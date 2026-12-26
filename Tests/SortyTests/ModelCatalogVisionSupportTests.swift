import XCTest
@testable import SortyLib
@testable import SortyCore

@MainActor
final class ModelCatalogVisionSupportTests: XCTestCase {
    func testKeyBasedCatalogBeforeSetupKeepsModelsAndExplainsFallback() async {
        let defaults = UserDefaults.standard
        let key = "uitestDisableStoredProviderCredentials"
        let previous = defaults.object(forKey: key)
        defaults.set(true, forKey: key)
        defer { defaults.set(previous, forKey: key) }

        let catalog = ModelCatalog()
        for provider in [AIProvider.openAI, .groq] {
            let config = AIConfig(provider: provider, apiKey: nil, model: "test-model")
            await catalog.refresh(provider: provider, force: true, authMethod: .apiKey, config: config)
            XCTAssertFalse(catalog.cachedModels(for: provider).isEmpty)
            XCTAssertEqual(catalog.usingFallback[provider], true)
            guard case .missingAPIKey? = catalog.lastError[provider] as? AIClientError else {
                return XCTFail("The picker should explain how to enable live models")
            }
        }
    }

    func testCodexRefreshRecoveryAndOutOfOrderGuard() async {
        let loaderState = CodexModelLoaderFailureState()
        let models = [ModelInfo(id: "sub-model", displayName: "Sub", provider: .openAI)]
        let catalog = ModelCatalog(codexModelLoader: {
            if await loaderState.shouldFail { throw URLError(.notConnectedToInternet) }
            return models
        })

        await catalog.refreshCodexSubscriptionModels(force: true)
        XCTAssertNotNil(catalog.lastCodexError)
        await loaderState.setShouldFail(false)
        await catalog.refreshCodexSubscriptionModels(force: true)
        XCTAssertNil(catalog.lastCodexError)
        XCTAssertEqual(catalog.codexSubscriptionModels, models)
        XCTAssertEqual(catalog.usingFallback[.openAI], false)

        await loaderState.setShouldFail(true)
        await catalog.refreshCodexSubscriptionModels(force: true)
        XCTAssertEqual(catalog.codexSubscriptionModels, models)
        XCTAssertEqual(catalog.usingFallback[.openAI], true)

        // Older in-flight request failing later must not overwrite newer success.
        var firstRequest: CheckedContinuation<[ModelInfo], Error>?
        var firstStarted: CheckedContinuation<Void, Never>?
        var callCount = 0
        let latest = [ModelInfo(id: "latest", displayName: "Latest", provider: .openAI)]
        let raceCatalog = ModelCatalog(codexModelLoader: {
            callCount += 1
            if callCount == 1 {
                return try await withCheckedThrowingContinuation { cont in
                    firstRequest = cont
                    firstStarted?.resume()
                }
            }
            return latest
        })
        let older = Task { await raceCatalog.refreshCodexSubscriptionModels(force: true) }
        await withCheckedContinuation { cont in
            if firstRequest != nil { cont.resume() } else { firstStarted = cont }
        }
        await raceCatalog.refreshCodexSubscriptionModels(force: true)
        firstRequest?.resume(throwing: URLError(.timedOut))
        await older.value
        XCTAssertEqual(raceCatalog.codexSubscriptionModels, latest)
        XCTAssertNil(raceCatalog.lastCodexError)
    }

    func testSupportsVisionHeuristicsAndMetadataOverrides() {
        let cases: [(id: String, provider: AIProvider, expected: Bool)] = [
            ("gpt-4o", .openAI, true),
            ("claude-sonnet-4", .anthropic, true),
            ("gemini-2.5-flash", .gemini, true),
            ("gemma-flash", .openAI, false),
            ("gemma-2-flash", .openRouter, false),
            ("llava:latest", .ollama, true),
            ("claude-sonnet-4-6", .openCodeZen, true),
            ("gpt-5.4", .openCodeGo, true),
            ("glm-5.3", .openCodeGo, false),
            ("qwen2.5-vl-72b-instruct", .openAICompatible, true),
            ("gpt-4o", .ollama, false),
            ("gemma3", .ollama, true),
        ]
        for c in cases {
            XCTAssertEqual(ModelCatalog.shared.supportsVision(modelId: c.id, provider: c.provider), c.expected, "\(c.provider)/\(c.id)")
        }

        let catalog = ModelCatalog()
        catalog.modelsByProvider[.openAICompatible] = [ModelInfo(id: "vision-proxy", displayName: "vision-proxy", provider: .openAICompatible, capabilities: ["text"])]
        catalog.modelsByProvider[.openRouter] = [
            ModelInfo(id: "router-mm", displayName: "router-mm", provider: .openRouter, capabilities: ["input:text", "input:image"]),
            ModelInfo(id: "router-gen", displayName: "router-gen", provider: .openRouter, capabilities: ["input:text", "output:image"]),
        ]
        catalog.modelsByProvider[.anthropic] = [ModelInfo(id: "claude-sonnet-4", displayName: "claude", provider: .anthropic, capabilities: ["no_image_input"])]

        XCTAssertFalse(catalog.supportsVision(modelId: "vision-proxy", provider: .openAICompatible))
        XCTAssertTrue(catalog.supportsVision(modelId: "router-mm", provider: .openRouter))
        XCTAssertFalse(catalog.supportsVision(modelId: "router-gen", provider: .openRouter))
        XCTAssertFalse(catalog.supportsVision(modelId: "claude-sonnet-4", provider: .anthropic))
    }

    func testCatalogFilteringReasoningMetadataAndOpenCodeModels() {
        let catalog = ModelCatalog()
        catalog.modelsByProvider[.openCodeZen] = [
            ModelInfo(id: "", displayName: "", provider: .openCodeZen),
            ModelInfo(id: "   ", displayName: "  ", provider: .openCodeZen),
            ModelInfo(id: "glm-5.3", displayName: "glm-5.3", provider: .openCodeZen),
            ModelInfo(id: " glm-5.3 ", displayName: " glm-5.3 ", provider: .openCodeZen),
        ]
        XCTAssertEqual(catalog.cachedModels(for: .openCodeZen).map(\.id), ["glm-5.3"])

        let custom = ReasoningEffort(rawValue: "extreme")
        catalog.modelsByProvider[.openRouter] = [
            ModelInfo(id: "p/r", displayName: "R", provider: .openRouter, supportedReasoningEfforts: [.low, .xhigh, custom], defaultReasoningEffort: .xhigh)
        ]
        let cfg = catalog.reasoningConfiguration(for: "p/r", provider: .openRouter)
        XCTAssertEqual(cfg?.efforts, [.low, .xhigh, custom])
        XCTAssertEqual(cfg?.defaultEffort, .xhigh)
        XCTAssertNil(catalog.reasoningConfiguration(for: "unknown", provider: .openRouter))

        // OpenCode model filter excludes SystemOne (`jev-*`) and classifies free models.
        let zenModels = ["glm-5.3", "qwen3.8-max", "claude-sonnet-4-6", "gemini-3-flash", "future-chat-9", "jev-1.13"]
            .map { ModelInfo(id: $0, displayName: $0, provider: .openCodeZen) }
        let filteredZen = ModelCatalog.openCodeChatModels(zenModels, for: .openCodeZen).map(\.id)
        XCTAssertFalse(filteredZen.contains("jev-1.13"))
        XCTAssertEqual(filteredZen.count, 5)

        XCTAssertFalse(ModelCatalog.isChatCapable(ModelInfo(id: "jev-1.13", displayName: "jev-1.13", provider: .openCodeZen, capabilities: ["chat"])))
        XCTAssertTrue(ModelCatalog.isChatCapable(ModelInfo(id: "glm-5.3", displayName: "glm-5.3", provider: .openCodeZen)))

        XCTAssertTrue(AIProvider.openCodeZen.isOpenCodeFreeModel("deepseek-v4.1-flash-free"))
        XCTAssertTrue(AIProvider.openCodeZen.isOpenCodeFreeModel("big-pickle"))
        XCTAssertFalse(AIProvider.openCodeGo.isOpenCodeFreeModel("big-pickle"))
        XCTAssertFalse(AIProvider.openRouter.isOpenCodeFreeModel("beam-free"))
    }
}

private actor CodexModelLoaderFailureState {
    var shouldFail = true
    func setShouldFail(_ shouldFail: Bool) { self.shouldFail = shouldFail }
}
