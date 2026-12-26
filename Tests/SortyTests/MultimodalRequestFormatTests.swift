import Foundation
import XCTest
@testable import SortyLib
@testable import SortyCore
@testable import SortyAI

final class MultimodalRequestFormatTests: XCTestCase {
    private var testDefaultsSuiteName = ""
    private var testDefaults: UserDefaults!

    override func setUp() {
        super.setUp()
        TestSynchronization.networkPrivacyModeLock.lock()
        testDefaultsSuiteName = "Sorty.MultimodalRequestFormatTests.\(UUID().uuidString)"
        testDefaults = UserDefaults(suiteName: testDefaultsSuiteName)
        testDefaults.removePersistentDomain(forName: testDefaultsSuiteName)
        NetworkPrivacyPolicy.setTestDefaultsSuiteName(testDefaultsSuiteName)
        testDefaults.set(false, forKey: NetworkPrivacyPolicy.internetPrivacyModeKey)

        MockHTTPURLProtocol.reset()
        AIRequestSupport.sessionOverride = { _ in
            let config = URLSessionConfiguration.ephemeral
            config.protocolClasses = [MockHTTPURLProtocol.self]
            return URLSession(configuration: config)
        }
    }

    override func tearDown() {
        AIRequestSupport.sessionOverride = nil
        NetworkPrivacyPolicy.setTestDefaultsSuiteName(nil)
        testDefaults.removePersistentDomain(forName: testDefaultsSuiteName)
        testDefaults = nil
        testDefaultsSuiteName = ""
        TestSynchronization.networkPrivacyModeLock.unlock()
        super.tearDown()
    }

    private func okJSON(_ request: URLRequest, _ body: String, status: Int = 200, headers: [String: String]? = nil) -> (HTTPURLResponse, Data) {
        (HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: headers)!, Data(body.utf8))
    }

    private func chatPlanBody(folder: String, file: String) -> String {
        #"{"choices":[{"message":{"content":"{\"folders\":[{\"name\":\"\#(folder)\",\"files\":[\"\#(file)\"]}],\"unorganized\":[]}"}}]}"#
    }

    func testReasoningModelUsesCompletionBudgetAndOmitsTemperature() throws {
        let client = OpenAIClient(config: AIConfig(provider: .openAI, apiKey: "k", model: "gpt-5-mini"))
        let url = try XCTUnwrap(URL(string: "https://api.openai.com/v1/chat/completions"))
        let body = try client.makeCompletionRequest(
            url: url, headers: [:], body: ["max_tokens": 321, "temperature": 0.2]
        ).jsonBody()
        XCTAssertEqual(body["max_completion_tokens"] as? Int, 321)
        XCTAssertNil(body["max_tokens"])
        XCTAssertNil(body["temperature"])
    }

    func testRejectedParameterAndSingleFileBudgetRecovery() async throws {
        let file = FileItem(path: "/tmp/report.pdf", name: "report", extension: "pdf", ocrText: "private-ocr-marker")
        let config = AIConfig(provider: .groq, apiURL: "https://groq.invalid/openai", apiKey: "k",
                              model: "test", enableStreaming: false, enableDeepScan: false)
        for status in [400, 413] {
            MockHTTPURLProtocol.reset()
            MockHTTPURLProtocol.requestHandler = { request in
                let body = try request.jsonBody()
                let rejected = status == 400 ? body["temperature"] != nil : (body["max_tokens"] as? Int ?? 0) > 2000
                if rejected {
                    return self.okJSON(request, status == 400 ? "unsupported parameter: temperature" : "Request too large", status: status)
                }
                return self.okJSON(request, self.chatPlanBody(folder: "Reports", file: "report.pdf"))
            }
            let plan = try await OpenAIClient(config: config).analyze(files: [file], customInstructions: "Use Reports")
            XCTAssertEqual(plan.suggestions.first?.files.first?.path, file.path)
            XCTAssertEqual(MockHTTPURLProtocol.capturedRequests().count, 2)
            let retry = try XCTUnwrap(MockHTTPURLProtocol.lastRequest).jsonBody()
            let messages = try XCTUnwrap(retry["messages"] as? [[String: Any]])
            let prompt = try XCTUnwrap(messages.last?["content"] as? String)
            XCTAssertTrue(prompt.contains("Use Reports"))
            XCTAssertFalse(prompt.contains("private-ocr-marker"))
        }
    }

    func testOpenCodeRoutingAndEndpoints() async throws {
        // Plan-specific format routing table.
        let routingCases: [(AIProvider, String, OpenCodeAPIFormat)] = [
            (.openCodeZen, "qwen3.8-max", .chatCompletions),
            (.openCodeGo, "qwen3.8-max", .messages),
            (.openCodeZen, " CLAUDE-SONNET-4-6 ", .messages),
            (.openCodeGo, "gpt-6-luna", .responses),
            (.openCodeZen, "gemini-3.1-pro", .gemini),
            (.openCodeGo, "minimax-m3", .messages),
            (.openCodeGo, "minimax-m2.7", .chatCompletions),
            (.openCodeZen, "muse-wonder-1.0", .responses),
        ]
        for (provider, model, expected) in routingCases {
            XCTAssertEqual(provider.openCodeAPIFormat(for: model), expected, "\(provider)/\(model)")
        }

        // OpenCode Go Messages uses Anthropic client + session header across health checks.
        let goMsg = try AIClientFactory.createClient(config: AIConfig(provider: .openCodeGo, apiURL: AIProvider.openCodeGo.defaultAPIURL, apiKey: "go-key", model: "minimax-m3", enableStreaming: false))
        XCTAssertTrue(goMsg is AnthropicClient)
        MockHTTPURLProtocol.requestHandler = { self.okJSON($0, #"{"content":[{"type":"text","text":"OK"}],"stop_reason":"end_turn"}"#) }
        let msgReply = try await goMsg.generateText(prompt: "Hello", systemPrompt: nil)
        XCTAssertEqual(msgReply, "OK")
        let msgReq = try XCTUnwrap(MockHTTPURLProtocol.lastRequest)
        XCTAssertEqual(msgReq.url?.absoluteString, "https://opencode.ai/inference/go/anthropic/v1/messages")
        XCTAssertEqual(msgReq.value(forHTTPHeaderField: "Authorization"), "Bearer go-key")
        let session = try XCTUnwrap(msgReq.value(forHTTPHeaderField: "x-opencode-session"))
        try await goMsg.checkHealth()
        XCTAssertEqual(MockHTTPURLProtocol.lastRequest?.value(forHTTPHeaderField: "x-opencode-session"), session)

        // OpenCode Go Chat endpoint & OpenCode Zen Responses endpoint.
        let goChat = OpenAIClient(config: AIConfig(provider: .openCodeGo, apiURL: AIProvider.openCodeGo.defaultAPIURL, apiKey: "go-key", model: "glm-5.3", enableStreaming: false))
        MockHTTPURLProtocol.requestHandler = { self.okJSON($0, self.chatPlanBody(folder: "Docs", file: "report.pdf")) }
        _ = try await goChat.analyze(files: [FileItem(path: "/tmp/report.pdf", name: "report", extension: "pdf")])
        XCTAssertEqual(MockHTTPURLProtocol.lastRequest?.url?.absoluteString, "https://opencode.ai/inference/go/openai/v1/chat/completions")

        let zenResp = try AIClientFactory.createClient(config: AIConfig(provider: .openCodeZen, apiURL: AIProvider.openCodeZen.defaultAPIURL, apiKey: "zen-key", model: "gpt-6-luna", enableStreaming: false))
        MockHTTPURLProtocol.requestHandler = { self.okJSON($0, #"{"status":"completed","output":[{"type":"reasoning","summary":[]},{"type":"message","content":[{"type":"output_text","text":"OK"}]}]}"#) }
        let respReply = try await zenResp.generateText(prompt: "Hello", systemPrompt: "Be concise")
        XCTAssertEqual(respReply, "OK")
        let respReq = try XCTUnwrap(MockHTTPURLProtocol.lastRequest)
        XCTAssertEqual(respReq.url?.absoluteString, "https://opencode.ai/inference/openai/v1/responses")
        let respBody = try respReq.jsonBody()
        XCTAssertNil(respBody["messages"])
        XCTAssertEqual(respBody["store"] as? Bool, false)
    }

    func testOpenCodeNativeStreamsAndGeminiFormatting() async throws {
        // Responses delta + incomplete rejection; Gemini thought filtering, missing finishReason, MAX_TOKENS rejection.
        let respClient = OpenAIClient(config: AIConfig(provider: .openCodeGo, model: "gpt-6-luna"))
        XCTAssertThrowsError(try respClient.normalizedCompletion(["type": "response.incomplete", "response": ["status": "incomplete"]], streaming: true))
        let delta = try respClient.normalizedCompletion(["type": "response.output_text.delta", "delta": "hello"], streaming: true)
        XCTAssertEqual(AIRequestSupport.streamCompletionChunk(from: delta), "hello")

        let gemini = OpenAIClient(config: AIConfig(provider: .openCodeZen, model: "gemini-3.1-pro"))
        let filtered = try gemini.normalizedCompletion(["candidates": [["content": ["parts": [["text": "secret", "thought": true], ["text": "visible"]]], "finishReason": "STOP"]]])
        XCTAssertEqual(AIRequestSupport.extractChatMessageText(from: try XCTUnwrap((filtered["choices"] as? [[String: Any]])?.first)), "visible")
        let noFinish = try gemini.normalizedCompletion(["candidates": [["content": ["parts": [["text": "visible"]]]]]])
        XCTAssertEqual((noFinish["choices"] as? [[String: Any]])?.first?["finish_reason"] as? String, "stop")
        XCTAssertThrowsError(try gemini.normalizedCompletion(["candidates": [["finishReason": "MAX_TOKENS"]]]))
        XCTAssertThrowsError(try gemini.normalizedCompletion(["candidates": [[:]]]))

        // Gemini image request preserves systemInstruction + inlineData.
        let gemReq = try gemini.makeCompletionRequest(
            url: URL(string: "https://opencode.ai/zen/v1/chat/completions")!,
            headers: [:],
            body: [
                "messages": [
                    ["role": "system", "content": "Be concise"],
                    ["role": "user", "content": [
                        ["type": "text", "text": "Describe"],
                        ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64,AQID"]],
                    ]],
                ],
                "max_tokens": 512,
                "stream": true,
            ]
        )
        XCTAssertEqual(gemReq.url?.path, "/inference/google/v1beta/models/gemini-3.1-pro:streamGenerateContent")
        XCTAssertEqual(gemReq.url?.query, "alt=sse")
        let gemBody = try gemReq.jsonBody()
        XCTAssertNotNil(gemBody["systemInstruction"])
        let parts = try XCTUnwrap(((gemBody["contents"] as? [[String: Any]])?.first?["parts"] as? [[String: Any]]))
        XCTAssertEqual(parts[1]["inlineData"] as? [String: String], ["mimeType": "image/jpeg", "data": "AQID"])

        // Responses SSE stream requires response.completed.
        let streamConfig = AIConfig(provider: .openCodeGo, apiURL: AIProvider.openCodeGo.defaultAPIURL, apiKey: "go-key", model: "gpt-6-luna", enableStreaming: true)
        let files = [FileItem(path: "/tmp/photo1.jpg", name: "photo1", extension: "jpg")]
        for completes in [true, false] {
            MockHTTPURLProtocol.requestHandler = { req in
                let plan = #"{"folders":[{"name":"Images","files":["photo1.jpg"]}],"unorganized":[]}"#
                let line = try JSONSerialization.data(withJSONObject: ["type": "response.output_text.delta", "delta": plan])
                var events = "data: \(String(decoding: line, as: UTF8.self))\n\n"
                if completes { events += "data: {\"type\":\"response.completed\",\"response\":{\"status\":\"completed\"}}\n\n" }
                return self.okJSON(req, events, headers: ["Content-Type": "text/event-stream"])
            }
            do {
                _ = try await OpenAIClient(config: streamConfig).analyze(files: files)
                XCTAssertTrue(completes)
            } catch AIClientError.jsonDecodingError where !completes {
            }
        }
    }

    func testOpenAIAndAnthropicMultimodalImagePayloads() async throws {
        let files = [FileItem(path: "/tmp/photo1.jpg", name: "photo1", extension: "jpg")]
        let images: [String: Data] = ["photo1.jpg": Data([0x01, 0x02, 0x03])]

        // OpenAI image_url + detail.
        let openAI = OpenAIClient(config: AIConfig(provider: .openAI, apiURL: "https://api.openai.com", apiKey: "k", model: "gpt-4o", enableStreaming: false, visionDetailLevel: .high))
        MockHTTPURLProtocol.requestHandler = { self.okJSON($0, self.chatPlanBody(folder: "Images", file: "photo1.jpg")) }
        _ = try await openAI.analyzeWithImages(files: files, imageData: images)
        let openAIJSON = try XCTUnwrap(MockHTTPURLProtocol.lastRequest).jsonBody()
        let openAIContent = try XCTUnwrap(((openAIJSON["messages"] as? [[String: Any]])?.last?["content"] as? [[String: Any]]))
        XCTAssertEqual((openAIContent.last?["image_url"] as? [String: Any])?["detail"] as? String, "high")

        // Anthropic base64 image source.
        let anthropic = AnthropicClient(config: AIConfig(provider: .anthropic, apiKey: "k", model: "claude-sonnet-4", enableStreaming: false))
        MockHTTPURLProtocol.reset()
        MockHTTPURLProtocol.requestHandler = { request in
            if try request.jsonBody()["temperature"] != nil {
                return self.okJSON(request, "temperature is not supported", status: 400)
            }
            return self.okJSON(request, #"{"content":[{"type":"text","text":"{\"folders\":[{\"name\":\"Images\",\"files\":[\"photo1.jpg\"]}],\"unorganized\":[]}"}]}"#)
        }
        _ = try await anthropic.analyzeWithImages(files: files, imageData: images)
        XCTAssertEqual(MockHTTPURLProtocol.capturedRequests().count, 2)
        let anthJSON = try XCTUnwrap(MockHTTPURLProtocol.lastRequest).jsonBody()
        let anthContent = try XCTUnwrap(((anthJSON["messages"] as? [[String: Any]])?.first?["content"] as? [[String: Any]]))
        let source = try XCTUnwrap(anthContent.last?["source"] as? [String: Any])
        XCTAssertEqual(source["type"] as? String, "base64")
        XCTAssertEqual(source["media_type"] as? String, "image/jpeg")
    }

    func testOpenRouterResponseHealingAndFallbackRetries() async throws {
        let files = [FileItem(path: "/tmp/report.pdf", name: "report", extension: "pdf")]
        let baseConfig = AIConfig(provider: .openRouter, apiURL: "https://openrouter.ai/api/v1", apiKey: "k", model: "openrouter/free", enableStreaming: false)

        // 1. Default request sends json_object + response-healing plugin without provider filter.
        MockHTTPURLProtocol.requestHandler = { self.okJSON($0, self.chatPlanBody(folder: "Documents", file: "report.pdf")) }
        _ = try await OpenAIClient(config: baseConfig).analyze(files: files)
        let firstJSON = try XCTUnwrap(MockHTTPURLProtocol.lastRequest).jsonBody()
        XCTAssertEqual((firstJSON["response_format"] as? [String: Any])?["type"] as? String, "json_object")
        XCTAssertNil(firstJSON["provider"])
        XCTAssertEqual((firstJSON["plugins"] as? [[String: Any]])?.first?["id"] as? String, "response-healing")

        // 2. Mid-stream provider 502 retries non-streaming with response-healing.
        var streamConfig = baseConfig; streamConfig.enableStreaming = true
        MockHTTPURLProtocol.reset()
        MockHTTPURLProtocol.requestHandler = { req in
            if (try req.jsonBody())["stream"] as? Bool == true {
                return self.okJSON(req, "data: {\"error\":{\"code\":502,\"message\":\"Provider disconnected\"},\"choices\":[{\"delta\":{\"content\":\"\"},\"finish_reason\":\"error\"}]}\n\ndata: [DONE]\n\n")
            }
            return self.okJSON(req, self.chatPlanBody(folder: "Documents", file: "report.pdf"))
        }
        let healed = try await OpenAIClient(config: streamConfig).analyze(files: files)
        XCTAssertEqual(healed.suggestions.first?.folderName, "Documents")
        XCTAssertNil(try XCTUnwrap(MockHTTPURLProtocol.lastRequest).jsonBody()["stream"])

        // 3. 404 unsupported params & empty completion both retry with portable JSON request.
        for rejectWith404 in [true, false] {
            MockHTTPURLProtocol.reset()
            MockHTTPURLProtocol.requestHandler = { req in
                if (try req.jsonBody())["response_format"] != nil {
                    if rejectWith404 {
                        return self.okJSON(req, #"{"error":{"message":"No endpoints found that can handle requested parameters"}}"#, status: 404)
                    }
                    return self.okJSON(req, #"{"choices":[{"message":{"content":null},"finish_reason":"stop"}]}"#)
                }
                return self.okJSON(req, self.chatPlanBody(folder: "Documents", file: "report.pdf"))
            }
            let plan = try await OpenAIClient(config: baseConfig).analyze(files: files)
            XCTAssertEqual(plan.suggestions.first?.folderName, "Documents")
            let reqs = MockHTTPURLProtocol.capturedRequests()
            XCTAssertEqual(reqs.count, 2)
            let fallback = try reqs[1].jsonBody()
            XCTAssertNil(fallback["response_format"])
            XCTAssertNil(fallback["plugins"])
        }

        // 4. Free route rejecting image input retries text-only.
        MockHTTPURLProtocol.reset()
        let photo = [FileItem(path: "/tmp/photo.jpg", name: "photo", extension: "jpg")]
        MockHTTPURLProtocol.requestHandler = { req in
            let messages = try XCTUnwrap((try req.jsonBody())["messages"] as? [[String: Any]])
            if messages.last?["content"] is [[String: Any]] {
                return self.okJSON(req, #"{"error":{"message":"No endpoints found that support image input"}}"#, status: 404)
            }
            return self.okJSON(req, self.chatPlanBody(folder: "Images", file: "photo.jpg"))
        }
        let textFallback = try await OpenAIClient(config: baseConfig).analyzeWithImages(files: photo, imageData: ["photo.jpg": Data([1, 2])])
        XCTAssertEqual(textFallback.suggestions.first?.folderName, "Images")
        let lastMsgs = try XCTUnwrap((try MockHTTPURLProtocol.capturedRequests()[1].jsonBody())["messages"] as? [[String: Any]])
        XCTAssertTrue(lastMsgs.last?["content"] is String)
    }
}

private final class MockHTTPURLProtocol: URLProtocol {
    nonisolated(unsafe) static var requestHandler: ((URLRequest) throws -> (HTTPURLResponse, Data))?
    nonisolated(unsafe) static var lastRequest: URLRequest?
    nonisolated(unsafe) static var requests: [URLRequest] = []
    private static let lock = NSLock()

    static func reset() {
        lock.lock(); defer { lock.unlock() }
        requestHandler = nil; lastRequest = nil; requests = []
    }

    static func capturedRequests() -> [URLRequest] {
        lock.lock(); defer { lock.unlock() }
        return requests
    }

    override class func canInit(with request: URLRequest) -> Bool {
        // This protocol belongs only to the test session. Never let an
        // unfamiliar provider fall through to the real network.
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        Self.lastRequest = request
        Self.requests.append(request)
        let handler = Self.requestHandler
        Self.lock.unlock()
        guard let handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

private extension URLRequest {
    func jsonBody() throws -> [String: Any] {
        let body = try XCTUnwrap(serializedBodyData())
        return try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
    }

    func serializedBodyData() -> Data? {
        if let httpBody { return httpBody }
        guard let stream = httpBodyStream else { return nil }
        stream.open(); defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let n = stream.read(&buffer, maxLength: buffer.count)
            if n <= 0 { break }
            data.append(buffer, count: n)
        }
        return data
    }
}
