import XCTest
@testable import SortyLib
@testable import SortyCore
@testable import SortyFS
import SortyModels

final class FolderWatcherTests: XCTestCase {
    @MainActor
    private final class ProbeDelegate: FolderWatcherDelegate {
        var onChanges: ((Set<String>) -> Void)?
        var onLostAccess: ((UUID) -> Void)?

        func folderWatcher(
            _ watcher: FolderWatcher,
            didDetectChangesIn folder: WatchedFolder,
            newFiles: Set<String>,
            resolvedURL: URL,
            completion: @escaping @Sendable (Bool) -> Void
        ) {
            onChanges?(newFiles)
            completion(true)
        }

        func folderWatcher(_ watcher: FolderWatcher, didDetectStaleBookmarkFor folder: WatchedFolder, newBookmarkData: Data) {}

        func folderWatcher(_ watcher: FolderWatcher, didLoseAccessTo folder: WatchedFolder) {
            onLostAccess?(folder.id)
        }
    }

    private func makeSandbox() throws -> (root: URL, watched: URL, state: URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Sorty-Watcher-\(UUID().uuidString)", isDirectory: true)
        let watched = root.appendingPathComponent("Watched", isDirectory: true)
        let state = root.appendingPathComponent("State", isDirectory: true)
        try FileManager.default.createDirectory(at: watched, withIntermediateDirectories: true)
        return (root, watched, state)
    }

    private static func waitForFile(_ url: URL) async throws {
        let deadline = Date().addingTimeInterval(5)
        while !FileManager.default.fileExists(atPath: url.path), Date() < deadline {
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    }

    @MainActor
    func testRestartRecoveryDeliversFileAddedWhileStoppedAndUnchangedReconcileSkipsRewrite() async throws {
        let sandbox = try makeSandbox()
        defer { try? FileManager.default.removeItem(at: sandbox.root) }
        try Data("before".utf8).write(to: sandbox.watched.appendingPathComponent("before.txt"))
        let folder = WatchedFolder(path: sandbox.watched.path, triggerDelay: 0.05)

        var firstWatcher: FolderWatcher? = FolderWatcher(persistenceRoot: sandbox.state)
        firstWatcher?.syncWithFolders([folder])

        let snapshotURL = sandbox.state.appendingPathComponent("WatcherSnapshots/\(folder.id.uuidString).json")
        try await Self.waitForFile(snapshotURL)
        let initialSnapshot = try Data(contentsOf: snapshotURL)

        firstWatcher?.reconcileNow()
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(try Data(contentsOf: snapshotURL), initialSnapshot)

        firstWatcher?.stopAllWatching()
        firstWatcher = nil
        try Data("after".utf8).write(to: sandbox.watched.appendingPathComponent("after.txt"))

        let delivered = expectation(description: "file added while stopped is recovered")
        var deliveredFiles: Set<String> = []
        let delegate = ProbeDelegate()
        delegate.onChanges = { files in
            deliveredFiles.formUnion(files)
            delivered.fulfill()
        }
        let secondWatcher = FolderWatcher(persistenceRoot: sandbox.state)
        secondWatcher.delegate = delegate
        secondWatcher.syncWithFolders([folder])
        defer { secondWatcher.stopAllWatching() }

        await fulfillment(of: [delivered], timeout: 10)
        XCTAssertEqual(deliveredFiles, ["after.txt"])
    }

    @MainActor
    func testMissingWatchedRootReportsLostAccessAndUnhealthyState() async throws {
        let sandbox = try makeSandbox()
        defer { try? FileManager.default.removeItem(at: sandbox.root) }
        let folder = WatchedFolder(path: sandbox.watched.path, triggerDelay: 0.05)

        let lostAccess = expectation(description: "watcher reports missing root")
        var lostIDs: Set<UUID> = []
        let delegate = ProbeDelegate()
        delegate.onLostAccess = { id in
            if lostIDs.insert(id).inserted { lostAccess.fulfill() }
        }
        let watcher = FolderWatcher(persistenceRoot: sandbox.state)
        watcher.delegate = delegate
        watcher.syncWithFolders([folder])
        defer { watcher.stopAllWatching() }

        try FileManager.default.removeItem(at: sandbox.watched)
        watcher.reconcileNow()

        await fulfillment(of: [lostAccess], timeout: 5)
        XCTAssertTrue(lostIDs.contains(folder.id))
        XCTAssertFalse(watcher.isFolderHealthy(folder))
    }

    func testCloudPlaceholdersAndMonitoringRootCoalescing() {
        XCTAssertTrue(FolderWatcher.shouldIgnoreCloudPlaceholder(at: URL(fileURLWithPath: "/tmp/.Document.pdf.icloud")))
        XCTAssertTrue(FolderWatcher.shouldIgnoreCloudPlaceholder(at: URL(fileURLWithPath: "/tmp/Document.cloud")))
        XCTAssertFalse(FolderWatcher.shouldIgnoreCloudPlaceholder(at: URL(fileURLWithPath: "/tmp/Planning.gdoc")))

        XCTAssertEqual(
            FolderWatcher.minimalMonitoringRoots(from: [
                "/Users/example/Documents",
                "/Users/example/Documents/Projects",
                "/Users/example/Documents/Projects/Sorty",
                "/Users/example/Documents-Archive",
            ]),
            ["/Users/example/Documents", "/Users/example/Documents-Archive"]
        )

        let many = (0..<10_000).map { "/Volumes/Archive-\($0 % 10)/group-\($0 % 100)/folder-\($0)" }
        let coalesced = FolderWatcher.coalescedMonitoringRoots(from: many)
        XCTAssertEqual(Set(coalesced), Set((0..<10).map { "/Volumes/Archive-\($0)" }))
    }

    @MainActor
    func testWatchedFoldersManagerPersistenceDedupeTriggerAndReauth() async throws {
        let manager = WatchedFoldersManager()
        manager.clearAll()
        defer { manager.clearAll() }

        let folder = WatchedFolder(path: "/tmp/Sorty-Watched-Journal", isEnabled: true, triggerDelay: 2, bookmarkData: Data([1, 2, 3]))
        manager.addFolder(folder)
        let revision = manager.monitoringRevision

        // Trigger timestamp update does not rebuild watcher configuration.
        manager.markTriggered(folder)
        XCTAssertNotNil(manager.folder(withID: folder.id)?.lastTriggered)
        XCTAssertEqual(manager.monitoringRevision, revision)

        // Reauthorization rejects a mismatched folder without mutating state.
        let reauth = manager.reauthorizeFolder(folder, with: URL(fileURLWithPath: "/tmp/Sorty-Different-Watched-Folder"))
        guard case .incorrectFolder = reauth else { return XCTFail("Expected mismatched folder rejection") }
        XCTAssertEqual(manager.folder(withID: folder.id)?.bookmarkData, Data([1, 2, 3]))
        XCTAssertEqual(manager.monitoringRevision, revision)

        // Reload restores indexed folder; duplicate persisted IDs collapse to one.
        let reloaded = WatchedFoldersManager()
        await reloaded.loadPersistedState()
        XCTAssertEqual(reloaded.folder(matchingPath: folder.path)?.id, folder.id)

        UserDefaults.standard.set(try JSONEncoder().encode([folder, folder]), forKey: "watchedFolders")
        defer { UserDefaults.standard.removeObject(forKey: "watchedFolders") }
        let deduped = WatchedFoldersManager()
        await deduped.loadPersistedState()
        XCTAssertEqual(deduped.folders.count, 1)
    }

    @MainActor
    func testWatchWorkLedgerQueueActiveAndReviewTransitions() {
        let t0 = Date(timeIntervalSince1970: 1_000)
        let a = WatchedFolder(path: "/tmp/watch-a")
        let b = WatchedFolder(path: "/tmp/watch-b")
        let c = WatchedFolder(path: "/tmp/watch-c")
        func batch(_ f: WatchedFolder, _ files: Set<String>, stability: Int = 0, op: Int = 0, at: Date? = nil) -> PendingWatchBatch {
            PendingWatchBatch(folder: f, files: files, resolvedURL: f.url, stabilityRetryAttempt: stability, operationRetryAttempt: op, nextAttemptAt: at ?? t0)
        }
        func review(_ f: WatchedFolder) -> PendingWatchReview {
            PendingWatchReview(folder: f, plan: OrganizationPlan(suggestions: [], unorganizedFiles: [], notes: "n"), fileCount: 3, mode: .organize)
        }

        var ledger = WatchWorkLedger()
        XCTAssertFalse(ledger.updateQueued(a.id) { $0.files = [] })
        XCTAssertFalse(ledger.updateReview(a.id) { $0.fileCount = 0 })

        // Enqueue merges files, keeps min retry/earliest attempt, and respects adoptingFolder.
        ledger.enqueue(batch(a, ["a"], stability: 3, op: 2, at: t0.addingTimeInterval(60)), adoptingFolder: true)
        var renamedA = a; renamedA.name = "Renamed"
        ledger.enqueue(batch(renamedA, ["b"], stability: 1, op: 2, at: t0), adoptingFolder: false)
        XCTAssertEqual(ledger.queuedBatch(for: a.id)?.files, ["a", "b"])
        XCTAssertEqual(ledger.queuedBatch(for: a.id)?.stabilityRetryAttempt, 1)
        XCTAssertEqual(ledger.queuedBatch(for: a.id)?.nextAttemptAt, t0)
        XCTAssertEqual(ledger.queuedBatch(for: a.id)?.folder.name, a.name)
        ledger.enqueue(batch(renamedA, ["c"], stability: 3, op: 2), adoptingFolder: true)
        XCTAssertEqual(ledger.queuedBatch(for: a.id)?.folder.name, "Renamed")

        // nextDueBatch skips future entries and review-held folders.
        ledger.enqueue(batch(b, ["b"], at: t0.addingTimeInterval(-5)), adoptingFolder: true)
        ledger.enqueue(batch(c, ["c"], at: t0.addingTimeInterval(500)), adoptingFolder: true)
        ledger.saveReview(review(a), for: a.id)
        XCTAssertEqual(ledger.nextDueBatch(at: t0)?.folderID, b.id)
        XCTAssertEqual(ledger.earliestQueuedAttempt, t0.addingTimeInterval(-5))

        // makeAllQueuedDue resets operation retries only; dropQueued keeps listed folders.
        ledger.makeAllQueuedDue(at: t0)
        XCTAssertEqual(ledger.queuedBatch(for: a.id)?.operationRetryAttempt, 0)
        XCTAssertEqual(ledger.queuedBatch(for: a.id)?.stabilityRetryAttempt, 1)
        XCTAssertTrue(ledger.dropQueued(keeping: [a.id]))
        XCTAssertNil(ledger.queuedBatch(for: b.id))

        // Active + queued merge into outstandingBatches; discardForManualRun preserves review.
        ledger.beginActive(batch(a, ["running"], stability: 0, op: 1, at: t0))
        XCTAssertEqual(ledger.outstandingBatches()[a.id]?.files, ["a", "b", "c", "running"])
        ledger.discardForManualRun(a.id)
        XCTAssertNil(ledger.queuedBatch(for: a.id))
        XCTAssertNil(ledger.activeBatch(for: a.id))
        XCTAssertTrue(ledger.hasReview(for: a.id))

        // Review claim resolve/restore round-trip and dropReviews clears claims.
        ledger.setClaim(PendingReviewClaim(sessionID: UUID(), organizer: FolderOrganizer()), for: a.id)
        let planID = ledger.review(for: a.id)!.plan.id
        XCTAssertEqual(ledger.reviewFolderID(forPlan: planID), a.id)
        let removed = ledger.resolveReview(a.id)!
        XCTAssertNil(ledger.claim(for: a.id))
        ledger.restoreReview(removed, for: a.id)
        XCTAssertNotNil(ledger.claim(for: a.id))
        XCTAssertTrue(ledger.dropReviews(keeping: []))
        XCTAssertNil(ledger.claim(for: a.id))
    }
}
