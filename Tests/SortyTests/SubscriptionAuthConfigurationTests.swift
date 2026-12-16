import XCTest
@testable import SortyLib
@testable import SortyCore
@testable import SortyAI
@testable import SortyModels

final class SubscriptionAuthConfigurationTests: XCTestCase {
    func testOpenCodeRequestCredentialsHonorSourceRotationAndSetupValidation() async throws {
        let previousContent = ProcessInfo.processInfo.environment["OPENCODE_AUTH_CONTENT"]
        let previousStore = AIKeychain.shared
        let disableKey = "uitestDisableStoredProviderCredentials"
        let previousDisabled = UserDefaults.standard.object(forKey: disableKey)
        AIKeychain.shared = EphemeralAIKeychainStore()
        UserDefaults.standard.set(false, forKey: disableKey)
        ProviderAuthResolver.invalidateCredentialCache()
        defer {
            if let previousContent { setenv("OPENCODE_AUTH_CONTENT", previousContent, 1) } else { unsetenv("OPENCODE_AUTH_CONTENT") }
            AIKeychain.shared = previousStore
            if let previousDisabled { UserDefaults.standard.set(previousDisabled, forKey: disableKey) } else { UserDefaults.standard.removeObject(forKey: disableKey) }
            ProviderAuthResolver.invalidateCredentialCache()
        }

        for provider in [AIProvider.openCodeZen, .openCodeGo] {
            let plan = provider == .openCodeZen ? "opencode" : "opencode-go"
            setenv("OPENCODE_AUTH_CONTENT", "{\"\(plan)\":{\"type\":\"api\",\"key\":\"connected-key\"}}", 1)
            var config = AIConfig(provider: provider)
            XCTAssertEqual(ProviderAuthResolver.authHeader(for: provider, config: config)?.value, "Bearer connected-key")
            let automatic = await ProviderAuthResolver.credentialAsync(for: provider, method: .apiKey, config: config)
            XCTAssertEqual(automatic, "connected-key")

            _ = await AIKeychain.shared.saveAsync(key: provider.keychainKey, value: "manual-key")
            ProviderAuthResolver.invalidateCredentialCache(for: provider)
            XCTAssertEqual(ProviderAuthResolver.authHeader(for: provider, config: config)?.value, "Bearer manual-key")

            config.openCodeAuthSources[provider.rawValue] = .connected
            config.apiKey = "stale-key"
            let connected = await ProviderAuthResolver.credentialAsync(for: provider, method: .apiKey, config: config)
            XCTAssertEqual(connected, "connected-key")
            setenv("OPENCODE_AUTH_CONTENT", "{\"\(plan)\":{\"type\":\"api\",\"key\":\"rotated-key\"}}", 1)
            XCTAssertEqual(ProviderAuthResolver.authHeader(for: provider, config: config)?.value, "Bearer rotated-key")
            setenv("OPENCODE_AUTH_CONTENT", "{\"\(plan)\":{\"type\":\"api\",\"key\":\"\"}}", 1)
            XCTAssertNil(ProviderAuthResolver.authHeader(for: provider, config: config))

            config.openCodeAuthSources[provider.rawValue] = .apiKey
            config.apiKey = nil
            XCTAssertEqual(ProviderAuthResolver.authHeader(for: provider, config: config)?.value, "Bearer manual-key")

            // Setup validation reflects hydrated key snapshot.
            config.openCodeAuthSources[provider.rawValue] = .connected
            config.apiKey = "hydrated-key"
            XCTAssertTrue(OnboardingSetupValidator.providerStatus(context: ProviderSetupContext(config: config, isCodexAuthenticated: false, isCodexInstalled: false, isAppleFoundationModelAvailable: false)).isReady)
            config.apiKey = "  "
            XCTAssertFalse(OnboardingSetupValidator.providerStatus(context: ProviderSetupContext(config: config, isCodexAuthenticated: false, isCodexInstalled: false, isAppleFoundationModelAvailable: false)).isReady)
        }
    }

    func testOpenCodeImportParsingXDGFileRotationAndPersistence() throws {
        // Separates plans, prefers stored API keys over env, rejects OAuth/empty/malformed.
        let both = Data(#"{"opencode":{"type":"api","key":" zen-key\n"},"opencode-go":{"type":"api","key":"go-key"}}"#.utf8)
        let env = ["OPENCODE_API_KEY": "env-key"]
        XCTAssertEqual(try OpenCodeCredentials.apiKey(for: .openCodeZen, data: both, environment: env), "zen-key")
        XCTAssertEqual(try OpenCodeCredentials.apiKey(for: .openCodeGo, data: both, environment: env), "go-key")
        let zenOnly = Data(#"{"opencode":{"type":"api","key":"zen-key"}}"#.utf8)
        XCTAssertThrowsError(try OpenCodeCredentials.apiKey(for: .openCodeGo, data: zenOnly, environment: [:]))
        XCTAssertEqual(try OpenCodeCredentials.apiKey(for: .openCodeGo, data: zenOnly, environment: env), "env-key")

        for bad in [
            #"{"opencode":{"type":"oauth","access":"never"}}"#,
            #"{"opencode":{"type":"wellknown","key":"never","token":"t"}}"#,
            #"{"opencode":{"type":"api","key":"  "}}"#,
            "not json",
        ] {
            XCTAssertThrowsError(try OpenCodeCredentials.apiKey(for: .openCodeZen, data: Data(bad.utf8), environment: [:]))
        }

        // XDG path, file fallback, rotation, and revocation.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        XCTAssertEqual(OpenCodeCredentials.authFileURL(environment: [:], homeDirectory: dir).path, dir.path + "/.local/share/opencode/auth.json")
        let xdgEnv = ["XDG_DATA_HOME": dir.path, "OPENCODE_API_KEY": "env-key"]
        XCTAssertEqual(try OpenCodeCredentials.loadAPIKey(for: .openCodeZen, environment: xdgEnv, homeDirectory: dir), "env-key")

        let authFile = OpenCodeCredentials.authFileURL(environment: xdgEnv, homeDirectory: dir)
        try FileManager.default.createDirectory(at: authFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        for key in ["first-key", "rotated-key"] {
            try JSONSerialization.data(withJSONObject: ["opencode-go": ["type": "api", "key": key]]).write(to: authFile)
            XCTAssertEqual(try OpenCodeCredentials.loadAPIKey(for: .openCodeGo, environment: ["XDG_DATA_HOME": dir.path], homeDirectory: dir), key)
        }
        try FileManager.default.removeItem(at: authFile)
        XCTAssertThrowsError(try OpenCodeCredentials.loadAPIKey(for: .openCodeGo, environment: ["XDG_DATA_HOME": dir.path], homeDirectory: dir))

        // Connected auth source survives restart without persisting secret; legacy JSON defaults to .automatic.
        var config = AIConfig(provider: .openCodeGo)
        config.openCodeAuthSources[AIProvider.openCodeGo.rawValue] = .connected
        let restored = try JSONDecoder().decode(AIConfig.self, from: JSONEncoder().encode(config))
        XCTAssertNil(restored.apiKey)
        XCTAssertTrue(restored.usesConnectedOpenCodeCredentials(for: .openCodeGo))
        XCTAssertEqual(try JSONDecoder().decode(AIConfig.self, from: Data(#"{"provider":"opencode_go"}"#.utf8)).openCodeAuthSource(for: .openCodeGo), .automatic)
    }

    func testCodexShellQuotingFeatureDiscoveryFailClosedAndArguments() async throws {
        XCTAssertEqual(CodexCLIAuthManager.shellQuoted("/tmp/codex '$HOME'; touch /tmp/pwn"), "'/tmp/codex '\\''$HOME'\\''; touch /tmp/pwn'")

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("sorty-codex-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let exe = dir.appendingPathComponent("codex")

        for broken in ["#!/bin/sh\nexit 1\n", "#!/bin/sh\nexit 0\n", "#!/bin/sh\nprintf 'apps stable true\\n'\n"] {
            try broken.write(to: exe, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: exe.path)
            do {
                _ = try await CodexSubscriptionClient.supportedFeaturesAsync(executablePath: exe.path)
                XCTFail("Expected fail-closed error")
            } catch {
                XCTAssertTrue(error is AIClientError)
            }
        }

        try "#!/bin/sh\nprintf 'shell_tool stable true\\napps stable true\\ncomputer_use stable true\\n'\n".write(to: exe, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: exe.path)
        let features = try await CodexSubscriptionClient.supportedFeaturesAsync(executablePath: exe.path)
        XCTAssertTrue(features.contains("shell_tool") && features.contains("computer_use"))

        let parsed = CodexSubscriptionClient.parseFeatureList("apps stable true\nbrowser_use stable true\nshell_tool stable true\nunified_exec stable true\n")
        let disabled = CodexSubscriptionClient.toolFeatures.filter(parsed.contains)
        let args = CodexSubscriptionClient.codexArguments(model: "gpt-test", outputURL: URL(fileURLWithPath: "/tmp/out.txt"), schemaURL: nil, imageFiles: [], disabledFeatures: disabled)
        XCTAssertEqual(args.last, "-")
        XCTAssertEqual(args.dropLast().suffix(8), ["--disable", "shell_tool", "--disable", "unified_exec", "--disable", "browser_use", "--disable", "apps"])
        XCTAssertFalse(args.contains("computer_use"))
    }

    func testRemovedCopilotMigrationsAndAuthRoutingPolicies() throws {
        // Removed Copilot migrates to automation model if present, otherwise requires repair.
        let migrated = try JSONDecoder().decode(AIConfig.self, from: Data(#"{"provider":"github_copilot","model":"gpt-5-mini","enableDeepScan":false,"automationProvider":"opencode_go","automationModel":"glm-5.3"}"#.utf8))
        XCTAssertEqual(migrated.provider, .openCodeGo)
        XCTAssertEqual(migrated.model, "glm-5.3")
        XCTAssertFalse(migrated.enableDeepScan)

        let broken = try JSONDecoder().decode(AIConfig.self, from: Data(#"{"provider":"github_copilot","automationProvider":"github_copilot"}"#.utf8))
        XCTAssertEqual(broken.provider, .unavailableProvider)
        let status = OnboardingSetupValidator.providerStatus(context: ProviderSetupContext(config: broken, isCodexAuthenticated: false, isCodexInstalled: false, isAppleFoundationModelAvailable: false))
        XCTAssertFalse(status.isReady)
        XCTAssertTrue(status.message.contains("GitHub Copilot was removed"))

        // Provider switch clears in-memory API key; account sign-in routes to CodexSubscriptionClient without Bearer header.
        var config = AIConfig(provider: .openRouter, apiKey: "secret", model: AIProvider.openRouter.defaultModel)
        config.provider = .openAI
        XCTAssertNil(config.apiKey)
        config.apiKey = "test-openai-key"
        XCTAssertEqual(ProviderAuthResolver.authHeader(for: .openAI, config: config)?.value, "Bearer test-openai-key")
        config.setAuthMethod(.accountSignIn, for: .openAI)
        XCTAssertNil(ProviderAuthResolver.authHeader(for: .openAI, config: config))
        XCTAssertTrue(try AIClientFactory.createClient(config: config) is CodexSubscriptionClient)
        XCTAssertTrue(ProviderAuthResolver.hasRequiredCredential(for: .ollama, config: AIConfig(provider: .ollama, apiKey: nil, requiresAPIKey: false)))

        // OpenCode plans use distinct keychain keys and endpoints.
        XCTAssertNotEqual(AIProvider.openCodeZen.keychainKey, AIProvider.openCodeGo.keychainKey)
        XCTAssertNotEqual(AIProvider.openCodeZen.defaultAPIURL, AIProvider.openCodeGo.defaultAPIURL)

        // Reasoning effort persists per provider+model and preserves custom provider-defined levels.
        var rConfig = AIConfig(provider: .openAI, model: "gpt-5.4-mini")
        rConfig.setReasoningEffort(.high)
        rConfig.model = "gpt-5.4"
        rConfig.setReasoningEffort(ReasoningEffort(rawValue: "extreme"))
        var decoded = try JSONDecoder().decode(AIConfig.self, from: JSONEncoder().encode(rConfig))
        XCTAssertEqual(decoded.reasoningEffort.requestValue, "extreme")
        decoded.model = "gpt-5.4-mini"
        XCTAssertEqual(decoded.reasoningEffort, .high)

        // Core provider factory construction across supported backends.
        for cfg in [
            AIConfig(provider: .openAI, apiURL: "https://api.openai.com", apiKey: "k", model: "gpt-4"),
            AIConfig(provider: .anthropic, apiURL: "https://api.anthropic.com/v1/messages", apiKey: "k", model: "claude-sonnet-4"),
            AIConfig(provider: .groq, apiURL: "https://api.groq.com/openai", apiKey: "k", model: "llama-3.3-70b-versatile"),
            AIConfig(provider: .ollama, apiURL: "http://localhost:11434", model: "llama3", requiresAPIKey: false),
        ] {
            XCTAssertNoThrow(try AIClientFactory.createClient(config: cfg), "\(cfg.provider)")
        }
    }
}
