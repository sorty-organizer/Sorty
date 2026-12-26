import XCTest
@testable import SortyCore
@testable import SortyLib
@testable import SortyOrganizer

final class FolderSuggestionTests: XCTestCase {
    func testNestedLookupsRenameMutationExtensionPreservationAndConfidenceClamping() {
        let rootFile = FileItem(path: "/test/file1.txt", name: "file1", extension: "txt", size: 100)
        let nestedFile = FileItem(path: "/test/nested/photo.jpg", name: "photo", extension: "jpg", size: 100)
        let otherFile = FileItem(path: "/test/other.txt", name: "other", extension: "txt", size: 100)

        let nestedRename = FileRenameMapping(originalFile: nestedFile, suggestedName: "renamed.png")
        XCTAssertEqual(nestedRename.suggestedName, "renamed.jpg")

        let subfolder = FolderSuggestion(
            folderName: "Nested",
            files: [nestedFile],
            fileRenameMappings: [nestedRename],
            fileTagMappings: [FileTagMapping(originalFile: nestedFile, tags: ["Nested"])]
        )
        var parent = FolderSuggestion(
            folderName: "Parent",
            files: [rootFile],
            subfolders: [subfolder],
            fileRenameMappings: [FileRenameMapping(originalFile: rootFile)]
        )

        XCTAssertEqual(parent.tags(for: nestedFile), ["Nested"])
        XCTAssertTrue(parent.tags(for: otherFile).isEmpty)
        XCTAssertEqual(parent.renameMapping(for: nestedFile)?.suggestedName, "renamed.jpg")
        XCTAssertEqual(parent.renameCount, 1)

        parent.updateRename(for: rootFile, newName: "renamed1.txt", reason: "Updated")
        XCTAssertEqual(parent.renameCount, 2)
        XCTAssertEqual(parent.renameMapping(for: rootFile)?.renameReason, "Updated")

        let low = FileRenameMapping(originalFile: rootFile, suggestedName: "uncertain.txt", renameConfidence: 0.1)
        XCTAssertTrue(low.isLowConfidence)
        XCTAssertTrue(low.isAutoSkippedForLowConfidence)
        XCTAssertEqual(low.finalFilename, rootFile.displayName)

        let high = FileRenameMapping(originalFile: rootFile, suggestedName: "certain.txt", renameConfidence: 1.4)
        XCTAssertEqual(high.renameConfidence, 1.0)
        XCTAssertFalse(high.isLowConfidence)
        XCTAssertTrue(high.shouldApplyRename)
    }

    func testOrganizeModeEnforcerStripsAIRenamesWhilePreservingUserEdits() {
        let aiFile = FileItem(path: "/test/a.txt", name: "a", extension: "txt", suggestedFilename: "legacy.txt")
        let userFile = FileItem(path: "/test/b.txt", name: "b", extension: "txt")
        let looseFile = FileItem(path: "/test/c.txt", name: "c", extension: "txt")

        var nested = FolderSuggestion(folderName: "Nested", files: [aiFile, userFile])
        nested.updateRename(for: aiFile, newName: "ai.txt")
        nested.updateRename(for: userFile, newName: "mine.txt", isUserEdited: true)

        var plan = OrganizationPlan(
            suggestions: [FolderSuggestion(folderName: "Documents", subfolders: [nested])],
            unorganizedFiles: [looseFile]
        )
        plan.unorganizedRenameMappings.upsertRename(for: looseFile, newName: "loose.txt", isUserEdited: true)

        let enforced = OrganizationModePlanEnforcer.enforce(plan, mode: .organize, baseURL: URL(fileURLWithPath: "/test"))
        let enforcedNested = enforced.suggestions[0].subfolders[0]
        XCTAssertNil(enforcedNested.files[0].suggestedFilename)
        XCTAssertEqual(enforcedNested.fileRenameMappings.compactMap(\.suggestedName), ["mine.txt"])
        XCTAssertEqual(enforced.totalRenameCount, 2)
    }

    func testRenameOnlyEnforcerKeepsSourceFoldersAndRejectsOutsideRoot() {
        let rootFile = FileItem(path: "/test/root.pdf", name: "root", extension: "pdf")
        let nestedFile = FileItem(path: "/test/Receipts/scan.pdf", name: "scan", extension: "pdf")
        let outsideFile = FileItem(path: "/private/outside.txt", name: "outside", extension: "txt")

        let plan = OrganizationPlan(suggestions: [
            FolderSuggestion(
                folderName: "AI Invented Destination",
                files: [rootFile, nestedFile, outsideFile],
                fileRenameMappings: [
                    FileRenameMapping(originalFile: rootFile, suggestedName: "report.pdf"),
                    FileRenameMapping(originalFile: nestedFile, suggestedName: "receipt.pdf"),
                    FileRenameMapping(originalFile: outsideFile, suggestedName: "renamed.txt")
                ]
            )
        ])

        let enforced = OrganizationModePlanEnforcer.enforce(plan, mode: .renameOnly, baseURL: URL(fileURLWithPath: "/test"))
        XCTAssertEqual(Set(enforced.suggestions.map(\.folderName)), Set(["", "Receipts"]))
        XCTAssertEqual(enforced.suggestions.first(where: { $0.folderName.isEmpty })?.files, [rootFile])
        XCTAssertEqual(enforced.suggestions.first(where: { $0.folderName == "Receipts" })?.files, [nestedFile])
        XCTAssertEqual(enforced.suggestions.reduce(0) { $0 + $1.renameCount }, 2)
        XCTAssertEqual(enforced.unorganizedFiles, [outsideFile])
    }

    func testValidationAllowsDeepRenameOnlyAndManyTopLevelFolders() throws {
        let rootURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let nestedURL = rootURL.appendingPathComponent("A/B/C/D", isDirectory: true)
        try FileManager.default.createDirectory(at: nestedURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: rootURL) }

        let deepFileURL = nestedURL.appendingPathComponent("scan.pdf")
        try Data("test".utf8).write(to: deepFileURL)
        let deepFile = FileItem(path: deepFileURL.path, name: "scan", extension: "pdf")
        let renamePlan = OrganizationModePlanEnforcer.enforce(
            OrganizationPlan(suggestions: [
                FolderSuggestion(
                    folderName: "Made Up",
                    files: [deepFile],
                    fileRenameMappings: [FileRenameMapping(originalFile: deepFile, suggestedName: "receipt.pdf")]
                )
            ]),
            mode: .renameOnly,
            baseURL: rootURL
        )
        XCTAssertNoThrow(try FileOrganizationValidator.validate(renamePlan, at: rootURL, mode: .renameOnly))

        let conflicting = OrganizationPlan(suggestions: [
            FolderSuggestion(folderName: "Receipts", files: [deepFile]),
            FolderSuggestion(folderName: "Reports", files: [deepFile])
        ])
        XCTAssertThrowsError(try FileOrganizationValidator.validate(conflicting, at: rootURL)) { error in
            guard case ValidationError.pathConflict = error else { return XCTFail("Unexpected error: \(error)") }
        }

        let manySuggestions = try (1...24).map { index in
            let url = rootURL.appendingPathComponent("source-\(index).txt")
            try Data("test".utf8).write(to: url)
            return FolderSuggestion(
                folderName: "Category \(index)",
                files: [FileItem(path: url.path, name: "source-\(index)", extension: "txt")]
            )
        }
        XCTAssertNoThrow(try FileOrganizationValidator.validate(OrganizationPlan(suggestions: manySuggestions), at: rootURL))
    }

    func testDestinationHierarchyNormalizationMergesFlattenedNestedAndSplitBatches() throws {
        let flattenedFile = FileItem(path: "/test/flattened.png", name: "flattened", extension: "png")
        let nestedFile = FileItem(path: "/test/nested.png", name: "nested", extension: "png")
        let plan = OrganizationPlan(suggestions: [
            FolderSuggestion(folderName: "CodexBar Project Files/Images And Icons", files: [flattenedFile]),
            FolderSuggestion(
                folderName: "CodexBar Project Files",
                subfolders: [FolderSuggestion(folderName: "Images And Icons", files: [nestedFile])]
            )
        ])

        let normalized = FolderOrganizer.normalizingDestinationHierarchy(in: plan)
        let parent = try XCTUnwrap(normalized.suggestions.first)
        let child = try XCTUnwrap(parent.subfolders.first)
        XCTAssertEqual(normalized.suggestions.count, 1)
        XCTAssertEqual(parent.folderName, "CodexBar Project Files")
        XCTAssertEqual(child.folderName, "Images And Icons")
        XCTAssertEqual(Set(child.files.map(\.id)), Set([flattenedFile.id, nestedFile.id]))

        let extra = FileItem(path: "/test/extra.txt", name: "extra", extension: "txt")
        let mergedSplit = FolderOrganizer.normalizingDestinationHierarchy(in: OrganizationPlan(suggestions: [
            FolderSuggestion(folderName: "Docs", files: [flattenedFile]),
            FolderSuggestion(folderName: "docs ", files: [extra]),
            FolderSuggestion(folderName: "Photos", files: [nestedFile])
        ]))
        let mergedWhole = FolderOrganizer.normalizingDestinationHierarchy(in: OrganizationPlan(suggestions: [
            FolderSuggestion(folderName: "Photos", files: [nestedFile]),
            FolderSuggestion(folderName: "Docs", files: [extra, flattenedFile])
        ]))
        XCTAssertEqual(Set(mergedSplit.suggestions.map(\.folderName)), ["Docs", "Photos"])
        XCTAssertEqual(
            Dictionary(uniqueKeysWithValues: mergedSplit.suggestions.map { ($0.folderName, Set($0.files.map(\.id))) }),
            Dictionary(uniqueKeysWithValues: mergedWhole.suggestions.map { ($0.folderName, Set($0.files.map(\.id))) })
        )
    }
}
