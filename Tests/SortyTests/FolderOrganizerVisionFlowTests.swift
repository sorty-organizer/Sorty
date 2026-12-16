import AppKit
import ImageIO
import PDFKit
import XCTest
@testable import SortyOrganizer
@testable import SortyLib
@testable import SortyCore

@MainActor
final class FolderOrganizerVisionFlowTests: XCTestCase {
    private var organizer: FolderOrganizer!
    private var tempDirectory: URL!

    override func setUp() async throws {
        OrganizerServices.visionSupportChecker = { ModelCatalog.shared.supportsVision(modelId: $0, provider: $1) }
        organizer = FolderOrganizer()
        tempDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
        ImageVisionAnalyzer.clearSharedCache()
    }

    override func tearDown() async throws {
        if let tempDirectory { try? FileManager.default.removeItem(at: tempDirectory) }
        organizer = nil
        OrganizerServices.visionSupportChecker = { _, _ in false }
        ImageVisionAnalyzer.clearSharedCache()
    }

    func testVisionFlowBatchLimitNoLimitFastModeRelativePathsAndFallback() async throws {
        let receipts = tempDirectory.appendingPathComponent("Receipts", isDirectory: true)
        let holidays = tempDirectory.appendingPathComponent("Holidays", isDirectory: true)
        try FileManager.default.createDirectory(at: receipts, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: holidays, withIntermediateDirectories: true)
        try createPNG(at: receipts.appendingPathComponent("image.png"), width: 80, height: 80)
        try createPNG(at: holidays.appendingPathComponent("image.png"), width: 80, height: 80)
        try "text".write(to: tempDirectory.appendingPathComponent("notes.txt"), atomically: true, encoding: .utf8)

        // 1. Respects visionBatchSize = 1 even in Fast Mode (enableDeepScan: false).
        let cappedConfig = AIConfig(provider: .openAI, apiURL: "https://api.openai.com", apiKey: "k", model: "gpt-4o", enableDeepScan: false, enableVision: true, visionBatchSize: 1, visionBatchStrategy: .firstN)
        try await organizer.configure(with: cappedConfig)
        let cappedMock = VisionFlowMockClient(config: cappedConfig)
        organizer.setAIClientForTesting(cappedMock)
        try await organizer.organize(directory: tempDirectory)
        let cappedImages = await cappedMock.lastImageCount
        XCTAssertEqual(cappedImages, 1)
        XCTAssertEqual(organizer.visionAnalysisSummary?.analyzedCount, 1)
        XCTAssertEqual(organizer.visionAnalysisSummary?.skippedCount, 1)

        // 2. limitVisionImages = false sends all images with relative paths preserved.
        let unlimitedConfig = AIConfig(provider: .openAI, apiURL: "https://api.openai.com", apiKey: "k", model: "gpt-4o", enableVision: true, limitVisionImages: false, visionBatchSize: 1)
        try await organizer.configure(with: unlimitedConfig)
        let unlimitedMock = VisionFlowMockClient(config: unlimitedConfig)
        organizer.setAIClientForTesting(unlimitedMock)
        try await organizer.organize(directory: tempDirectory)
        let names = await unlimitedMock.lastImageNames
        XCTAssertEqual(names, ["Holidays/image.png", "Receipts/image.png"])
        XCTAssertEqual(organizer.visionAnalysisSummary?.skippedCount, 0)

        // 3. Unsupported vision model falls back to text analysis with warning.
        let fallbackConfig = AIConfig(provider: .openAI, apiURL: "https://api.openai.com", apiKey: "k", model: "gemma-flash", enableVision: true)
        try await organizer.configure(with: fallbackConfig)
        let fallbackMock = VisionFlowMockClient(config: fallbackConfig)
        organizer.setAIClientForTesting(fallbackMock)
        try await organizer.organize(directory: tempDirectory)
        let analyzeCalls = await fallbackMock.analyzeCalls
        let visionCalls = await fallbackMock.analyzeWithImagesCalls
        XCTAssertEqual(analyzeCalls, 1)
        XCTAssertEqual(visionCalls, 0)
        XCTAssertNotNil(organizer.visionAnalysisSummary?.warningMessage)
    }

    func testRenameOnlyLearningsInjectionHonorsConsentAndFolderScope() async throws {
        let config = AIConfig(provider: .openAI, apiURL: "https://api.openai.com", apiKey: "k", model: "gpt-4o", mode: .renameOnly)
        try await organizer.configure(with: config)
        try "invoice".write(to: tempDirectory.appendingPathComponent("scan.pdf"), atomically: true, encoding: .utf8)

        let suiteName = "VisionFlowLearnings.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // Without consent, rules are not injected.
        let noConsent = LearningsManager(userDefaults: defaults)
        var privateProfile = LearningsProfile(consentGranted: false)
        privateProfile.inferredRules = [InferredRule(pattern: ".*", template: "Private/{filename}", priority: 100, explanation: "Private rename", status: .active)]
        noConsent.currentProfile = privateProfile
        organizer.learningsManager = noConsent
        let mock1 = VisionFlowMockClient(config: config)
        organizer.setAIClientForTesting(mock1)
        try await organizer.organize(directory: tempDirectory)
        let instr1 = await mock1.lastCustomInstructions
        XCTAssertFalse(instr1?.contains("Private rename") == true)

        // With consent, only current-folder scoped rules are injected.
        await noConsent.grantConsent()
        var consentedProfile = LearningsProfile(consentGranted: true)
        consentedProfile.inferredRules = [
            InferredRule(pattern: ".*\\.pdf$", template: "{date} Invoice.pdf", priority: 90, explanation: "Dated vendor invoice", scope: .folder(tempDirectory.path), status: .active),
            InferredRule(pattern: ".*\\.mov$", template: "Other/{filename}", priority: 100, explanation: "Other folder rule", scope: .folder("/Users/example/Elsewhere"), status: .active),
        ]
        noConsent.currentProfile = consentedProfile
        let mock2 = VisionFlowMockClient(config: config)
        organizer.setAIClientForTesting(mock2)
        try await organizer.organize(directory: tempDirectory)
        let instr2 = await mock2.lastCustomInstructions
        XCTAssertTrue(instr2?.contains("Dated vendor invoice") == true)
        XCTAssertFalse(instr2?.contains("Other folder rule") == true)
    }

    func testImageVisionAnalyzerResizeBudgetBatchProgressAndPDFPageLimit() async throws {
        // Encoded base64 budget sizing.
        for (byteCount, encoded) in [0, 4, 4, 4, 8].enumerated() {
            XCTAssertEqual(VisionPayloadBudget.encodedByteCount(for: Data(repeating: 0, count: byteCount)), encoded)
        }

        let analyzer = ImageVisionAnalyzer()
        let largeURL = tempDirectory.appendingPathComponent("large.png")
        let smallURL = tempDirectory.appendingPathComponent("Invoices/receipt.png")
        let corruptURL = tempDirectory.appendingPathComponent("corrupt.png")
        let textURL = tempDirectory.appendingPathComponent("notes.txt")
        let pdfURL = tempDirectory.appendingPathComponent("booklet.pdf")
        try FileManager.default.createDirectory(at: smallURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try createPNG(at: largeURL, width: 2000, height: 1000)
        try createPNG(at: smallURL, width: 100, height: 100)
        try Data("not-an-image".utf8).write(to: corruptURL)
        try "hello".write(to: textURL, atomically: true, encoding: .utf8)
        try createPDF(at: pdfURL, pageCount: 4)

        let largeData = await analyzer.prepareImageForVision(at: largeURL)
        XCTAssertEqual(imageDimensions(from: largeData)?.width, 1024)
        XCTAssertEqual(imageDimensions(from: largeData)?.height, 512)
        let smallData = await analyzer.prepareImageForVision(at: smallURL)
        XCTAssertEqual(imageDimensions(from: smallData)?.width, 100)
        let missingData = await analyzer.prepareImageForVision(at: tempDirectory.appendingPathComponent("missing.jpg"))
        let corruptData = await analyzer.prepareImageForVision(at: corruptURL)
        XCTAssertNil(missingData)
        XCTAssertNil(corruptData)

        let progress = VisionProgressRecorder()
        let files = [
            FileItem(path: smallURL.path, name: "receipt", extension: "png", size: 0),
            FileItem(path: corruptURL.path, name: "corrupt", extension: "png", size: 0),
            FileItem(path: pdfURL.path, name: "booklet", extension: "pdf", size: 0),
            FileItem(path: textURL.path, name: "notes", extension: "txt", size: 5),
        ]
        let batch = await analyzer.prepareFilesForVision(files: files, baseDirectoryURL: tempDirectory, pdfPageLimit: 2) { completed, total in
            await progress.record(completed: completed, total: total)
        }
        XCTAssertEqual(Set(batch.keys), ["Invoices/receipt.png", "booklet.pdf [Page 1]", "booklet.pdf [Page 2]"])
        let updates = await progress.updates
        XCTAssertEqual(updates.map(\.completed), [1, 2, 3, 4])
    }

    private func createPNG(at url: URL, width: Int, height: Int) throws {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else {
            return XCTFail("Failed to create bitmap")
        }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.systemBlue.setFill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: width, height: height)).fill()
        NSGraphicsContext.restoreGraphicsState()
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: url)
    }

    private func createPDF(at url: URL, pageCount: Int) throws {
        let doc = PDFDocument()
        for idx in 0..<pageCount {
            let img = NSImage(size: NSSize(width: 200, height: 200))
            img.lockFocus()
            NSColor.white.setFill()
            NSBezierPath(rect: NSRect(x: 0, y: 0, width: 200, height: 200)).fill()
            img.unlockFocus()
            doc.insert(try XCTUnwrap(PDFPage(image: img)), at: idx)
        }
        try XCTUnwrap(doc.dataRepresentation()).write(to: url)
    }

    private func imageDimensions(from data: Data?) -> (width: Int, height: Int)? {
        guard let data,
              let src = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any],
              let w = props[kCGImagePropertyPixelWidth as String] as? Int,
              let h = props[kCGImagePropertyPixelHeight as String] as? Int else { return nil }
        return (w, h)
    }
}

private actor VisionProgressRecorder {
    private(set) var updates: [(completed: Int, total: Int)] = []
    func record(completed: Int, total: Int) { updates.append((completed, total)) }
}

private actor VisionFlowMockClient: AIClientProtocol {
    let config: AIConfig
    @MainActor weak var streamingDelegate: StreamingDelegate?
    var analyzeCalls = 0
    var analyzeWithImagesCalls = 0
    var lastImageCount = 0
    var lastImageNames: [String] = []
    var lastCustomInstructions: String?

    init(config: AIConfig) { self.config = config }

    func analyze(files: [FileItem], customInstructions: String?, personaPrompt: String?, temperature: Double?) async throws -> OrganizationPlan {
        analyzeCalls += 1; lastCustomInstructions = customInstructions
        return OrganizationPlan(suggestions: [FolderSuggestion(folderName: "Grouped", files: files)])
    }

    func analyzeWithImages(files: [FileItem], imageData: [String: Data], customInstructions: String?, personaPrompt: String?, temperature: Double?) async throws -> OrganizationPlan {
        analyzeWithImagesCalls += 1; lastImageCount = imageData.count; lastImageNames = imageData.keys.sorted(); lastCustomInstructions = customInstructions
        return OrganizationPlan(suggestions: [FolderSuggestion(folderName: "Grouped", files: files)])
    }

    func generateText(prompt: String, systemPrompt: String?) async throws -> String { "ok" }
    func checkHealth() async throws {}
}
