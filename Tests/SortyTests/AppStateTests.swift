import XCTest
@testable import SortyCore
@testable import SortyLearnings
@testable import SortyLib
@testable import SortyOrganizer

@MainActor
final class AppStateTests: XCTestCase {
    private final class ExportSpyLearningsManager: LearningsManager {
        var exportDestination: URL?

        override func exportProfile(to url: URL) throws -> LearningsProfileArchiveSummary {
            exportDestination = url
            return try super.exportProfile(to: url)
        }
    }

    private var appState: AppState!
    private var organizer: FolderOrganizer!
    private var testDefaults: UserDefaults!
    private var testDefaultsSuiteName: String!

    override func setUp() async throws {
        testDefaultsSuiteName = "test.appstate.\(UUID().uuidString)"
        testDefaults = UserDefaults(suiteName: testDefaultsSuiteName)!
        appState = AppState(userDefaults: testDefaults)
        organizer = FolderOrganizer()
        appState.organizer = organizer
    }

    override func tearDown() async throws {
        NotificationManager.shared.dismissHUD(identifier: "setup-repair")
        if let testDefaultsSuiteName {
            testDefaults.removePersistentDomain(forName: testDefaultsSuiteName)
        }
        testDefaults = nil
        testDefaultsSuiteName = nil
        appState = nil
        organizer = nil
    }

    func testRegenerationPreparesPreviewAndDiscardsStaleReplacement() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SortyRegeneration-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let file = FileItem(path: directory.appendingPathComponent("receipt.txt").path, name: "receipt.txt")
        let plan = OrganizationPlan(suggestions: [FolderSuggestion(folderName: "Receipts", files: [file])])
        organizer.currentDirectory = directory
        organizer.currentPlan = plan
        organizer.state = .ready
        XCTAssertNil(organizer.aiClient)

        let client = MockAIClient(config: AIConfig(provider: .openAI, apiKey: "test", model: "gpt-4o"))
        await client.setHandler { files in
            OrganizationPlan(suggestions: [FolderSuggestion(folderName: "New receipts", files: files)])
        }
        appState.prepareManualOrganizationAction = { [organizer] preparedDirectory in
            XCTAssertEqual(preparedDirectory, directory)
            organizer?.setAIClientForTesting(client)
        }

        try await appState.regenerateCurrentPreview()
        XCTAssertEqual(organizer.state, .ready)
        XCTAssertEqual(organizer.currentPlan?.version, plan.version + 1)
        XCTAssertEqual(organizer.currentPlan?.suggestions.first?.folderName, "New receipts")

        // A replacement preview arriving during preparation cancels the stale regeneration.
        let replacement = OrganizationPlan(suggestions: [])
        appState.prepareManualOrganizationAction = { [organizer] _ in
            organizer?.currentPlan = replacement
        }
        do {
            try await appState.regenerateCurrentPreview()
            XCTFail("Expected CancellationError when preview is replaced")
        } catch is CancellationError {
            XCTAssertEqual(organizer.currentPlan?.id, replacement.id)
            XCTAssertEqual(organizer.state, .ready)
        }
    }

    func testOnboardingAndSkillIntroductionVersionTransitions() {
        // Fresh install shows onboarding without prematurely writing lastLaunchedVersion.
        let fresh = AppState(userDefaults: testDefaults)
        XCTAssertFalse(fresh.hasCompletedOnboarding)
        XCTAssertNil(testDefaults.string(forKey: "lastLaunchedVersion"))

        // Failed prior launch that wrote lastLaunchedVersion still requires onboarding.
        testDefaults.set("nightly", forKey: "lastLaunchedVersion")
        testDefaults.set(false, forKey: "hasCompletedOnboarding")
        XCTAssertFalse(AppState(userDefaults: testDefaults).hasCompletedOnboarding)

        // Updating from 0.9.0 -> 1.2.0 requires onboarding once, then persists after completion.
        testDefaults.set("0.9.0", forKey: "lastLaunchedVersion")
        testDefaults.set(true, forKey: "hasCompletedOnboarding")
        testDefaults.set(true, forKey: "hasCompletedSkillIntroduction")
        let updated120 = AppState(userDefaults: testDefaults, currentVersion: "1.2.0")
        XCTAssertFalse(updated120.hasCompletedOnboarding)
        testDefaults.set("1.2.0", forKey: "lastLaunchedVersion")
        updated120.recordOnboardingCompletion()
        XCTAssertTrue(AppState(userDefaults: testDefaults, currentVersion: "1.2.0").hasCompletedOnboarding)

        // Skill introduction appears on upgrade without overwriting prior onboarding, persists after continue,
        // and is not replayed when manually restarting onboarding.
        testDefaults.removePersistentDomain(forName: testDefaultsSuiteName)
        testDefaults.set(true, forKey: "hasCompletedOnboarding")
        testDefaults.set("1.2.0", forKey: "completedOnboardingVersion")

        let updated130 = AppState(userDefaults: testDefaults, currentVersion: "1.3.0")
        XCTAssertFalse(updated130.hasCompletedSkillIntroduction)
        XCTAssertFalse(updated130.hasCompletedOnboarding)
        XCTAssertTrue(testDefaults.bool(forKey: "hasCompletedOnboarding"))

        updated130.continueWithAppAfterSkillIntroduction()
        XCTAssertTrue(updated130.hasCompletedOnboarding)
        XCTAssertFalse(updated130.isRestartingOnboarding)

        let relaunched130 = AppState(userDefaults: testDefaults, currentVersion: "1.3.0")
        XCTAssertTrue(relaunched130.hasCompletedSkillIntroduction)
        XCTAssertTrue(relaunched130.hasCompletedOnboarding)

        let next140 = AppState(userDefaults: testDefaults, currentVersion: "1.4.0")
        XCTAssertTrue(next140.hasCompletedSkillIntroduction)
        XCTAssertTrue(next140.hasCompletedOnboarding)

        next140.showOnboarding()
        let restarted = AppState(userDefaults: testDefaults, currentVersion: "1.4.0")
        XCTAssertTrue(restarted.hasCompletedSkillIntroduction)
        XCTAssertFalse(restarted.hasCompletedOnboarding)
    }

    func testSetupRepairPersistenceAndProviderSetupValidatorTable() {
        appState.currentView = .history
        appState.startSetupRepair(message: "Provider setup is incomplete.", navigateToSettings: true)
        XCTAssertTrue(appState.requiresSetupRepair)
        XCTAssertEqual(appState.setupRepairMessage, "Provider setup is incomplete.")
        XCTAssertEqual(appState.currentView, .settings)
        XCTAssertEqual(appState.selectedSettingsSection, .provider)
        XCTAssertEqual(testDefaults.string(forKey: "setupRepairMessage"), "Provider setup is incomplete.")

        appState.clearSetupRepairState()
        XCTAssertFalse(appState.requiresSetupRepair)
        XCTAssertNil(appState.setupRepairMessage)
        XCTAssertFalse(testDefaults.bool(forKey: "requiresSetupRepair"))
        XCTAssertNil(testDefaults.string(forKey: "setupRepairMessage"))

        var codexConfig = AIConfig(provider: .openAI, apiURL: AIProvider.openAI.defaultAPIURL, apiKey: nil, model: AIProvider.openAI.defaultModel, requiresAPIKey: true)
        codexConfig.setAuthMethod(.accountSignIn, for: .openAI)

        let cases: [(String, AIConfig, Bool, Bool, Bool, String?, String?)] = [
            ("missingAPIKey", AIConfig(provider: .openAICompatible, apiURL: "https://api.example.com", apiKey: nil, model: AIProvider.openAICompatible.defaultModel, requiresAPIKey: true), false, false, false, "Credentials required", "API key"),
            ("configuredOllama", AIConfig(provider: .ollama, apiURL: "http://localhost:11434", apiKey: nil, model: AIProvider.ollama.defaultModel, requiresAPIKey: false), false, false, true, nil, nil),
            ("codexSignInRequired", codexConfig, false, true, false, nil, "Codex CLI")
        ]
        for (name, config, isAuth, isInstalled, expectedReady, expectedTitle, expectedMsg) in cases {
            let status = OnboardingSetupValidator.providerStatus(
                context: ProviderSetupContext(config: config, isCodexAuthenticated: isAuth, isCodexInstalled: isInstalled, isAppleFoundationModelAvailable: false)
            )
            XCTAssertEqual(status.isReady, expectedReady, name)
            if let expectedTitle { XCTAssertEqual(status.title, expectedTitle, name) }
            if let expectedMsg { XCTAssertTrue(status.message.contains(expectedMsg), "\(name): \(status.message)") }
        }
    }

    func testFilesAndFoldersPermissionRejectsCorruptBookmarkAndPersistsWhenSupported() throws {
        testDefaults.set(Data([0x00]), forKey: "filesAndFoldersPermissionBookmark")
        let corruptState = AppState(userDefaults: testDefaults)
        XCTAssertFalse(corruptState.hasFilesAndFoldersPermission())
        XCTAssertNil(testDefaults.data(forKey: "filesAndFoldersPermissionBookmark"))

        let folder = URL(fileURLWithPath: "/tmp")
        guard appState.grantFilesAndFoldersPermission(for: folder) else {
            throw XCTSkip("The test host cannot create security-scoped bookmarks.")
        }
        XCTAssertTrue(appState.hasFilesAndFoldersPermission())
        appState.selectedDirectory = nil
        let relaunched = AppState(userDefaults: testDefaults)
        XCTAssertTrue(relaunched.hasFilesAndFoldersPermission())
        relaunched.revokeFilesAndFoldersPermission()
        XCTAssertFalse(relaunched.hasFilesAndFoldersPermission())
    }

    func testHandoffLearningsExportWindowIsolationAndSparkleHelpers() {
        // Duplicates handoff normalizes/deduplicates file paths and records return route.
        let folder = URL(fileURLWithPath: "/tmp/handoff-folder")
        appState.currentView = .history
        appState.handoffToDuplicates(
            forFilePaths: ["/tmp/handoff-folder/a/../a/file1.txt", "/tmp/handoff-folder/a/file1.txt", "/tmp/handoff-folder/b/file2.txt"],
            preferredDirectory: folder,
            autoStart: true
        )
        XCTAssertEqual(appState.currentView, .duplicates)
        XCTAssertEqual(appState.navigationReturnRoute?.returnView, .history)
        XCTAssertEqual(appState.pendingDuplicatesHandoff?.filePaths, ["/tmp/handoff-folder/a/file1.txt", "/tmp/handoff-folder/b/file2.txt"])

        appState.handoffToDuplicates(directory: URL(fileURLWithPath: "/tmp/dir-only"), autoStart: false)
        XCTAssertEqual(appState.pendingDuplicatesHandoff?.filePaths, [])

        // Learnings export calls manager directly without posting legacy notification.
        final class Probe: @unchecked Sendable { var posted = false }
        let probe = Probe()
        let observer = NotificationCenter.default.addObserver(forName: .exportLearningsProfile, object: nil, queue: nil) { _ in probe.posted = true }
        defer { NotificationCenter.default.removeObserver(observer) }

        let manager = ExportSpyLearningsManager(userDefaults: testDefaults)
        manager.currentProfile = LearningsProfile()
        organizer.learningsManager = manager
        let destination = FileManager.default.temporaryDirectory.appendingPathComponent("sorty-export-\(UUID().uuidString).learnings")
        defer { try? FileManager.default.removeItem(at: destination) }

        appState.performLearningsProfileExport(destinationURL: destination)
        XCTAssertEqual(appState.currentView, .learnings)
        XCTAssertEqual(manager.exportDestination, destination)
        XCTAssertTrue(FileManager.default.fileExists(atPath: destination.path))
        XCTAssertFalse(probe.posted)

        // Window cancel isolation & nil-organizer safety.
        let stateB = AppState()
        let organizerB = FolderOrganizer()
        stateB.organizer = organizerB
        organizer.state = .organizing
        organizerB.state = .organizing
        appState.cancelOperation()
        XCTAssertEqual(organizer.state, .idle)
        XCTAssertEqual(organizerB.state, .organizing)

        appState.organizer = nil
        appState.resetSession()
        XCTAssertNil(appState.selectedDirectory)
        XCTAssertFalse(appState.canStartOrganization)
        XCTAssertFalse(appState.canApply)

        // Sparkle version history URLs & version-scoped traffic-light skip store.
        XCTAssertEqual(SparkleVersionHistoryLink.url(for: "1.2.0").absoluteString, "https://sorty-organizer.github.io/Sorty/changelog/#version-1-2-0")
        XCTAssertEqual(SparkleVersionHistoryLink.url(for: nil).absoluteString, "https://sorty-organizer.github.io/Sorty/changelog/")

        let skipStore = SparkleTrafficLightSkipStore(userDefaults: testDefaults)
        skipStore.markSkipped(version: "100", displayVersion: "1.0.0")
        skipStore.markSkipped(version: "101", displayVersion: "1.0.1")
        XCTAssertTrue(skipStore.contains(version: "100", displayVersion: "1.0.0"))
        skipStore.clearSkipped(version: "100", displayVersion: "1.0.0")
        XCTAssertFalse(skipStore.contains(version: "100", displayVersion: "1.0.0"))
        XCTAssertTrue(skipStore.contains(version: "101", displayVersion: "1.0.1"))
    }

    func testUsageDataEraserRemovesOnlySortyOwnedData() throws {
        let fm = FileManager.default
        let sandbox = fm.temporaryDirectory.appendingPathComponent("SortyUsageDataEraserTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: sandbox) }

        let appSupport = sandbox.appendingPathComponent("Application Support", isDirectory: true)
        let caches = sandbox.appendingPathComponent("Caches", isDirectory: true)
        let temporary = sandbox.appendingPathComponent("Temporary", isDirectory: true)
        let appGroup = sandbox.appendingPathComponent("App Group", isDirectory: true)
        let unrelated = temporary.appendingPathComponent("unrelated.txt")

        let ownedItems = [
            appSupport.appendingPathComponent("Sorty/Learnings/profile.learning"),
            appSupport.appendingPathComponent("com.sorty.app/Logs/sorty.log"),
            caches.appendingPathComponent("Sorty/VisionCache/image.jpg"),
            caches.appendingPathComponent("com.sorty.app/content-metadata-cache.json"),
            temporary.appendingPathComponent("sorty-codex-request.txt"),
            temporary.appendingPathComponent("SortyNotificationIcon-test.png"),
            appGroup.appendingPathComponent("Widget/overview-snapshot.json")
        ]
        for item in ownedItems + [unrelated] {
            try fm.createDirectory(at: item.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("test".utf8).write(to: item)
        }

        let failures = SortyUsageDataEraser.erase(
            fileManager: fm,
            bundleIdentifier: "com.sorty.app",
            locations: .init(applicationSupportDirectory: appSupport, cachesDirectory: caches, temporaryDirectory: temporary, appGroupContainer: appGroup)
        )
        XCTAssertTrue(failures.isEmpty)
        for item in ownedItems { XCTAssertFalse(fm.fileExists(atPath: item.path)) }
        XCTAssertTrue(fm.fileExists(atPath: unrelated.path))
        XCTAssertTrue(fm.fileExists(atPath: appGroup.path))
    }

    func testCompletionNotificationGatingAndSoundPolicy() {
        let saved = NotificationSettingsManager.shared.settings
        defer {
            NotificationSettingsManager.shared.settings = saved
            NotificationManager.shared.clearAnalytics()
        }

        let stats = BatchSummaryStats(filesMoved: 12, foldersCreated: 3, duration: 8, folderName: "Downloads", folderPath: NSHomeDirectory() + "/Downloads")

        var settings = saved
        settings.processingComplete = false
        settings.batchSummary = true
        settings.playCompletionSound = false
        NotificationSettingsManager.shared.settings = settings
        NotificationManager.shared.clearAnalytics()
        NotificationManager.shared.show(.batchSummary(stats: stats))
        XCTAssertTrue(NotificationManager.shared.analyticsEvents.contains { $0.eventType == .suppressed && $0.notificationType == "batchSummary" })

        settings.processingComplete = true
        NotificationSettingsManager.shared.settings = settings
        NotificationManager.shared.clearAnalytics()
        NotificationManager.shared.show(.batchSummary(stats: stats))
        XCTAssertFalse(NotificationManager.shared.analyticsEvents.contains { $0.eventType == .suppressed && $0.notificationType == "batchSummary" })

        let manager = NotificationManager.shared
        XCTAssertTrue(manager.shouldPlayCompletionSound(for: .processingComplete(fileCount: 5, folderName: "Downloads", folderPath: nil, canUndo: false)))
        XCTAssertTrue(manager.shouldPlayCompletionSound(for: .batchSummary(stats: stats)))
        XCTAssertFalse(manager.shouldPlayCompletionSound(for: .batchSummary(stats: BatchSummaryStats())))
        XCTAssertFalse(manager.shouldPlayCompletionSound(for: .batchSummary(stats: BatchSummaryStats(filesMoved: 1, errorsEncountered: 1, duration: 2, folderName: "Downloads"))))
        XCTAssertFalse(manager.shouldPlayCompletionSound(for: .previewReady(folderName: "Downloads")))
        XCTAssertFalse(manager.shouldPlayCompletionSound(for: .processingError(message: "boom", isCritical: false)))
        XCTAssertFalse(manager.shouldPlayCompletionSound(for: .info(title: "t", message: "m")))
    }

    func testAppRelocationClassificationAndMoveScript() throws {
        XCTAssertEqual(AppRelocationService.classifyMoveFailure("execution error: User canceled. (-128)"), .cancelled)
        if case let .failed(_, reason) = AppRelocationService.classifyMoveFailure("execution error: The administrator user name or password was incorrect. (-60007)") {
            XCTAssertEqual(reason, "not_authorized")
        } else { XCTFail("expected not_authorized") }
        if case let .failed(msg, reason) = AppRelocationService.classifyMoveFailure("") {
            XCTAssertEqual(reason, "script_failed")
            XCTAssertFalse(msg.isEmpty)
        } else { XCTFail("expected script_failed") }
        if case let .failed(_, reason) = AppRelocationService.classifyMoveFailure("0:412: execution error: mv: rename /Applications/Sorty.app to /Applications/.Sorty-replaced.app: Operation not permitted (10)") {
            XCTAssertEqual(reason, "replace_blocked")
        } else { XCTFail("expected replace_blocked") }
        if case let .failed(msg, reason) = AppRelocationService.classifyMoveFailure("0:412: execution error: mv: /Users/me/Downloads/Sorty.app: Operation not permitted (11)") {
            XCTAssertEqual(reason, "source_blocked")
            XCTAssertFalse(msg.contains("/Users/me"))
        } else { XCTFail("expected source_blocked") }

        let root = FileManager.default.temporaryDirectory.appendingPathComponent("SortyMoveScript-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("Downloads/Sorty.app", isDirectory: true)
        let applications = root.appendingPathComponent("Applications", isDirectory: true)
        let destination = applications.appendingPathComponent("Sorty.app", isDirectory: true)
        let trash = root.appendingPathComponent("Trash", isDirectory: true)
        for dir in [source, destination, trash] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        try Data("new".utf8).write(to: source.appendingPathComponent("marker"))
        try Data("old".utf8).write(to: destination.appendingPathComponent("marker"))

        func run(_ src: URL) -> (status: Int32, error: String) {
            let script = AppRelocationService.moveScript(source: src, destination: destination, trashDirectory: trash)
                .replacingOccurrences(of: " with administrator privileges", with: "")
            let process = Process()
            let errors = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", script]
            process.standardError = errors
            try? process.run()
            let data = errors.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return (process.terminationStatus, String(decoding: data, as: UTF8.self))
        }

        let missing = run(root.appendingPathComponent("Missing.app"))
        XCTAssertNotEqual(missing.status, 0)
        if case let .failed(_, reason) = AppRelocationService.classifyMoveFailure(missing.error) {
            XCTAssertEqual(reason, "source_missing")
        } else { XCTFail("expected source_missing, got \(missing.error)") }
        XCTAssertEqual(try String(contentsOf: destination.appendingPathComponent("marker"), encoding: .utf8), "old")

        XCTAssertEqual(run(source).status, 0)
        XCTAssertEqual(try String(contentsOf: destination.appendingPathComponent("marker"), encoding: .utf8), "new")
        XCTAssertFalse(FileManager.default.fileExists(atPath: source.path))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: applications.path), ["Sorty.app"])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: trash.path).count, 1)
    }
}
