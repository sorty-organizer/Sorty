import Synchronization
import XCTest
@testable import SortyLib
@testable import SortyCore
@testable import SortyFS
@testable import SortyAI
@testable import SortyModels

final class FileSystemManagerTests: XCTestCase {
    private var fileSystemManager: FileSystemManager!
    private var tempDirectory: URL!

    @MainActor
    override func setUp() async throws {
        fileSystemManager = FileSystemManager()
        tempDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
    }

    @MainActor
    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: tempDirectory)
        fileSystemManager = nil
    }

    private func write(_ name: String, contents: String, in directory: URL? = nil) throws -> URL {
        let dir = directory ?? tempDirectory!
        let url = dir.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try contents.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private func makeItem(at url: URL, isDirectory: Bool = false) -> FileItem {
        let size = isDirectory ? 0 : Int64((try? Data(contentsOf: url).count) ?? 0)
        return FileItem(
            path: url.path,
            name: isDirectory ? url.lastPathComponent : url.deletingPathExtension().lastPathComponent,
            extension: isDirectory ? "" : url.pathExtension,
            size: size,
            isDirectory: isDirectory
        )
    }

    private func directoryContents(_ directory: URL) throws -> [String: String] {
        var result: [String: String] = [:]
        for name in try FileManager.default.contentsOfDirectory(atPath: directory.path) {
            result[name] = try String(contentsOf: directory.appendingPathComponent(name), encoding: .utf8)
        }
        return result
    }

    private func diskTags(at path: String) throws -> [String] {
        try URL(fileURLWithPath: path).resourceValues(forKeys: [.tagNamesKey]).tagNames ?? []
    }

    @MainActor
    func testCollisionMetadataTargetsMovedFile() async throws {
        let source = try write("test.txt", contents: "Moved content")
        let destFolder = tempDirectory.appendingPathComponent("Dest")
        let existing = try write("test.txt", contents: "Existing content", in: destFolder)
        let item = makeItem(at: source)
        var suggestion = FolderSuggestion(folderName: "Dest", files: [item])
        suggestion.fileTagMappings.append(FileTagMapping(originalFile: item, tags: ["CollisionTarget"], comment: "Moved file"))

        let operations = try await fileSystemManager.applyOrganization(
            OrganizationPlan(suggestions: [suggestion]),
            at: tempDirectory
        )

        let moved = destFolder.appendingPathComponent("test_1.txt")
        let tagOperation = try XCTUnwrap(operations.first { $0.type == .tagFile })
        XCTAssertEqual(tagOperation.sourcePath, moved.path)
        XCTAssertEqual(try String(contentsOf: existing, encoding: .utf8), "Existing content")
        XCTAssertEqual(try String(contentsOf: moved, encoding: .utf8), "Moved content")
    }

    @MainActor
    func testCollisionMatrixPreservesBytesAndSupportsUndo() async throws {
        // 1. Case-insensitive collision (APFS): REPORT.TXT vs existing report.txt.
        let caseDest = tempDirectory.appendingPathComponent("CaseDest", isDirectory: true)
        _ = try write("report.txt", contents: "original", in: caseDest)
        let incoming = try write("REPORT.TXT", contents: "incoming")
        _ = try await fileSystemManager.applyOrganization(
            OrganizationPlan(suggestions: [FolderSuggestion(folderName: "CaseDest", files: [makeItem(at: incoming)])]),
            at: tempDirectory,
            enableTagging: false
        )
        let caseLanded = try directoryContents(caseDest)
        XCTAssertEqual(caseLanded.count, 2)
        XCTAssertEqual(caseLanded["report.txt"], "original")
        XCTAssertTrue(caseLanded.values.contains("incoming"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: incoming.path))

        // 2. Same basename from different source directories resolved by ID.
        let noteA = try write("InboxA/note.txt", contents: "alpha")
        let noteB = try write("InboxB/note.txt", contents: "beta")
        let itemA = makeItem(at: noteA)
        let itemB = makeItem(at: noteB)
        XCTAssertNotEqual(itemA.id, itemB.id)
        let sameNameOps = try await fileSystemManager.applyOrganization(
            OrganizationPlan(suggestions: [FolderSuggestion(folderName: "Notes", files: [itemA, itemB])]),
            at: tempDirectory,
            enableTagging: false
        )
        let notesLanded = try directoryContents(tempDirectory.appendingPathComponent("Notes"))
        XCTAssertEqual(Set(notesLanded.values), ["alpha", "beta"])
        XCTAssertEqual(sameNameOps.filter { $0.type == .moveFile }.count, 2)

        // 3. Conflicting rename targets uniquify and undo byte-for-byte.
        let srcA = try write("a.txt", contents: "A-content")
        let srcB = try write("b.txt", contents: "B-content")
        let fileA = makeItem(at: srcA)
        let fileB = makeItem(at: srcB)
        var renameFolder = FolderSuggestion(folderName: "Renamed", files: [fileA, fileB])
        renameFolder.updateRename(for: fileA, newName: "shared.txt")
        renameFolder.updateRename(for: fileB, newName: "shared.txt")

        let renameOps = try await fileSystemManager.applyOrganization(
            OrganizationPlan(suggestions: [renameFolder]),
            at: tempDirectory,
            dryRun: false
        )
        let renamedDir = tempDirectory.appendingPathComponent("Renamed")
        let renamedLanded = try directoryContents(renamedDir)
        XCTAssertEqual(Set(renamedLanded.values), ["A-content", "B-content"])
        XCTAssertEqual(renameOps.filter { $0.type == .renameFile }.count, 2)

        _ = try await fileSystemManager.reverseOperations(renameOps)
        XCTAssertEqual(try String(contentsOf: srcA, encoding: .utf8), "A-content")
        XCTAssertEqual(try String(contentsOf: srcB, encoding: .utf8), "B-content")
        XCTAssertFalse(FileManager.default.fileExists(atPath: renamedDir.appendingPathComponent("shared.txt").path))
    }

    @MainActor
    func testMoveFilesRejectsSymlinkedDestinationOutsideBaseDirectory() async throws {
        let source = try write("secret.txt", contents: "Sensitive")
        let item = makeItem(at: source)

        for (linkName, folderName, escapedRelative) in [
            ("Escapes", "Escapes", "secret.txt"),
            ("Linked", "Linked/Export", "Export/secret.txt")
        ] {
            let outside = FileManager.default.temporaryDirectory
                .appendingPathComponent("sorty-outside-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: outside) }
            try FileManager.default.createSymbolicLink(
                at: tempDirectory.appendingPathComponent(linkName),
                withDestinationURL: outside
            )

            let plan = OrganizationPlan(suggestions: [FolderSuggestion(folderName: folderName, files: [item])])
            do {
                _ = try await fileSystemManager.applyOrganization(plan, at: tempDirectory, enableTagging: false)
                XCTFail("Expected symlink escape \(folderName) to be rejected")
            } catch FileSystemError.preValidationFailed(let issues) {
                XCTAssertTrue(issues.contains { $0.contains("outside the selected directory") })
            } catch FileSystemError.partialApplyFailure(_, let underlying) {
                XCTAssertTrue(underlying.contains("outside the selected directory"))
            }
            XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
            XCTAssertFalse(FileManager.default.fileExists(atPath: outside.appendingPathComponent(escapedRelative).path))
        }
    }

    @MainActor
    func testCancellationInsideNestedFolderCreationPreservesBackupForUndo() async throws {
        let original = try write("Reports", contents: "existing file")
        let source = try write("new.txt", contents: "new file")
        let child = FolderSuggestion(folderName: "Annual", files: [makeItem(at: source)])
        let plan = OrganizationPlan(suggestions: [
            FolderSuggestion(folderName: "Reports", files: [], subfolders: [child])
        ])
        let manager = try XCTUnwrap(fileSystemManager)
        let root = try XCTUnwrap(tempDirectory)
        let apply = Task {
            try await manager.applyOrganization(plan, at: root, enableTagging: false) { _, _ in
                var directory: ObjCBool = false
                if FileManager.default.fileExists(atPath: original.path, isDirectory: &directory), directory.boolValue {
                    withUnsafeCurrentTask { $0?.cancel() }
                }
            }
        }
        do {
            _ = try await apply.value
            XCTFail("Expected cancellation inside the parent suggestion")
        } catch FileSystemError.partialApplyFailure(let operations, _) {
            _ = try await manager.reverseOperations(operations)
        }
        XCTAssertEqual(try Data(contentsOf: original), Data("existing file".utf8))
        XCTAssertEqual(try Data(contentsOf: source), Data("new file".utf8))
    }

    @MainActor
    func testFolderNameFileConflictBackupIsTrackedAndUndoable() async throws {
        let conflictingFile = try write("Receipts", contents: "existing file")
        let source = try write("receipt.txt", contents: "new receipt")
        let plan = OrganizationPlan(suggestions: [FolderSuggestion(folderName: "Receipts", files: [makeItem(at: source)])])

        let operations = try await fileSystemManager.applyOrganization(plan, at: tempDirectory, dryRun: false)
        XCTAssertTrue(operations.contains { $0.type == .moveFile && $0.sourcePath == conflictingFile.path })

        _ = try await fileSystemManager.reverseOperations(operations)
        var isDirectory: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: conflictingFile.path, isDirectory: &isDirectory))
        XCTAssertFalse(isDirectory.boolValue)
    }

    @MainActor
    func testRenameFlowParseApplyAndUndo() async throws {
        let sourceA = try write("doc1.pdf", contents: "A")
        let sourceB = try write("doc2.pdf", contents: "B")
        let originalFiles = [makeItem(at: sourceA), makeItem(at: sourceB)]

        let json = """
        {
          "folders": [
            {
              "name": "Invoices",
              "subfolders": [
                {
                  "name": "2026",
                  "files": [
                    {"filename": "doc1.pdf", "suggested_name": "2026-01_Invoice_Acme.pdf", "rename_reason": "Acme invoice"},
                    {"filename": "doc2.pdf", "suggested_name": "2026-01_Invoice_Beta.pdf", "rename_reason": "Beta invoice"}
                  ]
                }
              ]
            }
          ],
          "unorganized": []
        }
        """

        let plan = try ResponseParser.parseResponse(json, originalFiles: originalFiles, mode: .organizeAndRename)
        let operations = try await fileSystemManager.applyOrganization(plan, at: tempDirectory, dryRun: false)

        XCTAssertTrue(FileManager.default.fileExists(atPath: tempDirectory.appendingPathComponent("Invoices/2026/2026-01_Invoice_Acme.pdf").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: tempDirectory.appendingPathComponent("Invoices/2026/2026-01_Invoice_Beta.pdf").path))
        XCTAssertTrue(operations.contains { $0.type == .renameFile })

        _ = try await fileSystemManager.reverseOperations(operations)
        XCTAssertTrue(FileManager.default.fileExists(atPath: sourceA.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: sourceB.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: tempDirectory.appendingPathComponent("Invoices/2026").path))
    }

    @MainActor
    func testUnorganizedRenameAppliesInPlaceAndClashesBecomeUnique() async throws {
        let source = try write("Inbox/scan 3.pdf", contents: "scan")
        _ = try write("Inbox/Lease.pdf", contents: "taken")
        let file = makeItem(at: source)
        var plan = OrganizationPlan(suggestions: [], unorganizedFiles: [file])
        plan.unorganizedRenameMappings.upsertRename(for: file, newName: "Lease.pdf", isUserEdited: true)

        let operations = try await fileSystemManager.applyOrganization(plan, at: tempDirectory, enableTagging: false)
        XCTAssertFalse(FileManager.default.fileExists(atPath: source.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: tempDirectory.appendingPathComponent("Inbox/Lease_1.pdf").path))
        XCTAssertEqual(operations.filter { $0.type == .renameFile }.map(\.sourcePath), [source.path])
    }

    @MainActor
    func testApplyHonorsRenameConfidenceSelectionPolicy() async throws {
        let medium = makeItem(at: try write("scan.pdf", contents: "medium"))
        let low = makeItem(at: try write("export.pdf", contents: "low"))
        let folder = FolderSuggestion(
            folderName: "Documents",
            files: [medium, low],
            fileRenameMappings: [
                FileRenameMapping(originalFile: medium, suggestedName: "Possible Invoice.pdf", renameConfidence: 0.6),
                FileRenameMapping(originalFile: low, suggestedName: "Possible Client Export.pdf", renameConfidence: 0.2, isSelected: true)
            ]
        )

        let operations = try await fileSystemManager.applyOrganization(
            OrganizationPlan(suggestions: [folder]),
            at: tempDirectory,
            dryRun: false
        )
        XCTAssertTrue(FileManager.default.fileExists(atPath: tempDirectory.appendingPathComponent("Documents/scan.pdf").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: tempDirectory.appendingPathComponent("Documents/Possible Invoice.pdf").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: tempDirectory.appendingPathComponent("Documents/Possible Client Export.pdf").path))
        XCTAssertEqual(operations.filter { $0.type == .renameFile }.count, 1)
    }

    @MainActor
    func testCrossVolumeCopyVerifiesContentMetadataAndTree() async throws {
        let fsm = fileSystemManager!
        await fsm.setCrossVolumeDetectorForTesting { _, _ in true }
        defer { Task { await fsm.setCrossVolumeDetectorForTesting(nil) } }

        // Phase 1: rename with extension preservation, progress callback, and clean undo.
        let photoSource = try write("camera.jpg", contents: "image")
        let photoFile = makeItem(at: photoSource)
        var photoFolder = FolderSuggestion(folderName: "Photos", files: [photoFile])
        photoFolder.updateRename(for: photoFile, newName: "Sunset.png")

        let recordedProgress = Mutex<[Double]>([])
        await fileSystemManager.setCrossVolumeProgressHandler { _, progress in
            recordedProgress.withLock { $0.append(progress) }
        }
        let photoOps = try await fileSystemManager.applyOrganization(
            OrganizationPlan(suggestions: [photoFolder]),
            at: tempDirectory,
            dryRun: false
        )
        await fileSystemManager.setCrossVolumeProgressHandler(nil)

        let photoDest = tempDirectory.appendingPathComponent("Photos/Sunset.jpg")
        XCTAssertTrue(FileManager.default.fileExists(atPath: photoDest.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: photoSource.path))
        XCTAssertTrue(recordedProgress.withLock { $0.contains { $0 >= 1.0 } })
        XCTAssertTrue(photoOps.contains { $0.type == .renameFile && $0.destinationPath == photoDest.path })

        let restoreResult = try await fileSystemManager.reverseOperations(photoOps)
        XCTAssertEqual(restoreResult.successfulOperations, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: photoSource.path))
        XCTAssertFalse(try FileManager.default.contentsOfDirectory(atPath: tempDirectory.path).contains { $0.hasPrefix(".sorty-transfer-") })

        // Phase 2: mtime preserved without staging residue.
        let metaSource = try write("report.txt", contents: "important")
        let expectedDate = Date(timeIntervalSince1970: 1_700_000_000)
        try FileManager.default.setAttributes([.modificationDate: expectedDate], ofItemAtPath: metaSource.path)
        _ = try await fileSystemManager.applyOrganization(
            OrganizationPlan(suggestions: [FolderSuggestion(folderName: "Archive", files: [makeItem(at: metaSource)])]),
            at: tempDirectory,
            dryRun: false
        )
        let metaDest = tempDirectory.appendingPathComponent("Archive/report.txt")
        let actualDate = try XCTUnwrap(FileManager.default.attributesOfItem(atPath: metaDest.path)[.modificationDate] as? Date)
        XCTAssertEqual(actualDate.timeIntervalSince1970, expectedDate.timeIntervalSince1970, accuracy: 1)
        XCTAssertFalse(try FileManager.default.contentsOfDirectory(atPath: metaDest.deletingLastPathComponent().path).contains { $0.hasPrefix(".sorty-transfer-") })

        // Phase 3: directory tree copy verifies nested contents.
        _ = try write("Project/alpha.txt", contents: "alpha")
        _ = try write("Project/Nested/beta.txt", contents: "beta")
        let treeSource = tempDirectory.appendingPathComponent("Project", isDirectory: true)
        _ = try await fileSystemManager.applyOrganization(
            OrganizationPlan(suggestions: [FolderSuggestion(folderName: "External", files: [makeItem(at: treeSource, isDirectory: true)])]),
            at: tempDirectory,
            enableTagging: false
        )
        let treeDest = tempDirectory.appendingPathComponent("External/Project", isDirectory: true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: treeSource.path))
        XCTAssertEqual(try String(contentsOf: treeDest.appendingPathComponent("alpha.txt"), encoding: .utf8), "alpha")
        XCTAssertEqual(try String(contentsOf: treeDest.appendingPathComponent("Nested/beta.txt"), encoding: .utf8), "beta")
    }

    @MainActor
    func testCrossVolumeMoveKeepsSourceEditedDuringCopy() async throws {
        let source = try write("editing.txt", contents: "before")
        let originalDate = Date(timeIntervalSince1970: 1_700_000_000)
        try FileManager.default.setAttributes([.modificationDate: originalDate], ofItemAtPath: source.path)
        await fileSystemManager.setCrossVolumeDetectorForTesting { _, _ in true }
        await fileSystemManager.setCrossVolumeProgressHandler { _, progress in
            guard progress == 1 else { return }
            do {
                try Data("edited".utf8).write(to: source)
                try FileManager.default.setAttributes([.modificationDate: originalDate.addingTimeInterval(60)], ofItemAtPath: source.path)
            } catch {
                XCTFail("Could not edit source during copy: \(error)")
            }
        }
        let plan = OrganizationPlan(suggestions: [FolderSuggestion(folderName: "Archive", files: [makeItem(at: source)])])
        do {
            _ = try await fileSystemManager.applyOrganization(plan, at: tempDirectory, enableTagging: false)
            XCTFail("A changed source must fail verification before deletion")
        } catch FileSystemError.partialApplyFailure(let operations, _) {
            XCTAssertTrue(operations.allSatisfy { $0.type == .createFolder })
        }

        XCTAssertEqual(try Data(contentsOf: source), Data("edited".utf8))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: tempDirectory.appendingPathComponent("Archive").path), [])
    }

    @MainActor
    func testCrossVolumeDirectoryMoveKeepsEditedChildren() async throws {
        for childName in ["older.txt", ".hidden.txt", "Bundle.app/Contents/data.txt"] {
            let source = tempDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            let child = try write(childName, contents: "before", in: source)
            let oldDate = Date(timeIntervalSince1970: 1_700_000_000)
            try FileManager.default.setAttributes([.modificationDate: oldDate], ofItemAtPath: child.path)
            _ = try write("newer.txt", contents: "newer", in: source)
            await fileSystemManager.setCrossVolumeDetectorForTesting { _, _ in true }
            await fileSystemManager.setCrossVolumeProgressHandler { _, progress in
                guard progress == 1 else { return }
                do {
                    try Data("edited".utf8).write(to: child)
                    try FileManager.default.setAttributes([.modificationDate: oldDate.addingTimeInterval(60)], ofItemAtPath: child.path)
                } catch {
                    XCTFail("Could not edit directory child during copy: \(error)")
                }
            }
            let archive = tempDirectory.appendingPathComponent("Archive-\(source.lastPathComponent)")
            let plan = OrganizationPlan(suggestions: [FolderSuggestion(folderName: archive.lastPathComponent, files: [makeItem(at: source, isDirectory: true)])])
            do {
                _ = try await fileSystemManager.applyOrganization(plan, at: tempDirectory, enableTagging: false)
                XCTFail("An edited child must fail verification before deletion: \(childName)")
            } catch FileSystemError.partialApplyFailure(let operations, _) {
                XCTAssertTrue(operations.allSatisfy { $0.type == .createFolder })
            }
            XCTAssertEqual(try Data(contentsOf: child), Data("edited".utf8))
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: archive.path), [])
        }
    }

    @MainActor
    func testPreflightRejectsMissingSourceCloudMetadataAndInsufficientCapacity() async throws {
        // 1. Missing source rejected before folder creation.
        let missing = try write("offline.txt", contents: "cloud")
        let missingItem = makeItem(at: missing)
        try FileManager.default.removeItem(at: missing)
        do {
            _ = try await fileSystemManager.applyOrganization(
                OrganizationPlan(suggestions: [FolderSuggestion(folderName: "Archive", files: [missingItem])]),
                at: tempDirectory
            )
            XCTFail("Expected missing source preflight failure")
        } catch FileSystemError.preValidationFailed(let issues) {
            XCTAssertTrue(issues.contains { $0.contains("does not exist") })
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: tempDirectory.appendingPathComponent("Archive").path))

        // 2. Unsupported cloud Finder metadata rejected before move.
        let doc = try write("document.txt", contents: "document")
        let googleDrive = tempDirectory.appendingPathComponent("CloudStorage/GoogleDrive-account", isDirectory: true)
        try FileManager.default.createDirectory(at: googleDrive, withIntermediateDirectories: true)
        do {
            _ = try await fileSystemManager.applyOrganization(
                OrganizationPlan(suggestions: [FolderSuggestion(folderName: googleDrive.path, files: [makeItem(at: doc)], tags: ["Blue"])]),
                at: tempDirectory
            )
            XCTFail("Expected unsupported cloud metadata preflight failure")
        } catch FileSystemError.preValidationFailed(let issues) {
            XCTAssertTrue(issues.contains { $0.contains("does not support Finder tags or comments") })
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: doc.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: googleDrive.appendingPathComponent("document.txt").path))

        // 3. Aggregated cross-volume capacity shortage rejected before folder creation.
        let first = try write("first.bin", contents: "12345678")
        let second = try write("second.bin", contents: "87654321")
        let fsm = fileSystemManager!
        await fsm.setCrossVolumeDetectorForTesting { _, _ in true }
        await fsm.setAvailableCapacityForTesting { _ in 12 }
        defer {
            Task {
                await fsm.setCrossVolumeDetectorForTesting(nil)
                await fsm.setAvailableCapacityForTesting(nil)
            }
        }
        do {
            _ = try await fileSystemManager.applyOrganization(
                OrganizationPlan(suggestions: [FolderSuggestion(folderName: "External", files: [makeItem(at: first), makeItem(at: second)])]),
                at: tempDirectory
            )
            XCTFail("Expected capacity preflight failure")
        } catch FileSystemError.preValidationFailed(let issues) {
            XCTAssertTrue(issues.contains { $0.contains("Not enough free space") })
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: tempDirectory.appendingPathComponent("External").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: first.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: second.path))
    }

    @MainActor
    func testApplyReportsProviderFailureInsteadOfFalseSuccess() async throws {
        let source = try write("cloud-file.txt", contents: "cloud content")
        let file = makeItem(at: source)
        let plan = OrganizationPlan(suggestions: [
            FolderSuggestion(folderName: "First", files: [file]),
            FolderSuggestion(folderName: "Second", files: [file])
        ])

        do {
            _ = try await fileSystemManager.applyOrganization(plan, at: tempDirectory, enableTagging: false)
            XCTFail("Expected duplicate target move to fail apply")
        } catch FileSystemError.partialApplyFailure(let operations, _) {
            XCTAssertEqual(operations.filter { $0.type == .moveFile }.count, 1)
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: tempDirectory.appendingPathComponent("First/cloud-file.txt").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: tempDirectory.appendingPathComponent("Second/cloud-file.txt").path))
    }

    @MainActor
    func testTaggingDryRunToggleInPlaceAndReverse() async throws {
        // 1. Dry-run emits move + tag ops without mutating disk.
        let drySource = try write("dry.txt", contents: "Content")
        let dryItem = makeItem(at: drySource)
        var drySuggestion = FolderSuggestion(folderName: "Documents", files: [dryItem])
        drySuggestion.fileTagMappings.append(FileTagMapping(originalFile: dryItem, tags: ["Important", "Work"]))
        let dryOps = try await fileSystemManager.applyOrganization(
            OrganizationPlan(suggestions: [drySuggestion]),
            at: tempDirectory,
            dryRun: true
        )
        XCTAssertEqual(dryOps.filter { $0.type == .moveFile }.count, 1)
        XCTAssertEqual(dryOps.first { $0.type == .tagFile }?.metadata?.newTags, ["Important", "Work"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: drySource.path))
        XCTAssertEqual(try diskTags(at: drySource.path), [])

        // 2. enableTagging: false skips tag operations.
        let noTagOps = try await fileSystemManager.applyOrganization(
            OrganizationPlan(suggestions: [drySuggestion]),
            at: tempDirectory,
            dryRun: false,
            enableTagging: false
        )
        XCTAssertFalse(noTagOps.contains { $0.type == .tagFile })

        // 3. In-place file records zero move/rename ops and tag reversal preserves pre-existing tags.
        let taggedFile = try write("Tagged/file.txt", contents: "Content")
        try (taggedFile as NSURL).setResourceValue(["Existing"], forKey: .tagNamesKey)
        let taggedItem = makeItem(at: taggedFile)
        var taggedSuggestion = FolderSuggestion(folderName: "Tagged", files: [taggedItem])
        taggedSuggestion.fileTagMappings.append(FileTagMapping(originalFile: taggedItem, tags: ["TestTag"]))

        let ops = try await fileSystemManager.applyOrganization(
            OrganizationPlan(suggestions: [taggedSuggestion]),
            at: tempDirectory,
            enableTagging: true
        )
        XCTAssertTrue(ops.filter { $0.type == .moveFile || $0.type == .renameFile }.isEmpty)
        XCTAssertEqual(Set(try diskTags(at: taggedFile.path)), ["Existing", "TestTag"])

        _ = try await fileSystemManager.reverseOperations(ops.filter { $0.type == .tagFile })
        XCTAssertEqual(try diskTags(at: taggedFile.path), ["Existing"])
    }

    @MainActor
    func testEmptyFolderCleanupKeepsSelectedRootAndItsParent() async throws {
        _ = try write("Selected/.DS_Store", contents: "")
        let destinationFile = try write("Selected/Dest/move_me.txt", contents: "Content")
        let restoredFile = tempDirectory.appendingPathComponent("move_me.txt")
        let operation = FileSystemManager.FileOperation(
            type: .moveFile,
            sourcePath: restoredFile.path,
            destinationPath: destinationFile.path
        )

        _ = try await fileSystemManager.reverseOperations([operation])
        XCTAssertTrue(FileManager.default.fileExists(atPath: tempDirectory.appendingPathComponent("Selected").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: tempDirectory.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: restoredFile.path))
    }
}

// MARK: - Duplicate Restoration Manager Tests

@MainActor
final class DuplicateRestorationManagerTests: XCTestCase {
    private var manager: DuplicateRestorationManager!
    private var tempDirectory: URL!

    override func setUp() async throws {
        manager = DuplicateRestorationManager.shared
        manager.clearAllData()
        tempDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: tempDirectory)
        manager.clearAllData()
        manager = nil
        tempDirectory = nil
    }

    private func write(_ name: String, contents: String) throws -> FileItem {
        let url = tempDirectory.appendingPathComponent(name)
        try contents.write(to: url, atomically: true, encoding: .utf8)
        return FileItem(path: url.path, name: url.deletingPathExtension().lastPathComponent, extension: url.pathExtension, size: Int64(contents.utf8.count))
    }

    func testMoveToTrashAndRestoreLifecycle() throws {
        let original = try write("original.txt", contents: "Original Content")
        let dup1 = try write("duplicate1.txt", contents: "Original Content")
        let dup2 = try write("duplicate2.txt", contents: "Original Content")

        let deleted = try manager.moveToTrash(files: [dup1, dup2])
        XCTAssertEqual(deleted.count, 2)
        XCTAssertEqual(manager.restoredItems.count, 2)
        XCTAssertEqual(deleted[0].originalPath, dup1.path)
        XCTAssertEqual(deleted[0].deletedPath, dup1.path)
        XCTAssertNotNil(deleted[0].trashPath)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dup1.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: dup2.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: tempDirectory.appendingPathComponent(".duplicates").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: original.path))

        // Restore succeeds even after the surviving original is removed.
        try FileManager.default.removeItem(atPath: original.path)
        try manager.restore(item: deleted[0])
        XCTAssertTrue(FileManager.default.fileExists(atPath: dup1.path))
        XCTAssertEqual(manager.restoredItems.count, 1)

        // Restore refuses to overwrite a newly recreated file at the deleted path.
        try "Occupied".write(to: URL(fileURLWithPath: dup2.path), atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try manager.restore(item: deleted[1])) { error in
            XCTAssertTrue(error is DuplicateRestorationManager.RestorationError)
        }
    }

    func testCleanupRejectsSameSizeReplacementWithPreservedTimestamp() async throws {
        let selectedURL = tempDirectory.appendingPathComponent("selected.txt")
        let replacementURL = tempDirectory.appendingPathComponent("replacement.txt")
        try Data("AAAA".utf8).write(to: selectedURL)
        let scannedItem = try await DirectoryScanner().scanFile(at: selectedURL)
        let scannedDate = try XCTUnwrap(scannedItem.modificationDate)
        XCTAssertNotNil(scannedItem.fileSystemIdentity)

        try Data("BBBB".utf8).write(to: replacementURL)
        try FileManager.default.removeItem(at: selectedURL)
        try FileManager.default.moveItem(at: replacementURL, to: selectedURL)
        try FileManager.default.setAttributes([.modificationDate: scannedDate], ofItemAtPath: selectedURL.path)

        do {
            _ = try await manager.moveToTrashAsync(files: [scannedItem])
            XCTFail("Cleanup should reject a replaced file")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("was replaced after the scan"))
        }
        XCTAssertEqual(try Data(contentsOf: selectedURL), Data("BBBB".utf8))
        XCTAssertTrue(manager.restoredItems.isEmpty)
    }

    func testPartialTrashFailurePreservesCompletedRestorationHistory() async throws {
        let moved = try write("moved.txt", contents: "Content")
        let missing = FileItem(path: tempDirectory.appendingPathComponent("missing.txt").path, name: "missing", extension: "txt", size: 0)

        XCTAssertThrowsError(try manager.moveToTrash(files: [moved, missing])) { error in
            guard let partial = error as? PartialTrashFailure else {
                return XCTFail("Expected PartialTrashFailure, got \(error)")
            }
            XCTAssertEqual(partial.movedItems.map(\.originalPath), [moved.path])
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: moved.path))
        XCTAssertEqual(manager.restoredItems.map(\.originalPath), [moved.path])

        // Async path also preserves already-moved items on partial batch failure.
        manager.clearAllData()
        let asyncMoved = try write("async-moved.txt", contents: "Content")
        do {
            _ = try await manager.moveToTrashAsync(files: [asyncMoved, asyncMoved, missing])
            XCTFail("Expected async partial trash failure")
        } catch let partial as PartialTrashFailure {
            XCTAssertEqual(partial.movedItems.map(\.originalPath), [asyncMoved.path])
            XCTAssertTrue(partial.underlyingError.localizedDescription.contains("missing.txt"))
        }
        XCTAssertEqual(manager.restoredItems.map(\.originalPath), [asyncMoved.path])
    }
}
