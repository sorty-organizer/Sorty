import XCTest
@testable import SortyCore
@testable import SortyLib
@testable import SortyModels

class HistoryTests: XCTestCase {
    var history: OrganizationHistory!
    private var testSuiteName: String!
    private var testDefaults: UserDefaults!
    private var storageDirectory: URL!

    @MainActor
    override func setUp() async throws {
        testSuiteName = "com.sorty.tests.history.\(name)"
        testDefaults = UserDefaults(suiteName: testSuiteName)!
        testDefaults.removePersistentDomain(forName: testSuiteName)
        storageDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
        history = OrganizationHistory(userDefaults: testDefaults, storageDirectory: storageDirectory)
        await history.loadPersistedState()
    }

    @MainActor
    override func tearDown() async throws {
        await history?.waitForPendingPersistence()
        testDefaults?.removePersistentDomain(forName: testSuiteName)
        if let storageDirectory {
            try? FileManager.default.removeItem(at: storageDirectory)
        }
        testDefaults = nil
        storageDirectory = nil
        history = nil
    }

    func testDisplayNameResolution() {
        let tempUUIDPath = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
        let stableEntryID = UUID(uuidString: "93DC199E-F79F-436E-8F36-9EA949227CB6")!
        let outsideUUID = UUID().uuidString

        let cases: [(OrganizationHistoryEntry, String)] = [
            (
                OrganizationHistoryEntry(directoryPath: "/Users/test/Downloads", filesOrganized: 0, foldersCreated: 0),
                "Downloads"
            ),
            (
                OrganizationHistoryEntry(
                    directoryPath: "/Users/test/Downloads",
                    filesOrganized: 0,
                    foldersCreated: 0,
                    plan: OrganizationPlan(sessionName: "Project Documents")
                ),
                "Project Documents"
            ),
            (
                OrganizationHistoryEntry(
                    directoryPath: tempUUIDPath,
                    filesOrganized: 0,
                    foldersCreated: 0,
                    plan: OrganizationPlan(suggestions: [
                        FolderSuggestion(folderName: "Invoices"),
                        FolderSuggestion(folderName: "Receipts")
                    ])
                ),
                "Invoices & Receipts Organization"
            ),
            (
                OrganizationHistoryEntry(
                    id: stableEntryID,
                    directoryPath: tempUUIDPath,
                    filesOrganized: 0,
                    foldersCreated: 0,
                    success: false,
                    status: .failed
                ),
                "Failed Organization 93DC199E"
            ),
            (
                OrganizationHistoryEntry(directoryPath: "/Users/test/\(outsideUUID)", filesOrganized: 0, foldersCreated: 0),
                outsideUUID
            )
        ]

        for (entry, expected) in cases {
            XCTAssertEqual(entry.displayName, expected)
        }
    }

    @MainActor
    func testEntryStatsAndApplicablePlan() {
        history.addEntry(OrganizationHistoryEntry(directoryPath: "/p1", filesOrganized: 10, foldersCreated: 3, status: .completed))
        history.addEntry(OrganizationHistoryEntry(directoryPath: "/p2", filesOrganized: 5, foldersCreated: 1, status: .completed))
        history.addEntry(OrganizationHistoryEntry(directoryPath: "/p3", filesOrganized: 0, foldersCreated: 0, status: .failed))

        XCTAssertEqual(history.totalFilesOrganized, 15)
        XCTAssertEqual(history.totalFoldersCreated, 4)
        XCTAssertEqual(history.totalSessions, 3)
        XCTAssertEqual(history.failedCount, 1)
        XCTAssertEqual(history.successRate, 2.0 / 3.0, accuracy: 0.01)

        let cancelledWithPlan = OrganizationHistoryEntry(
            directoryPath: "/planned",
            filesOrganized: 0,
            foldersCreated: 0,
            plan: OrganizationPlan(suggestions: [FolderSuggestion(folderName: "Invoices")]),
            success: false,
            status: .cancelled
        )
        let completedWithOps = OrganizationHistoryEntry(
            directoryPath: "/planned",
            filesOrganized: 1,
            foldersCreated: 1,
            plan: OrganizationPlan(),
            status: .completed,
            operations: [FileSystemManager.FileOperation(type: .createFolder, sourcePath: "/planned", destinationPath: "/planned/Invoices")]
        )
        XCTAssertTrue(cancelledWithPlan.hasApplicablePlan)
        XCTAssertFalse(completedWithOps.hasApplicablePlan)
    }

    @MainActor
    func testPersistenceLegacyMigrationAndBackupRecovery() async throws {
        // Legacy UserDefaults migration into file store.
        let legacySuite = "com.sorty.tests.history.legacy.\(UUID().uuidString)"
        let legacyDefaults = try XCTUnwrap(UserDefaults(suiteName: legacySuite))
        let legacyDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: legacyDir, withIntermediateDirectories: true)
        defer {
            legacyDefaults.removePersistentDomain(forName: legacySuite)
            try? FileManager.default.removeItem(at: legacyDir)
        }

        let legacyEntry = OrganizationHistoryEntry(directoryPath: "/legacy", filesOrganized: 3, foldersCreated: 1, status: .completed)
        legacyDefaults.set(try JSONEncoder().encode([legacyEntry]), forKey: "organizationHistory")

        let migrated = OrganizationHistory(userDefaults: legacyDefaults, storageDirectory: legacyDir)
        await migrated.loadPersistedState()
        XCTAssertEqual(migrated.entries.map(\.directoryPath), ["/legacy"])
        XCTAssertNil(legacyDefaults.data(forKey: "organizationHistory"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: try XCTUnwrap(migrated.storageFileURL).path))

        // Persistence round-trip + corrupted primary recovery from backup.
        history.addEntry(OrganizationHistoryEntry(directoryPath: "/one", filesOrganized: 1, foldersCreated: 1, status: .completed))
        history.addEntry(OrganizationHistoryEntry(directoryPath: "/two", filesOrganized: 2, foldersCreated: 1, status: .completed))
        await history.waitForPendingPersistence()

        let reloaded = OrganizationHistory(userDefaults: testDefaults, storageDirectory: storageDirectory)
        await reloaded.loadPersistedState()
        XCTAssertEqual(Set(reloaded.entries.map(\.directoryPath)), ["/one", "/two"])

        let primaryURL = try XCTUnwrap(history.storageFileURL)
        let backupURL = try XCTUnwrap(history.backupStorageFileURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: backupURL.path))
        try Data("{\"entries\": [".utf8).write(to: primaryURL)

        let recovered = OrganizationHistory(userDefaults: testDefaults, storageDirectory: storageDirectory)
        await recovered.loadPersistedState()
        XCTAssertEqual(Set(recovered.entries.map(\.directoryPath)), ["/one", "/two"])
        XCTAssertEqual(
            OrganizationHistory.loadPersistedEntries(userDefaults: testDefaults, storageDirectory: storageDirectory).count,
            2
        )
    }

    @MainActor
    func testConstructionDefersDecodeAndLoadAppliesRetentionLimit() async throws {
        let entries = (0..<5_000).map { index in
            OrganizationHistoryEntry(
                timestamp: Date(timeIntervalSince1970: TimeInterval(index)),
                directoryPath: "/history/\(index)",
                filesOrganized: index,
                foldersCreated: 1
            )
        }
        try JSONEncoder().encode(entries).write(to: storageDirectory.appendingPathComponent("organization-history.json"))

        let startedAt = CFAbsoluteTimeGetCurrent()
        let deferred = OrganizationHistory(userDefaults: testDefaults, storageDirectory: storageDirectory)
        let constructionDuration = CFAbsoluteTimeGetCurrent() - startedAt

        XCTAssertFalse(deferred.hasLoadedPersistedState)
        XCTAssertTrue(deferred.entries.isEmpty)
        XCTAssertLessThan(constructionDuration, 0.05)

        await deferred.loadPersistedState()
        XCTAssertTrue(deferred.hasLoadedPersistedState)
        XCTAssertEqual(deferred.entries.count, 100)
        XCTAssertEqual(deferred.entries.first?.directoryPath, "/history/4999")
    }

    @MainActor
    func testImportMergeAndRetentionLimit() {
        let existingID = UUID()
        let unchanged = OrganizationHistoryEntry(id: existingID, directoryPath: "/existing", filesOrganized: 1, foldersCreated: 1)
        history.addEntry(unchanged)

        let firstResult = history.importEntries([unchanged])
        XCTAssertEqual(firstResult.unchanged, 1)
        XCTAssertEqual(firstResult.changed, 0)

        let updated = OrganizationHistoryEntry(id: existingID, directoryPath: "/existing", filesOrganized: 2, foldersCreated: 1)
        let added = OrganizationHistoryEntry(directoryPath: "/imported", filesOrganized: 3, foldersCreated: 2)
        let secondResult = history.importEntries([updated, added])
        XCTAssertEqual(secondResult.added, 1)
        XCTAssertEqual(secondResult.updated, 1)
        XCTAssertEqual(history.entries.first(where: { $0.id == existingID })?.filesOrganized, 2)

        history.clearHistory()
        let bulk = (0..<105).map { index in
            OrganizationHistoryEntry(
                timestamp: Date(timeIntervalSince1970: TimeInterval(index)),
                directoryPath: "/imported/\(index)",
                filesOrganized: index,
                foldersCreated: 0
            )
        }
        let bulkResult = history.importEntries(bulk)
        XCTAssertEqual(history.entries.count, 100)
        XCTAssertEqual(bulkResult.added, 105)
        XCTAssertEqual(bulkResult.omittedByRetentionLimit, 5)
        XCTAssertEqual(history.entries.first?.directoryPath, "/imported/104")
        XCTAssertEqual(history.entries.last?.directoryPath, "/imported/5")
    }

    func testHistoryFiltersMatchOnlyTheirIntendedStatusOrSource() {
        let cases: [(HistoryView.HistoryFilter, OrganizationStatus, OrganizationEntrySource, Bool, Bool, Bool)] = [
            (.all, .completed, .manual, false, false, true),
            (.all, .failed, .watchedFolder, false, false, true),
            (.undoable, .completed, .manual, false, true, true),
            (.undoable, .partiallyUndone, .manual, false, true, true),
            (.undoable, .completed, .manual, true, true, false),
            (.undoable, .completed, .manual, false, false, false),
            (.undoable, .failed, .manual, false, true, false),
            (.failed, .failed, .manual, false, false, true),
            (.failed, .cancelled, .manual, false, false, false),
            (.skipped, .skipped, .manual, false, false, true),
            (.skipped, .cancelled, .manual, false, false, false),
            (.cancelled, .cancelled, .manual, false, false, true),
            (.cancelled, .skipped, .manual, false, false, false),
            (.manual, .completed, .manual, false, false, true),
            (.manual, .completed, .watchedFolder, false, false, false),
            (.watched, .completed, .watchedFolder, false, false, true),
            (.watched, .completed, .manual, false, false, false)
        ]

        for (filter, status, source, isUndone, hasOperations, expected) in cases {
            XCTAssertEqual(
                filter.includes(status: status, source: source, isUndone: isUndone, hasOperations: hasOperations),
                expected,
                "\(filter.rawValue) failed for \(status.rawValue), \(source.rawValue)"
            )
        }
    }

    @MainActor
    func testUserStatsSnapshotEmptyAndAggregated() async {
        let empty = UserStatsSnapshot.load(userDefaults: testDefaults, storageDirectory: storageDirectory)
        XCTAssertEqual(empty.sessions, 0)
        XCTAssertEqual(empty.filesOrganized, 0)
        XCTAssertEqual(empty.activeDays, 0)
        XCTAssertEqual(empty.successRatePercent, 0)

        let calendar = Calendar.current
        let dayOne = calendar.startOfDay(for: Date())
        let dayTwo = calendar.date(byAdding: .day, value: -1, to: dayOne)!
        history.addEntry(OrganizationHistoryEntry(timestamp: dayOne.addingTimeInterval(60), directoryPath: "/tmp/a", filesOrganized: 12, foldersCreated: 2, status: .completed))
        history.addEntry(OrganizationHistoryEntry(timestamp: dayOne.addingTimeInterval(3600), directoryPath: "/tmp/b", filesOrganized: 99, foldersCreated: 2, success: false, status: .failed))
        history.addEntry(OrganizationHistoryEntry(timestamp: dayTwo.addingTimeInterval(120), directoryPath: "/tmp/c", filesOrganized: 8, foldersCreated: 2, status: .completed))
        await history.waitForPendingPersistence()

        let loaded = UserStatsSnapshot.load(userDefaults: testDefaults, storageDirectory: storageDirectory)
        XCTAssertEqual(loaded.sessions, 3)
        XCTAssertEqual(loaded.filesOrganized, 20)
        XCTAssertEqual(loaded.successRatePercent, 67)
        XCTAssertEqual(loaded.activeDays, 2)
    }

    func testGenerationStatsCalculationsAndFormatting() {
        let stats = GenerationStats(
            duration: 4.2,
            tps: 120,
            ttft: 0.8,
            totalTokens: 900,
            model: "  gpt-5.4.high  ",
            filesScanned: 12,
            promptTokens: 1100,
            estimatedCost: Decimal(string: "0.02")
        )
        XCTAssertEqual(stats.responseTokens, 900)
        XCTAssertEqual(stats.totalContextTokens, 2000)
        XCTAssertEqual(stats.estimatedTimeSaved, 240)
        XCTAssertEqual(GenerationStats.estimatedTimeSaved(forFileCount: -1), 0)
        XCTAssertTrue(stats.hasBillableCost)
        XCTAssertEqual(stats.compactModelName, "gpt-5")

        let zero = GenerationStats(duration: 1, tps: 10, ttft: 0.2, totalTokens: 100, model: "   ", estimatedCost: 0)
        XCTAssertNil(zero.totalContextTokens)
        XCTAssertFalse(zero.hasBillableCost)
        XCTAssertEqual(zero.compactModelName, "   ")

        XCTAssertEqual(GenerationStats.formatDuration(-2), "0.0s")
        XCTAssertEqual(GenerationStats.formatDuration(9.34), "9.3s")
        XCTAssertEqual(GenerationStats.formatDuration(14.7), "15s")
        XCTAssertEqual(GenerationStats.formatDuration(125), "2m 5s")
        XCTAssertEqual(GenerationStats.formatDuration(3660), "1h 1m")

        let sep = Locale.current.decimalSeparator ?? "."
        let small = GenerationStats.formatCost(Decimal(string: "0.0094") ?? 0)
        let standard = GenerationStats.formatCost(Decimal(string: "1.23") ?? 0)
        XCTAssertGreaterThanOrEqual(small.components(separatedBy: sep).last?.count ?? 0, 4)
        XCTAssertGreaterThanOrEqual(standard.components(separatedBy: sep).last?.count ?? 0, 2)
    }

    func testWidgetSnapshotSummarizesRecentActivity() {
        let newer = OrganizationHistoryEntry(timestamp: Date(timeIntervalSince1970: 200), directoryPath: "/Users/test/Downloads", filesOrganized: 18, foldersCreated: 4, success: true, status: .completed)
        let older = OrganizationHistoryEntry(timestamp: Date(timeIntervalSince1970: 100), directoryPath: "/Users/test/Desktop", filesOrganized: 3, foldersCreated: 1, success: false, status: .failed, errorMessage: "Boom")
        let snapshot = SortyWidgetSnapshotStore.makeSnapshot(
            entries: [older, newer],
            watchedFolders: [
                WatchedFolder(path: "/Users/test/Downloads", isEnabled: true, autoOrganize: true),
                WatchedFolder(path: "/Users/test/Desktop", isEnabled: true, autoOrganize: false),
                WatchedFolder(path: "/Users/test/Documents", isEnabled: false, autoOrganize: true)
            ],
            storageLocations: [
                StorageLocation(path: "/Volumes/Archive", isEnabled: true),
                StorageLocation(path: "/Volumes/Cold", isEnabled: false)
            ],
            now: Date(timeIntervalSince1970: 300)
        )
        XCTAssertEqual(snapshot.generatedAt, Date(timeIntervalSince1970: 300))
        XCTAssertEqual(snapshot.totalSessions, 2)
        XCTAssertEqual(snapshot.totalFilesOrganized, 18)
        XCTAssertEqual(snapshot.successCount, 1)
        XCTAssertEqual(snapshot.failedCount, 1)
        XCTAssertEqual(snapshot.activeWatchedFolderCount, 1)
        XCTAssertEqual(snapshot.enabledStorageLocationCount, 1)
        XCTAssertEqual(snapshot.lastRunFolderName, "Downloads")
        XCTAssertEqual(snapshot.lastRunFilesOrganized, 18)
        XCTAssertEqual(snapshot.lastRunStatus, .completed)
        XCTAssertEqual(snapshot.lastRunDate, Date(timeIntervalSince1970: 200))
    }
}
