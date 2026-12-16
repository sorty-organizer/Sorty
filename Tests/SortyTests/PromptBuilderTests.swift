import XCTest
@testable import SortyLib
@testable import SortyCore
@testable import SortyAI

final class PromptBuilderTests: XCTestCase {
    private var tempDir: URL!

    override func setUp() {
        super.setUp()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PromptBuilderTests-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        if let tempDir { try? FileManager.default.removeItem(at: tempDir) }
        super.tearDown()
    }

    func testPromptSafeFilenameAndSystemPromptStructuralContracts() {
        XCTAssertEqual(PromptBuilder.promptSafeFilename("a<b>"), "a&lt;b&gt;")
        XCTAssertEqual(PromptBuilder.promptSafeFilename("a&lt;b&gt;"), "a&amp;lt;b&amp;gt;")

        let full = PromptBuilder.buildSystemPrompt(personaInfo: "", mode: .organizeAndRename, enableTagging: true)
        XCTAssertFalse(full.contains(">>"))
        XCTAssertFalse(full.contains("```"))
        XCTAssertFalse(full.contains("..."))
        XCTAssertTrue(full.contains("VALID_STORAGE_PATHS"))
        XCTAssertTrue(full.contains("learning_action"))

        let file = FileItem(path: "/tmp/report.pdf", name: "report", extension: "pdf")
        for level in [PromptBuilder.CompactionLevel.standard, .ultra, .summary, .micro] {
            let pair = PromptBuilder.promptPair(for: level, config: AIConfig(mode: .organize), files: [file])
            let combined = pair.system + "\n" + pair.user
            XCTAssertFalse(pair.system.contains(">>"), "\(level)")
            XCTAssertTrue(combined.contains("exclude_current_run_from_learning"), "\(level)")
        }

        // AIConfig temperature bounds.
        XCTAssertEqual(AIConfig().temperature, AIConfig.organizationTemperature, accuracy: 0.0001)
        XCTAssertEqual(AIConfig(temperature: 99).temperature, 2, accuracy: 0.0001)
        XCTAssertEqual(AIConfig(temperature: -1).temperature, 0, accuracy: 0.0001)
    }

    func testCompactionPreservesFileEvidenceFinderTagsNamingAndContext() {
        let file = FileItem(
            path: "/tmp/Clients/Acme/scan.pdf",
            relativePath: "Clients/Acme/scan.pdf",
            name: "scan",
            extension: "pdf",
            size: 4_096,
            modificationDate: Date(timeIntervalSince1970: 1_715_558_400),
            contentMetadata: ContentMetadata(textPreview: "Vendor invoice text.", documentTitle: "May 2026 Invoice"),
            finderTags: ["Taxes", "Needs Review"],
            finderLabelNumber: FinderTagColor.red.rawValue
        )
        var config = AIConfig(mode: .renameOnly)
        config.namingStyle = .datePrefix
        config.customNamingInstructions = "Put vendor first."
        config.renameRules = [RenameRule(pattern: "^IMG_", replacement: "Photo-")]

        let preserved = PromptBuilder.preservedContext(
            customInstructions: PromptBuilder.wrapDirectUserInstructions("Max 4 folders.") + "\n<learnings_context>\nrule_id: invoice-date\n</learnings_context>",
            personaPrompt: "Client-first names."
        )
        XCTAssertTrue(preserved.contains("<active_persona>"))
        XCTAssertTrue(preserved.contains("<user_instructions>"))
        XCTAssertTrue(preserved.contains("rule_id: invoice-date"))

        for level in [PromptBuilder.CompactionLevel.standard, .ultra, .summary, .micro] {
            let pair = PromptBuilder.promptPair(for: level, config: config, files: [file])
            let combined = pair.system + "\n" + pair.user
            for needle in [
                "name:scan.pdf", "path:Clients/Acme/scan.pdf", "bytes:4096",
                "title:May 2026 Invoice", "hint:Vendor invoice text.",
                "finder_tags:Taxes,Needs Review", "finder_color:Red",
                "Put vendor first.", "^IMG_ -> Photo-",
            ] {
                XCTAssertTrue(combined.contains(needle), "Missing \(needle) in \(level)")
            }
        }
    }

    func testRenameModeAndOrganizeOnlyPromptContracts() {
        let metadata = ContentMetadata(textPreview: "Acme service agreement", documentTitle: "Signed Agreement", pageCount: 8)
        let file = FileItem(path: "/tmp/Scan_0042.pdf", name: "Scan_0042", extension: "pdf", size: 1024, contentMetadata: metadata)

        let renameOnly = PromptBuilder.buildOrganizationPrompt(
            files: [file],
            mode: .renameOnly,
            namingStyle: .custom,
            renameNamingOptions: RenameNamingOptions(separator: .spaces, caseStyle: .title, maxFilenameLength: 70, outputLanguage: "German", datePolicy: .alwaysWhenReliable),
            customNamingInstructions: "Client before type.",
            enableSmartRename: true,
            includeContentMetadata: true,
            storageLocationsContext: "VALID_STORAGE_PATHS: /Archive",
            existingFoldersContext: "Existing folders: Receipts"
        )
        XCTAssertTrue(renameOnly.contains("'.'"))
        XCTAssertFalse(renameOnly.contains("VALID_STORAGE_PATHS"))
        XCTAssertFalse(renameOnly.contains("Existing folders"))
        XCTAssertTrue(renameOnly.contains("Output language: German"))
        XCTAssertTrue(renameOnly.contains("70"))
        XCTAssertTrue(renameOnly.contains("Client before type."))
        XCTAssertTrue(renameOnly.contains("Signed Agreement"))

        let compactRename = PromptBuilder.buildCompactPrompt(files: [file], mode: .organizeAndRename)
        XCTAssertTrue(compactRename.contains("\"rename_suggestions\""))

        let organizeOnly = PromptBuilder.buildOrganizationPrompt(files: [file], mode: .organize, customInstructions: "Rename every file.")
        XCTAssertTrue(organizeOnly.contains("organize-only"))
        XCTAssertFalse(organizeOnly.contains("Prefer renaming files in this workflow"))
    }

    func testMetadataOrderingFastModeBudgetAndDegradation() throws {
        let ts = Date(timeIntervalSince1970: 1_700_000_000)
        let richFile = FileItem(
            path: "/Users/example/Work/Reports/Q4.pdf",
            relativePath: "Reports/Q4.pdf",
            name: "Q4",
            extension: "pdf",
            size: 4_096,
            creationDate: ts,
            modificationDate: ts,
            lastAccessDate: ts,
            contentMetadata: ContentMetadata(textPreview: "Confidential revenue", documentTitle: "Q4 Results", exifData: ["lens": "35mm"], author: "A. Example", ocrConfidence: 0.97, mediaInfo: ["codec": "example"]),
            sha256Hash: "abc123",
            imageWidth: 1_920,
            imageHeight: 1_080,
            cloudStatus: .synced,
            finderComment: "Ready to file",
            finderTags: ["Work"]
        )

        // Full mode redacts absolute host path, includes metadata, and puts tags/title before dates.
        let full = PromptBuilder.buildOrganizationPrompt(files: [richFile], includeContentMetadata: true)
        XCTAssertFalse(full.contains("/Users/example"))
        for expected in ["Reports/Q4.pdf", "4096 bytes", "1920x1080", "SHA-256: abc123", "Author: A. Example", "lens=35mm", "codec=example", "Confidential revenue"] {
            XCTAssertTrue(full.contains(expected), expected)
        }
        let tagsIdx = try XCTUnwrap(full.range(of: "[finder_tags]")?.lowerBound)
        let titleIdx = try XCTUnwrap(full.range(of: "Title: Q4 Results")?.lowerBound)
        let createdIdx = try XCTUnwrap(full.range(of: "created:")?.lowerBound)
        XCTAssertLessThan(tagsIdx, createdIdx)
        XCTAssertLessThan(titleIdx, createdIdx)

        // Fast mode keeps file metadata but omits content preview.
        let fast = PromptBuilder.buildOrganizationPrompt(files: [richFile], includeContentMetadata: false)
        XCTAssertTrue(fast.contains("[finder_tags]") && fast.contains("Ready to file"))
        XCTAssertFalse(fast.contains("Confidential revenue"))

        // Compact prompt also puts tags/title before modified date and hides absolute host path.
        let compact = PromptBuilder.buildCompactPrompt(files: [richFile])
        XCTAssertFalse(compact.contains("/Users/example"))
        XCTAssertLessThan(try XCTUnwrap(compact.range(of: "finder_tags:")?.lowerBound), try XCTUnwrap(compact.range(of: "modified:")?.lowerBound))
        XCTAssertLessThan(try XCTUnwrap(compact.range(of: "title:Q4 Results")?.lowerBound), try XCTUnwrap(compact.range(of: "modified:")?.lowerBound))

        // Adaptive cap and budget degradation preserve essential evidence + tail JSON contract.
        XCTAssertEqual(PromptBuilder.maxFullMetadataFiles(for: 100), 100)
        XCTAssertEqual(PromptBuilder.maxFullMetadataFiles(for: 199), 160)
        XCTAssertEqual(PromptBuilder.maxFullMetadataFiles(for: 200), 80)

        let many = (0..<250).map { i in
            FileItem(
                path: "/tmp/deg/file-\(String(format: "%03d", i)).txt",
                name: "file-\(String(format: "%03d", i))",
                extension: "txt",
                size: 128,
                contentMetadata: ContentMetadata(textPreview: "cue \(i)", documentTitle: "Deg Title \(i)"),
                finderTags: ["DegTag\(i)"]
            )
        }
        let degraded = PromptBuilder.buildOrganizationPrompt(files: many)
        XCTAssertTrue(degraded.contains("essential evidence") && degraded.contains("DegTag249") && degraded.contains("Deg Title 249"))

        let oversized = "Organize these files.\nFiles to process (500 total):\n\n"
            + String(repeating: "long-file-name.pdf [file, 100 bytes]\n", count: 500)
            + "\n## FILE METADATA\nReturn folder_assignments with file_ids.\nProvide the organization structure in JSON format."
        let budgeted = PromptBuilder.enforceMainPromptBudget(oversized, budget: 500)
        XCTAssertTrue(budgeted.contains("Return folder_assignments with file_ids"))
        XCTAssertTrue(budgeted.contains("remaining files omitted"))
    }

    func testExistingFoldersReferenceDirectoryAndManifestContexts() async throws {
        // Existing folders reaches depth 30 and never follows symlinks outside.
        let deepComponents = (1...30).map { "Level-\($0)" }
        let deepFolder = deepComponents.reduce(tempDir!) { $0.appendingPathComponent($1, isDirectory: true) }
        try FileManager.default.createDirectory(at: deepFolder, withIntermediateDirectories: true)
        let outside = FileManager.default.temporaryDirectory.appendingPathComponent("PBOutside-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: outside.appendingPathComponent("Outside", isDirectory: true), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: outside) }
        try FileManager.default.createSymbolicLink(at: tempDir.appendingPathComponent("Linked", isDirectory: true), withDestinationURL: outside)

        let existing = try XCTUnwrap(PromptBuilder.buildExistingFoldersContext(at: tempDir))
        XCTAssertTrue(existing.contains("- " + deepComponents.joined(separator: "/")))
        XCTAssertFalse(existing.contains("Linked/Outside"))

        // Reference directory context: empty, multi-dir, truncation, depth cap.
        XCTAssertTrue(PromptBuilder.buildReferenceDirectoryContext(paths: []).isEmpty)
        XCTAssertTrue(PromptBuilder.buildReferenceDirectoryContext(paths: ["/nonexistent/\(UUID().uuidString)"]).isEmpty)
        let refRoot = tempDir.appendingPathComponent("RefRoot", isDirectory: true)
        for i in 0..<8 {
            try FileManager.default.createDirectory(at: refRoot.appendingPathComponent("Folder\(i)/L2/L3", isDirectory: true), withIntermediateDirectories: true)
        }
        let refContext = PromptBuilder.buildReferenceDirectoryContext(paths: ["/nonexistent", refRoot.path], maxDepth: 2, maxEntriesPerDirectory: 5)
        XCTAssertTrue(refContext.contains("REFERENCE MODEL DIRECTORIES"))
        XCTAssertTrue(refContext.contains("truncated"))
        XCTAssertFalse(refContext.contains("L3"))

        // Directory manifest: empty nil, relative paths, Finder tags, truncation, off-main parity, cancellation.
        XCTAssertNil(PromptBuilder.buildDirectoryManifestContext(baseDirectoryURL: tempDir, files: []))
        var taggedFolder = tempDir.appendingPathComponent("Incoming", isDirectory: true)
        try FileManager.default.createDirectory(at: taggedFolder, withIntermediateDirectories: true)
        var values = URLResourceValues(); values.labelNumber = FinderTagColor.red.rawValue
        try taggedFolder.setResourceValues(values)

        let files = (1...5).map { i in
            FileItem(
                path: tempDir.appendingPathComponent("Incoming/item\(i).pdf").path,
                name: "item\(i)",
                extension: "pdf",
                size: 10,
                finderTags: ["Accounts"],
                finderLabelNumber: FinderTagColor.green.rawValue
            )
        }
        let manifest = try XCTUnwrap(PromptBuilder.buildDirectoryManifestContext(baseDirectoryURL: tempDir, files: files, maxEntries: 3))
        XCTAssertTrue(manifest.contains("Incoming/item1.pdf") && manifest.contains("finder_color Green") && manifest.contains("... and 2 more files in scope"))
        let offMain = try await PromptBuilder.buildDirectoryManifestContextOffMain(baseDirectoryURL: tempDir, files: [files[0]])
        XCTAssertEqual(offMain, PromptBuilder.buildDirectoryManifestContext(baseDirectoryURL: tempDir, files: [files[0]]))

        let taggedCtx = try XCTUnwrap(PromptBuilder.buildFinderTaggedFolderContext(baseDirectoryURL: tempDir, files: [files[0]]))
        XCTAssertTrue(taggedCtx.contains("- Incoming |") && taggedCtx.contains("finder_color Red"))

        let dir = tempDir!
        let cancelled = Task {
            while !Task.isCancelled { await Task.yield() }
            return try await PromptBuilder.buildDirectoryManifestContextOffMain(baseDirectoryURL: dir, files: [files[0]])
        }
        cancelled.cancel()
        do {
            _ = try await cancelled.value
            XCTFail("Expected CancellationError")
        } catch is CancellationError {
        }
    }

    func testImproveInstructionsToolParsing() {
        XCTAssertEqual(
            ImproveInstructionsTool.parse(#"{"action":"replace","replacement":"Group invoices by client."}"#),
            .replacement("Group invoices by client.")
        )
        XCTAssertEqual(
            ImproveInstructionsTool.parse("```json\n{\"action\":\"replace\",\"replacement\":\"Keep project files together.\"}\n```"),
            .replacement("Keep project files together.")
        )
        XCTAssertEqual(
            ImproveInstructionsTool.parse(#"{"action":"request_user_input","message":"Add instructions."}"#),
            .needsUserInput("Add instructions.")
        )
        let refusal = "I can't assist with improving those instructions."
        XCTAssertEqual(ImproveInstructionsTool.parse(refusal), .needsUserInput(refusal))
        let plain = "Group screenshots by project."
        XCTAssertEqual(ImproveInstructionsTool.parse(plain), .replacement(plain))
    }
}
