//
//  OpenAIClient.swift
//  Sorty
//
//  OpenAI-Compatible API Client with Streaming Support
//

import Foundation
import CryptoKit

/// Persists the per-provider fast-mode toggles for API paths.
/// Codex subscription fast mode keeps its own key in `CodexSubscriptionSettings`.
public enum FastModeSettings {
    public static let openAIFastModeKey = "openAIFastMode"
    public static let openRouterFastModeKey = "openRouterFastMode"

    public static var isOpenAIFastModeEnabled: Bool {
        UserDefaults.standard.bool(forKey: openAIFastModeKey)
    }

    public static var isOpenRouterFastModeEnabled: Bool {
        UserDefaults.standard.bool(forKey: openRouterFastModeKey)
    }
}

public final class OpenAIClient: AIClientProtocol, Sendable {
    public let config: AIConfig
    private let sessionID = UUID().uuidString
    @MainActor public weak var streamingDelegate: StreamingDelegate?
    
    public init(config: AIConfig) {
        self.config = config
    }

    private func authHeaders() -> [String: String] {
        var headers = ProviderAuthResolver.authHeaders(for: config.provider, config: config)
        if config.provider == .openCodeGo {
            headers["User-Agent"] = "Sorty/1.0"
            headers["x-opencode-session"] = sessionID
        }
        return headers
    }

    private var usesNativeOpenCodeCompletion: Bool {
        let format = config.provider.openCodeAPIFormat(for: config.model)
        return format == .responses || format == .gemini
    }

    /// Converts the shared prompt into the protocol required by this OpenCode model.
    func makeCompletionRequest(url: URL, headers: [String: String], body: [String: Any]) throws -> URLRequest {
        let format = config.provider.openCodeAPIFormat(for: config.model)
        let streaming = body["stream"] as? Bool ?? false
        func openCodeURL() throws -> URL {
            guard let endpoint = config.provider.openCodeEndpoint(for: config.model, streaming: streaming) else {
                throw AIClientError.invalidURL
            }
            return endpoint
        }
        guard usesNativeOpenCodeCompletion else {
            let url = format == nil ? url : try openCodeURL()
            var payload = body
            if url.host == "api.openai.com" {
                let model = config.model.lowercased()
                if ["gpt-5", "gpt-6", "o1", "o3", "o4"].contains(where: model.hasPrefix) {
                    if let limit = payload.removeValue(forKey: "max_tokens") {
                        payload["max_completion_tokens"] = limit
                    }
                    payload.removeValue(forKey: "temperature")
                }
            }
            if (config.provider == .openAI && url.host == "api.openai.com") || config.provider == .openRouter,
               let messages = body["messages"] as? [[String: Any]],
               let system = messages.first,
               system["role"] as? String == "system",
               let instructions = system["content"] as? String,
               !instructions.isEmpty {
                // Fresh clients are created for batches. A per-client UUID or
                // file-list hash would discard affinity between those batches.
                let digest = SHA256.hash(data: Data(instructions.utf8))
                    .map { String(format: "%02x", $0) }.joined()
                let key = "sorty-v1-\(digest)"
                if config.provider == .openRouter {
                    // Applies to every routed model, including Gemini,
                    // DeepSeek and Z.AI. Provider fallback remains available.
                    payload["session_id"] = key
                } else {
                    payload["prompt_cache_key"] = key
                }
            }
            return try AIRequestSupport.makeJSONRequest(url: url, headers: headers, body: payload)
        }
        let messages = body["messages"] as? [[String: Any]] ?? []
        let maxTokens = body["max_tokens"] as? Int ?? resolvedMaxTokens()
        if format == .responses {
            let input: [[String: Any]] = messages.map { message in
                let content: [[String: Any]]
                if let text = message["content"] as? String {
                    content = [["type": "input_text", "text": text]]
                } else {
                    content = (message["content"] as? [[String: Any]] ?? []).compactMap { part in
                        if let text = part["text"] as? String {
                            return ["type": "input_text", "text": text]
                        }
                        if let image = part["image_url"] as? [String: Any], let url = image["url"] as? String {
                            return ["type": "input_image", "image_url": url, "detail": image["detail"] ?? "auto"]
                        }
                        return nil
                    }
                }
                return ["role": message["role"] ?? "user", "content": content]
            }
            var payload: [String: Any] = [
                "model": config.model, "input": input,
                "max_output_tokens": max(16, maxTokens), "stream": streaming, "store": false
            ]
            // Temperature is a standard Responses parameter; reasoning effort stays
            // out because native endpoints manage reasoning themselves.
            if let temperature = body["temperature"] { payload["temperature"] = temperature }
            return try AIRequestSupport.makeJSONRequest(
                url: try openCodeURL(), headers: headers, body: payload
            )
        }

        var systemParts: [[String: Any]] = []
        var contents: [[String: Any]] = []
        for message in messages {
            var parts: [[String: Any]] = []
            if let text = message["content"] as? String {
                parts.append(["text": text])
            } else {
                for part in message["content"] as? [[String: Any]] ?? [] {
                    if let text = part["text"] as? String { parts.append(["text": text]) }
                    if let image = part["image_url"] as? [String: Any],
                       let dataURL = image["url"] as? String,
                       dataURL.hasPrefix("data:"), let comma = dataURL.firstIndex(of: ",") {
                        let mime = dataURL.dropFirst(5).prefix { $0 != ";" }
                        parts.append(["inlineData": [
                            "mimeType": String(mime), "data": String(dataURL[dataURL.index(after: comma)...])
                        ]])
                    }
                }
            }
            if message["role"] as? String == "system" {
                systemParts += parts
            } else {
                contents.append(["role": message["role"] as? String == "assistant" ? "model" : "user", "parts": parts])
            }
        }
        var generation: [String: Any] = ["maxOutputTokens": maxTokens]
        if let temperature = body["temperature"] { generation["temperature"] = temperature }
        var payload: [String: Any] = ["contents": contents, "generationConfig": generation]
        if !systemParts.isEmpty { payload["systemInstruction"] = ["parts": systemParts] }
        return try AIRequestSupport.makeJSONRequest(url: try openCodeURL(), headers: headers, body: payload)
    }

    /// Normalize native output without exposing reasoning text as organization JSON.
    func normalizedCompletion(_ raw: [String: Any], streaming: Bool = false) throws -> [String: Any] {
        guard usesNativeOpenCodeCompletion else { return raw }
        if let error = raw["error"] as? [String: Any] {
            throw AIClientError.apiError(statusCode: 502, message: error["message"] as? String ?? "OpenCode returned an error.")
        }
        var text = ""
        var finish: String?
        if config.provider.openCodeAPIFormat(for: config.model) == .responses {
            let type = raw["type"] as? String ?? ""
            let response = raw["response"] as? [String: Any] ?? raw
            let status = response["status"] as? String
            if type == "response.incomplete" || status == "incomplete" {
                throw AIClientError.apiError(statusCode: 422, message: "OUTPUT_LIMIT: The model response was incomplete. Use a smaller batch or a higher output limit.")
            }
            if type == "response.failed" || type == "error" || status == "failed" || status == "cancelled" {
                let error = response["error"] as? [String: Any]
                throw AIClientError.apiError(statusCode: 502, message: error?["message"] as? String ?? "OpenCode could not complete the response.")
            }
            if streaming {
                if type == "response.output_text.delta" { text = raw["delta"] as? String ?? "" }
                if type == "response.completed" { finish = "stop" }
            } else {
                guard status == "completed" else { throw AIClientError.invalidResponse }
                for output in response["output"] as? [[String: Any]] ?? [] where output["type"] as? String == "message" {
                    for part in output["content"] as? [[String: Any]] ?? [] where part["type"] as? String == "output_text" {
                        text += part["text"] as? String ?? ""
                    }
                }
                finish = "stop"
            }
        } else {
            if let feedback = raw["promptFeedback"] as? [String: Any], feedback["blockReason"] != nil {
                throw AIClientError.apiError(statusCode: 422, message: "The model blocked this prompt.")
            }
            let candidate = (raw["candidates"] as? [[String: Any]])?.first ?? [:]
            if let reason = candidate["finishReason"] as? String {
                guard reason == "STOP" else {
                    throw AIClientError.apiError(statusCode: 422, message: reason == "MAX_TOKENS"
                        ? "OUTPUT_LIMIT: The model reached its output limit."
                        : "The model stopped without a usable response: \(reason)")
                }
                finish = "stop"
            }
            let content = candidate["content"] as? [String: Any] ?? [:]
            for part in content["parts"] as? [[String: Any]] ?? [] where part["thought"] as? Bool != true {
                text += part["text"] as? String ?? ""
            }
            // Some Gemini responses omit finishReason on success; accept usable
            // text as a completed stop so valid output is not discarded.
            if finish == nil, !streaming, !text.isEmpty { finish = "stop" }
            if !streaming && finish == nil { throw AIClientError.invalidResponse }
        }
        var choice: [String: Any] = [streaming ? "delta" : "message": ["content": text]]
        if let finish { choice["finish_reason"] = finish }
        return ["choices": [choice]]
    }
    
    private func resolvedTemperature(_ override: Double?) -> Double {
        override ?? config.temperature
    }

    private func resolvedMaxTokens() -> Int {
        config.maxTokens ?? config.provider.defaultOrganizeMaxTokens
    }

    private func applyOrganizeTimeout(to request: inout URLRequest) {
        // Respect the configured request timeout so large organize calls fail
        // fast instead of hanging on the URLRequest default. Resource time is
        // capped per batch (120-180s) and waitsForConnectivity is set on the
        // session configuration (URLRequest has no such flag).
        request.timeoutInterval = min(
            AIRequestSupport.clampedTimeout(config.requestTimeout, minimum: 30),
            300
        )
    }
    
    public func analyze(files: [FileItem], customInstructions: String? = nil, personaPrompt: String? = nil, temperature: Double? = nil) async throws -> OrganizationPlan {
        try await analyzeOrganization(files: files, imageData: nil, customInstructions: customInstructions, personaPrompt: personaPrompt, temperature: temperature)
    }

    public func analyzeWithImages(files: [FileItem], imageData: [String: Data], customInstructions: String? = nil, personaPrompt: String? = nil, temperature: Double? = nil) async throws -> OrganizationPlan {
        try await analyzeOrganization(files: files, imageData: imageData, customInstructions: customInstructions, personaPrompt: personaPrompt, temperature: temperature)
    }

    /// Keeps text and image organization on the same prompt and request path.
    /// Nil images preserve the text wire format; an empty image dictionary
    /// still uses multimodal content and its existing fallback policy.
    private func analyzeOrganization(
        files: [FileItem],
        imageData: [String: Data]?,
        customInstructions: String?,
        personaPrompt: String?,
        temperature: Double?
    ) async throws -> OrganizationPlan {
        let apiURL = try AIRequestSupport.requireAPIURL(from: config)
        try AIRequestSupport.requireAPIKeyIfNeeded(from: config)
        let url = try AIRequestSupport.openAIChatCompletionsURL(from: apiURL)

        let orderedImageNames = imageData.map(Self.orderedImageFilenames) ?? []
        
        let prompts = SharedOrganizePipeline.buildPrompts(
            config: config,
            files: files,
            customInstructions: customInstructions,
            personaPrompt: personaPrompt,
            analyzedImageFilenames: orderedImageNames
        )
        let systemPrompt = prompts.system
        let userPrompt = prompts.user
        let estimatedPromptTokens = PromptBuilder.estimateTokens(systemPrompt + userPrompt)
        
        // Build multimodal content
        var contentArray: [[String: Any]] = [
            ["type": "text", "text": userPrompt]
        ]

        // Add images as cached base64 so retries never re-encode multi-MB data.
        let visionDetail = imageData == nil ? "" : AIRequestSupport.effectiveVisionDetail(for: config)
        for name in orderedImageNames {
            guard let data = imageData?[name] else { continue }
            let base64 = ImageBase64Cache.shared.base64(for: name, data: data)
            contentArray.append([
                "type": "image_url",
                "image_url": [
                    "url": "data:image/jpeg;base64,\(base64)",
                    "detail": visionDetail
                ]
            ])
        }
        
        var requestBody: [String: Any] = [
            "model": config.model,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": imageData == nil ? userPrompt as Any : contentArray as Any]
            ],
            "temperature": resolvedTemperature(temperature)
        ]
        
        requestBody["max_tokens"] = resolvedMaxTokens()
        configureStructuredOrganizationOutput(in: &requestBody)

        do {
            return try await performOrganizationRequest(
                url: url,
                requestBody: requestBody,
                files: files,
                promptTokens: estimatedPromptTokens,
                isMultimodal: imageData != nil
            )
        } catch let AIClientError.apiError(status, message) where imageData == nil &&
            files.count <= 8 && (status == 413 || (status == 400 && Self.isContextLimit(message))) {
            try Task.checkCancellation()
            // Splitting cannot shrink fixed prompt overhead. Keep the user's
            // instructions, file IDs and naming policy, and omit verbose metadata.
            let safeFiles = files.map { file in
                var copy = file
                if !config.enableDeepScan {
                    copy.contentMetadata = nil
                    copy.ocrText = nil
                }
                return copy
            }
            let pair = PromptBuilder.promptPair(for: .standard, config: config, files: safeFiles)
            let context = PromptBuilder.preservedContext(customInstructions: customInstructions, personaPrompt: personaPrompt)
            let compactUser = [context, pair.user, "Keep explanations brief. Return only the complete JSON plan."]
                .filter { !$0.isEmpty }.joined(separator: "\n\n")
            var compact = requestBody
            compact["messages"] = [
                ["role": "system", "content": pair.system],
                ["role": "user", "content": compactUser]
            ]
            // Input pressure benefits from a smaller reservation. Truncated
            // completions need the entire original output allowance.
            if !message.lowercased().contains("output limit") {
                compact["max_tokens"] = min(resolvedMaxTokens(), 1024 + 256 * files.count)
            }
            return try await analyzeNonStreaming(
                url: url, requestBody: compact, files: files,
                promptTokens: PromptBuilder.estimateTokens(pair.system + compactUser)
            )
        } catch where imageData != nil && AIRequestSupport.isPayloadTooLarge(error) {
            // Strip images first on 400/413/422 (payload too large or
            // unsupported media) instead of re-sending the same megabytes.
            ModelLog.log(
                "Multimodal request rejected (\(error.localizedDescription)); retrying once with file metadata only.",
                level: .warning,
                category: "OpenAIClient"
            )
            return try await analyze(
                files: files,
                customInstructions: customInstructions,
                personaPrompt: personaPrompt,
                temperature: temperature
            )
        } catch where imageData != nil && config.provider == .openRouter && Self.shouldRetryOpenRouterWithoutImages(error) {
            ModelLog.log(
                "OpenRouter could not complete the multimodal request; retrying once with file metadata only.",
                level: .warning,
                category: "OpenAIClient"
            )
            return try await analyze(
                files: files,
                customInstructions: customInstructions,
                personaPrompt: personaPrompt,
                temperature: temperature
            )
        } catch {
            await notifyStreamingFailure(error)
            throw error
        }
    }

    static func orderedImageFilenames(from imageData: [String: Data]) -> [String] {
        imageData.keys.sorted()
    }

    /// OpenRouter's free route can select reasoning models. Keep their internal
    /// planning out of the response and reserve the completion for Sorty's plan.
    private func configureStructuredOrganizationOutput(in requestBody: inout [String: Any]) {
        Self.configureReasoningEffort(
            in: &requestBody,
            provider: config.provider,
            effort: config.reasoningEffort
        )
        Self.configureFastMode(in: &requestBody, provider: config.provider)

        guard config.provider == .openRouter else { return }

        requestBody["response_format"] = ["type": "json_object"]
        if !config.enableStreaming {
            requestBody["plugins"] = [["id": "response-healing"]]
        }
    }
    
    public func generateText(prompt: String, systemPrompt: String? = nil) async throws -> String {
        try await generateText(
            prompt: prompt,
            systemPrompt: systemPrompt,
            responseFormat: .plain
        )
    }

    public func generateText(
        prompt: String,
        systemPrompt: String? = nil,
        responseFormat: AITextResponseFormat
    ) async throws -> String {
        let apiURL = try AIRequestSupport.requireAPIURL(from: config)
        try AIRequestSupport.requireAPIKeyIfNeeded(from: config)
        let url = try AIRequestSupport.openAIChatCompletionsURL(from: apiURL)
        
        var requestBody: [String: Any] = [
            "model": config.model,
            "messages": [
                ["role": "system", "content": systemPrompt ?? "You are a helpful assistant."],
                ["role": "user", "content": prompt]
            ],
            "temperature": AIConfig.generationTemperature
        ]
        
        requestBody["max_tokens"] = config.maxTokens ?? config.provider.defaultOrganizeMaxTokens

        Self.configureTextGenerationOutput(
            in: &requestBody,
            provider: config.provider,
            responseFormat: responseFormat,
            reasoningEffort: config.reasoningEffort
        )
        
        let headers = authHeaders()
        var request = try makeCompletionRequest(url: url, headers: headers, body: requestBody)
        request.timeoutInterval = min(AIRequestSupport.clampedTimeout(config.requestTimeout), 60)

        let session = await AIRequestSupport.session(for: config)
        let (data, response) = try await AIRequestSupport.withTransientHTTPRetry(maxElapsed: .milliseconds(Int64(request.timeoutInterval * 1_000))) {
            try await session.data(for: request)
        }

        _ = try AIRequestSupport.validateHTTPResponse(data: data, response: response)
        
        let rawResponse = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        let jsonResponse = try normalizedCompletion(rawResponse)
        
        guard let choices = jsonResponse["choices"] as? [[String: Any]],
              let firstChoice = choices.first,
              let content = AIRequestSupport.extractChatMessageText(from: firstChoice),
              !content.isEmpty else {
            throw AIClientError.invalidResponseFormat
        }
        
        return content
    }

    static func configureTextGenerationOutput(
        in requestBody: inout [String: Any],
        provider: AIProvider,
        responseFormat: AITextResponseFormat,
        reasoningEffort: ReasoningEffort = .automatic
    ) {
        configureReasoningEffort(in: &requestBody, provider: provider, effort: reasoningEffort)
        configureFastMode(in: &requestBody, provider: provider)

        if provider == .openRouter, responseFormat == .jsonObject {
            requestBody["response_format"] = ["type": "json_object"]
            requestBody["plugins"] = [["id": "response-healing"]]
        }
    }

    static func configureReasoningEffort(
        in requestBody: inout [String: Any],
        provider: AIProvider,
        effort: ReasoningEffort
    ) {
        guard let requestValue = effort.requestValue else { return }

        switch provider {
        case .openRouter:
            requestBody.removeValue(forKey: "temperature")
            requestBody["reasoning"] = [
                "effort": requestValue,
                "exclude": true
            ]
        case .openAI, .gemini:
            requestBody.removeValue(forKey: "temperature")
            requestBody["reasoning_effort"] = requestValue
        case .unavailableProvider, .openCodeZen, .openCodeGo, .groq, .openAICompatible, .ollama, .anthropic, .appleFoundationModel:
            break
        }
    }

    /// Applies the fast service tier for providers that offer one.
    /// OpenAI uses `service_tier: "fast"` (premium billing); OpenRouter
    /// sorts providers by throughput. Other providers have no fast tier.
    static func configureFastMode(
        in requestBody: inout [String: Any],
        provider: AIProvider,
        openAIFastMode: Bool = FastModeSettings.isOpenAIFastModeEnabled,
        openRouterFastMode: Bool = FastModeSettings.isOpenRouterFastModeEnabled
    ) {
        switch provider {
        case .openAI:
            if openAIFastMode {
                requestBody["service_tier"] = "fast"
            }
        case .openRouter:
            if openRouterFastMode {
                requestBody["provider"] = ["sort": "throughput"]
            }
        case .unavailableProvider, .openCodeZen, .openCodeGo, .groq, .openAICompatible, .ollama, .anthropic, .gemini, .appleFoundationModel:
            break
        }
    }
    
    public func checkHealth() async throws {
        let apiURL = try AIRequestSupport.requireAPIURL(from: config)

        if config.provider == .openAI,
           ProviderAuthResolver.effectiveAuthMethod(for: .openAI, config: config) == .accountSignIn {
            try await CodexSubscriptionClient(config: config).checkHealth()
            return
        } else {
            try AIRequestSupport.requireAPIKeyIfNeeded(from: config)
        }

        let headers = authHeaders()
        var request: URLRequest
        if config.provider == .openCodeZen || config.provider == .openCodeGo {
            // OpenCode's public model catalog does not validate credentials or
            // model access. Probe the selected model with a bounded completion.
            let url = try AIRequestSupport.openAIChatCompletionsURL(from: apiURL)
            request = try makeCompletionRequest(url: url, headers: headers, body: [
                "model": config.model,
                "messages": [["role": "user", "content": "Reply OK."]],
                "max_tokens": 1,
                "stream": false
            ])
        } else {
            let url = try AIRequestSupport.openAIModelsURL(from: apiURL)
            request = try AIRequestSupport.makeJSONRequest(url: url, method: "GET", headers: headers)
        }
        request.timeoutInterval = min(AIRequestSupport.clampedTimeout(config.requestTimeout), 60)

        let session = await AIRequestSupport.session(for: config)
        let (data, response) = try await AIRequestSupport.withTransientHTTPRetry(maxElapsed: .milliseconds(Int64(request.timeoutInterval * 1_000))) {
            try await session.data(for: request)
        }
        _ = try AIRequestSupport.validateHTTPResponse(data: data, response: response)
    }

    private static func isContextLimit(_ message: String) -> Bool {
        let lower = message.lowercased()
        return ["context_length_exceeded", "context length", "maximum context", "too many tokens"]
            .contains(where: lower.contains)
    }

    /// Only change parameters explicitly rejected by the endpoint. A malformed
    /// request or invalid credential must never trigger a blind retry.
    private static func compatibleRequest(_ body: [String: Any], error: Error) -> [String: Any]? {
        guard case let AIClientError.apiError(status, message) = error,
              [400, 422].contains(status) else { return nil }
        let lower = message.lowercased()
        guard lower.contains("unsupported") || lower.contains("not supported") ||
              lower.contains("does not support") || lower.contains("unknown parameter") else { return nil }
        var retry = body
        for key in ["temperature", "reasoning_effort", "service_tier", "response_format"] where lower.contains(key) {
            retry.removeValue(forKey: key)
        }
        if lower.contains("max_tokens"), lower.contains("max_completion_tokens"),
           let limit = retry.removeValue(forKey: "max_tokens") {
            retry["max_completion_tokens"] = limit
        }
        return retry.count != body.count || retry["max_completion_tokens"] != nil ? retry : nil
    }

    private func performOrganizationRequest(
        url: URL,
        requestBody: [String: Any],
        files: [FileItem],
        promptTokens: Int?,
        isMultimodal: Bool
    ) async throws -> OrganizationPlan {
        do {
            if config.enableStreaming {
                return try await analyzeWithStreaming(
                    url: url,
                    requestBody: requestBody,
                    files: files,
                    promptTokens: promptTokens
                )
            }
            return try await analyzeNonStreaming(
                url: url,
                requestBody: requestBody,
                files: files,
                promptTokens: promptTokens
            )
        } catch {
            if !usesNativeOpenCodeCompletion, config.provider != .openRouter,
               let compatible = Self.compatibleRequest(requestBody, error: error) {
                try Task.checkCancellation()
                return try await analyzeNonStreaming(
                    url: url, requestBody: compatible, files: files, promptTokens: promptTokens
                )
            }
            guard config.provider == .openRouter,
                  !isMultimodal || !Self.isOpenRouterVisionRoutingError(error),
                  Self.shouldRetryOpenRouterPortably(error) else {
                throw error
            }

            return try await retryOpenRouterWithPortableJSONRequest(
                url: url,
                requestBody: requestBody,
                files: files,
                promptTokens: promptTokens
            )
        }
    }

    private func notifyStreamingFailure(_ error: Error) async {
        await MainActor.run {
            streamingDelegate?.didFail(error: error)
        }
    }
    
    // MARK: - Non-Streaming Implementation
    
    private func analyzeNonStreaming(url: URL, requestBody: [String: Any], files: [FileItem], promptTokens: Int?) async throws -> OrganizationPlan {
        let startTime = Date()
        let headers = authHeaders()

        var request = try makeCompletionRequest(url: url, headers: headers, body: requestBody)
        applyOrganizeTimeout(to: &request)

        let session = await AIRequestSupport.session(for: config)
        do {
            let (data, response) = try await AIRequestSupport.withTransientHTTPRetry(maxElapsed: .milliseconds(Int64(request.timeoutInterval * 1_000))) {
                try await session.data(for: request)
            }
            let endTime = Date()
            let duration = endTime.timeIntervalSince(startTime)

            _ = try AIRequestSupport.validateHTTPResponse(data: data, response: response)
            
            guard let rawResponse = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw AIClientError.jsonDecodingError(
                    context: "The provider returned a JSON value that was not a chat-completion object."
                )
            }
            let jsonResponse = try normalizedCompletion(rawResponse)

            guard let choices = jsonResponse["choices"] as? [[String: Any]],
                  let firstChoice = choices.first else {
                throw AIClientError.jsonDecodingError(
                    context: Self.missingCompletionContext(from: jsonResponse)
                )
            }
            if let finishError = Self.finishReasonError(from: ["choices": [firstChoice]]) {
                throw AIClientError.apiError(statusCode: finishError.statusCode, message: finishError.message)
            }
            guard let content = AIRequestSupport.extractChatMessageText(from: firstChoice),
                  !content.isEmpty else {
                throw AIClientError.jsonDecodingError(
                    context: Self.missingCompletionContext(from: jsonResponse)
                )
            }
            
            // Calculate stats
            // For non-streaming, TTFT is essentially the total duration as we wait for the full response
            // Estimated tokens: ~4 chars per token
            let estimatedTokens = content.count / 4
            
            let stats = SharedOrganizePipeline.makeStats(
                config: config,
                files: files,
                duration: duration,
                ttft: duration,
                totalTokens: estimatedTokens,
                promptTokens: promptTokens
            )
            
            let parsedPlan: OrganizationPlan
            do {
                parsedPlan = try ResponseParser.parseResponse(content, originalFiles: files, mode: config.mode)
            } catch {
                throw AIClientError.jsonDecodingError(context: error.localizedDescription)
            }

            var plan = parsedPlan
            plan.generationStats = stats
            await MainActor.run {
                streamingDelegate?.didComplete(content: content)
            }
            return plan
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as AIClientError {
            throw error
        } catch {
            throw AIClientError.networkError(error)
        }
    }
    
    // MARK: - Streaming Implementation
    
    private func analyzeWithStreaming(url: URL, requestBody: [String: Any], files: [FileItem], promptTokens: Int?) async throws -> OrganizationPlan {
        var streamingRequestBody = requestBody
        streamingRequestBody["stream"] = true
        
        let headers = authHeaders()

        var request = try makeCompletionRequest(url: url, headers: headers, body: streamingRequestBody)
        applyOrganizeTimeout(to: &request)
        
        let startTime = Date()
        var firstTokenTime: Date?
        var accumulatedContent = ""
        
        let session = await AIRequestSupport.session(for: config)
        do {
            let (bytes, response) = try await AIRequestSupport.withTransientHTTPRetry(maxElapsed: .milliseconds(Int64(request.timeoutInterval * 1_000))) {
                try await session.bytes(for: request)
            }
            
            guard let httpResponse = response as? HTTPURLResponse else {
                throw AIClientError.invalidResponse
            }
            
            guard (200...299).contains(httpResponse.statusCode) else {
                // For streaming errors, we need to collect the error message
                let errorMessage = try await AIRequestSupport.readStreamingErrorBody(bytes)
                throw AIClientError.apiError(statusCode: httpResponse.statusCode, message: errorMessage)
            }

            // Process SSE stream (per-line cancellation; task cancel stops bytes).
            // Payloads are buffered per event so spec-compliant multi-line data
            // events decode once instead of being dropped.
            var openRouterStreamFallback = false
            var receivedNativeCompletion = false
            var coalescer = StreamingChunkCoalescer()
            try await AIRequestSupport.consumeSSEEvents(bytes) { jsonString in
                // Parse the JSON chunk
                guard let jsonData = jsonString.data(using: .utf8),
                      let raw = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
                    return true
                }
                let json = try normalizedCompletion(raw, streaming: true)
                if let choices = json["choices"] as? [[String: Any]],
                   choices.first?["finish_reason"] as? String == "stop" {
                    receivedNativeCompletion = true
                }

                if let streamError = Self.streamError(from: json) {
                    if config.provider == .openRouter, Self.isTransientStreamError(streamError.statusCode) {
                        openRouterStreamFallback = true
                        return false
                    }
                    throw AIClientError.apiError(
                        statusCode: streamError.statusCode,
                        message: streamError.message
                    )
                }

                if let finishError = Self.finishReasonError(from: json) {
                    throw AIClientError.apiError(
                        statusCode: finishError.statusCode,
                        message: finishError.message
                    )
                }

                guard let completionChunk = AIRequestSupport.streamCompletionChunk(from: json),
                      !completionChunk.isEmpty else { return true }

                if firstTokenTime == nil {
                    firstTokenTime = Date()
                }

                accumulatedContent += completionChunk

                if let payload = coalescer.append(completionChunk) {
                    await MainActor.run {
                        streamingDelegate?.didReceiveChunk(payload)
                    }
                }
                return true
            }
            if let tail = coalescer.flush() {
                await MainActor.run {
                    streamingDelegate?.didReceiveChunk(tail)
                }
            }
            // Gemini sometimes omits finishReason on success (mirroring the
            // non-streaming fallback in normalizedCompletion): accept delivered
            // content and let ResponseParser judge truncation. Responses always
            // sends response.completed, so a missing event there means failure.
            let isGeminiStream = config.provider.openCodeAPIFormat(for: config.model) == .gemini
            if usesNativeOpenCodeCompletion && !receivedNativeCompletion
                && (!isGeminiStream || accumulatedContent.isEmpty) {
                throw AIClientError.jsonDecodingError(context: "The model stream ended before its completion event.")
            }
            if openRouterStreamFallback {
                return try await retryOpenRouterWithoutStreaming(
                    url: url,
                    requestBody: requestBody,
                    files: files,
                    promptTokens: promptTokens
                )
            }
            
            let endTime = Date()
            let duration = endTime.timeIntervalSince(startTime)
            let ttft = firstTokenTime?.timeIntervalSince(startTime) ?? duration
            
            // improved token estimation: ~4 chars per token
            let estimatedTokens = accumulatedContent.count / 4
            
            let stats = SharedOrganizePipeline.makeStats(
                config: config,
                files: files,
                duration: duration,
                ttft: ttft,
                totalTokens: estimatedTokens,
                promptTokens: promptTokens
            )
            
            var plan: OrganizationPlan
            do {
                plan = try SharedOrganizePipeline.parsePlan(accumulatedContent, files: files, mode: config.mode)
            } catch {
                guard config.provider == .openRouter else { throw error }
                return try await retryOpenRouterWithoutStreaming(
                    url: url,
                    requestBody: requestBody,
                    files: files,
                    promptTokens: promptTokens
                )
            }
            plan.generationStats = stats
            let finalContent = accumulatedContent
            await MainActor.run {
                streamingDelegate?.didComplete(content: finalContent)
            }
            return plan
            
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as AIClientError {
            throw error
        } catch {
            let clientError = AIClientError.networkError(error)
            throw clientError
        }
    }

    private struct StreamError {
        let statusCode: Int
        let message: String
    }

    private func retryOpenRouterWithoutStreaming(
        url: URL,
        requestBody: [String: Any],
        files: [FileItem],
        promptTokens: Int?
    ) async throws -> OrganizationPlan {
        var fallbackBody = requestBody
        fallbackBody["plugins"] = [["id": "response-healing"]]
        return try await analyzeNonStreaming(
            url: url,
            requestBody: fallbackBody,
            files: files,
            promptTokens: promptTokens
        )
    }

    private func retryOpenRouterWithPortableJSONRequest(
        url: URL,
        requestBody: [String: Any],
        files: [FileItem],
        promptTokens: Int?
    ) async throws -> OrganizationPlan {
        var fallbackBody = requestBody
        fallbackBody.removeValue(forKey: "provider")
        fallbackBody.removeValue(forKey: "response_format")
        fallbackBody.removeValue(forKey: "reasoning")
        fallbackBody.removeValue(forKey: "plugins")
        fallbackBody.removeValue(forKey: "stream")
        if let temperature = fallbackBody["temperature"] as? Double {
            fallbackBody["temperature"] = min(temperature, 0.2)
        }

        ModelLog.log(
            "Retrying OpenRouter once without optional routing parameters.",
            level: .warning,
            category: "OpenAIClient"
        )
        return try await analyzeNonStreaming(
            url: url,
            requestBody: fallbackBody,
            files: files,
            promptTokens: promptTokens
        )
    }

    private static func shouldRetryOpenRouterPortably(_ error: Error) -> Bool {
        guard let clientError = error as? AIClientError else { return false }
        switch clientError {
        case .invalidResponseFormat, .jsonDecodingError:
            return true
        case .apiError(let statusCode, let message):
            let normalized = message.lowercased()
            let parameterMismatch = normalized.contains("no endpoints") ||
                normalized.contains("requested parameters") ||
                normalized.contains("unsupported parameter") ||
                normalized.contains("response_format") ||
                normalized.contains("reasoning")
            return parameterMismatch || [400, 404, 422, 503].contains(statusCode)
        default:
            return false
        }
    }

    private static func isOpenRouterVisionRoutingError(_ error: Error) -> Bool {
        guard case let AIClientError.apiError(statusCode, message) = error,
              [400, 404, 422, 503].contains(statusCode) else {
            return false
        }
        let normalized = message.lowercased()
        return normalized.contains("vision") ||
            (normalized.contains("image") && (
                normalized.contains("input") ||
                normalized.contains("support") ||
                normalized.contains("endpoint") ||
                normalized.contains("modal")
            ))
    }

    private static func shouldRetryOpenRouterWithoutImages(_ error: Error) -> Bool {
        if isOpenRouterVisionRoutingError(error) {
            return true
        }
        guard let clientError = error as? AIClientError else { return false }
        switch clientError {
        case .invalidResponseFormat, .jsonDecodingError:
            return true
        default:
            return false
        }
    }

    private static func missingCompletionContext(from response: [String: Any]) -> String {
        let responseKeys = response.keys.sorted().joined(separator: ", ")
        let choices = response["choices"] as? [[String: Any]]
        let firstChoice = choices?.first
        let choiceKeys = firstChoice?.keys.sorted().joined(separator: ", ") ?? "none"
        let messageKeys = (firstChoice?["message"] as? [String: Any])?.keys.sorted().joined(separator: ", ") ?? "none"
        let finishReason = firstChoice?["finish_reason"] as? String ?? "missing"
        return "HTTP 200 contained no completion text (response keys: [\(responseKeys)]; choices: \(choices?.count ?? 0); choice keys: [\(choiceKeys)]; message keys: [\(messageKeys)]; finish reason: \(finishReason))."
    }

    private static func streamError(from json: [String: Any]) -> StreamError? {
        let firstChoice = (json["choices"] as? [[String: Any]])?.first
        guard let payload = (json["error"] as? [String: Any]) ??
            (firstChoice?["error"] as? [String: Any]) else {
            return nil
        }

        let metadata = payload["metadata"] as? [String: Any]
        let errorType = metadata?["error_type"] as? String
        let statusCode: Int
        if let number = payload["code"] as? NSNumber {
            statusCode = number.intValue
        } else if let string = payload["code"] as? String, let parsed = Int(string) {
            statusCode = parsed
        } else {
            switch errorType {
            case "rate_limit_exceeded":
                statusCode = 429
            case "provider_overloaded":
                statusCode = 503
            case "timeout":
                statusCode = 504
            default:
                statusCode = 502
            }
        }

        let message = (payload["message"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedMessage = if let message, !message.isEmpty {
            message
        } else {
            "The AI provider stopped the response before it completed."
        }
        return StreamError(
            statusCode: statusCode,
            message: resolvedMessage
        )
    }

    private static func finishReasonError(from json: [String: Any]) -> StreamError? {
        guard let firstChoice = (json["choices"] as? [[String: Any]])?.first,
              let finishReason = firstChoice["finish_reason"] as? String else {
            return nil
        }

        switch finishReason {
        case "length":
            return StreamError(
                statusCode: 413,
                message: "The model reached its output limit before finishing the organization plan. Try fewer files or a model with a larger output limit."
            )
        case "content_filter":
            return StreamError(
                statusCode: 422,
                message: "The model stopped because its content filter rejected part of the response."
            )
        case "error":
            return StreamError(
                statusCode: 502,
                message: "The AI provider stopped the response before it completed."
            )
        default:
            return nil
        }
    }

    private static func isTransientStreamError(_ statusCode: Int) -> Bool {
        [429, 500, 502, 503, 504].contains(statusCode)
    }

}
