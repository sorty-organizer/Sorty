import XCTest
@testable import SortyLib
@testable import SortyCore
@testable import SortyAI
@testable import SortyModels

final class ResponseParserTests: XCTestCase {
    private func file(_ displayName: String, relativePath: String? = nil, dir: String = "/path") -> FileItem {
        let url = URL(fileURLWithPath: dir).appendingPathComponent(displayName)
        return FileItem(
            path: relativePath.map { "/base/\($0)" } ?? url.path,
            relativePath: relativePath,
            name: url.deletingPathExtension().lastPathComponent,
            extension: url.pathExtension,
            size: 100
        )
    }

    func testValidJSONPartialWarningsAndRecoveryFormats() throws {
        let files = [file("vacation.jpg"), file("profile.png"), file("notes.txt")]
        let validJSON = """
        {
          "session_name": "Vacation Photos",
          "folders": [
            {
              "name": "Images",
              "description": "Photo files",
              "reasoning": "Detected image extensions",
              "semantic_tags": ["travel", "2026"],
              "confidence": 0.95,
              "files": ["vacation.jpg", "profile.png"]
            }
          ],
          "notes": "Organized by file type"
        }
        """
        let plan = try ResponseParser.parseResponse(validJSON, originalFiles: files)
        XCTAssertEqual(plan.sessionName, "Vacation Photos")
        XCTAssertEqual(plan.suggestions.first?.folderName, "Images")
        XCTAssertEqual(plan.suggestions.first?.semanticTags, ["travel", "2026"])
        XCTAssertEqual(plan.suggestions.first?.confidenceScore, 0.95)
        XCTAssertTrue(plan.isPartial && plan.needsReview)
        XCTAssertEqual(plan.unorganizedFiles.map(\.name), ["notes"])
        XCTAssertTrue(plan.parseWarnings[0].contains("1 of 3 file(s) were unmapped"))

        let report = file("report.pdf")
        let recoverableInputs = [
            "```json\n{\"folders\":[{\"name\":\"Docs\",\"files\":[\"report.pdf\"]}]}\n```",
            "Thinking about {project buckets}.\n{\"folders\":[{\"name\":\"Docs\",\"files\":[\"report.pdf\"]}]}",
            "{\"folders\":[{\"name\":\"Docs\",\"files\":[\"report.pdf\",],},],\"unorganized\":[],}",
            #">> general: Ready. {"folders":[{"name":"Docs","files":["report.pdf"]}],"notes":"ok"}"#,
        ]
        for input in recoverableInputs {
            let recovered = try ResponseParser.parseResponse(input, originalFiles: [report])
            XCTAssertEqual(recovered.suggestions.first?.folderName, "Docs")
            XCTAssertEqual(recovered.suggestions.first?.files, [report])
        }

        // Malformed folder entry does not discard valid sibling folder.
        let broken = file("broken.txt")
        let mixedJSON = """
        {"folders":[{"description":"missing name","files":["broken.txt"]},{"name":"Docs","files":["report.pdf"]}]}
        """
        let mixed = try ResponseParser.parseResponse(mixedJSON, originalFiles: [broken, report])
        XCTAssertEqual(mixed.suggestions.map(\.folderName), ["Docs"])
        XCTAssertEqual(mixed.unorganizedFiles, [broken])
    }

    func testFolderMetadataFileTagsAndUnorganizedFormats() throws {
        let invoice = file("invoice.pdf")
        let nestedA = file("a.txt")
        let json = """
        {
          "folders": [
            {
              "name": "Work",
              "tags": ["Urgent", "Internal"],
              "comment": "Move to NAS",
              "files": [{"filename": "invoice.pdf", "tags": ["Finance", "2024"]}],
              "subfolders": [
                {"name": "ProjectA", "tags": ["LocalA"], "comment": "Specific", "files": ["a.txt"]}
              ]
            },
            {"name": "EmptyMeta", "tags": [], "comment": "", "files": []}
          ]
        }
        """
        let plan = try ResponseParser.parseResponse(json, originalFiles: [invoice, nestedA])
        XCTAssertEqual(plan.suggestions[0].tags, ["Urgent", "Internal"])
        XCTAssertEqual(plan.suggestions[0].comment, "Move to NAS")
        XCTAssertEqual(Set(plan.suggestions[0].tags(for: invoice)), ["Finance", "2024"])
        XCTAssertEqual(plan.suggestions[0].subfolders[0].tags, ["LocalA"])
        XCTAssertEqual(plan.suggestions[0].subfolders[0].comment, "Specific")
        XCTAssertTrue(plan.suggestions[1].tags.isEmpty)

        // Both object and string entries in `unorganized` parse cleanly.
        let unknown = file("unknown.xyz")
        for unorganizedJSON in [
            #"{"folders":[],"unorganized":[{"filename":"unknown.xyz","reason":"Unknown"}]}"#,
            #"{"folders":[],"unorganized":["unknown.xyz"]}"#,
        ] {
            let unorgPlan = try ResponseParser.parseResponse(unorganizedJSON, originalFiles: [unknown])
            XCTAssertEqual(unorgPlan.unorganizedDetails.first?.filename, "unknown.xyz")
            XCTAssertEqual(unorgPlan.unorganizedFiles.count, 1)
        }
    }

    func testRenameModesConfidencePolicyAndEvidenceDowngrade() throws {
        let scan = file("scan.pdf")

        // organizeAndRename keeps rename + tags; organize strips rename fields.
        let renameJSON = """
        {
          "folders": [{
            "name": "Finances",
            "file_ids": [0],
            "files": [{
              "filename": "scan.pdf",
              "suggested_name": "Receipt_Amazon_2024-01.pdf",
              "rename_reason": "PDF title identifies January 2024 Amazon receipt",
              "rename_confidence": 0.92,
              "tags": ["Receipt", "Amazon"]
            }]
          }]
        }
        """
        let orgAndRename = try ResponseParser.parseResponse(renameJSON, originalFiles: [scan], mode: .organizeAndRename)
        XCTAssertEqual(orgAndRename.suggestions[0].renameMapping(for: scan)?.suggestedName, "Receipt_Amazon_2024-01.pdf")
        XCTAssertEqual(Set(orgAndRename.suggestions[0].tags(for: scan)), ["Receipt", "Amazon"])

        let orgOnly = try ResponseParser.parseResponse(renameJSON, originalFiles: [scan], mode: .organize)
        XCTAssertEqual(orgOnly.suggestions[0].renameCount, 0)

        // renameOnly preserves reason on unchanged file.
        let unchangedJSON = """
        {"folders":[{"name":".","files":[{"filename":"scan.pdf","rename_reason":"Already clear.","rename_confidence":0.91}]}]}
        """
        let unchanged = try XCTUnwrap(try ResponseParser.parseResponse(unchangedJSON, originalFiles: [scan], mode: .renameOnly).suggestions[0].fileRenameMappings.first)
        XCTAssertFalse(unchanged.hasRename)
        XCTAssertEqual(unchanged.renameReason, "Already clear.")

        // Low-confidence rename is auto-skipped; vague-evidence rename is downgraded to low confidence.
        for badJSON in [
            #"{"folders":[{"name":"Docs","files":[{"filename":"scan.pdf","suggested_name":"Invoice.pdf","rename_reason":"Has date","rename_confidence":0.2}]}]}"#,
            #"{"folders":[{"name":".","files":[{"filename":"scan.pdf","suggested_name":"Acme Invoice.pdf","rename_reason":"More descriptive","rename_confidence":0.96}]}]}"#,
        ] {
            let mapping = try XCTUnwrap(try ResponseParser.parseResponse(badJSON, originalFiles: [scan], mode: .organizeAndRename).suggestions[0].fileRenameMappings.first)
            XCTAssertEqual(mapping.confidenceBand, .low)
            XCTAssertFalse(mapping.shouldApplyRename)
            XCTAssertEqual(mapping.finalFilename, "scan.pdf")
        }
    }

    func testCompactFileIDsRenameSuggestionsLargeInventoryAndDualSchema() throws {
        let files = [file("notes.txt"), file("image.png"), file("report.pdf")]
        let compactJSON = """
        {
          "folder_assignments": [{
            "name": "Documents",
            "file_ids": [1, 3],
            "files": ["image.png"],
            "rename_suggestions": [{
              "file_id": 3,
              "suggested_name": "Acme Service Agreement.pdf",
              "rename_reason": "Document title and client name appear in the scanned text",
              "rename_confidence": 0.94
            }]
          }]
        }
        """
        let plan = try ResponseParser.parseResponse(compactJSON, originalFiles: files, mode: .organizeAndRename)
        XCTAssertEqual(plan.suggestions[0].files.count, 3)
        XCTAssertEqual(plan.suggestions[0].renameMapping(for: files[2])?.suggestedName, "Acme Service Agreement.pdf")

        // Dual schema prefers the section that actually maps files.
        let dualJSON = """
        {"folder_assignments":[{"name":"2025","files":["notes.txt"]}],"folders":[{"name":"Empty","files":[]}]}
        """
        let dual = try ResponseParser.parseResponse(dualJSON, originalFiles: [files[0]])
        XCTAssertEqual(dual.suggestions.map(\.folderName), ["2025"])

        // Large 25k inventory resolves 1-based file_ids accurately.
        let large = (1...25_000).map { FileItem(path: "/large/file-\($0).txt", name: "file-\($0)", extension: "txt", size: Int64($0)) }
        let largePlan = try ResponseParser.parseResponse(
            #"{"folder_assignments":[{"name":"Selected","file_ids":[1,12500,25000]}]}"#,
            originalFiles: large
        )
        XCTAssertEqual(largePlan.suggestions.first?.files.map(\.displayName), ["file-1.txt", "file-12500.txt", "file-25000.txt"])
        XCTAssertEqual(largePlan.unorganizedFiles.count, 24_997)
    }

    func testMatchingSafetyRejectsHallucinationsAmbiguityAndDeduplicates() throws {
        let report = file("report.pdf")
        let notes = file("notes.txt")
        let secondPDF = file("second.pdf")

        // Bare extension token, missing files, invalid IDs, empty/malformed JSON, and empty folders all throw.
        for invalid in [
            ("", []),
            ("{ this is not: valid json }", []),
            (#"{"folders":[{"name":"Docs","files":["pdf"]}]}"#, [report, secondPDF]),
            (#"{"folders":[{"name":"Docs","files":["pdf"]}]}"#, [report]),
            (#"{"folders":[{"name":"Docs","files":["missing-file.pdf"]}]}"#, [report, notes]),
            (#"{"folder_assignments":[{"name":"Invalid","file_ids":[99]}]}"#, [report, notes]),
            (#"{"folders":[],"notes":"empty"}"#, []),
        ] {
            XCTAssertThrowsError(try ResponseParser.parseResponse(invalid.0, originalFiles: invalid.1))
        }

        // Unicode folder and file names parse cleanly.
        let unicodeFile = file("文件.txt")
        let unicodePlan = try ResponseParser.parseResponse(#"{"folders":[{"name":"文件夹","files":["文件.txt"],"reasoning":"日本語"}]}"#, originalFiles: [unicodeFile])
        XCTAssertEqual(unicodePlan.suggestions.first?.folderName, "文件夹")

        // Hallucinated near-miss & unrelated filenames never silently bind siblings.
        let finalReport = file("report_final.pdf")
        let nearMiss = try ResponseParser.parseResponse(
            #"{"folders":[{"name":"Docs","files":["report.pdf","notes.txt"]}]}"#,
            originalFiles: [finalReport, notes]
        )
        XCTAssertEqual(nearMiss.suggestions[0].files, [notes])
        XCTAssertEqual(nearMiss.unorganizedFiles, [finalReport])
        XCTAssertTrue(nearMiss.parseWarnings.contains { $0.contains("report.pdf") })

        // Duplicate cross-folder claim deduplicates and warns.
        let dupPlan = try ResponseParser.parseResponse(
            #"{"f":[{"n":"Reports","files":["report.pdf"]},{"n":"Backup","files":["report.pdf"]}]}"#,
            originalFiles: [report]
        )
        XCTAssertEqual(dupPlan.totalFiles, 1)
        XCTAssertEqual(dupPlan.suggestions[1].files.count, 0)
        XCTAssertTrue(dupPlan.parseWarnings.contains { $0.contains("duplicate") })

        // Exact, case-folded, backslash-path, stem-dedup, and relative-path bindings still work.
        let nested = file("report.pdf", relativePath: "docs/report.pdf")
        for (input, orig) in [
            (#"{"folders":[{"name":"Docs","files":["REPORT.PDF"]}]}"#, [report]),
            (#"{"folders":[{"name":"Docs","files":["Archive\\report.pdf"]}]}"#, [report]),
            (#"{"folders":[{"name":"Docs","files":["docs/report.pdf"]}]}"#, [nested]),
            (#"{"folders":[{"name":"Docs","files":["report","report"]}]}"#, [report]),
        ] {
            let parsed = try ResponseParser.parseResponse(input, originalFiles: orig)
            XCTAssertEqual(parsed.suggestions[0].files, orig, input)
        }
    }

    func testPartialExtractionAndLearningToolCall() throws {
        let files = [file("bridge.jpg"), file("audio.m4a"), file("fountain.jpg")]
        let partialIDs = ResponseParser.extractPartialResults(
            ">> general: Ready.\n{\"folder_assignments\":[{\"name\":\"Media\",\"file_ids\":[1, 3",
            originalFiles: files
        )
        XCTAssertEqual(partialIDs?.suggestions.first?.folderName, "Media")
        XCTAssertEqual(partialIDs?.suggestions.first?.files.count, 2)

        let report = file("report.pdf")
        let partialRename = ResponseParser.extractPartialResults(
            #"{"folder_assignments":[{"name":"Docs","rename_suggestions":[{"file_id":1,"suggested_name":"summary.pdf"},"#,
            originalFiles: [report],
            mode: .organizeAndRename
        )
        XCTAssertEqual(partialRename?.suggestions.first?.files, [report])

        let invoice = file("invoice.pdf")
        let partialTags = ResponseParser.extractPartialResults(
            #"{"folders":[{"name":"Tagged","files":[{"filename":"invoice.pdf","tags":["Finance","2026"]},{"filename":"report.pdf","tags":["Work"]}]}]"#,
            originalFiles: [invoice, report]
        )
        XCTAssertEqual(partialTags?.suggestions.first?.tags(for: invoice), ["Finance", "2026"])
        XCTAssertEqual(partialTags?.suggestions.first?.tags(for: report), ["Work"])

        // Learning action exclude vs null.
        let excluded = try ResponseParser.parseResponse(
            #"{"folder_assignments":[{"name":"Reports","file_ids":[1]}],"learning_action":{"name":"exclude_current_run_from_learning","reason":"asked","source":"direct_instructions"}}"#,
            originalFiles: [report]
        )
        XCTAssertTrue(excluded.learningToolCall?.excludesCurrentRun == true)
        XCTAssertEqual(excluded.learningToolCall?.source, "direct_instructions")

        let allowed = try ResponseParser.parseResponse(
            #"{"folder_assignments":[{"name":"Reports","file_ids":[1]}],"learning_action":null}"#,
            originalFiles: [report]
        )
        XCTAssertNil(allowed.learningToolCall)
    }
}
