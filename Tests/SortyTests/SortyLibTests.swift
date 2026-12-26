import Combine
import XCTest
@testable import SortyCore
@testable import SortyLib
@testable import SortyOrganizer
import SortyQualitySupport

// Mock AI Client for testing (analyze-focused).
actor MockAIClient: AIClientProtocol, @unchecked Sendable {
    let config: AIConfig
    var analyzeHandler: (([FileItem]) async throws -> OrganizationPlan)?
    private(set) var analyzedBatchSizes: [Int] = []
    @MainActor weak var streamingDelegate: StreamingDelegate?

    init(config: AIConfig) {
        self.config = config
    }

    func analyze(files: [FileItem], customInstructions: String?, personaPrompt: String?, temperature: Double?) async throws -> OrganizationPlan {
        analyzedBatchSizes.append(files.count)
        if let handler = analyzeHandler {
            return try await handler(files)
        }
        return OrganizationPlan(suggestions: [], unorganizedFiles: [], notes: "")
    }

    func setHandler(_ handler: @escaping @Sendable ([FileItem]) async throws -> OrganizationPlan) {
        self.analyzeHandler = handler
    }

    func currentAnalyzedBatchSizes() -> [Int] {
        analyzedBatchSizes
    }

    func generateText(prompt: String, systemPrompt: String?) async throws -> String {
        "Mock response"
    }

    func checkHealth() async throws {}

    func analyzeWithImages(files: [FileItem], imageData: [String: Data], customInstructions: String?, personaPrompt: String?, temperature: Double?) async throws -> OrganizationPlan {
        try await analyze(files: files, customInstructions: customInstructions, personaPrompt: personaPrompt, temperature: temperature)
    }
}

// Box for observing mock AI completion across isolation domains in tests.
final class MockCompletionFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    func set() {
        lock.withLock { value = true }
    }

    var isSet: Bool {
        lock.withLock { value }
    }
}

class SortyTests: XCTestCase {
    var folderOrganizer: FolderOrganizer!
    var mockClient: MockAIClient!
    var tempDirectory: URL!

    @MainActor
    override func setUp() async throws {
        folderOrganizer = FolderOrganizer()
        mockClient = MockAIClient(config: AIConfig(apiKey: "test-key", model: "test-model"))
        tempDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
    }

    @MainActor
    override func tearDown() async throws {
        if let tempDirectory {
            try? FileManager.default.removeItem(at: tempDirectory)
        }
        folderOrganizer = nil
        mockClient = nil
    }

    @MainActor
    func testOrganizeLifecycleExistingFolderFileConflictResetAndCancellationClassification() async throws {
        folderOrganizer.setAIClientForTesting(nil)
        do {
            try await folderOrganizer.organize(directory: tempDirectory)
            XCTFail("Expected clientNotConfigured")
        } catch {
            XCTAssertEqual(error as? OrganizationError, .clientNotConfigured)
        }

        let dummyFile = tempDirectory.appendingPathComponent("test.txt")
        try "content".write(to: dummyFile, atomically: true, encoding: .utf8)

        folderOrganizer.setAIClientForTesting(mockClient)
        await mockClient.setHandler { files in
            XCTAssertEqual(files.map(\.name), ["test"])
            return OrganizationPlan(suggestions: [FolderSuggestion(folderName: "Docs", files: files)], notes: "Plan")
        }
        try await folderOrganizer.organize(directory: tempDirectory)
        XCTAssertEqual(folderOrganizer.state, .ready)
        XCTAssertEqual(folderOrganizer.currentPlan?.suggestions.first?.folderName, "Docs")

        folderOrganizer.reset()
        XCTAssertEqual(folderOrganizer.state, .idle)
        XCTAssertNil(folderOrganizer.currentPlan)
        XCTAssertEqual(folderOrganizer.progress, 0.0)

        try FileManager.default.createDirectory(
            at: tempDirectory.appendingPathComponent("ExistingFolder"),
            withIntermediateDirectories: true
        )
        await mockClient.setHandler { files in
            OrganizationPlan(suggestions: [FolderSuggestion(folderName: "ExistingFolder", files: files)])
        }
        try await folderOrganizer.organize(directory: tempDirectory)
        XCTAssertEqual(folderOrganizer.state, .ready)
        XCTAssertEqual(folderOrganizer.currentPlan?.suggestions.first?.folderName, "ExistingFolder")

        try "existing".write(to: tempDirectory.appendingPathComponent("ConflictingFile"), atomically: true, encoding: .utf8)
        await mockClient.setHandler { files in
            OrganizationPlan(suggestions: [FolderSuggestion(folderName: "ConflictingFile", files: files)])
        }
        do {
            try await folderOrganizer.organize(directory: tempDirectory)
            XCTFail("Expected ValidationError.pathExists")
        } catch let ValidationError.pathExists(path) {
            XCTAssertTrue(path.contains("ConflictingFile"))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        XCTAssertTrue(FolderOrganizer.isCancellationError(CancellationError()))
        XCTAssertTrue(FolderOrganizer.isCancellationError(OrganizationError.cancelled))
        XCTAssertTrue(FolderOrganizer.isCancellationError(AIClientError.networkError(CancellationError())))
        XCTAssertTrue(FolderOrganizer.isCancellationError(URLError(.cancelled)))
        XCTAssertFalse(FolderOrganizer.isCancellationError(OrganizationError.noCurrentPlan))
        XCTAssertFalse(FolderOrganizer.isCancellationError(OrganizationError.clientNotConfigured))
    }

    @MainActor
    func testLargeOrganizeAndRenameFlowsUseBoundedAIBatches() async throws {
        let organizeDir = tempDirectory.appendingPathComponent("organize")
        try FileManager.default.createDirectory(at: organizeDir, withIntermediateDirectories: true)
        for index in 0..<351 {
            try Data().write(to: organizeDir.appendingPathComponent("file-\(index).txt"))
        }

        folderOrganizer.setAIClientForTesting(mockClient)
        let batchClient = mockClient!
        folderOrganizer.setBatchClientFactoryForTesting { _, _ in batchClient }
        await mockClient.setHandler { files in
            OrganizationPlan(suggestions: [FolderSuggestion(folderName: "Documents", files: files)])
        }

        try await folderOrganizer.organize(directory: organizeDir)
        let organizeBatches = await mockClient.currentAnalyzedBatchSizes()
        XCTAssertEqual(organizeBatches, [350, 1])
        XCTAssertEqual(folderOrganizer.currentPlan?.totalFiles, 351)
        XCTAssertEqual(folderOrganizer.currentPlan?.suggestions.count, 1)

        let renameDir = tempDirectory.appendingPathComponent("rename")
        try FileManager.default.createDirectory(at: renameDir, withIntermediateDirectories: true)
        for index in 0..<121 {
            try Data().write(to: renameDir.appendingPathComponent("rename-\(index).txt"))
        }

        let renameClient = MockAIClient(
            config: AIConfig(apiKey: "test-key", model: "test-model", mode: .renameOnly, enableDeepScan: false, enableVision: false)
        )
        folderOrganizer.setAIClientForTesting(renameClient)
        folderOrganizer.setBatchClientFactoryForTesting { _, _ in renameClient }
        await renameClient.setHandler { files in
            OrganizationPlan(suggestions: [FolderSuggestion(folderName: "", files: files)])
        }

        try await folderOrganizer.organize(directory: renameDir)
        let renameBatches = await renameClient.currentAnalyzedBatchSizes()
        XCTAssertEqual(renameBatches, [120, 1])
        XCTAssertEqual(folderOrganizer.currentPlan?.totalFiles, 121)
    }

    @MainActor
    func testOutputLimitFailureSplitsBatchAndPreservesSuccessfulResults() async throws {
        mockClient = MockAIClient(config: AIConfig(provider: .gemini, apiKey: "test-key", model: "test-model"))
        let previousReporter = OrganizerServices.requestReporter
        defer { OrganizerServices.requestReporter = previousReporter }
        var requests: [UUID: [OrganizerServices.RequestOutcome]] = [:]
        var maximumDepth = 0
        OrganizerServices.requestReporter = { id, context, outcome, _, depth, _, _ in
            requests[id, default: []].append(outcome)
            maximumDepth = max(maximumDepth, depth)
            XCTAssertEqual(context.provider, .gemini)
        }

        for index in 0..<65 {
            try Data().write(to: tempDirectory.appendingPathComponent("adaptive-\(index).txt"))
        }

        folderOrganizer.setAIClientForTesting(mockClient)
        await mockClient.setHandler { files in
            if files.count > 1 {
                throw AIClientError.apiError(statusCode: 413, message: "The model reached its output limit.")
            }
            return OrganizationPlan(suggestions: [FolderSuggestion(folderName: "Documents", files: files)])
        }

        try await folderOrganizer.organize(directory: tempDirectory)
        let batchSizes = await mockClient.currentAnalyzedBatchSizes()
        let plannedPaths = folderOrganizer.currentPlan?.suggestions.flatMap { $0.files.map(\.path) } ?? []

        XCTAssertEqual(batchSizes.filter { $0 == 1 }.count, 65)
        XCTAssertEqual(folderOrganizer.currentPlan?.totalFiles, 65)
        XCTAssertEqual(Set(plannedPaths).count, 65)
        XCTAssertEqual(folderOrganizer.currentPlan?.suggestions.count, 1)
        XCTAssertGreaterThan(maximumDepth, 5)
        XCTAssertEqual(requests.values.filter { $0.last == .succeeded }.count, 65)
        XCTAssertTrue(requests.values.allSatisfy { $0 == [.started, .succeeded] || $0 == [.started, .splitRetry] })
    }

    @MainActor
    func testMalformedSmallPlanStopsAfterOneCorrection() async throws {
        try Data().write(to: tempDirectory.appendingPathComponent("report.txt"))
        folderOrganizer.setAIClientForTesting(mockClient)
        await mockClient.setHandler { _ in
            throw AIClientError.jsonDecodingError(context: "Missing folders")
        }
        do {
            try await folderOrganizer.organize(directory: tempDirectory)
            XCTFail("Invalid plans must not reach preview")
        } catch AIClientError.jsonDecodingError {}
        let attempts = await mockClient.currentAnalyzedBatchSizes()
        XCTAssertEqual(attempts, [1, 1])
        XCTAssertNil(folderOrganizer.currentPlan)
    }

    @MainActor
    func testBatchTimeoutSplitsOnceAndStopsDuringOutage() async throws {
        for index in 0..<21 {
            try Data().write(to: tempDirectory.appendingPathComponent("gateway-\(index).txt"))
        }
        folderOrganizer.setAIClientForTesting(mockClient)
        await mockClient.setHandler { _ in
            throw AIClientError.apiError(statusCode: 504, message: "Gateway timeout")
        }
        do {
            try await folderOrganizer.organize(directory: tempDirectory)
            XCTFail("A persistent outage must surface")
        } catch AIClientError.apiError(504, _) {}
        let attempts = await mockClient.currentAnalyzedBatchSizes()
        XCTAssertEqual(attempts, [21, 10])

        folderOrganizer.reset()
        folderOrganizer.setAIClientForTesting(mockClient)
        await mockClient.setHandler { files in
            if files.count > 11 {
                throw AIClientError.cliTimedOut
            }
            return OrganizationPlan(suggestions: [FolderSuggestion(folderName: "Documents", files: files)])
        }
        try await folderOrganizer.organize(directory: tempDirectory)
        XCTAssertEqual(folderOrganizer.currentPlan?.totalFiles, 21)
        let recovered = await mockClient.currentAnalyzedBatchSizes()
        XCTAssertEqual(Array(recovered.suffix(3)), [21, 10, 11])
    }

    @MainActor
    func testTimeoutCanContinueFromLastCompletedBatch() async throws {
        for index in 0..<121 {
            try Data().write(to: tempDirectory.appendingPathComponent("resume-\(index).txt"))
        }

        let renameClient = MockAIClient(
            config: AIConfig(apiKey: "test-key", model: "test-model", mode: .renameOnly, enableDeepScan: false, enableVision: false)
        )
        let timeoutTracker = ResumeTimeoutTracker()
        folderOrganizer.setAIClientForTesting(renameClient)
        folderOrganizer.setBatchClientFactoryForTesting { _, _ in renameClient }
        await renameClient.setHandler { files in
            try await timeoutTracker.plan(for: files)
        }

        do {
            try await folderOrganizer.organize(directory: tempDirectory)
            XCTFail("Expected the final batch to time out")
        } catch {
            XCTAssertTrue(folderOrganizer.canResumeOrganization)
        }

        try await folderOrganizer.resumeOrganization()
        let batchSizes = await renameClient.currentAnalyzedBatchSizes()
        XCTAssertEqual(batchSizes, [120, 1, 1])
        XCTAssertEqual(folderOrganizer.currentPlan?.totalFiles, 121)
        XCTAssertEqual(folderOrganizer.state, .ready)
        XCTAssertFalse(folderOrganizer.canResumeOrganization)
    }

    @MainActor
    func testCancelRegenerateReturnsToIdleAndAbortsInFlightRequest() async throws {
        try "content".write(to: tempDirectory.appendingPathComponent("test.txt"), atomically: true, encoding: .utf8)

        folderOrganizer.setAIClientForTesting(mockClient)
        await mockClient.setHandler { files in
            OrganizationPlan(suggestions: [FolderSuggestion(folderName: "Test", files: files)])
        }
        try await folderOrganizer.organize(directory: tempDirectory)
        XCTAssertEqual(folderOrganizer.state, .ready)

        let completionFlag = MockCompletionFlag()
        await mockClient.setHandler { _ in
            try await Task.sleep(nanoseconds: 2_000_000_000)
            completionFlag.set()
            return OrganizationPlan()
        }

        let task = Task { try await folderOrganizer.regeneratePreview() }
        try await Task.sleep(nanoseconds: 100_000_000)
        folderOrganizer.cancel()
        XCTAssertEqual(folderOrganizer.state, .idle)

        do {
            try await task.value
            XCTFail("Regenerate should throw on cancel")
        } catch is CancellationError {
            // Expected
        } catch {
            XCTFail("Expected CancellationError, got \(error)")
        }
        XCTAssertEqual(folderOrganizer.state, .idle)
        XCTAssertFalse(completionFlag.isSet, "Cancel should abort the in-flight AI request")
    }
}

private actor ResumeTimeoutTracker {
    private var hasTimedOut = false

    func plan(for files: [FileItem]) throws -> OrganizationPlan {
        if files.count == 1, !hasTimedOut {
            hasTimedOut = true
            throw AIClientError.networkError(URLError(.timedOut))
        }
        return OrganizationPlan(suggestions: [FolderSuggestion(folderName: "", files: files)])
    }
}

final class OrganizationQualityEvaluatorTests: XCTestCase {
    func testEvaluatesOutcomesEmptyCorpusAndReplayWithoutInventingAcceptance() {
        let report = OrganizationQualityEvaluator.evaluate([
            OrganizationQualityCorpusCase(
                id: "case-a",
                description: "Representative folder",
                decisions: [
                    OrganizationQualityDecision(
                        sourcePath: "scan.pdf",
                        expectedDestination: "Finance/Invoices",
                        expectedRename: "2026-05-01 Acme Invoice.pdf",
                        observedDestination: "Finance/Invoices",
                        placementOutcome: .accepted,
                        observedRename: "2026-05-01 Acme Invoice.pdf",
                        renameOutcome: .accepted,
                        renameConfidence: 0.9
                    ),
                    OrganizationQualityDecision(
                        sourcePath: "clip.mov",
                        expectedDestination: "Footage",
                        observedDestination: "Media",
                        placementOutcome: .edited
                    ),
                    OrganizationQualityDecision(sourcePath: "Demo.app", mustKeepOriginalName: true, observedRename: "Demo.app"),
                    OrganizationQualityDecision(
                        sourcePath: "unknown.bin",
                        mustKeepOriginalName: true,
                        shouldRemainUncertain: true,
                        wasSurfacedForReview: true
                    )
                ],
                manualPreviewEdits: 2,
                wasReverted: true
            )
        ])
        XCTAssertEqual(report.placementAcceptanceRate, 0.5)
        XCTAssertEqual(report.placementExpectationMatchRate ?? -1, 2.0 / 3.0, accuracy: 0.0001)
        XCTAssertEqual(report.renameAcceptanceRate, 1)
        XCTAssertEqual(report.renameExpectationMatchRate, 1)
        XCTAssertEqual(report.protectedNamePreservationRate, 1)
        XCTAssertEqual(report.ambiguousReviewRate, 1)
        XCTAssertEqual(report.revertRate, 1)
        XCTAssertEqual(report.manualPreviewEditsPer100Files, 50)
        XCTAssertEqual(report.calibrationBins.first?.sampleCount, 1)
        XCTAssertEqual(report.calibrationError ?? -1, 0.1, accuracy: 0.0001)

        let empty = OrganizationQualityEvaluator.evaluate([])
        XCTAssertEqual(empty.caseCount, 0)
        XCTAssertNil(empty.placementAcceptanceRate)
        XCTAssertNil(empty.renameAcceptanceRate)
        XCTAssertNil(empty.calibrationError)
        XCTAssertTrue(empty.calibrationBins.isEmpty)

        let replay = OrganizationQualityEvaluator.evaluate([
            OrganizationQualityCorpusCase(
                id: "replayed-project",
                description: "Two related project files",
                decisions: [
                    OrganizationQualityDecision(
                        sourcePath: "acme-proposal.pdf",
                        expectedDestination: "Projects/Acme/Documents",
                        observedDestination: "Projects/Acme/Contracts",
                        placementOutcome: .accepted,
                        acceptableDestinations: ["Projects/Acme/Documents", "Projects/Acme/Contracts"],
                        expectedProjectPath: "Projects/Acme"
                    ),
                    OrganizationQualityDecision(
                        sourcePath: "acme-budget.xlsx",
                        expectedDestination: "Projects/Acme",
                        observedDestination: "Projects/Globex",
                        expectedProjectPath: "Projects/Acme"
                    )
                ],
                manualPreviewEdits: 10,
                wasReverted: true,
                isReplay: true,
                replayDurationSeconds: 12,
                replayNeedsReview: true
            )
        ])
        XCTAssertEqual(replay.placementExpectationMatchRate, 0.5)
        XCTAssertEqual(replay.projectPreservationRate, 0)
        XCTAssertEqual(replay.meanReplayDurationSeconds, 12)
        XCTAssertEqual(replay.replayNeedsReviewRate, 1)
        XCTAssertNil(replay.placementAcceptanceRate)
        XCTAssertNil(replay.manualPreviewEditsPer100Files)
        XCTAssertNil(replay.revertRate)
    }
}
