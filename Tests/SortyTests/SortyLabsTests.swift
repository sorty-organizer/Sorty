import Foundation
import XCTest
@testable import SortyAI
@testable import SortyCore
@testable import SortyFS
@testable import SortyModels
@testable import SortyOrganizer

final class SortyLabsTests: XCTestCase {
    private var tempDirectory: URL!

    override func setUpWithError() throws {
        tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SortyLabsTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDirectory)
    }

    func testProjectClusterAndRootDetection() throws {
        let files = [
            "Tokyo-Day1.jpg", "Tokyo-Day2.heic", "Tokyo Hotel Booking.pdf",
            "invoice-1.pdf", "invoice-2.pdf", "invoice-3.pdf",
            "IMG_0001.jpg", "IMG_0002.jpg", "IMG_0003.png"
        ].map { name -> FileItem in
            let url = URL(fileURLWithPath: "/tmp/\(name)")
            return FileItem(path: url.path, name: url.deletingPathExtension().lastPathComponent, extension: url.pathExtension)
        }
        let clusters = ProjectClusterDetector.detect(in: files)
        XCTAssertEqual(clusters.map(\.label), ["tokyo"])
        XCTAssertEqual(clusters.first?.fileNames.count, 3)

        let repo = tempDirectory.appendingPathComponent("App", isDirectory: true)
        try FileManager.default.createDirectory(at: repo.appendingPathComponent(".git"), withIntermediateDirectories: true)
        let plain = tempDirectory.appendingPathComponent("Photos", isDirectory: true)
        try FileManager.default.createDirectory(at: plain, withIntermediateDirectories: true)
        XCTAssertTrue(ProjectFolderDetector.isProjectRoot(repo))
        XCTAssertFalse(ProjectFolderDetector.isProjectRoot(plain))
    }

    func testExpiringFilesKindsMarksRecentlyOpenedAndKeepKey() throws {
        XCTAssertEqual(ExpiringFilesManager.reasonForKind(of: URL(fileURLWithPath: "/x/Setup.dmg")), .installer)
        XCTAssertEqual(ExpiringFilesManager.reasonForKind(of: URL(fileURLWithPath: "/x/Archive.zip")), .archive)
        XCTAssertEqual(ExpiringFilesManager.reasonForKind(of: URL(fileURLWithPath: "/x/Screenshot 1.png")), .screenshot)
        XCTAssertNil(ExpiringFilesManager.reasonForKind(of: URL(fileURLWithPath: "/x/Report.pdf")))

        let notes = tempDirectory.appendingPathComponent("Notes.txt")
        FileManager.default.createFile(atPath: notes.path, contents: Data("x".utf8))
        let marked = ExpiringFilesManager.scan(
            folders: [tempDirectory],
            cutoff: Date().addingTimeInterval(-14 * 86_400),
            kept: [],
            marks: [ExpiringFilesManager.key(for: notes): Date().addingTimeInterval(-60)]
        )
        XCTAssertEqual(marked.map(\.reason), [.markedByYou])

        try FileManager.default.removeItem(at: notes)
        let shot = tempDirectory.appendingPathComponent("Screenshot 1.png")
        FileManager.default.createFile(atPath: shot.path, contents: Data("x".utf8))
        let cutoff = Date().addingTimeInterval(3_600)

        let candidate = try XCTUnwrap(ExpiringFilesManager.scan(folders: [tempDirectory], cutoff: cutoff, kept: [], marks: [:]).first)
        XCTAssertEqual(candidate.reason, .screenshot)

        let openedLater = FileSignals(lastOpened: { _ in cutoff.addingTimeInterval(60) }, isScreenCapture: { _ in false })
        XCTAssertTrue(ExpiringFilesManager.scan(folders: [tempDirectory], cutoff: cutoff, kept: [], marks: [:], signals: openedLater).isEmpty)
        XCTAssertTrue(ExpiringFilesManager.scan(folders: [tempDirectory], cutoff: cutoff, kept: [candidate.keepKey], marks: [:]).isEmpty)

        let otherCopy = ExpiringFilesManager.keepKey(for: shot, added: candidate.dateAdded.addingTimeInterval(-86_400))
        XCTAssertEqual(ExpiringFilesManager.scan(folders: [tempDirectory], cutoff: cutoff, kept: [otherCopy], marks: [:]).count, 1)
    }

    func testFinishedDownloadsNeedAnOpenAndAMatchingResult() throws {
        let added = Date().addingTimeInterval(-3_600)
        let dmg = tempDirectory.appendingPathComponent("Slack-4.41.105-arm64.dmg")
        let zip = tempDirectory.appendingPathComponent("Assets.zip")
        let folder = tempDirectory.appendingPathComponent("Assets", isDirectory: true)
        let untouched = tempDirectory.appendingPathComponent("Other.zip")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let otherArchive = tempDirectory.appendingPathComponent("Assets.tar.gz")

        XCTAssertEqual(FinishedDownloadDetector.productName(of: dmg), "slack")

        let detector = FinishedDownloadDetector(installedApps: [.init(name: "Slack", added: Date())]) { $0 == untouched ? nil : Date() }
        XCTAssertEqual(detector.reason(for: dmg, addedOn: added, siblings: []), .installed)
        XCTAssertEqual(detector.reason(for: zip, addedOn: added, siblings: [zip, folder]), .extracted)
        XCTAssertNil(detector.reason(for: zip, addedOn: added, siblings: [zip]))
        XCTAssertNil(detector.reason(for: zip, addedOn: added, siblings: [zip, otherArchive]))
        XCTAssertNil(detector.reason(for: zip, addedOn: Date().addingTimeInterval(3_600), siblings: [zip, folder]))
        XCTAssertNil(detector.reason(for: untouched, addedOn: added, siblings: [untouched, folder]))

        let olderApp = FinishedDownloadDetector(installedApps: [.init(name: "Slack", added: added.addingTimeInterval(-86_400))]) { _ in Date() }
        XCTAssertNil(olderApp.reason(for: dmg, addedOn: added, siblings: []))
        XCTAssertFalse(FinishedDownloadDetector.namesMatch("archiver", "Arc"))
    }
}
