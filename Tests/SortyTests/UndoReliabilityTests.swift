import XCTest
@testable import SortyOrganizer
@testable import SortyLib
@testable import SortyCore

private actor BlockingHook {
    private var hasEntered = false
    private var enteredContinuation: CheckedContinuation<Void, Never>?
    private var releaseContinuation: CheckedContinuation<Void, Never>?

    func block() async {
        hasEntered = true
        enteredContinuation?.resume()
        enteredContinuation = nil
        await withCheckedContinuation { continuation in
            releaseContinuation = continuation
        }
    }

    func waitUntilEntered() async {
        if hasEntered { return }
        await withCheckedContinuation { continuation in
            enteredContinuation = continuation
        }
    }

    func release() {
        releaseContinuation?.resume()
        releaseContinuation = nil
    }
}

@MainActor
final class UndoReliabilityTests: XCTestCase {
    private var history: OrganizationHistory!
    private var organizer: FolderOrganizer!
    private var defaults: UserDefaults!
    private var suiteName: String!
    private var workspaceDirectory: URL!
    private var historyStorageDirectory: URL!

    override func setUp() async throws {
        suiteName = "UndoReliabilityTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)

        workspaceDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        historyStorageDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: workspaceDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: historyStorageDirectory, withIntermediateDirectories: true)

        history = OrganizationHistory(userDefaults: defaults, storageDirectory: historyStorageDirectory)
        await history.loadPersistedState()
        organizer = FolderOrganizer(history: history)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: workspaceDirectory)
        try? FileManager.default.removeItem(at: historyStorageDirectory)
        defaults.removePersistentDomain(forName: suiteName)
        history = nil
        organizer = nil
        defaults = nil
        suiteName = nil
        workspaceDirectory = nil
        historyStorageDirectory = nil
    }

    // MARK: - Undo Reliability

    func testPartialUndoRetainsOnlyFailedRemainderForRetry() async throws {
        let created = try makeMovedEntry(fileNames: ["keep.txt", "retry.txt"])
        history.addEntry(created.entry)
        try FileManager.default.removeItem(at: created.destinations[1])

        let firstResult = try await organizer.undoHistoryEntry(created.entry)
        XCTAssertEqual(firstResult.successfulOperations, 1)
        XCTAssertEqual(firstResult.missingFiles, ["retry.txt"])

        let partial = try XCTUnwrap(history.entries.first)
        XCTAssertEqual(partial.status, .partiallyUndone)
        XCTAssertFalse(partial.isUndone)
        XCTAssertEqual(partial.operations?.map(\.id), [created.entry.operations![1].id])
        XCTAssertEqual(partial.undoRestoredCount, 1)
        XCTAssertEqual(partial.undoFailedFiles, ["retry.txt"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: created.sources[0].path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: created.sources[1].path))

        try "retry".write(to: created.destinations[1], atomically: true, encoding: .utf8)
        let secondResult = try await organizer.undoHistoryEntry(partial)
        XCTAssertEqual(secondResult.successfulOperations, 1)
        XCTAssertTrue(secondResult.missingFiles.isEmpty)

        let fullyUndone = try XCTUnwrap(history.entries.first)
        XCTAssertEqual(fullyUndone.status, .undo)
        XCTAssertTrue(fullyUndone.isUndone)
        XCTAssertNil(fullyUndone.operations)
        XCTAssertEqual(fullyUndone.undoRestoredCount, 2)
        XCTAssertNil(fullyUndone.undoFailedFiles)
        XCTAssertTrue(FileManager.default.fileExists(atPath: created.sources[1].path))
    }

    func testUndoRecordsEarlierSuccessWhenALaterFilesystemRestoreFails() async throws {
        let destDir = workspaceDirectory.appendingPathComponent("Organized", isDirectory: true)
        try FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)

        let blockedParent = workspaceDirectory.appendingPathComponent("blocked")
        try "not a directory".write(to: blockedParent, atomically: true, encoding: .utf8)
        let failedDest = destDir.appendingPathComponent("failed.txt")
        let restoredDest = destDir.appendingPathComponent("restored.txt")
        try "failed".write(to: failedDest, atomically: true, encoding: .utf8)
        try "restored".write(to: restoredDest, atomically: true, encoding: .utf8)

        let failedOp = FileSystemManager.FileOperation(
            type: .moveFile,
            sourcePath: blockedParent.appendingPathComponent("failed.txt").path,
            destinationPath: failedDest.path
        )
        let restoredOp = FileSystemManager.FileOperation(
            type: .moveFile,
            sourcePath: workspaceDirectory.appendingPathComponent("restored.txt").path,
            destinationPath: restoredDest.path
        )
        let entry = OrganizationHistoryEntry(
            directoryPath: workspaceDirectory.path,
            filesOrganized: 2,
            foldersCreated: 1,
            status: .completed,
            operations: [failedOp, restoredOp]
        )
        history.addEntry(entry)

        let result = try await organizer.undoHistoryEntry(entry)
        XCTAssertEqual(result.successfulOperations, 1)
        XCTAssertEqual(result.retryableFailedOperationIDs, [failedOp.id])
        XCTAssertTrue(FileManager.default.fileExists(atPath: workspaceDirectory.appendingPathComponent("restored.txt").path))

        let partial = try XCTUnwrap(history.entries.first)
        XCTAssertEqual(partial.operations?.map(\.id), [failedOp.id])
        XCTAssertEqual(partial.undoRestoredCount, 1)
    }

    func testFailedSingleOperationUndoRemainsRetryable() async throws {
        let created = try makeMovedEntry(fileNames: ["single.txt"])
        history.addEntry(created.entry)
        let operation = try XCTUnwrap(created.entry.operations?.first)
        try FileManager.default.removeItem(at: created.destinations[0])

        let firstResult = try await organizer.undoSingleOperation(from: created.entry, operation: operation)
        XCTAssertEqual(firstResult.retryableFailedOperationIDs, [operation.id])

        let partial = try XCTUnwrap(history.entries.first)
        XCTAssertEqual(partial.status, .partiallyUndone)
        XCTAssertEqual(partial.operations?.map(\.id), [operation.id])

        try "single".write(to: created.destinations[0], atomically: true, encoding: .utf8)
        let secondResult = try await organizer.undoSingleOperation(from: partial, operation: operation)
        XCTAssertEqual(secondResult.successfulOperations, 1)

        let fullyUndone = try XCTUnwrap(history.entries.first)
        XCTAssertEqual(fullyUndone.status, .undo)
        XCTAssertTrue(fullyUndone.isUndone)
        XCTAssertNil(fullyUndone.operations)
    }

    func testConcurrentUndoForSameEntryIsRejected() async throws {
        let created = try makeMovedEntry(fileNames: ["race.txt"])
        history.addEntry(created.entry)

        let hook = BlockingHook()
        organizer.setRevertOperationHookForTesting { await hook.block() }
        defer { organizer.setRevertOperationHookForTesting(nil) }

        let firstTask = Task { try await self.organizer.undoHistoryEntry(created.entry) }
        await hook.waitUntilEntered()

        do {
            _ = try await organizer.undoHistoryEntry(created.entry)
            XCTFail("Expected concurrent undo to be rejected")
        } catch let error as OrganizationError {
            XCTAssertEqual(
                error,
                .revertAlreadyInProgress(URL(fileURLWithPath: created.entry.directoryPath).standardizedFileURL.path)
            )
        }

        await hook.release()
        let result = try await firstTask.value
        XCTAssertEqual(result.successfulOperations, 1)
        XCTAssertEqual(history.entries.first?.status, .undo)
    }

    func testUndoCreatedFolderWithUserContentRemainsRetryable() async throws {
        let createdFolder = workspaceDirectory.appendingPathComponent("Created", isDirectory: true)
        try FileManager.default.createDirectory(at: createdFolder, withIntermediateDirectories: true)
        let manualNote = createdFolder.appendingPathComponent("manual-note.txt")
        try "user content".write(to: manualNote, atomically: true, encoding: .utf8)

        let operation = FileSystemManager.FileOperation(
            type: .createFolder,
            sourcePath: createdFolder.path,
            destinationPath: nil,
            metadata: .init(wasCreatedDuringOrganization: true)
        )
        let entry = OrganizationHistoryEntry(
            directoryPath: workspaceDirectory.path,
            filesOrganized: 0,
            foldersCreated: 1,
            status: .completed,
            operations: [operation]
        )
        history.addEntry(entry)

        let firstResult = try await organizer.undoHistoryEntry(entry)
        XCTAssertEqual(firstResult.successfulOperations, 0)
        XCTAssertEqual(firstResult.retryableFailedOperationIDs, [operation.id])
        XCTAssertTrue(FileManager.default.fileExists(atPath: createdFolder.path))

        let partial = try XCTUnwrap(history.entries.first)
        XCTAssertEqual(partial.status, .partiallyUndone)

        try FileManager.default.removeItem(at: manualNote)
        let secondResult = try await organizer.undoHistoryEntry(partial)
        XCTAssertEqual(secondResult.successfulOperations, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: createdFolder.path))
        XCTAssertEqual(history.entries.first?.status, .undo)
    }

    // MARK: - Apply & Organize Concurrency / Lifecycle

    func testApplyRejectsDirectoryDifferentFromPlanDirectory() async throws {
        let sourceDir = try makeSubdir("Source")
        let otherDir = try makeSubdir("Other")
        let file = try writeFile("a.txt", in: sourceDir)
        organizer.currentDirectory = sourceDir
        organizer.currentPlan = OrganizationPlan(suggestions: [FolderSuggestion(folderName: "Docs", files: [file])])

        do {
            try await organizer.apply(at: otherDir)
            XCTFail("Apply must reject a directory different from the plan's source")
        } catch OrganizationError.planDirectoryMismatch {
        }

        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: otherDir.appendingPathComponent("Docs/a.txt").path))
    }

    func testConcurrentDoubleApplySingleFlightsAndUndoRestores() async throws {
        let sourceDir = try makeSubdir("Source")
        let files = try ["a.txt", "b.txt"].map { try writeFile($0, in: sourceDir) }
        organizer.currentPlan = OrganizationPlan(suggestions: [FolderSuggestion(folderName: "Docs", files: files)])

        let organizer = self.organizer!
        async let first: Void = organizer.apply(at: sourceDir)
        async let second: Void = organizer.apply(at: sourceDir)
        try await first
        try await second

        XCTAssertEqual(organizer.state, .completed)
        let completed = history.entries.filter { $0.status == .completed && $0.directoryPath == sourceDir.path }
        XCTAssertEqual(completed.count, 1)
        for file in files {
            XCTAssertTrue(FileManager.default.fileExists(atPath: sourceDir.appendingPathComponent("Docs/\(file.displayName)").path))
        }

        // Undo from a fresh idle organizer still tracks the restore and brings every file back.
        let idleOrganizer = FolderOrganizer(history: history)
        let result = try await idleOrganizer.undoHistoryEntry(try XCTUnwrap(completed.first))
        XCTAssertFalse(result.hasIssues)
        XCTAssertEqual(idleOrganizer.state, .idle)
        for file in files {
            XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        }
        await history.waitForPendingPersistence()
    }

    func testCancelAfterMovesRecordsUndoablePartialHistory() async throws {
        let sourceDir = try makeSubdir("Source")
        let files = try ["a.txt", "b.txt"].map { try writeFile($0, in: sourceDir) }
        organizer.currentPlan = OrganizationPlan(suggestions: [FolderSuggestion(folderName: "Docs", files: files)])
        organizer.setPostMoveCancellationCheckHookForTesting { [weak organizer] in
            await MainActor.run { organizer?.cancel() }
        }

        do {
            try await organizer.apply(at: sourceDir)
            XCTFail("apply must surface cancellation")
        } catch {}

        let partial = try XCTUnwrap(history.entries.first { $0.directoryPath == sourceDir.path })
        XCTAssertNotEqual(partial.status, .completed)
        XCTAssertFalse(partial.operations?.isEmpty ?? true)

        let result = try await organizer.undoHistoryEntry(partial)
        XCTAssertFalse(result.hasIssues)
        for file in files {
            XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        }
        await history.waitForPendingPersistence()
    }

    func testConcurrentOrganizeCallsSingleFlight() async throws {
        let sourceDir = try makeSubdir("Source")
        _ = try writeFile("a.txt", in: sourceDir)

        let mockClient = MockAIClient(config: AIConfig(apiKey: "test-key", model: "test-model", enableSmartRename: false))
        let hook = BlockingHook()
        await mockClient.setHandler { files in
            await hook.block()
            return OrganizationPlan(suggestions: [FolderSuggestion(folderName: "Docs", files: files)])
        }
        organizer.setAIClientForTesting(mockClient)

        let first = Task { try await self.organizer.organize(directory: sourceDir) }
        await hook.waitUntilEntered()
        try await organizer.organize(directory: sourceDir)
        await hook.release()
        try await first.value

        XCTAssertEqual(organizer.state, .ready)
        XCTAssertNotNil(organizer.currentPlan)
        let analyzedBatchSizes = await mockClient.currentAnalyzedBatchSizes()
        XCTAssertEqual(analyzedBatchSizes.count, 1)
    }

    func testIncrementalAutoApplyReachesCompleted() async throws {
        let sourceDir = try makeSubdir("Source")
        _ = try writeFile("a.txt", in: sourceDir)
        let mockClient = MockAIClient(
            config: AIConfig(apiKey: "test-key", model: "test-model", enableSmartRename: false, enableFileTagging: false)
        )
        await mockClient.setHandler { files in
            OrganizationPlan(suggestions: [FolderSuggestion(folderName: "Docs", files: files)])
        }
        organizer.setAIClientForTesting(mockClient)

        try await organizer.organizeIncremental(directory: sourceDir, autoApply: true)

        XCTAssertEqual(organizer.state, .completed)
        XCTAssertTrue(FileManager.default.fileExists(atPath: sourceDir.appendingPathComponent("Docs/a.txt").path))
        XCTAssertEqual(history.entries.filter { $0.status == .completed && $0.directoryPath == sourceDir.path }.count, 1)
        await history.waitForPendingPersistence()
    }

    // MARK: - Helpers

    private func makeSubdir(_ name: String) throws -> URL {
        let dir = workspaceDirectory.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func writeFile(_ name: String, in directory: URL) throws -> FileItem {
        let url = directory.appendingPathComponent(name)
        try "contents of \(name)".write(to: url, atomically: true, encoding: .utf8)
        return FileItem(
            path: url.path,
            name: url.deletingPathExtension().lastPathComponent,
            extension: url.pathExtension,
            size: 16
        )
    }

    private func makeMovedEntry(fileNames: [String]) throws -> (
        entry: OrganizationHistoryEntry,
        sources: [URL],
        destinations: [URL]
    ) {
        let destinationDirectory = try makeSubdir("Organized")
        var operations: [FileSystemManager.FileOperation] = []
        var sources: [URL] = []
        var destinations: [URL] = []

        for fileName in fileNames {
            let sourceURL = workspaceDirectory.appendingPathComponent(fileName)
            let destinationURL = destinationDirectory.appendingPathComponent(fileName)
            try fileName.write(to: sourceURL, atomically: true, encoding: .utf8)
            try FileManager.default.moveItem(at: sourceURL, to: destinationURL)
            operations.append(.init(type: .moveFile, sourcePath: sourceURL.path, destinationPath: destinationURL.path))
            sources.append(sourceURL)
            destinations.append(destinationURL)
        }

        let entry = OrganizationHistoryEntry(
            directoryPath: workspaceDirectory.path,
            filesOrganized: fileNames.count,
            foldersCreated: 1,
            status: .completed,
            operations: operations
        )
        return (entry, sources, destinations)
    }
}
