import XCTest
@testable import SortyLib
@testable import SortyCore
@testable import SortyAI

enum TestSynchronization {
    // Shared lock for tests that mutate process-wide network privacy mode defaults.
    static let networkPrivacyModeLock = NSLock()
}

private final class SuspendedNetworkPrivacyURLProtocol: URLProtocol {
    nonisolated(unsafe) static var onStart: (() -> Void)?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() { Self.onStart?() }
    override func stopLoading() {}
}

final class NetworkPrivacyPolicyTests: XCTestCase {
    private var testDefaultsSuiteName = ""
    private var testDefaults: UserDefaults!

    override func setUp() {
        super.setUp()
        TestSynchronization.networkPrivacyModeLock.lock()
        testDefaultsSuiteName = "Sorty.NetworkPrivacyPolicyTests.\(UUID().uuidString)"
        testDefaults = UserDefaults(suiteName: testDefaultsSuiteName)
        testDefaults.removePersistentDomain(forName: testDefaultsSuiteName)
        NetworkPrivacyPolicy.setTestDefaultsSuiteName(testDefaultsSuiteName)
        testDefaults.removeObject(forKey: NetworkPrivacyPolicy.internetPrivacyModeKey)
    }

    override func tearDown() {
        SuspendedNetworkPrivacyURLProtocol.onStart = nil
        NetworkPrivacyPolicy.setTestDefaultsSuiteName(nil)
        testDefaults.removePersistentDomain(forName: testDefaultsSuiteName)
        testDefaults = nil
        testDefaultsSuiteName = ""
        TestSynchronization.networkPrivacyModeLock.unlock()
        super.tearDown()
    }

    func testLoopbackPolicyRedirectsRequestSupportCodexAndSparkleBlocking() async throws {
        XCTAssertFalse(NetworkPrivacyPolicy.isInternetPrivacyModeEnabled)
        XCTAssertTrue(NetworkPrivacyPolicy.isRequestAllowed(url: URL(string: "https://api.openai.com/v1/models")!))

        testDefaults.set(true, forKey: NetworkPrivacyPolicy.internetPrivacyModeKey)
        for (urlString, allowed) in [
            ("http://localhost:11434/api/tags", true),
            ("http://127.0.0.1:11434/api/tags", true),
            ("http://127.0.0.2:11434/api/tags", true),
            ("http://[::1]:11434/api/tags", true),
            ("http://[0:0:0:0:0:0:0:1]:11434/api/tags", true),
            ("http://126.0.0.1:11434/api/tags", false),
            ("https://api.openai.com/v1/models", false),
        ] {
            XCTAssertEqual(NetworkPrivacyPolicy.isRequestAllowed(url: URL(string: urlString)!), allowed, urlString)
        }

        let remote = URL(string: "https://api.openai.com/v1/models")!
        let local = URL(string: "http://localhost:11434/api/tags")!
        XCTAssertNoThrow(try AIRequestSupport.makeJSONRequest(url: local, method: "GET"))
        XCTAssertThrowsError(try AIRequestSupport.makeJSONRequest(url: remote, method: "GET")) { error in
            guard case AIClientError.internetAccessBlocked = error else { return XCTFail("Unexpected \(error)") }
        }

        // Loopback -> remote HTTP redirect is blocked.
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        var redirected: URLRequest?
        NetworkPrivacyURLSessionDelegate().urlSession(
            session,
            task: session.dataTask(with: local),
            willPerformHTTPRedirection: HTTPURLResponse(url: local, statusCode: 302, httpVersion: nil, headerFields: ["Location": remote.absoluteString])!,
            newRequest: URLRequest(url: remote)
        ) { redirected = $0 }
        XCTAssertNil(redirected)

        // Codex CLI health check and Sparkle updates stop before network access.
        do {
            try await CodexSubscriptionClient(config: .default).checkHealth()
            XCTFail("Expected privacy block")
        } catch let error as AIClientError {
            XCTAssertTrue(error.isInternetAccessBlocked)
        }
        await MainActor.run {
            let updater = SparkleUpdateManager()
            updater.checkForUpdates()
            XCTAssertEqual(updater.updateState, .error(NetworkPrivacyPolicy.blockedMessage))
        }
    }

    func testEnablingPrivacyModeCancelsInFlightRemoteRequest() async throws {
        NetworkPrivacyPolicy.setTestDefaultsSuiteName(nil)
        let key = NetworkPrivacyPolicy.internetPrivacyModeKey
        let previous = UserDefaults.standard.object(forKey: key)
        defer {
            if let previous { UserDefaults.standard.set(previous, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
        }
        UserDefaults.standard.set(false, forKey: key)
        let started = expectation(description: "Request started")
        SuspendedNetworkPrivacyURLProtocol.onStart = { started.fulfill() }

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SuspendedNetworkPrivacyURLProtocol.self]
        let session = NetworkPrivacyPolicy.makeSession(configuration: config)
        defer { session.invalidateAndCancel() }

        let task = Task { try await session.data(from: URL(string: "https://example.com/private-upload")!) }
        await fulfillment(of: [started], timeout: 1)
        UserDefaults.standard.set(true, forKey: key)

        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .cancelled)
        }
    }

    func testAIRequestSupportEndpointsRetriesPayloadDetectionAndSSEBuffer() async throws {
        // Endpoints.
        let geminiBase = try XCTUnwrap(AIProvider.gemini.defaultAPIURL)
        XCTAssertEqual(try AIRequestSupport.openAIChatCompletionsURL(from: geminiBase).absoluteString, "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions")
        for apiURL in [geminiBase, geminiBase + "/", geminiBase + "/chat/completions"] {
            XCTAssertEqual(try AIRequestSupport.openAIModelsURL(from: apiURL).absoluteString, "https://generativelanguage.googleapis.com/v1beta/openai/models")
        }
        XCTAssertEqual(try AIRequestSupport.openAIModelsURL(from: "https://proxy.example.com/custom/v1/chat/completions/extra").absoluteString, "https://proxy.example.com/custom/v1/models")

        // Payload-too-large detection.
        XCTAssertFalse(AIRequestSupport.isPayloadTooLarge(AIClientError.apiError(statusCode: 400, message: "Invalid model")))
        XCTAssertTrue(AIRequestSupport.isPayloadTooLarge(AIClientError.apiError(statusCode: 413, message: "Request rejected")))
        XCTAssertFalse(AIRequestSupport.isPayloadTooLarge(AIClientError.apiError(statusCode: 413, message: "The model reached its output limit before finishing the organization plan.")))
        XCTAssertTrue(AIRequestSupport.isPayloadTooLarge(AIClientError.apiError(statusCode: 400, message: "Unsupported image format")))

        // Transient HTTP retries: 502 retries until 200; 400 and quota-exhausted 429 do not retry.
        let url = URL(string: "https://example.com/v1/chat/completions")!
        var attempts502 = 0
        let (_, resp502) = try await AIRequestSupport.withTransientHTTPRetry(delays: [.zero, .zero]) {
            attempts502 += 1
            return (Data(), HTTPURLResponse(url: url, statusCode: attempts502 < 3 ? 502 : 200, httpVersion: nil, headerFields: nil)! as URLResponse)
        }
        XCTAssertEqual(attempts502, 3)
        XCTAssertEqual((resp502 as? HTTPURLResponse)?.statusCode, 200)

        for (code, body) in [(400, ""), (429, "Free tier quota exhausted")] {
            var attempts = 0
            _ = try await AIRequestSupport.withTransientHTTPRetry(delays: [.zero]) {
                attempts += 1
                return (Data(body.utf8), HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: nil)! as URLResponse)
            }
            XCTAssertEqual(attempts, 1, "HTTP \(code)")
        }

        // SSE buffer preserves incomplete payload before [DONE].
        var sse = AIRequestSupport.SSEDataBuffer()
        XCTAssertNil(sse.consume(line: "data: {\"partial\": true"))
        XCTAssertEqual(sse.consume(line: "data: [DONE]"), "{\"partial\": true")
        XCTAssertEqual(sse.flush(), "[DONE]")
    }

    func testQuotaClassificationCredentialRedactionPathMaskingAndLogScrubbing() throws {
        // Quota vs generic 429 + URL api_key redaction.
        let freeTier = "Free tier requests on this model are rate-limited. Upgrade to paid credits"
        let quotaErr = AIClientError.apiError(statusCode: 429, message: freeTier)
        XCTAssertTrue(quotaErr.isQuotaExhausted)
        XCTAssertFalse(AIClientError.apiError(statusCode: 429, message: "Too many requests").isQuotaExhausted)
        XCTAssertFalse(AIClientError.apiError(statusCode: 403, message: freeTier).isQuotaExhausted)

        let secret = "AIzaShort_key-with-hyphen"
        let redactedErr = AIClientError.apiError(statusCode: 403, message: "Rejected https://example.com/v1?api_key=\(secret)&model=test")
        XCTAssertFalse(redactedErr.failureReason?.contains(secret) == true)
        XCTAssertTrue(redactedErr.failureReason?.contains("api_key=[REDACTED KEY]") == true)

        // PrivacyPathMasker redacts /Users/, /users/, and non-Users username segments without partial-segment false positives.
        XCTAssertEqual(PrivacyPathMasker.redactedPath("/Users/alice/Downloads/Docs"), "/Users/[REDACTED_USER]/Downloads/Docs")
        XCTAssertEqual(PrivacyPathMasker.redactedText("A: /Users/alex/D | B: /users/jordan/E", currentUsername: "ignored"), "A: /Users/[REDACTED_USER]/D | B: /users/[REDACTED_USER]/E")
        XCTAssertEqual(PrivacyPathMasker.redactedText("scan /Volumes/Data/alice/Invoices and /home/alice/.config", currentUsername: "alice"), "scan /Volumes/Data/[REDACTED_USER]/Invoices and /home/[REDACTED_USER]/.config")
        XCTAssertNil(PrivacyPathMasker.userPathSegments(in: "/tmp/alice_backup/files", currentUsername: "alice"))

        // Bug-report log scrubbing drops filenames/free text, keeps structured codes, and filters recent errors.
        let scrubbed = LogManager.scrubForReport("Move failed: “Tax Return 2025.pdf” in “Finance”. Retried budget.xlsx (code 516)")
        XCTAssertFalse(scrubbed.contains("Tax Return") || scrubbed.contains("Finance") || scrubbed.contains("budget"))
        XCTAssertTrue(scrubbed.contains("code 516"))
        let ctxScrubbed = LogManager.scrubForReport(#"Request failed | Context: {"provider":"openai","status":429,"file":"notes.txt","detail":"Folder Taxes"}"#)
        XCTAssertTrue(ctxScrubbed.contains(#""provider":"openai""#) && ctxScrubbed.contains(#""status":429"#))
        XCTAssertFalse(ctxScrubbed.contains("notes") || ctxScrubbed.contains("Taxes"))

        let logDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: logDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: logDir) }
        let now = Date()
        let iso = ISO8601DateFormatter()
        try """
        [\(iso.string(from: now.addingTimeInterval(-3_600)))] [ERROR] [Organizer] old failure
        [\(iso.string(from: now.addingTimeInterval(-60)))] [INFO] [Organizer] routine step
        [\(iso.string(from: now.addingTimeInterval(-60)))] [ERROR] [Organizer] HTTP 429 from provider
        """.write(to: logDir.appendingPathComponent("sorty.log"), atomically: true, encoding: .utf8)
        let excerpt = LogManager.recentIssues(in: logDir, now: now)
        XCTAssertTrue(excerpt.contains("HTTP 429 from provider"))
        XCTAssertFalse(excerpt.contains("old failure") || excerpt.contains("routine step"))
    }

    @MainActor
    func testSecurityManagerLockExpiryAndFeatureFlagBypass() async throws {
        UserDefaults.standard.removeObject(forKey: "sensitiveActionAuthenticationEnabled")
        defer { UserDefaults.standard.removeObject(forKey: "sensitiveActionAuthenticationEnabled") }
        let manager = SecurityManager()

        XCTAssertFalse(manager.isUnlocked)
        XCTAssertTrue(manager.isSessionExpired)
        manager.sessionTimeoutInterval = 0.05
        manager.refreshSession()
        XCTAssertFalse(manager.isSessionExpired)
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertTrue(manager.isSessionExpired)

        manager.isUnlocked = true
        manager.authenticationMethod = .biometric
        manager.lock()
        XCTAssertFalse(manager.isUnlocked)
        XCTAssertEqual(manager.authenticationMethod, .none)
        XCTAssertTrue(manager.isSessionExpired)

        let bypassed = await manager.authenticateForSensitiveAction(reason: "Test")
        XCTAssertTrue(bypassed)
        XCTAssertFalse(manager.isUnlocked)
    }
}
