import Synchronization
import XCTest
@testable import SortyLib
@testable import SortyCore
@testable import SortyFS

final class DirectoryScannerTests: XCTestCase {
    private var scanner: DirectoryScanner!
    private var tempDirectory: URL!

    override func setUp() async throws {
        scanner = DirectoryScanner()
        tempDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: tempDirectory)
        scanner = nil
    }

    private func write(_ relativePath: String, contents: String) throws -> URL {
        let url = tempDirectory.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try contents.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    func testScanHandlesRecursionHiddenToggleHashesFastModeAndNonDirectory() async throws {
        let regularFile = try write("visible.txt", contents: "Visible")
        _ = try write(".hidden.txt", contents: "Hidden")
        _ = try write("SubDir/sub.txt", contents: "Sub")

        let fastFiles = try await scanner.scanDirectory(at: tempDirectory, includeHidden: false, deepScan: false, computeHashes: true)
        XCTAssertEqual(Set(fastFiles.map(\.name)), ["visible", "sub"])
        XCTAssertEqual(fastFiles.first(where: { $0.name == "sub" })?.relativePath, "SubDir/sub.txt")
        XCTAssertTrue(fastFiles.allSatisfy { $0.contentMetadata == nil && !($0.sha256Hash ?? "").isEmpty })

        let withHidden = try await scanner.scanDirectory(at: tempDirectory, includeHidden: true)
        XCTAssertEqual(withHidden.count, 3)

        do {
            _ = try await scanner.scanDirectory(at: regularFile)
            XCTFail("Expected non-directory root to be rejected")
        } catch ScannerError.notDirectory {
        }
    }

    func testDeepScanEnrichesSupportedFilesAndReportsProgress() async throws {
        let content = "This is a sample text file for deep scanning."
        _ = try write("sample.txt", contents: content)
        _ = try write("sample.xyz", contents: "Unsupported")
        let progress = Mutex<[(Int, Int)]>([])
        await scanner.setDeepScanProgressCallback { current, total in
            progress.withLock { $0.append((current, total)) }
        }

        let files = try await scanner.scanDirectory(at: tempDirectory, deepScan: true)
        XCTAssertEqual(files.first(where: { $0.displayName == "sample.txt" })?.contentMetadata?.textPreview, content)
        XCTAssertNil(files.first(where: { $0.displayName == "sample.xyz" })?.contentMetadata)
        let updates = progress.withLock { $0 }
        XCTAssertEqual(updates.map(\.0), [1, 2])
        XCTAssertTrue(updates.allSatisfy { $0.1 == 0 })
    }

    func testScanningPrunesExcludedSubtreesTagsAndSingleExcludedFile() async throws {
        _ = try write("node_modules/package/index.js", contents: "dependency")
        let scratch = try write("scratch.tmp", contents: "temporary")
        let taggedFile = try write("private.txt", contents: "private")
        let taggedFolderFile = try write("Archive/old.txt", contents: "archived")
        _ = try write("public.txt", contents: "public")

        for var url in [taggedFile, taggedFolderFile.deletingLastPathComponent()] {
            var values = URLResourceValues()
            values.labelNumber = FinderTagColor.red.rawValue
            try url.setResourceValues(values)
        }

        let matcher = ExclusionMatcher(rules: [
            ExclusionRule(type: .folderName, pattern: "node_modules"),
            ExclusionRule(type: .finderTag, pattern: String(FinderTagColor.red.rawValue)),
            ExclusionRule(type: .fileExtension, pattern: "tmp"),
        ])

        let files = try await scanner.scanDirectory(at: tempDirectory, deepScan: true, exclusionMatcher: matcher)
        XCTAssertEqual(files.map(\.displayName), ["public.txt"])
        XCTAssertNotNil(files.first?.contentMetadata)

        do {
            _ = try await scanner.scanFile(at: scratch, exclusionMatcher: matcher)
            XCTFail("Expected excluded file to be rejected")
        } catch ScannerError.excluded {
        }
    }

    func testCloudStorageAndGoogleDriveNativeDocumentsScanAsSynced() async throws {
        _ = try write("Planning.gdoc", contents: #"{"url":"https://docs.google.com/document/d/example"}"#)
        _ = try write("Budget.gsheet", contents: #"{"url":"https://docs.google.com/spreadsheets/d/example"}"#)
        _ = try write("Library/CloudStorage/GoogleDrive-user@example.com/My Drive/Invoice.pdf", contents: "pdf")

        let files = try await scanner.scanDirectory(at: tempDirectory)
        XCTAssertEqual(Set(files.map(\.displayName)), ["Planning.gdoc", "Budget.gsheet", "Invoice.pdf"])
        XCTAssertTrue(files.allSatisfy { $0.cloudStatus == .synced })
    }

    func testReferenceDirectoryScannerSamplingDeterminismCloudSkipAndErrors() async throws {
        let refRoot = tempDirectory.appendingPathComponent("Ref", isDirectory: true)
        let photos = refRoot.appendingPathComponent("Summer Photos", isDirectory: true)
        try FileManager.default.createDirectory(at: photos, withIntermediateDirectories: true)
        for index in 0..<25 {
            try Data([UInt8(index)]).write(to: photos.appendingPathComponent(String(format: "Summer Beach %02d.jpg", index)))
        }
        try Data().write(to: refRoot.appendingPathComponent("offline.cloud"))

        let first = try await ReferenceDirectoryScanner.scan(url: refRoot)
        let second = try await ReferenceDirectoryScanner.scan(url: refRoot)
        let folder = try XCTUnwrap(first.folderHierarchy.first)

        XCTAssertEqual(first.version, ReferenceDirectorySnapshot.currentVersion)
        XCTAssertEqual(first.totalFileCount, 25)
        XCTAssertEqual(first.fileExtensionDistribution["jpg"], 25)
        XCTAssertEqual(first.fileCategoryDistribution[.photo], 25)
        XCTAssertEqual(folder.sampleFileNames.count, 5)
        XCTAssertEqual(folder.sampleFileNames.first, "Summer Beach 00.jpg")
        XCTAssertEqual(folder.sampleFileNames.last, "Summer Beach 24.jpg")
        XCTAssertTrue(first.fileNamingConventions.contains("Title Case"))
        XCTAssertEqual(first.folderHierarchy, second.folderHierarchy)
        XCTAssertEqual(first.fileNamingConventions, second.fileNamingConventions)

        let missing = tempDirectory.appendingPathComponent("MissingRef", isDirectory: true)
        do {
            _ = try await ReferenceDirectoryScanner.scan(url: missing)
            XCTFail("Expected unavailable directory scan to fail")
        } catch ReferenceDirectoryScanError.unavailable {
        }
    }

    func testReferenceDirectoryLegacySnapshotDecodesAndRequestsRescan() throws {
        struct LegacySnapshot: Encodable {
            let scannedAt = Date(timeIntervalSinceReferenceDate: 10)
            let folderHierarchy: [ReferenceFolder] = []
            let namingConventions = ["Title Case"]
            let totalFolderCount = 0
            let totalFileCount = 3
        }
        let snapshot = try JSONDecoder().decode(ReferenceDirectorySnapshot.self, from: JSONEncoder().encode(LegacySnapshot()))
        XCTAssertEqual(snapshot.version, 1)
        XCTAssertTrue(snapshot.needsRescan)
        XCTAssertTrue(snapshot.fileCategoryDistribution.isEmpty)
        XCTAssertTrue(snapshot.fileNamingConventions.isEmpty)
    }

    func testScanHandlesUnicodeSpecialPathsSymlinksAndEdgeFilenames() async throws {
        // Unicode, emoji, quotes, backslashes, leading dash, spaces, special chars, zero-byte, no-ext, multi-ext, deep path.
        let specialFiles = [
            "文件.txt", "файл.doc", "📁 Documents.txt", "File \"quoted\".txt",
            "File\\backslashes.txt", "-dash.txt", "Makefile", "archive.tar.gz",
            "Folder With Spaces/Path (with) #special/file.txt",
        ]
        for rel in specialFiles { _ = try write(rel, contents: rel == "Makefile" ? "" : "x") }

        let realFile = try write("real.txt", contents: "real")
        try FileManager.default.createSymbolicLink(at: tempDirectory.appendingPathComponent("link-file.txt"), withDestinationURL: realFile)
        let realDir = tempDirectory.appendingPathComponent("RealDir", isDirectory: true)
        _ = try write("RealDir/nested.txt", contents: "nested")
        try FileManager.default.createSymbolicLink(at: tempDirectory.appendingPathComponent("link-dir"), withDestinationURL: realDir)
        try FileManager.default.createSymbolicLink(at: tempDirectory.appendingPathComponent("broken-link.txt"), withDestinationURL: tempDirectory.appendingPathComponent("missing.txt"))

        let scanned = try await scanner.scanDirectory(at: tempDirectory)
        XCTAssertEqual(scanned.count, specialFiles.count + 2)
        XCTAssertEqual(scanned.first { $0.name == "Makefile" }?.extension, "")
        XCTAssertEqual(scanned.first { $0.displayName == "archive.tar.gz" }?.extension, "gz")
        XCTAssertFalse(scanned.contains { $0.displayName.contains("link-") })
    }
}
