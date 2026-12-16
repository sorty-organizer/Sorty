import Foundation
import XCTest
@testable import SortyCore
@testable import SortyLib

@MainActor
final class SettingsViewModelStartupTests: XCTestCase {
    private func makeDefaults() throws -> (UserDefaults, String) {
        let suite = "SettingsViewModelStartupTests.\(UUID().uuidString)"
        return (try XCTUnwrap(UserDefaults(suiteName: suite)), suite)
    }

    private func noopStore(
        load: @escaping @Sendable (String) async -> String? = { _ in nil },
        save: @escaping @Sendable (String, String) async -> Bool = { _, _ in true },
        saveImmediately: @escaping @MainActor (String, String) -> Bool = { _, _ in true },
        delete: @escaping @Sendable (String) async -> Bool = { _ in true }
    ) -> SettingsCredentialStore {
        SettingsCredentialStore(load: load, save: save, saveImmediately: saveImmediately, delete: delete)
    }

    func testOpenCodeConnectionNoKeychainWriteRejectsChangedConfigAndCancellation() async throws {
        // 1. Connecting OpenCode credentials does not touch Keychain or serialize apiKey to defaults.
        let (defaults1, suite1) = try makeDefaults()
        defer { defaults1.removePersistentDomain(forName: suite1) }
        var goConfig = AIConfig.default
        goConfig.provider = .openCodeGo
        defaults1.set(try JSONEncoder().encode(goConfig), forKey: "aiConfig")

        let vm1 = SettingsViewModel(
            userDefaults: defaults1,
            credentialStore: noopStore(
                load: { _ in "existing-key" },
                save: { _, _ in false },
                saveImmediately: { _, _ in XCTFail("OpenCode connection must not write Keychain"); return false },
                delete: { _ in XCTFail("OpenCode connection must not delete manual keys"); return false }
            ),
            observesNotifications: false
        )
        await vm1.loadPersistedState()
        while vm1.isConfiguredCredentialHydrating { await Task.yield() }
        try await vm1.importOpenCodeCredentials { "connected-key" }
        XCTAssertEqual(vm1.config.apiKey, "connected-key")
        XCTAssertTrue(vm1.config.usesConnectedOpenCodeCredentials(for: .openCodeGo))
        XCTAssertFalse(vm1.config.usesConnectedOpenCodeCredentials(for: .openCodeZen))
        vm1.forceSave()
        let saved = try JSONDecoder().decode(AIConfig.self, from: XCTUnwrap(defaults1.data(forKey: "aiConfig")))
        XCTAssertNil(saved.apiKey)
        XCTAssertTrue(saved.usesConnectedOpenCodeCredentials(for: .openCodeGo))

        // 2. Changing configuration during import rejects stale key; cancelling writes nothing.
        let (defaults2, suite2) = try makeDefaults()
        defer { defaults2.removePersistentDomain(forName: suite2) }
        var zenConfig = AIConfig.default
        zenConfig.provider = .openCodeZen
        defaults2.set(try JSONEncoder().encode(zenConfig), forKey: "aiConfig")
        var immediateWrites = 0
        let vm2 = SettingsViewModel(
            userDefaults: defaults2,
            credentialStore: noopStore(saveImmediately: { _, _ in immediateWrites += 1; return true }),
            observesNotifications: false
        )
        await vm2.loadPersistedState()
        while vm2.isConfiguredCredentialHydrating { await Task.yield() }

        do {
            try await vm2.importOpenCodeCredentials {
                await MainActor.run { vm2.config.model = "changed-during-connection" }
                return "stale-key"
            }
            XCTFail("Expected changed-configuration rejection")
        } catch {
            XCTAssertNil(vm2.config.apiKey)
            XCTAssertFalse(vm2.config.usesConnectedOpenCodeCredentials(for: .openCodeZen))
        }

        let cancelledTask = Task { try await vm2.importOpenCodeCredentials { "imported-key" } }
        cancelledTask.cancel()
        do {
            try await cancelledTask.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {
            XCTAssertEqual(immediateWrites, 0)
            XCTAssertNil(vm2.config.apiKey)
        }
    }

    func testDeferredInitFileTaggingResetSafetyAndPrewarmErrorReset() async throws {
        defer { AISessionManager.shared.setPrewarmStateForTesting(isPrewarmed: false, error: nil) }

        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        var stored = AIConfig.default
        stored.model = "startup-test-model"
        stored.enableFileTagging = false
        defaults.set(try JSONEncoder().encode(stored), forKey: "aiConfig")

        let slowStore = noopStore(load: { _ in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            return nil
        })

        let startedAt = CFAbsoluteTimeGetCurrent()
        let vm = SettingsViewModel(userDefaults: defaults, credentialStore: slowStore, observesNotifications: false)
        XCTAssertFalse(vm.hasLoadedPersistedState)
        XCTAssertLessThan(CFAbsoluteTimeGetCurrent() - startedAt, 0.05)

        await vm.loadPersistedState()
        XCTAssertTrue(vm.hasLoadedPersistedState)
        XCTAssertEqual(vm.config.model, "startup-test-model")
        XCTAssertFalse(vm.config.enableFileTagging)

        // Reset before hydration prevents stale persisted config from returning.
        let resetVM = SettingsViewModel(userDefaults: defaults, credentialStore: noopStore(), observesNotifications: false)
        resetVM.reset()
        await resetVM.loadPersistedState()
        XCTAssertTrue(resetVM.hasLoadedPersistedState)
        XCTAssertEqual(resetVM.config.model, AIConfig.default.model)

        // Prewarm error resets directly and synchronously upon config change.
        AISessionManager.shared.setPrewarmStateForTesting(isPrewarmed: false, error: "Could not establish connection to OpenAI")
        AISessionManager.shared.resetPrewarmState(for: .openAI)
        XCTAssertNil(AISessionManager.shared.prewarmError)
        XCTAssertFalse(AISessionManager.shared.isPrewarmed)

        AISessionManager.shared.setPrewarmStateForTesting(isPrewarmed: false, error: "Could not establish connection to OpenAI")
        resetVM.config.apiURL = "https://example.com/v1"
        XCTAssertNil(AISessionManager.shared.prewarmError)
    }

    func testProviderSwitchImmediateSavesAndHydrationCredentialProtection() async throws {
        // 1. Switching to provider without API key clears credential; updateAPIKey & forceSave persist immediately.
        let (defaults1, suite1) = try makeDefaults()
        defer { defaults1.removePersistentDomain(forName: suite1) }
        defaults1.set(
            try JSONEncoder().encode(AIConfig(provider: .openRouter, model: AIProvider.openRouter.defaultModel)),
            forKey: "aiConfig"
        )

        var lastSaved: (String, String)?
        let vm1 = SettingsViewModel(
            userDefaults: defaults1,
            credentialStore: noopStore(
                load: { _ in "stale-credential" },
                saveImmediately: { key, value in lastSaved = (key, value); return true }
            ),
            observesNotifications: false
        )
        await vm1.loadPersistedState()

        vm1.updateAPIKey("openrouter-secret")
        XCTAssertEqual(lastSaved?.0, AIProvider.openRouter.keychainKey)
        XCTAssertEqual(lastSaved?.1, "openrouter-secret")

        vm1.config.apiKey = "forced-secret"
        vm1.forceSave()
        XCTAssertEqual(lastSaved?.0, AIProvider.openRouter.keychainKey)
        XCTAssertEqual(lastSaved?.1, "forced-secret")

        vm1.config.provider = .ollama
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(vm1.config.provider, .ollama)
        XCTAssertNil(vm1.config.apiKey)

        // 2. Saving a non-credential setting while Keychain hydration is in flight must not delete the stored key.
        let (defaults2, suite2) = try makeDefaults()
        defer { defaults2.removePersistentDomain(forName: suite2) }
        var openRouter = AIConfig.default
        openRouter.provider = .openRouter
        openRouter.model = AIProvider.openRouter.defaultModel
        defaults2.set(try JSONEncoder().encode(openRouter), forKey: "aiConfig")

        let recorder = CredentialDeleteRecorder()
        let vm2 = SettingsViewModel(
            userDefaults: defaults2,
            credentialStore: noopStore(
                load: { key in
                    if key == "apiKey" { return nil }
                    try? await Task.sleep(for: .milliseconds(800))
                    return "persisted-openrouter-key"
                },
                delete: { key in await recorder.recordDelete(key); return true }
            ),
            observesNotifications: false
        )
        await vm2.loadPersistedState()
        XCTAssertTrue(vm2.isConfiguredCredentialHydrating)

        vm2.config.enableReasoning.toggle()
        try await Task.sleep(for: .milliseconds(600))
        let deletesDuringHydration = await recorder.deletes
        XCTAssertEqual(deletesDuringHydration, [])

        try await Task.sleep(for: .milliseconds(300))
        let deletesAfterHydration = await recorder.deletes
        XCTAssertEqual(vm2.config.apiKey, "persisted-openrouter-key")
        XCTAssertFalse(vm2.isConfiguredCredentialHydrating)
        XCTAssertEqual(deletesAfterHydration, [])
    }

    func testSettingsSearchIndexConsistencyAndRanking() {
        // Category groups partition all visible categories without duplicates.
        let grouped = SettingsCategoryGroup.allCases.flatMap(SettingsCategory.categories(for:))
        XCTAssertEqual(Set(grouped), Set(SettingsCategory.allCases))
        XCTAssertEqual(grouped.count, SettingsCategory.allCases.count)

        // Every focus target routes to a visible category; every snippet & fallback resolves back to its category.
        let visible = Set(SettingsCategory.allCases)
        for target in SettingsFocusTarget.allCases {
            XCTAssertTrue(visible.contains(target.category), "\(target.rawValue) routes to hidden category")
        }
        for category in SettingsCategory.allCases {
            for snippet in category.featureSnippets {
                XCTAssertEqual(category.focusTarget(for: snippet)?.category, category, "\(category.rawValue) > \(snippet.title)")
            }
            let fallback = SettingsFeatureSnippet(title: category.rawValue, summary: "Open this section")
            XCTAssertNotNil(category.focusTarget(for: fallback), "Missing fallback for \(category.rawValue)")
        }
        XCTAssertNil(SettingsCategory.rules.focusTarget(for: SettingsFeatureSnippet(title: "Unknown", summary: "Custom")))

        // Representative normalization, scheme, negative match, and ranking queries.
        XCTAssertTrue(SettingsCategory.general.matchesSearch(query: "launch-at-login"))
        XCTAssertTrue(SettingsCategory.deeplinks.matchesSearch(query: "sorty://"))
        XCTAssertFalse(SettingsCategory.help.matchesSearch(query: "deep scanning"))
        XCTAssertEqual(SettingsCategory.rules.featureMatches(query: "finder tags").first?.snippet.title, "Enable File Tagging")
        XCTAssertEqual(SettingsCategory.deeplinks.featureMatches(query: "finder settings").first?.snippet.title, "Finder Settings")
        XCTAssertEqual(SettingsCategory.strategy.featureMatches(query: "max filename length").first?.snippet.title, "Maximum Filename Length")
    }
}

private actor CredentialDeleteRecorder {
    private(set) var deletes: [String] = []
    func recordDelete(_ key: String) { deletes.append(key) }
}
