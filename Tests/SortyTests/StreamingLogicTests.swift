import Combine
import XCTest
@testable import SortyOrganizer
@testable import SortyLib
@testable import SortyCore

@MainActor
final class StreamingLogicTests: XCTestCase {
    private var organizer: FolderOrganizer!

    override func setUp() async throws {
        organizer = FolderOrganizer()
    }

    override func tearDown() async throws {
        organizer = nil
    }

    private func settle() async {
        await organizer.flushStreamingUpdatesForTesting()
    }

    func testConcurrentBatchesKeepTheirStreamAndFileIDsSeparate() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("sorty-batch-stream-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        for index in 0..<351 {
            try Data("content".utf8).write(to: directory.appendingPathComponent(String(format: "file-%03d.txt", index)))
        }

        let config = AIConfig(provider: .openAI, apiURL: "https://api.openai.com", apiKey: "test-key", model: "gpt-4o")
        try await organizer.configure(with: config)
        let firstStarted = expectation(description: "First batch streamed")
        let secondStarted = expectation(description: "Second batch streamed")
        let (releaseStream, release) = AsyncStream<Void>.makeStream()
        let first = IsolatedBatchStreamingMockClient(config: config, marker: "first batch", started: firstStarted, release: releaseStream)
        let second = IsolatedBatchStreamingMockClient(config: config, marker: "second batch", started: secondStarted)
        organizer.setAIClientForTesting(first)
        organizer.setBatchClientFactoryForTesting { _, index in index == 0 ? first : second }

        let run = Task { try await organizer.organize(directory: directory) }
        defer { release.yield(()); release.finish() }
        await fulfillment(of: [firstStarted, secondStarted], timeout: 10)

        XCTAssertTrue(organizer.streamingContent.contains("first batch"))
        XCTAssertFalse(organizer.streamingContent.contains("second batch"))
        XCTAssertEqual(organizer.streamFileIDTable.count, 350)
        let firstBatchNames = await first.analyzedFileNames()
        XCTAssertEqual(organizer.streamFileIDTable[1]?.displayName, firstBatchNames.first)
        XCTAssertEqual(organizer.streamFileIDTable[350]?.displayName, firstBatchNames.last)

        release.yield(())
        release.finish()
        try await run.value
    }

    func testBatchUpdatesAndStateTransitions() {
        var updateCount = 0
        let sub = organizer.objectWillChange.sink { updateCount += 1 }
        organizer.withBatchUpdates {
            organizer.progress = 0.4
            organizer.organizationStage = "Analyzing files"
            organizer.currentInsight = "Reading filenames"
        }
        XCTAssertEqual(updateCount, 1)
        XCTAssertTrue(organizer.transition(to: .scanning))
        XCTAssertEqual(updateCount, 2)
        withExtendedLifetime(sub) {}

        let validPairs: [(OrganizationState, OrganizationState)] = [
            (.idle, .scanning), (.scanning, .organizing), (.scanning, .ready),
            (.organizing, .ready), (.ready, .applying), (.applying, .completed),
            (.completed, .scanning), (.completed, .ready), (.completed, .applying), (.completed, .idle),
            (.ready, .scanning), (.organizing, .scanning), (.organizing, .applying), (.organizing, .completed),
        ]
        for (from, to) in validPairs {
            XCTAssertTrue(OrganizationState.canTransition(from: from, to: to), "\(from) -> \(to)")
        }
        let invalidPairs: [(OrganizationState, OrganizationState)] = [(.idle, .applying), (.idle, .ready), (.applying, .applying)]
        for (from, to) in invalidPairs {
            XCTAssertFalse(OrganizationState.canTransition(from: from, to: to), "\(from) -> \(to)")
        }

        let fresh = FolderOrganizer()
        XCTAssertFalse(fresh.transition(to: .applying))
        XCTAssertEqual(fresh.state, .idle)
        XCTAssertTrue(fresh.transition(to: .applying, force: true))
        XCTAssertEqual(fresh.state, .applying)
    }

    func testStreamingLifecycleBoundsProgressToggleAndCancel() async throws {
        // Stage label matches workflow mode on first chunk.
        for (mode, expectedStage) in [
            (OrganizationMode.organize, "Sorty is organizing your files..."),
            (.renameOnly, "Sorty is preparing rename suggestions..."),
            (.organizeAndRename, "Sorty is organizing and renaming your files..."),
        ] {
            let org = FolderOrganizer()
            try await org.configure(with: AIConfig(mode: mode))
            org.didReceiveChunk("chunk")
            XCTAssertEqual(org.organizationStage, expectedStage)
        }

        // Live insights toggle suppresses then backfills display updates.
        organizer.setLiveInsightsEnabled(false)
        organizer.didReceiveChunk("creating folder: 'Receipts' for report.pdf")
        XCTAssertTrue(organizer.currentInsight.isEmpty && organizer.truncatedDisplayStreamingContent.isEmpty)
        organizer.setLiveInsightsEnabled(true)
        await settle()
        XCTAssertFalse(organizer.truncatedDisplayStreamingContent.isEmpty)

        // Progress caps at 0.80 with/without live insights, does not advance without chunks, and resets on retry stream.
        for insightsEnabled in [true, false] {
            organizer = FolderOrganizer()
            organizer.liveInsightsEnabled = insightsEnabled
            organizer.didReceiveChunk(String(repeating: "x", count: 100_000))
            await settle()
            XCTAssertEqual(organizer.progress, 0.80, accuracy: 0.0001)
            await Task.yield()
            XCTAssertEqual(organizer.progress, 0.80, accuracy: 0.0001)
        }

        organizer.didComplete(content: "first stream")
        XCTAssertFalse(organizer.isStreaming)
        organizer.progress = 0.87
        organizer.didReceiveChunk("retry stream")
        await settle()
        XCTAssertTrue(organizer.isStreaming)
        XCTAssertEqual(organizer.streamingContent, "retry stream")
        XCTAssertLessThan(organizer.progress, 0.5)

        // UTF-8 & character-boundary truncation bounds + cancel reset.
        organizer = FolderOrganizer()
        organizer.didReceiveChunk(String(repeating: "🗂️", count: 50_000))
        XCTAssertLessThanOrEqual(organizer.streamingContent.utf8.count, 256_000)
        XCTAssertFalse(organizer.streamingContent.contains("\u{FFFD}"))

        let accent = "e\u{301}"
        for count in [1_000, 1_001, 48_001] {
            organizer = FolderOrganizer()
            let text = String(repeating: accent, count: count)
            organizer.didReceiveChunk(text)
            await settle()
            XCTAssertEqual(organizer.displayStreamingContent, String(text.suffix(48_000)))
            XCTAssertEqual(organizer.truncatedDisplayStreamingContent, (count > 1_000 ? "..." : "") + String(text.suffix(1_000)))
        }

        organizer.cancel()
        XCTAssertEqual(organizer.state, .idle)
        XCTAssertTrue(organizer.streamingContent.isEmpty && organizer.displayStreamingContent.isEmpty && !organizer.isStreaming)
    }

    func testStreamingInsightsHistoryCapAndProgressLines() async {
        // Insight extraction across categories, JSON skipping, and history cap of 5.
        let samples = [
            "analyzing document: 'report.pdf' for organization",
            "creating folder: 'Documents' for PDFs",
            "considering: the user prefers flat structure for small projects",
            "will move these files into the Archives directory for safekeeping",
            #"{"folders": [{"name": "Images"}]}. Pure JSON skipped by general."#,
        ]
        for (i, sample) in samples.enumerated() {
            organizer.streamingContent = ""
            organizer.didReceiveChunk(String(repeating: " ", count: 100) + sample)
            organizer.didReceiveChunk(" padding \(i)")
            await settle()
        }
        XCTAssertFalse(organizer.insightHistory.isEmpty)
        for g in organizer.insightHistory where g.category == .general {
            XCTAssertFalse(g.text.contains("{") || g.text.contains("}"))
        }
        for i in 0..<8 {
            organizer.streamingContent = ""
            organizer.didReceiveChunk(String(repeating: " ", count: 100) + "creating folder: 'Folder\(i)' for files \(i)")
            organizer.didReceiveChunk(" pad \(i)")
            await settle()
        }
        XCTAssertLessThanOrEqual(organizer.insightHistory.count, 5)

        // Progress-line parser: recovers after long irrelevant line, handles chunked prefix, skips low-signal "to name".
        organizer = FolderOrganizer()
        organizer.didReceiveChunk(String(repeating: "x", count: 100_000))
        organizer.didReceiveChunk("\n>> decision: Grouping project documents together\n")
        XCTAssertEqual(organizer.currentInsight, "Grouping project documents together")

        organizer.didReceiveChunk("  >")
        organizer.didReceiveChunk("> file: Assigning report.pdf")
        organizer.didReceiveChunk(" to Reports\n")
        XCTAssertEqual(organizer.currentInsight, "Assigning report.pdf to Reports")
        XCTAssertEqual(organizer.insightHistory.last?.category, .file)

        organizer.didReceiveChunk(">> file: Assigning assets2.m4a to name\n")
        XCTAssertFalse(organizer.insightHistory.contains { $0.text.contains("assets2.m4a") && $0.text.contains("to name") })
    }

    func testRegenerateWithModelWhileOrganizingRestartsAnalysis() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        try "hello".write(to: tempDir.appendingPathComponent("notes.txt"), atomically: true, encoding: .utf8)

        let config = AIConfig(provider: .openAI, apiURL: "https://api.openai.com", apiKey: "test-key", model: "gpt-5.4")
        try await organizer.configure(with: config)
        let mockClient = RestartableStreamingMockClient(config: config)
        organizer.setAIClientForTesting(mockClient)

        let initialRun = Task { try? await organizer.organize(directory: tempDir) }
        await mockClient.waitForAnalyzeCallCount(1)
        organizer.showTimeoutMessage = true

        try await organizer.regenerateWithModel(provider: .openAI, model: "gpt-5-mini")
        _ = await initialRun.result

        let finalCount = await mockClient.currentAnalyzeCallCount()
        XCTAssertEqual(finalCount, 2)
        XCTAssertEqual(organizer.state, .ready)
        XCTAssertFalse(organizer.showTimeoutMessage)
        XCTAssertNotNil(organizer.currentPlan)
    }

    func testAIInsightExtractorJSONProseNoiseAndSafety() async {
        let extractor = AIInsightExtractor()

        // Unique lookup resolves thumbnail; duplicate basename refuses arbitrary thumbnail.
        let unique = await extractor.extractInsight(
            from: #"{"folders":[{"name":"Receipts","files":["report.pdf"]}]}"#,
            scannedFilePathLookup: ["report.pdf": ["/tmp/report.pdf"]],
            currentDirectoryPath: "/tmp"
        )
        XCTAssertEqual(unique?.category, .file)
        XCTAssertEqual(unique?.filePath, "/tmp/report.pdf")

        let ambiguous = await extractor.extractInsight(
            from: #"{"folders":[{"name":"Receipts","files":["report.pdf"]}]}"#,
            scannedFilePathLookup: ["report.pdf": ["/tmp/one/report.pdf", "/tmp/two/report.pdf"]],
            currentDirectoryPath: "/tmp"
        )
        XCTAssertNil(ambiguous?.filePath)

        // Partial folder, reasoning, prose file+folder, prose file-only.
        let partialFolder = await extractor.extractInsight(from: #"{"folders":[{"name":"Legal","files":["#, scannedFilePathLookup: [:], currentDirectoryPath: nil)
        XCTAssertEqual(partialFolder?.category, .folder)
        let reasoning = await extractor.extractInsight(from: #"{"reasoning":"Grouping records by quarter keeps reports easy to audit."}"#, scannedFilePathLookup: [:], currentDirectoryPath: nil)
        XCTAssertEqual(reasoning?.category, .decision)

        let lookup = ["getting started_1.tns": ["/tmp/Getting Started_1.tns"]]
        let assign = await extractor.extractInsight(from: "Maybe Manuals folder. Getting Started_1.tns fits there.", scannedFilePathLookup: lookup, currentDirectoryPath: "/tmp")
        XCTAssertEqual(assign?.text, "Assigning Getting Started_1.tns to Manuals")
        let inspect = await extractor.extractInsight(from: "Inspecting file Getting Started_1.tns to decide where it belongs.", scannedFilePathLookup: lookup, currentDirectoryPath: "/tmp")
        XCTAssertEqual(inspect?.text, "Analyzing Getting Started_1.tns")

        // Noise, generic "name" folder, and learning_action are rejected.
        for noise in [
            "IMPORTANT: The following patterns are STRICTLY EXCLUDED and must NOT be moved.",
            "Analyzing category (Documents). limit: <=10. Preferred categories: Documents.",
            "They are all .jpg files. We have .m4a too.",
        ] {
            let skipped = await extractor.extractInsight(from: noise, scannedFilePathLookup: [:], currentDirectoryPath: nil)
            XCTAssertNil(skipped, noise)
        }
        let generic = await extractor.extractInsight(from: #"{"folders":[{"name":"name","files":[{"filename":"assets2.m4a"}]}]}"#, scannedFilePathLookup: ["assets2.m4a": ["/tmp/assets2.m4a"]], currentDirectoryPath: "/tmp")
        XCTAssertFalse(generic?.text.contains("to name") ?? false)
        let toolCall = await extractor.extractInsight(from: #"{"learning_action":{"name":"exclude_current_run_from_learning","reason":"skip""#, scannedFilePathLookup: [:], currentDirectoryPath: nil)
        XCTAssertNotEqual(toolCall?.category, .folder)
        XCTAssertFalse(toolCall?.text.contains(LearningToolCall.excludeCurrentRunToolName) ?? false)
    }

    func testOrganizingStreamSuggestionsCompactLegacyAndPartialSafety() {
        func makeFiles(_ names: [String]) -> ([FileItem], [Int: FileItem]) {
            let files = names.map { name in
                let url = URL(fileURLWithPath: "/test").appendingPathComponent(name)
                return FileItem(path: url.path, name: url.deletingPathExtension().lastPathComponent, extension: url.pathExtension, size: 1_024)
            }
            return (files, Dictionary(uniqueKeysWithValues: files.enumerated().map { ($0.offset + 1, $0.element) }))
        }

        let (files, table) = makeFiles(["report.pdf", "photo.jpg", "notes.txt"])
        let compact = OrganizingStreamSuggestions.parse(
            from: #"{"folder_assignments":[{"name":"Bob\"s Files","file_ids":[1,3],"rename_suggestions":[{"file_id":1,"suggested_name":"Q1.pdf"}]},{"name":"Photos","file_i"#,
            files: files,
            fileIDTable: table
        )
        XCTAssertEqual(compact.map(\.folderName), [#"Bob"s Files"#, "Photos"])
        XCTAssertEqual(compact[0].files.map(\.displayName), ["report.pdf", "notes.txt"])
        XCTAssertEqual(compact[0].fileRenameMappings.first?.suggestedName, "Q1.pdf")
        XCTAssertTrue(compact[1].files.isEmpty)

        // Unclosed file_ids drops trailing partial digit; incomplete folder name does not surface.
        let unclosed = OrganizingStreamSuggestions.parse(
            from: #"{"folder_assignments":[{"name":"Docs","file_ids":[2,3,1"#,
            files: files,
            fileIDTable: table
        )
        XCTAssertEqual(unclosed.first?.files.map(\.displayName), ["photo.jpg", "notes.txt"])
        let incompleteName = OrganizingStreamSuggestions.parse(
            from: #"{"folder_assignments":[{"name":"Docs","file_ids":[1]},{"name":"Pho"#,
            files: files,
            fileIDTable: table
        )
        XCTAssertEqual(incompleteName.map(\.folderName), ["Docs"])

        // Legacy formats (plain strings + filename objects) parse; ambiguous basenames & empty table never guess.
        let legacy = OrganizingStreamSuggestions.parse(
            from: #"{"folders":[{"name":"Docs","files":["report.pdf"]},{"name":"Photos","files":[{"filename":"photo.jpg","suggested_name":"Beach.jpg"}]}]}"#,
            files: files
        )
        XCTAssertEqual(legacy[0].files.map(\.displayName), ["report.pdf"])
        XCTAssertEqual(legacy[1].fileRenameMappings.first?.suggestedName, "Beach.jpg")

        let dupA = FileItem(path: "/test/a/report.pdf", name: "report", extension: "pdf")
        let dupB = FileItem(path: "/test/b/report.pdf", name: "report", extension: "pdf")
        XCTAssertTrue(OrganizingStreamSuggestions.parse(from: #"{"folders":[{"name":"Docs","files":["report.pdf"]}]}"#, files: [dupA, dupB]).allSatisfy { $0.files.isEmpty })
        XCTAssertTrue(OrganizingStreamSuggestions.parse(from: #"{"folder_assignments":[{"name":"Docs","file_ids":[1]}]}"#, files: files).allSatisfy { $0.files.isEmpty })
    }
}

private actor IsolatedBatchStreamingMockClient: AIClientProtocol {
    let config: AIConfig
    @MainActor weak var streamingDelegate: StreamingDelegate?
    private let marker: String
    private let started: XCTestExpectation
    private let release: AsyncStream<Void>?
    private var fileNames: [String] = []

    init(config: AIConfig, marker: String, started: XCTestExpectation, release: AsyncStream<Void>? = nil) {
        self.config = config; self.marker = marker; self.started = started; self.release = release
    }

    func analyze(files: [FileItem], customInstructions: String?, personaPrompt: String?, temperature: Double?) async throws -> OrganizationPlan {
        fileNames = files.map(\.displayName)
        let marker = marker
        await MainActor.run { [weak self] in self?.streamingDelegate?.didReceiveChunk(marker) }
        started.fulfill()
        if let release { for await _ in release { break } }
        return OrganizationPlan(suggestions: [FolderSuggestion(folderName: "Sorted", files: files)], notes: marker)
    }

    func analyzeWithImages(files: [FileItem], imageData: [String: Data], customInstructions: String?, personaPrompt: String?, temperature: Double?) async throws -> OrganizationPlan {
        try await analyze(files: files, customInstructions: customInstructions, personaPrompt: personaPrompt, temperature: temperature)
    }

    func generateText(prompt: String, systemPrompt: String?) async throws -> String { "ok" }
    func checkHealth() async throws {}
    func analyzedFileNames() -> [String] { fileNames }
}

private actor RestartableStreamingMockClient: AIClientProtocol {
    let config: AIConfig
    @MainActor weak var streamingDelegate: StreamingDelegate?
    private(set) var analyzeCallCount = 0
    private let firstCallBlocker = AsyncStream<Void> { _ in }
    private var waiters: [(target: Int, continuation: CheckedContinuation<Void, Never>)] = []

    init(config: AIConfig) { self.config = config }
    func currentAnalyzeCallCount() -> Int { analyzeCallCount }

    func waitForAnalyzeCallCount(_ target: Int) async {
        guard analyzeCallCount < target else { return }
        await withCheckedContinuation { waiters.append((target, $0)) }
    }

    func analyze(files: [FileItem], customInstructions: String?, personaPrompt: String?, temperature: Double?) async throws -> OrganizationPlan {
        analyzeCallCount += 1
        let callNumber = analyzeCallCount
        let ready = waiters.filter { $0.target <= analyzeCallCount }
        waiters.removeAll { $0.target <= analyzeCallCount }
        ready.forEach { $0.continuation.resume() }
        if callNumber == 1 {
            for await _ in firstCallBlocker {}
            try Task.checkCancellation()
        }
        return OrganizationPlan(suggestions: [FolderSuggestion(folderName: "Sorted", files: files)], notes: "call \(callNumber)")
    }

    func analyzeWithImages(files: [FileItem], imageData: [String: Data], customInstructions: String?, personaPrompt: String?, temperature: Double?) async throws -> OrganizationPlan {
        try await analyze(files: files, customInstructions: customInstructions, personaPrompt: personaPrompt, temperature: temperature)
    }

    func generateText(prompt: String, systemPrompt: String?) async throws -> String { "ok" }
    func checkHealth() async throws {}
}
