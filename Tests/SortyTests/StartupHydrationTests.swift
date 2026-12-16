import XCTest
@testable import SortyCore
@testable import SortyFileSystem
@testable import SortyLib

/// Focused startup hydration, HydrationGate, reset invalidation, and bookmarkless restore invariants.
@MainActor
final class StartupHydrationTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
    }

    private func makeDefaults() throws -> (UserDefaults, String) {
        let suite = "StartupHydrationTests.\(UUID().uuidString)"
        return (try XCTUnwrap(UserDefaults(suiteName: suite)), suite)
    }

    func testHydrationGateJoinInvalidateAndFinish() async {
        let gate = HydrationGate<Int>()
        var starts = 0
        let first = gate.join { starts += 1; return Task { 7 } }
        let second = gate.join { starts += 1; return Task { 9 } }
        let v1 = await first.task.value
        let v2 = await second.task.value
        XCTAssertEqual(starts, 1)
        XCTAssertEqual(v1, 7)
        XCTAssertEqual(v2, 7)
        XCTAssertTrue(gate.isCurrent(first.generation))

        gate.invalidate()
        XCTAssertFalse(gate.isCurrent(first.generation))
        let afterInvalidate = gate.join { Task { 2 } }
        let v3 = await afterInvalidate.task.value
        XCTAssertEqual(v3, 2)
        XCTAssertTrue(gate.isCurrent(afterInvalidate.generation))

        gate.finish()
        let afterFinish = gate.join { Task { 3 } }
        let v4 = await afterFinish.task.value
        XCTAssertEqual(v4, 3)
    }

    func testExclusionAndPersonaDeferredInitEarlyMutationAndResetSafety() async throws {
        // ExclusionRulesManager: deferred init, early add merges, clearAll before hydration stays empty, clearEverything restores defaults.
        let (exDefaults, exSuite) = try makeDefaults()
        defer { exDefaults.removePersistentDomain(forName: exSuite) }
        let seededRule = ExclusionRule(type: .folderName, pattern: "PersistedFolder")
        exDefaults.set(try JSONEncoder().encode([seededRule]), forKey: "exclusionRules")

        let t0 = CFAbsoluteTimeGetCurrent()
        let exManager = ExclusionRulesManager(userDefaults: exDefaults)
        XCTAssertFalse(exManager.hasLoadedPersistedState)
        XCTAssertTrue(exManager.rules.isEmpty)
        XCTAssertLessThan(CFAbsoluteTimeGetCurrent() - t0, 0.05)

        exManager.addRule(ExclusionRule(type: .fileExtension, pattern: "tmp"))
        await exManager.loadPersistedState()
        XCTAssertTrue(exManager.hasLoadedPersistedState)
        XCTAssertTrue(exManager.rules.contains { $0.pattern == "PersistedFolder" })
        XCTAssertTrue(exManager.rules.contains { $0.pattern == "tmp" })

        exManager.clearEverything()
        XCTAssertFalse(exManager.rules.contains { $0.pattern == "PersistedFolder" })
        XCTAssertTrue(exManager.rules.contains { $0.pattern == "node_modules" })

        let (exResetDefaults, exResetSuite) = try makeDefaults()
        defer { exResetDefaults.removePersistentDomain(forName: exResetSuite) }
        exResetDefaults.set(try JSONEncoder().encode([ExclusionRule(type: .folderName, pattern: "MustNotReturn")]), forKey: "exclusionRules")
        let exReset = ExclusionRulesManager(userDefaults: exResetDefaults)
        exReset.clearAllRules()
        await exReset.loadPersistedState()
        XCTAssertTrue(exReset.hasLoadedPersistedState)
        XCTAssertTrue(exReset.rules.isEmpty)

        // PersonaManager: deferred init, early selection wins, reset before hydration stays general.
        let (pDefaults, pSuite) = try makeDefaults()
        defer { pDefaults.removePersistentDomain(forName: pSuite) }
        pDefaults.set(PersonaType.developer.rawValue, forKey: "selectedPersona")

        let t1 = CFAbsoluteTimeGetCurrent()
        let personaManager = PersonaManager(userDefaults: pDefaults)
        XCTAssertFalse(personaManager.hasLoadedPersistedState)
        XCTAssertEqual(personaManager.selectedPersona, .general)
        XCTAssertLessThan(CFAbsoluteTimeGetCurrent() - t1, 0.05)

        personaManager.selectPersona(.photographer)
        await personaManager.loadPersistedState()
        XCTAssertTrue(personaManager.hasLoadedPersistedState)
        XCTAssertEqual(personaManager.selectedPersona, .photographer)

        pDefaults.set(PersonaType.office.rawValue, forKey: "selectedPersona")
        let personaReset = PersonaManager(userDefaults: pDefaults)
        personaReset.reset()
        await personaReset.loadPersistedState()
        XCTAssertTrue(personaReset.hasLoadedPersistedState)
        XCTAssertEqual(personaReset.selectedPersona, .general)
    }

    func testStoreManagersPreserveEarlyAddsAndClearBeforeHydration() async throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        // CustomPersonaStore: early add preserved; clearAll before hydration stays empty.
        defaults.set(try JSONEncoder().encode([CustomPersona(name: "Persisted", promptModifier: "p")]), forKey: "customPersonas")
        let customStore = CustomPersonaStore(userDefaults: defaults)
        customStore.addPersona(CustomPersona(name: "Early", promptModifier: "e"))
        await customStore.loadPersistedState()
        XCTAssertTrue(customStore.hasLoadedPersistedState)
        XCTAssertTrue(customStore.customPersonas.contains { $0.name == "Persisted" })
        XCTAssertTrue(customStore.customPersonas.contains { $0.name == "Early" })

        let clearStore = CustomPersonaStore(userDefaults: defaults)
        clearStore.clearAll()
        await clearStore.loadPersistedState()
        XCTAssertTrue(clearStore.hasLoadedPersistedState)
        XCTAssertTrue(clearStore.customPersonas.isEmpty)

        // NamingPresetManager, SteeringPromptManager, LearningsManager preserve early additions.
        defaults.set(try JSONEncoder().encode([NamingPreset(name: "Persisted", instructions: "p")]), forKey: "sorty.namingPresets")
        let naming = NamingPresetManager(userDefaults: defaults)
        naming.addPreset(NamingPreset(name: "Early", instructions: "e"))
        await naming.loadPersistedState()
        XCTAssertTrue(naming.customPresets.contains { $0.name == "Persisted" })
        XCTAssertTrue(naming.customPresets.contains { $0.name == "Early" })

        defaults.set(try JSONEncoder().encode([SavedSteeringPrompt(name: "Persisted", prompt: "p")]), forKey: "sorty.steeringPrompts")
        let steering = SteeringPromptManager(userDefaults: defaults)
        XCTAssertTrue(steering.addPrompt(SavedSteeringPrompt(name: "Early", prompt: "e")))
        await steering.loadPersistedState()
        XCTAssertTrue(steering.prompts.contains { $0.name == "Persisted" })
        XCTAssertTrue(steering.prompts.contains { $0.name == "Early" })

        let persistedDir = ReferenceModelDirectory(path: "/tmp/persisted-reference")
        defaults.set(try JSONEncoder().encode([persistedDir]), forKey: "learningsModelDirectories")
        let learnings = LearningsManager(userDefaults: defaults)
        XCTAssertTrue(learnings.addModelDirectory(path: "/tmp/early-reference"))
        await learnings.loadPersistedState()
        XCTAssertTrue(learnings.modelDirectories.contains { $0.path == persistedDir.path })
        XCTAssertTrue(learnings.modelDirectories.contains { $0.path == "/tmp/early-reference" })
    }

    func testStorageAndWatchedFolderBookmarklessRestoreAndRemoveRace() async throws {
        let storage = StorageLocationsManager()
        storage.clearAll()
        defer { storage.clearAll() }
        await storage.loadPersistedState()

        let dir = tempRoot.appendingPathComponent("Archive", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        storage.addLocation(StorageLocation(path: dir.path, name: "Archive"))
        await storage.refreshAccessStatus()
        XCTAssertEqual(storage.locations.first?.accessStatus, .valid)

        try FileManager.default.removeItem(at: dir)
        await storage.refreshAccessStatus()
        XCTAssertEqual(storage.locations.first?.accessStatus, .lost)

        let watched = WatchedFoldersManager()
        watched.clearAll()
        defer { watched.clearAll() }
        await watched.loadPersistedState()

        let folder = WatchedFolder(path: tempRoot.path)
        watched.addFolder(folder)
        await watched.restoreSecurityScopedAccess()
        XCTAssertEqual(watched.folders.count, 1)
        XCTAssertEqual(watched.accessIssueFolderCount, 0)

        watched.removeFolder(folder)
        await watched.restoreSecurityScopedAccess()
        XCTAssertTrue(watched.folders.isEmpty)
        XCTAssertEqual(watched.accessIssueFolderCount, 0)
    }
}
