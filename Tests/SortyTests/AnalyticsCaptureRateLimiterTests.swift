import Foundation
import XCTest
@testable import SortyCore
@testable import SortyLib

final class AnalyticsCaptureRateLimiterTests: XCTestCase {
    func testAnalyticsAndReliabilityRateLimitersEnforceWindowAndReset() {
        var analytics = AnalyticsCaptureRateLimiter()
        for _ in 0..<120 { XCTAssertTrue(analytics.shouldCapture(now: 10)) }
        XCTAssertFalse(analytics.shouldCapture(now: 10))
        XCTAssertTrue(analytics.shouldCapture(now: 70))
        analytics.reset()
        XCTAssertTrue(analytics.shouldCapture(now: 10))

        var reliability = ReliabilityCaptureRateLimiter()
        for _ in 0..<30 { XCTAssertTrue(reliability.shouldCapture(now: 10)) }
        XCTAssertFalse(reliability.shouldCapture(now: 10))
        XCTAssertTrue(reliability.shouldCapture(now: 70))
        reliability.reset()
        XCTAssertTrue(reliability.shouldCapture(now: 10))
    }

    func testAnalyticsEventNamesValidationAndCountryCode() {
        XCTAssertEqual(AnalyticsEventName.workflow(workflow: "organize", stage: "plan_ready", outcome: "success"), "Organize Plan Ready")
        XCTAssertEqual(AnalyticsEventName.workflow(workflow: "organize", stage: "plan_generation", outcome: "failed"), "Organize Plan Generation Failed")
        XCTAssertEqual(AnalyticsEventName.workflow(workflow: "duplicate_scan", stage: "cancelled", outcome: "cancelled"), "Duplicate Scan Cancelled")
        XCTAssertEqual(AnalyticsEventName.workflow(workflow: "app", stage: "deleted", outcome: "success"), "App Deleted")
        XCTAssertEqual(AnalyticsEventName.workflow(workflow: "app", stage: "moved", outcome: "success"), "App Moved")
        XCTAssertEqual(AnalyticsEventName.workflow(workflow: "app", stage: "move", outcome: "failed"), "App Move Failed")
        XCTAssertEqual(AnalyticsEventName.workflow(workflow: "app", stage: "move", outcome: "cancelled"), "App Move Cancelled")
        XCTAssertEqual(AnalyticsEventName.feature(subfeature: "health_check", action: "completed", outcome: "success"), "Health Check Completed")
        XCTAssertEqual(AnalyticsEventName.feature(subfeature: "custom_personas", action: "persona_selected", outcome: "success"), "Custom Personas Selected")
        XCTAssertEqual(AnalyticsEventName.buttonClicked("apply_changes"), "Apply Changes Clicked")
        XCTAssertEqual(AnalyticsEventName.screenName(screen: "settings", section: "advanced"), "Settings › Advanced")
        XCTAssertEqual(AnalyticsEventName.screenName(screen: "settings_ai_provider", section: "ai_provider"), "Settings › AI Provider")

        XCTAssertTrue(AnalyticsEventName.isValid("Organize Plan Ready"))
        XCTAssertFalse(AnalyticsEventName.isValid("app:feature_used"))
        XCTAssertFalse(AnalyticsEventName.isValid("/Users/me/Documents"))
        XCTAssertFalse(AnalyticsEventName.isValid(String(repeating: "A", count: 81)))
        XCTAssertEqual(AnalyticsManager.countryCode(locale: Locale(identifier: "en_GB")), "GB")
    }
}

@MainActor
final class ReliabilityErrorDiagnosticsTests: XCTestCase {
    func testRequestContextRedactsSecretsAndClassifiesEndpointKinds() {
        let secret = "private-customer-model-and-api-key"
        var config = AIConfig(
            provider: .openAICompatible,
            apiURL: "https://private.example/\(secret)?key=\(secret)",
            apiKey: secret,
            model: secret,
            requestTimeout: 75,
            maxTokens: 2048,
            enableStreaming: true,
            enableVision: false
        )
        let context = AIRequestDiagnosticContext(config: config, fileCount: 350, attachmentCount: 0)
        config.provider = .gemini
        let data = ReliabilityManager.requestDiagnostics(context)

        XCTAssertEqual(data["ai_provider"] as? String, AIProvider.openAICompatible.rawValue)
        XCTAssertEqual(data["endpoint_kind"] as? String, "custom")
        XCTAssertEqual(data["model_family"] as? String, "other")
        XCTAssertEqual(data["configured_timeout_seconds"] as? Int, 75)
        XCTAssertEqual(data["output_token_limit"] as? Int, 2048)
        XCTAssertFalse(String(describing: data).contains(secret))
        XCTAssertFalse(String(reflecting: context).contains(secret))
        XCTAssertFalse(String(describing: data).contains("private.example"))

        let endpoints: [(AIProvider, String?, AIRequestDiagnosticContext.EndpointKind)] = [
            (.gemini, AIProvider.gemini.defaultAPIURL, .provider),
            (.ollama, "http://localhost:11434", .local),
            (.openAICompatible, "http://[::1]:8080/v1", .local),
            (.openAI, "https://proxy.example/v1", .custom),
            (.appleFoundationModel, nil, .onDevice)
        ]
        for (provider, url, expected) in endpoints {
            XCTAssertEqual(AIRequestDiagnosticContext(config: AIConfig(provider: provider, apiURL: url, model: "m")).endpointKind, expected)
        }
    }

    func testProviderCodesBillingDecodingAndLimitHintsNeverLeakUntrustedContent() {
        let notFound = ReliabilityManager.errorDiagnostics(
            AIClientError.apiError(statusCode: 404, message: #"{"error":{"code":"model_not_found","message":"private-file secret-token","param":"private-param"}}"#)
        )
        XCTAssertEqual(notFound["provider_error_code"] as? String, "model_not_found")
        XCTAssertFalse(String(describing: notFound).contains("private"))
        XCTAssertFalse(String(describing: notFound).contains("secret-token"))

        for msg in [
            #"{"error":{"code":"insufficient_credits","message":"secret-token private-file"}}"#,
            #"{"code":"insufficient_credits","message":"secret-token private-file"}"#
        ] {
            let d = ReliabilityManager.errorDiagnostics(AIClientError.apiError(statusCode: 402, message: msg))
            XCTAssertEqual(d["provider_error_code"] as? String, "insufficient_credits")
            XCTAssertEqual(d["provider_reason_recognized"] as? Bool, true)
            XCTAssertFalse(String(describing: d).contains("secret-token"))
            XCTAssertFalse(String(describing: d).contains("private-file"))
        }

        for unknown in ["private-file secret-token", #"{"error":{"code":"private-secret-code"}}"#, String(repeating: "x", count: 65_537)] {
            let d = ReliabilityManager.errorDiagnostics(AIClientError.apiError(statusCode: 402, message: unknown))
            XCTAssertNil(d["provider_error_code"])
            XCTAssertEqual(d["provider_reason_recognized"] as? Bool, false)
            XCTAssertFalse(String(describing: d).contains("private"))
        }

        for (ctx, expected) in [
            ("Invalid JSON response from AI", "invalid_json"),
            ("Response missing required fields", "missing_required_fields"),
            ("HTTP 200 contained no completion text (private-response)", "empty_completion"),
            ("The model stream ended before its completion event.", "incomplete_stream"),
            ("private-response", "unknown")
        ] {
            let d = ReliabilityManager.errorDiagnostics(AIClientError.jsonDecodingError(context: ctx))
            XCTAssertEqual(d["decoding_failure"] as? String, expected)
            XCTAssertFalse(String(describing: d).contains("private-response"))
        }

        for (msg, expectedHint) in [
            ("The model reached its output limit.", "output"),
            ("Anthropic reached max_tokens.", "output"),
            ("Maximum context length exceeded.", "context"),
            ("Request entity too large.", "request_size"),
            ("Rejected.", "unknown")
        ] {
            let d = ReliabilityManager.errorDiagnostics(AIClientError.apiError(statusCode: 413, message: msg + " private-file-name secret-token"))
            XCTAssertEqual(d["limit_hint"] as? String, expectedHint)
            XCTAssertFalse(String(describing: d).contains("private-file-name"))
            XCTAssertFalse(String(describing: d).contains("secret-token"))
        }
    }

    func testBreadcrumbsUIOperationsAndErrorPrivacyRedaction() {
        XCTAssertNil(ReliabilityManager.uiOperationDiagnostics("private-folder", phase: "constructing", itemCount: 1))
        XCTAssertNil(ReliabilityManager.uiOperationDiagnostics("organize_folder_panel", phase: "secret-token", itemCount: 1))
        let uiData = ReliabilityManager.uiOperationDiagnostics("duplicates_exact_section", phase: "expanding", itemCount: 12345)
        XCTAssertEqual(uiData?["phase"] as? String, "expanding")
        XCTAssertNotNil(uiData?["item_count_bucket"])
        XCTAssertFalse(String(describing: uiData).contains("12345"))

        XCTAssertNotNil(ReliabilityManager.workflowDiagnostics(workflow: "duplicate_scan", stage: "scanning", outcome: "started"))
        XCTAssertNil(ReliabilityManager.workflowDiagnostics(workflow: "private-folder", stage: "scanning", outcome: "started"))
        XCTAssertNil(ReliabilityManager.workflowDiagnostics(workflow: "organize", stage: "private-stage", outcome: "started"))
        XCTAssertNil(ReliabilityManager.workflowDiagnostics(workflow: "organize", stage: "started", outcome: "private-outcome"))
        XCTAssertNotNil(ReliabilityManager.screenDiagnostics("settings_ai_provider"))
        XCTAssertNil(ReliabilityManager.screenDiagnostics("settings_private-customer"))

        let customDomain = NSError(domain: "private-file-name", code: NSURLErrorCancelled)
        XCTAssertFalse(ReliabilityManager.shouldIgnore(customDomain))
        XCTAssertNil(ReliabilityManager.errorDiagnostics(customDomain)["system_error_domain"])

        let corrupted = DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "private response"))
        let corruptedDiag = ReliabilityManager.errorDiagnostics(corrupted)
        XCTAssertEqual(corruptedDiag["decoding_failure"] as? String, "data_corrupted")
        XCTAssertFalse(String(describing: corruptedDiag).contains("private response"))

        let mismatch = OrganizationError.planDirectoryMismatch(expected: "/private/source", actual: "/private/target")
        XCTAssertEqual(ReliabilityManager.classify(mismatch).cause, "plan_directory_mismatch")
        XCTAssertFalse(String(describing: ReliabilityManager.errorDiagnostics(mismatch)).contains("/private/"))

        let partial = FileSystemError.partialApplyFailure(operations: [], underlyingDescription: "private filename")
        XCTAssertEqual(ReliabilityManager.classify(partial).cause, "partial_apply_failure")
        XCTAssertEqual(ReliabilityManager.classify(partial).category, "filesystem")
        XCTAssertFalse(String(describing: ReliabilityManager.errorDiagnostics(partial)).contains("private"))
    }

    func testClassificationFaultsIssueTitleAndSDKEventKinds() {
        let http503 = AIClientError.apiError(statusCode: 503, message: "private credential")
        XCTAssertEqual(ReliabilityManager.classify(http503).cause, "http_503")
        XCTAssertEqual(ReliabilityManager.errorDiagnostics(http503)["http_status"] as? Int, 503)
        XCTAssertFalse(String(describing: ReliabilityManager.errorDiagnostics(http503)).contains("private credential"))

        let quota = AIClientError.apiError(statusCode: 429, message: "insufficient quota")
        XCTAssertEqual(ReliabilityManager.classify(quota).cause, "quota_exhausted")

        let timeout = AIClientError.networkError(URLError(.timedOut))
        XCTAssertEqual(ReliabilityManager.classify(timeout).cause, "timeout")
        XCTAssertEqual(ReliabilityManager.errorDiagnostics(timeout)["system_error_code"] as? Int, NSURLErrorTimedOut)
        XCTAssertTrue(ReliabilityManager.shouldIgnore(AIClientError.networkError(URLError(.cancelled))))

        let localTimeout = AIClientError.cliTimedOut
        XCTAssertEqual(ReliabilityManager.classify(localTimeout).cause, "cli_timeout")
        XCTAssertNil(ReliabilityManager.errorDiagnostics(localTimeout)["http_status"])

        let faults: [(Error, ReliabilityFault)] = [
            (localTimeout, .system),
            (AIClientError.apiError(statusCode: 413, message: ""), .sorty),
            (http503, .aiProvider),
            (quota, .aiProvider),
            (AIClientError.apiError(statusCode: 401, message: ""), .setup),
            (AIClientError.apiError(statusCode: 404, message: ""), .setup),
            (AIClientError.jsonDecodingError(context: "private"), .aiOutput),
            (timeout, .network),
            (FileSystemError.diskFull(path: "/private/file", underlyingErrno: nil), .system),
            (OrganizationError.noCurrentPlan, .sorty),
            (NSError(domain: "com.example", code: 1), .unknown)
        ]
        for (error, expected) in faults {
            XCTAssertEqual(ReliabilityManager.classify(error).fault, expected, "\(error)")
        }

        let title = ReliabilityManager.issueTitle(
            feature: "organize",
            operation: "generate_plan",
            classification: ReliabilityManager.classify(AIClientError.apiError(statusCode: 413, message: "private-file-name"))
        )
        XCTAssertEqual(title.type, "SortyError")
        XCTAssertEqual(title.value, "Organize › Generate plan — HTTP 413 (request too large)")

        XCTAssertEqual(ReliabilityEventKind.inferred(exceptionTypes: ["App Hanging"], isFatal: false, hasUnhandledException: false), .hang)
        XCTAssertEqual(ReliabilityEventKind.inferred(exceptionTypes: ["App Hang Fully Blocked"], isFatal: false, hasUnhandledException: false), .hang)
        XCTAssertEqual(ReliabilityEventKind.inferred(exceptionTypes: ["WatchdogTermination"], isFatal: true, hasUnhandledException: false), .watchdogTermination)
        XCTAssertEqual(ReliabilityEventKind.inferred(exceptionTypes: ["EXC_BAD_ACCESS"], isFatal: true, hasUnhandledException: true), .crash)
    }
}
