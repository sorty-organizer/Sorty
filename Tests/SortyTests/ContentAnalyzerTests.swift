import XCTest
@testable import SortyLib
@testable import SortyCore
@testable import SortyFS
@testable import SortyAI

final class ContentAnalyzerTests: XCTestCase {
    private var tempDirectory: URL!

    override func setUp() async throws {
        tempDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        if let tempDirectory {
            try? FileManager.default.removeItem(at: tempDirectory)
        }
    }

    func testContentMetadataIsEmptyAllTextAndSummary() {
        XCTAssertTrue(ContentMetadata().isEmpty)
        XCTAssertNil(ContentMetadata().allTextContent)
        XCTAssertEqual(ContentMetadata().summary, "")

        XCTAssertFalse(ContentMetadata(pageCount: 10).isEmpty)
        XCTAssertFalse(ContentMetadata(duration: 60).isEmpty)
        XCTAssertFalse(ContentMetadata(mediaInfo: ["codec": "AAC"]).isEmpty)
        XCTAssertEqual(ContentMetadata(textPreview: "Preview", ocrText: "OCR").allTextContent, "Preview OCR")

        let rich = ContentMetadata(
            textPreview: "This is the content preview",
            documentTitle: "My Document",
            exifData: ["camera": "iPhone 15 Pro", "dateTime": "2024-01-15 10:30:00"],
            pageCount: 42,
            ocrText: "OCR extracted text",
            detectedKeywords: ["invoice", "receipt"],
            duration: 195,
            mediaInfo: ["title": "Song", "artist": "Bach"]
        )
        let summary = rich.summary
        for expected in [
            "Title: \"My Document\"",
            "Content:",
            "OCR:",
            "Detected:",
            "invoice",
            "Camera: iPhone 15 Pro",
            "Taken:",
            "42 pages",
            "Duration: 3m 15s",
            "Track: Song",
            "Artist: Bach",
        ] {
            XCTAssertTrue(summary.contains(expected), "Missing \(expected) in \(summary)")
        }
    }

    func testAnalyzeExtractsTextRTFTruncatesAndPreservesUTF8AtReadCap() async throws {
        let analyzer = ContentAnalyzer()

        let missingMeta = await analyzer.analyze(fileURL: URL(fileURLWithPath: "/path/that/does/not/exist.txt"))
        XCTAssertNil(missingMeta)

        let unsupported = tempDirectory.appendingPathComponent("test.xyz")
        try "some content".write(to: unsupported, atomically: true, encoding: .utf8)
        let unsupportedMeta = await analyzer.analyze(fileURL: unsupported)
        XCTAssertNil(unsupportedMeta)

        let textFile = tempDirectory.appendingPathComponent("test.txt")
        let content = "This is a test text file with some content for analysis."
        try content.write(to: textFile, atomically: true, encoding: .utf8)
        let textMeta = await analyzer.analyze(fileURL: textFile)
        XCTAssertEqual(textMeta?.textPreview, content)

        let rtfFile = tempDirectory.appendingPathComponent("test.rtf")
        try #"{\rtf1\ansi Hello World}"#.write(to: rtfFile, atomically: true, encoding: .utf8)
        let rtfMeta = await analyzer.analyze(fileURL: rtfFile)
        XCTAssertTrue(rtfMeta?.textPreview?.contains("Hello World") == true)
        XCTAssertFalse(rtfMeta?.textPreview?.contains("\\rtf1") == true)

        let largeFile = tempDirectory.appendingPathComponent("large.txt")
        try String(repeating: "A", count: 5000).write(to: largeFile, atomically: true, encoding: .utf8)
        let largeMeta = await analyzer.analyze(fileURL: largeFile)
        XCTAssertNotNil(largeMeta)
        XCTAssertLessThanOrEqual(largeMeta?.textPreview?.count ?? 0, ContentAnalyzer.defaultTextPreviewLength)

        // Every CJK scalar is 3 UTF-8 bytes so the 256 KB read cap splits one mid-sequence.
        let cjkFile = tempDirectory.appendingPathComponent("cjk.txt")
        try String(repeating: "中文测试内容", count: 40_000).write(to: cjkFile, atomically: true, encoding: .utf8)
        let cjkMeta = await analyzer.analyze(fileURL: cjkFile)
        XCTAssertTrue(cjkMeta?.textPreview?.contains("中文测试内容") == true)
        XCTAssertFalse(cjkMeta?.textPreview?.contains("\u{FFFD}") == true)
    }

    func testCacheInvalidatesOnModificationAndDeepScanFlagSkipsDocuments() async throws {
        let analyzer = ContentAnalyzer()
        let file = tempDirectory.appendingPathComponent("mutable.txt")
        try "Original".write(to: file, atomically: true, encoding: .utf8)

        let first = await analyzer.analyze(fileURL: file)
        XCTAssertEqual(first?.textPreview, "Original")
        let cached = await analyzer.analyze(fileURL: file)
        XCTAssertEqual(cached?.textPreview, "Original")

        try "Updated content".write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(2)], ofItemAtPath: file.path)
        let refreshed = await analyzer.analyze(fileURL: file)
        XCTAssertEqual(refreshed?.textPreview, "Updated content")

        await analyzer.setEnableDeepDocumentScan(false)
        let skippedTxt = tempDirectory.appendingPathComponent("skip.txt")
        let skippedRTF = tempDirectory.appendingPathComponent("skip.rtf")
        try "Skip me".write(to: skippedTxt, atomically: true, encoding: .utf8)
        try #"{\rtf1\ansi Skip}"#.write(to: skippedRTF, atomically: true, encoding: .utf8)
        let skippedTxtMeta = await analyzer.analyze(fileURL: skippedTxt)
        let skippedRTFMeta = await analyzer.analyze(fileURL: skippedRTF)
        XCTAssertNil(skippedTxtMeta)
        XCTAssertNil(skippedRTFMeta)
    }

    func testOCRKeywordsDetectCustomAndDeduplicateDefaults() {
        let invoice = OCRResult(text: "This is an invoice for payment of $500", confidence: 0.9, wordCount: 8)
        let detected = invoice.detectKeywords(using: ["invoice", "payment", "budget"])
        XCTAssertEqual(detected.filter { $0 == "invoice" }.count, 1)
        XCTAssertTrue(detected.contains("payment"))

        let custom = OCRResult(text: "Quarterly budget forecast for engineering team", confidence: 0.85, wordCount: 6)
        XCTAssertEqual(Set(custom.detectKeywords(using: ["budget", "forecast", "engineering"])), ["budget", "forecast", "engineering"])
    }

    func testLegacyVisionDefaultsMigrateToQualityFirstSampling() throws {
        let legacy = AIConfig(limitVisionImages: true, visionBatchSize: 5, visionBatchStrategy: .firstN)
        let decoded = try JSONDecoder().decode(AIConfig.self, from: JSONEncoder().encode(legacy))
        XCTAssertEqual(decoded.visionBatchSize, 12)
        XCTAssertEqual(decoded.visionBatchStrategy, .noText)
    }

    func testDeepScannedFilesPrioritizedAndPromptOrderStable() {
        let withMeta = (0..<30).map {
            FileItem(path: "/test/file\($0).pdf", name: "file\($0)", extension: "pdf", size: 1024, contentMetadata: ContentMetadata(textPreview: "Content \($0)"))
        }
        let withoutMeta = (30..<80).map {
            FileItem(path: "/test/file\($0).pdf", name: "file\($0)", extension: "pdf", size: 1024)
        }

        let prioritized = PromptBuilder.buildOrganizationPrompt(files: withoutMeta + withMeta, includeContentMetadata: true)
        for i in 0..<30 {
            XCTAssertTrue(prioritized.contains("file\(i).pdf"))
        }

        let forward = PromptBuilder.buildOrganizationPrompt(files: withoutMeta, includeContentMetadata: false)
        let reversed = PromptBuilder.buildOrganizationPrompt(files: Array(withoutMeta.reversed()), includeContentMetadata: false)
        XCTAssertEqual(forward, reversed, "Scan order must not change the prompt prefix")
        for i in 30..<80 {
            XCTAssertTrue(forward.contains("file\(i).pdf"))
        }
    }
}

private extension ContentAnalyzer {
    func setEnableDeepDocumentScan(_ value: Bool) {
        enableDeepDocumentScan = value
    }
}
