import XCTest
@testable import SortyCore
@testable import SortyLib

@MainActor
final class WindowSessionTests: XCTestCase {
    private var session: WindowSession!
    private var settingsViewModel: SettingsViewModel!
    private var personaManager: PersonaManager!
    private var customPersonaStore: CustomPersonaStore!
    private var watchedFoldersManager: WatchedFoldersManager!
    private var exclusionRules: ExclusionRulesManager!
    private var storageLocationsManager: StorageLocationsManager!
    private var learningsManager: LearningsManager!

    override func setUp() async throws {
        session = WindowSession()
        settingsViewModel = SettingsViewModel()
        await settingsViewModel.loadPersistedState()
        personaManager = PersonaManager()
        customPersonaStore = CustomPersonaStore()
        watchedFoldersManager = WatchedFoldersManager()
        watchedFoldersManager.clearAll()
        exclusionRules = ExclusionRulesManager()
        storageLocationsManager = StorageLocationsManager()
        learningsManager = LearningsManager()
    }

    override func tearDown() async throws {
        watchedFoldersManager.clearAll()
        session = nil
        settingsViewModel = nil
        personaManager = nil
        customPersonaStore = nil
        watchedFoldersManager = nil
        exclusionRules = nil
        storageLocationsManager = nil
        learningsManager = nil
    }

    func testWindowSessionSharingDeduperAndScopedNotifications() {
        let dedupeURL = URL(string: "sorty://watched?action=add&path=/tmp/test")!
        XCTAssertTrue(ExternalDeeplinkDeduper.shouldHandle(dedupeURL))
        XCTAssertFalse(ExternalDeeplinkDeduper.shouldHandle(dedupeURL))

        let updateManager = SparkleUpdateManager()
        let sharedSession = WindowSession(updateManager: updateManager)
        XCTAssertTrue(sharedSession.appState.updateManager === updateManager)
        XCTAssertEqual(sharedSession.appState.windowSessionID, sharedSession.id)

        let suiteName = "WindowSessionHistoryTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        let storageDir = FileManager.default.temporaryDirectory.appendingPathComponent(suiteName, isDirectory: true)
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: storageDir)
        }
        let history = OrganizationHistory(userDefaults: defaults, storageDirectory: storageDir)
        XCTAssertTrue(WindowSession(history: history).organizer.history === history)
        XCTAssertTrue(WindowSession(history: history).organizer.history === history)

        let targetID = UUID()
        let otherID = UUID()
        let scopedNote = Notification(
            name: .importLearningsProfile,
            object: nil,
            userInfo: MainWindowRouter.scopedUserInfo(targetSessionID: targetID)
        )
        XCTAssertTrue(scopedNote.targetsWindowSession(targetID))
        XCTAssertFalse(scopedNote.targetsWindowSession(otherID))

        final class TargetCapture: @unchecked Sendable { var value: String? }
        let appState = AppState(windowSessionID: targetID, updateManager: updateManager, userDefaults: defaults)
        let exp = expectation(description: "import notification")
        let capture = TargetCapture()
        let observer = NotificationCenter.default.addObserver(forName: .importLearningsProfile, object: nil, queue: .main) { note in
            capture.value = note.userInfo?[WindowRoutingUserInfoKey.targetSessionID] as? String
            exp.fulfill()
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        appState.importLearningsProfile()
        wait(for: [exp], timeout: 1.0)
        XCTAssertEqual(capture.value, targetID.uuidString)
    }

    func testExternalAutostartLinksNeverPrepareOrganization() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("sorty-scan-deeplink-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        session.appState.organizer = session.organizer
        var preparationCount = 0
        session.appState.prepareManualOrganizationAction = { _ in preparationCount += 1 }

        for rawURL in [
            "sorty://scan?path=\(directory.path)",
            "sorty://organize?path=\(directory.path)&autostart=true",
            "sorty://organize?autostart=true"
        ] {
            DeeplinkHandler.shared.handle(url: try XCTUnwrap(URL(string: rawURL)))
            handle(try XCTUnwrap(DeeplinkHandler.shared.pendingDestination))
            DeeplinkHandler.shared.clearPending()
            XCTAssertEqual(session.appState.selectedDirectory?.standardizedFileURL, directory.standardizedFileURL)
        }

        try await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(preparationCount, 0)
        XCTAssertEqual(session.appState.currentView, .organize)
    }

    func testWatchedExclusionsAndLearningsDeeplinkSafety() throws {
        // Missing watched folder is rejected.
        handle(.watched(action: "add", path: "/tmp/sorty-missing-\(UUID().uuidString)"))
        XCTAssertEqual(session.appState.currentView, .watchedFolders)
        XCTAssertTrue(watchedFoldersManager.folders.isEmpty)
        XCTAssertNil(session.appState.highlightedWatchedFolderID)

        // New watched folder is created disabled and review-only.
        let newDir = FileManager.default.temporaryDirectory.appendingPathComponent("sorty-watch-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: newDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: newDir) }

        handle(.watched(action: "add", path: newDir.path))
        let created = try XCTUnwrap(watchedFoldersManager.folders.first)
        XCTAssertEqual(created.path, newDir.standardizedFileURL.path)
        XCTAssertEqual(session.appState.highlightedWatchedFolderID, created.id)
        XCTAssertFalse(created.isEnabled)
        XCTAssertFalse(created.autoOrganize)
        XCTAssertEqual(created.effectiveApplyPolicy, .notifyAndReview)

        // Existing watched folder is highlighted via standardized path without resetting policy.
        watchedFoldersManager.clearAll()
        let existing = WatchedFolder(path: newDir.standardizedFileURL.path)
        watchedFoldersManager.addFolder(existing)
        handle(.watched(action: "add", path: newDir.appendingPathComponent(".").path))
        XCTAssertEqual(watchedFoldersManager.folders.count, 1)
        XCTAssertEqual(session.appState.highlightedWatchedFolderID, existing.id)
        XCTAssertTrue(watchedFoldersManager.folders[0].isEnabled)
        XCTAssertEqual(watchedFoldersManager.folders[0].effectiveApplyPolicy, .autoApply)

        // Exclusion rule added via deeplink is saved disabled.
        let pattern = "sorty-link-pattern-\(UUID().uuidString)"
        handle(.exclusions(action: "add", pattern: "  \(pattern)  "))
        let rule = try XCTUnwrap(exclusionRules.rules.first { $0.pattern == pattern })
        defer { exclusionRules.removeRule(rule) }
        XCTAssertFalse(rule.isEnabled)
        XCTAssertEqual(session.appState.currentView, .exclusions)

        // Learnings clear requires explicit deletion confirmation.
        handle(.learnings(action: .clear, project: nil))
        XCTAssertEqual(session.appState.currentView, .learnings)
        XCTAssertTrue(session.appState.showDeleteUsageDataConfirmation)
    }

    func testSettingsSectionRoutingAppliesExpectedViewAndFocus() async {
        let rows: [(String?, SettingsCategory?)] = [
            ("provider", .provider),
            ("watched", .automation),
            ("watched-folders", .automation),
            ("storage", .rules),
            ("storage-locations", .rules),
            ("totally-unknown-section", nil),
            ("provider", .provider),
            (nil, nil)
        ]
        for (section, expected) in rows {
            handle(.settings(section: section))
            for _ in 0..<6 { await Task.yield() }
            XCTAssertEqual(session.appState.currentView, .settings)
            XCTAssertEqual(session.appState.selectedSettingsSection, expected)
            XCTAssertNil(session.appState.settingsFocusTarget)
        }
    }

    private func handle(_ destination: DeeplinkDestination) {
        session.handle(
            destination: destination,
            settingsViewModel: settingsViewModel,
            personaManager: personaManager,
            customPersonaStore: customPersonaStore,
            watchedFoldersManager: watchedFoldersManager,
            exclusionRules: exclusionRules,
            storageLocationsManager: storageLocationsManager,
            learningsManager: learningsManager
        )
    }
}
