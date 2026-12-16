import Darwin
import XCTest
@testable import SortyLib
@testable import SortyCore
@testable import SortyFS
@testable import SortyFileSystem
@testable import SortyModels

final class DuplicateDetectorTests: XCTestCase {
    private var detector: DuplicateDetector!
    private var tempDirectory: URL!

    override func setUp() async throws {
        detector = DuplicateDetector()
        tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("DuplicateDetectorTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        if let tempDirectory {
            try? FileManager.default.removeItem(at: tempDirectory)
        }
        detector = nil
    }

    private func write(_ relativePath: String, data: Data) throws -> URL {
        let url = tempDirectory.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
        return url
    }

    private func makeItem(at url: URL, size: Int64? = nil, modificationDate: Date? = nil) -> FileItem {
        let byteCount = size ?? Int64((try? Data(contentsOf: url).count) ?? 0)
        return FileItem(
            path: url.path,
            name: url.deletingPathExtension().lastPathComponent,
            extension: url.pathExtension,
            size: byteCount,
            modificationDate: modificationDate
        )
    }

    func testLargeUniqueSizeInventoryAvoidsHashWork() async {
        let files = (0..<100_000).map {
            FileItem(path: "/virtual/\($0).bin", name: "\($0)", extension: "bin", size: Int64($0 + 1))
        }
        let result = await detector.findExactDuplicates(in: files)
        XCTAssertEqual(result.candidateCount, 0)
        XCTAssertEqual(result.sampledCount, 0)
        XCTAssertEqual(result.hashedCount, 0)
        XCTAssertTrue(result.groups.isEmpty)
    }

    func testLargeFilesUseSamplesBeforeFullHashing() async throws {
        let duplicateData = Data(repeating: 0x41, count: 256 * 1_024)
        let original = try write("original.bin", data: duplicateData)
        let copy = try write("copy.bin", data: duplicateData)
        let different = try write("different.bin", data: Data(repeating: 0x42, count: duplicateData.count))

        let result = await detector.findExactDuplicates(in: [original, copy, different].map { makeItem(at: $0, size: Int64(duplicateData.count)) })
        XCTAssertEqual(result.candidateCount, 3)
        XCTAssertEqual(result.sampledCount, 3)
        XCTAssertEqual(result.hashedCount, 2)
        XCTAssertEqual(result.groups.count, 1)
        XCTAssertEqual(result.groups.first?.files.count, 2)
    }

    func testStreamingHashStopsAfterCancellation() async throws {
        let fileURL = try write("cancel.bin", data: Data(repeating: 0x5A, count: 16 * 1_024 * 1_024))
        let hashTask = Task(priority: .utility) { HashUtility.computeSHA256(for: fileURL) }
        hashTask.cancel()
        let hash = await hashTask.value
        XCTAssertNil(hash)
    }

    func testDuplicateInventoryDepthSecondPassAndSemanticLimit() async throws {
        let scanner = DirectoryScanner()

        // 1. maxScanDepth = 0 excludes nested files and records fileSystemIdentity.
        let depthRoot = tempDirectory.appendingPathComponent("Depth", isDirectory: true)
        _ = try write("Depth/first.txt", data: Data("same".utf8))
        _ = try write("Depth/second.txt", data: Data("same".utf8))
        _ = try write("Depth/Nested/third.txt", data: Data("same".utf8))
        var depthSettings = DuplicateSettings()
        depthSettings.maxScanDepth = 0
        depthSettings.includeSemanticDuplicates = false
        let depthInv = try await scanner.scanDirectoryForDuplicates(at: depthRoot, settings: depthSettings)
        XCTAssertEqual(depthInv.scannedFileCount, 2)
        XCTAssertEqual(depthInv.exactCandidates.count, 2)
        XCTAssertTrue(depthInv.exactCandidates.allSatisfy { $0.fileSystemIdentity != nil })
        XCTAssertTrue(depthInv.semanticCandidates.isEmpty)

        // 2. Second pass finds nested exact candidates even with semanticFileLimit = 0.
        let nestedRoot = tempDirectory.appendingPathComponent("SecondPass", isDirectory: true)
        let n1 = try write("SecondPass/Nested/first.txt", data: Data("same-content".utf8))
        let n2 = try write("SecondPass/Nested/second.txt", data: Data("same-content".utf8))
        let secondInv = try await scanner.scanDirectoryForDuplicates(at: nestedRoot, settings: DuplicateSettings(), semanticFileLimit: 0)
        XCTAssertEqual(
            Set(secondInv.exactCandidates.map { URL(fileURLWithPath: $0.path).resolvingSymlinksInPath().standardizedFileURL.path }),
            Set([n1, n2].map { $0.resolvingSymlinksInPath().standardizedFileURL.path })
        )

        // 3. Exceeding semanticFileLimit skips unbounded semantic analysis.
        let limitRoot = tempDirectory.appendingPathComponent("Limit", isDirectory: true)
        for i in 0..<3 { _ = try write("Limit/\(i).txt", data: Data("file-\(i)".utf8)) }
        let limitInv = try await scanner.scanDirectoryForDuplicates(at: limitRoot, settings: DuplicateSettings(), semanticFileLimit: 2)
        XCTAssertEqual(limitInv.scannedFileCount, 3)
        XCTAssertEqual(limitInv.semanticSkippedFileCount, 3)
        XCTAssertTrue(limitInv.semanticCandidates.isEmpty)
    }

    @MainActor
    func testManagerEmptyAndCancelledScanPreserveState() async throws {
        let manager = DuplicateDetectionManager()
        await manager.scanForDuplicates(files: [], settings: DuplicateSettings())
        XCTAssertEqual(manager.state, .completed(count: 0))
        XCTAssertEqual(manager.scanProgress, 1.0)
        XCTAssertFalse(manager.isScanning)

        let first = try write("first.txt", data: Data("same".utf8))
        let second = try write("second.txt", data: Data("same".utf8))
        var settings = DuplicateSettings()
        settings.includeSemanticDuplicates = false
        await manager.scanForDuplicates(files: [makeItem(at: first), makeItem(at: second)], settings: settings)
        let originalGroupID = try XCTUnwrap(manager.duplicateGroups.first?.id)

        let cancelled = Task { @MainActor in await manager.scanForDuplicates(files: [], settings: settings) }
        cancelled.cancel()
        await cancelled.value
        XCTAssertEqual(manager.duplicateGroups.map(\.id), [originalGroupID])
    }

    @MainActor
    func testManagerRequiresMatchingContentEvenInFastMode() async throws {
        let first = try write("First/report.txt", data: Data("ABCD".utf8))
        let second = try write("Second/report.txt", data: Data("WXYZ".utf8))
        let timestamp = Date()
        var settings = DuplicateSettings()
        settings.comparisonMethod = .fast
        settings.includeSemanticDuplicates = false

        let manager = DuplicateDetectionManager()
        await manager.scanForDuplicates(
            files: [makeItem(at: first, modificationDate: timestamp), makeItem(at: second, modificationDate: timestamp)],
            settings: settings
        )
        XCTAssertTrue(manager.duplicateGroups.isEmpty)
        XCTAssertEqual(manager.hashCandidateCount, 2)
        XCTAssertEqual(manager.hashedFileCount, 2)
    }

    @MainActor
    func testManagerGroupsExactCopiesReusesCacheAndReportsMissingFiles() async throws {
        let exactURLs = try ["original.txt", "renamed-copy.txt", "Nested/another-name.txt"].map {
            try write($0, data: Data("same-content".utf8))
        }
        let uniqueURL = try write("unique.txt", data: Data("unique".utf8))
        let timestamp = Date()
        let files = exactURLs.map { makeItem(at: $0, modificationDate: timestamp) } + [makeItem(at: uniqueURL, modificationDate: timestamp)]

        var settings = DuplicateSettings()
        settings.includeSemanticDuplicates = false
        let manager = DuplicateDetectionManager()

        await manager.scanForDuplicates(files: files, settings: settings)
        XCTAssertEqual(manager.duplicateGroups.count, 1)
        XCTAssertEqual(manager.duplicateGroups.first?.files.count, 3)
        XCTAssertEqual(manager.hashedFileCount, 3)
        XCTAssertEqual(manager.hashCacheHitCount, 0)

        await manager.scanForDuplicates(files: files, settings: settings)
        XCTAssertEqual(manager.hashedFileCount, 0)
        XCTAssertEqual(manager.hashCacheHitCount, 3)

        let missing = ["first.bin", "second.bin"].map { FileItem(path: "/missing/\($0)", name: $0, extension: "bin", size: 8) }
        await manager.scanForDuplicates(files: missing, settings: settings)
        XCTAssertEqual(manager.unreadableFileCount, 2)
        XCTAssertTrue(manager.duplicateGroups.isEmpty)
    }

    @MainActor
    func testManagerPromotesSemanticCandidatesWithIdenticalContentToExactDuplicates() async throws {
        let first = try write("proposal-v1.txt", data: Data("same proposal content".utf8))
        let second = try write("proposal-v2.txt", data: Data("same proposal content".utf8))
        var settings = DuplicateSettings()
        settings.includeSemanticDuplicates = true
        let manager = DuplicateDetectionManager()

        await manager.scanForDuplicates(files: [makeItem(at: first), makeItem(at: second)], settings: settings)
        XCTAssertEqual(manager.duplicateGroups.count, 1)
        XCTAssertEqual(manager.duplicateGroups.first?.files.count, 2)
        XCTAssertTrue(manager.semanticGroups.isEmpty)
    }

    func testFIFOIsNeverHashedOrCollectedAsCandidate() async throws {
        let first = try write("empty-one.txt", data: Data())
        let second = try write("empty-two.txt", data: Data())
        let fifo = tempDirectory.appendingPathComponent("pipe")
        XCTAssertEqual(mkfifo(fifo.path, 0o644), 0)
        XCTAssertNil(HashUtility.computeSHA256(for: fifo))

        var settings = DuplicateSettings()
        settings.includeSemanticDuplicates = false
        let inventory = try await DirectoryScanner().scanDirectoryForDuplicates(at: tempDirectory, settings: settings)
        XCTAssertEqual(
            Set(inventory.exactCandidates.map { URL(fileURLWithPath: $0.path).resolvingSymlinksInPath().standardizedFileURL.path }),
            Set([first, second].map { $0.resolvingSymlinksInPath().standardizedFileURL.path })
        )
    }

    func testReplacedFileWithPreservedMetadataIsRehashed() async throws {
        let first = try write("first.txt", data: Data("AAAA".utf8))
        let second = try write("second.txt", data: Data("AAAA".utf8))
        let modified = try XCTUnwrap(FileManager.default.attributesOfItem(atPath: second.path)[.modificationDate] as? Date)
        let items = [makeItem(at: first), makeItem(at: second, modificationDate: modified)]

        let firstResult = await detector.findExactDuplicates(in: items)
        XCTAssertEqual(firstResult.groups.count, 1)

        let replacement = try write("replacement.tmp", data: Data("BBBB".utf8))
        try FileManager.default.removeItem(at: second)
        try FileManager.default.moveItem(at: replacement, to: second)
        try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: second.path)

        let secondResult = await detector.findExactDuplicates(in: items)
        XCTAssertTrue(secondResult.groups.isEmpty)
        XCTAssertEqual(secondResult.hashedCount, 1)
    }

    func testSettingsThresholdClampingAndCleanupPreferenceResolver() {
        XCTAssertEqual(DuplicateSettings(semanticSimilarityThreshold: 0.25).semanticSimilarityThreshold, DuplicateSettings.minSemanticSimilarityThreshold)
        XCTAssertEqual(DuplicateSettings(semanticSimilarityThreshold: 1.25).semanticSimilarityThreshold, DuplicateSettings.maxSemanticSimilarityThreshold)
        XCTAssertEqual(KeepStrategy.usefulCleanupCases, [.newest, .oldest, .shortestPath])
        for range in SimilarFileMatchRange.allCases {
            XCTAssertEqual(DuplicateSettings.clampedSemanticSimilarityThreshold(range.threshold), range.threshold)
        }

        let smallOld = FileItem(path: "/Photos/Exports/Edited/photo.jpg", name: "photo", extension: "jpg", size: 1_000, modificationDate: Date(timeIntervalSince1970: 100), imageWidth: 1_000, imageHeight: 1_000)
        let largeNewShort = FileItem(path: "/Photos/photo.jpg", name: "photo", extension: "jpg", size: 4_000, modificationDate: Date(timeIntervalSince1970: 300), imageWidth: 4_000, imageHeight: 4_000)
        XCTAssertEqual(CleanupPreferenceResolver.preferredFileID(in: [smallOld, largeNewShort], strategy: .largest), largeNewShort.id)
        XCTAssertEqual(CleanupPreferenceResolver.preferredFileID(in: [smallOld, largeNewShort], strategy: .newest), largeNewShort.id)
        XCTAssertEqual(CleanupPreferenceResolver.preferredFileID(in: [smallOld, largeNewShort], strategy: .shortestPath), largeNewShort.id)
        XCTAssertEqual(CleanupPreferenceResolver.preferredFileID(in: [smallOld, largeNewShort], strategy: .oldest), smallOld.id)
    }

    func testSemanticDuplicateDetectorClusteringVersionsAndTextSimilarity() async {
        // Hamming mapping & clamping + potential savings.
        XCTAssertEqual(SemanticDuplicateDetector.hammingThreshold(for: 1.0), 0)
        XCTAssertEqual(SemanticDuplicateDetector.hammingThreshold(for: 0.9), 6)
        XCTAssertEqual(SemanticDuplicateDetector.hammingThreshold(for: 0.1), 19)
        XCTAssertEqual(SemanticDuplicateDetector.similarityForHammingDistance(6), 0.90625, accuracy: 0.0001)

        let detector = SemanticDuplicateDetector(similarityThreshold: 0.90)

        // Transitive perceptual-hash clustering merges overlapping image evidence.
        let chain = [
            FileItem(path: "/test/a.jpg", name: "a", extension: "jpg", size: 100, contentFingerprint: String(repeating: "0", count: 64)),
            FileItem(path: "/test/b.jpg", name: "b", extension: "jpg", size: 100, contentFingerprint: String(repeating: "0", count: 60) + String(repeating: "1", count: 4)),
            FileItem(path: "/test/c.jpg", name: "c", extension: "jpg", size: 100, contentFingerprint: String(repeating: "0", count: 56) + String(repeating: "1", count: 8)),
        ]
        let chainGroups = await detector.findSemanticDuplicates(in: chain)
        XCTAssertEqual(chainGroups.count, 1)
        XCTAssertEqual(Set(chainGroups[0].files.map(\.id)), Set(chain.map(\.id)))

        // Unrelated same-second photos are not grouped as bursts; bare years are not grouped as versions.
        let now = Date()
        let unrelated = [
            FileItem(path: "/test/receipt.jpg", name: "receipt", extension: "jpg", size: 1_000, creationDate: now, imageWidth: 4_000, imageHeight: 3_000),
            FileItem(path: "/test/screenshot.jpg", name: "screenshot", extension: "jpg", size: 1_000, creationDate: now.addingTimeInterval(1), imageWidth: 4_000, imageHeight: 3_000),
            FileItem(path: "/test/tax-return-2024.pdf", name: "tax-return-2024", extension: "pdf"),
            FileItem(path: "/test/tax-return-2025.pdf", name: "tax-return-2025", extension: "pdf"),
        ]
        let unrelatedGroups = await detector.findSemanticDuplicates(in: unrelated)
        XCTAssertTrue(unrelatedGroups.isEmpty)

        // Explicit document versions group as .documentVersions.
        let versions = [
            FileItem(path: "/test/proposal-v1.pdf", name: "proposal-v1", extension: "pdf"),
            FileItem(path: "/test/proposal-v2.pdf", name: "proposal-v2", extension: "pdf"),
        ]
        let versionGroups = await detector.findSemanticDuplicates(in: versions)
        XCTAssertEqual(versionGroups.first?.groupType, .documentVersions)

        // Resolution variants require visual similarity.
        let fp0 = String(repeating: "0", count: 64)
        let fp1 = String(repeating: "1", count: 64)
        let dissimilar = [
            FileItem(path: "/test/banner-large.jpg", name: "banner-large", extension: "jpg", size: 2_000, contentFingerprint: fp0, imageWidth: 2_000, imageHeight: 1_000),
            FileItem(path: "/test/banner-small.jpg", name: "banner-small", extension: "jpg", size: 1_000, contentFingerprint: fp1, imageWidth: 1_000, imageHeight: 500),
        ]
        let dissimilarGroups = await detector.findSemanticDuplicates(in: dissimilar)
        XCTAssertTrue(dissimilarGroups.isEmpty)

        let similar = [
            FileItem(path: "/test/banner-large.jpg", name: "banner-large", extension: "jpg", size: 2_000, contentFingerprint: fp0, imageWidth: 2_000, imageHeight: 1_000),
            FileItem(path: "/test/banner-small.jpg", name: "banner-small", extension: "jpg", size: 1_000, contentFingerprint: fp0, imageWidth: 1_000, imageHeight: 500),
        ]
        let variantGroups = await detector.findSemanticDuplicates(in: similar)
        XCTAssertEqual(variantGroups.first?.groupType, .resolutionVariants)

        // Text similarity tolerates small edits but uses word order to reject swapped roles.
        XCTAssertGreaterThan(
            SemanticDuplicateDetector.textSimilarity(
                "Quarterly revenue increased by 18 percent, while operating costs stayed flat.",
                "Quarterly revenue increased by 18 percent while operating costs remained flat."
            ),
            0.80
        )
        XCTAssertLessThan(
            SemanticDuplicateDetector.textSimilarity(
                "Alice approved the payment after Bob reviewed the invoice.",
                "Bob approved the invoice after Alice reviewed the payment."
            ),
            0.90
        )
    }
}
