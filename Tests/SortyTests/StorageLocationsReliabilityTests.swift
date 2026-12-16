import XCTest
@testable import SortyOrganizer
@testable import SortyLib
@testable import SortyCore
@testable import SortyFileSystem

final class StorageLocationsReliabilityTests: XCTestCase {
    private var tempRoot: URL!
    private var defaults: UserDefaults!
    private var defaultsSuiteName: String!

    override func setUpWithError() throws {
        defaultsSuiteName = "StorageLocationsReliabilityTests.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: defaultsSuiteName))
        tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        defaults.removePersistentDomain(forName: defaultsSuiteName)
        defaults = nil
        if let tempRoot { try? FileManager.default.removeItem(at: tempRoot) }
    }

    private func write(_ relativePath: String, contents: String = "data") throws -> FileItem {
        let url = tempRoot.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try contents.write(to: url, atomically: true, encoding: .utf8)
        return FileItem(path: url.path, name: url.deletingPathExtension().lastPathComponent, extension: url.pathExtension, size: Int64(contents.utf8.count))
    }

    func testValidatorAcceptsValidStoragePlans() throws {
        let sourceDir = tempRoot.appendingPathComponent("Source", isDirectory: true)
        let storageDir = tempRoot.appendingPathComponent("Archive", isDirectory: true)
        let excelSubfolder = storageDir.appendingPathComponent("Excel Sheets", isDirectory: true)
        let projectDir = sourceDir.appendingPathComponent("Project Alpha", isDirectory: true)
        for dir in [sourceDir, excelSubfolder, storageDir.appendingPathComponent("2025", isDirectory: true), projectDir] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }

        let notes = try write("Source/notes.txt")
        let storageFile = try write("Archive/receipt.pdf")
        let budget = try write("Source/budget.xlsx")
        let dirItem = FileItem(path: projectDir.path, name: "Project Alpha", extension: "", size: 0, isDirectory: true)
        let bulkFiles = try (1...3).map { try write("Source/Invoices/invoice-\($0).pdf") }
        let stayFile = try write("Source/Receipts/draft.txt")
        let allowed = [StorageLocation(path: storageDir.path)]

        let validPlans: [OrganizationPlan] = [
            // Trailing slash on allowed storage path.
            OrganizationPlan(suggestions: [FolderSuggestion(folderName: storageDir.path + "/", files: [notes])]),
            // Source already in storage moving into storage subfolder.
            OrganizationPlan(suggestions: [FolderSuggestion(folderName: storageDir.path, subfolders: [FolderSuggestion(folderName: "2025", files: [storageFile])])]),
            // Absolute storage subfolder destination.
            OrganizationPlan(suggestions: [FolderSuggestion(folderName: excelSubfolder.path, files: [budget])]),
            // Directory item + bulk files + selective local/storage split.
            OrganizationPlan(suggestions: [
                FolderSuggestion(folderName: storageDir.path, files: [dirItem] + bulkFiles),
                FolderSuggestion(folderName: "LocalNotes", files: [stayFile])
            ]),
            // Organizing from storage location back into source folder.
            OrganizationPlan(suggestions: [FolderSuggestion(folderName: "Projects", files: [storageFile])]),
        ]
        for plan in validPlans {
            XCTAssertNoThrow(try FileOrganizationValidator.validate(plan, at: sourceDir, allowedStorageLocations: allowed))
        }
    }

    func testValidatorRejectsSymlinkEscapeAndParentTraversal() throws {
        let sourceDir = tempRoot.appendingPathComponent("Source", isDirectory: true)
        let storageDir = tempRoot.appendingPathComponent("Archive", isDirectory: true)
        let outsideDir = tempRoot.appendingPathComponent("Outside", isDirectory: true)
        for dir in [sourceDir, storageDir, outsideDir] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        let secret = try write("Source/secret.txt")

        for linkName in ["outside", "Outside Link"] {
            let link = storageDir.appendingPathComponent(linkName, isDirectory: true)
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outsideDir)
            let plan = OrganizationPlan(suggestions: [FolderSuggestion(folderName: link.path, files: [secret])])
            XCTAssertThrowsError(try FileOrganizationValidator.validate(plan, at: sourceDir, allowedStorageLocations: [StorageLocation(path: storageDir.path)])) { error in
                guard case ValidationError.invalidStorageLocation = error else {
                    return XCTFail("Expected invalidStorageLocation, got \(error)")
                }
            }
        }

        let traversalPlan = OrganizationPlan(suggestions: [FolderSuggestion(folderName: "../Sibling")])
        XCTAssertThrowsError(try FileOrganizationValidator.validate(traversalPlan, at: tempRoot)) { error in
            guard case ValidationError.destinationEscapesBaseDirectory = error else {
                return XCTFail("Unexpected validation error: \(error)")
            }
        }
    }

    func testDestinationNormalizerTable() throws {
        let canonical = StorageLocationPathResolver.canonicalPath
        let file = FileItem(path: "/tmp/source/budget.xlsx", name: "budget", extension: "xlsx", size: 10)
        let singleArchive = [StorageLocation(path: "/tmp/archive-root", name: "Archive")]
        let multi = [
            StorageLocation(path: "/tmp/archive-root", name: "Archive"),
            StorageLocation(path: "/tmp/projects-root", name: "Projects"),
        ]

        let cases: [(folder: String, locations: [StorageLocation], sourceDir: URL?, expected: String)] = [
            ("storage/Excel Sheets", singleArchive, nil, canonical("/tmp/archive-root/Excel Sheets")),
            ("Archive/2025", multi, nil, canonical("/tmp/archive-root/2025")),
            ("storage", multi, nil, "storage"),
            ("Documents", [StorageLocation(path: "/tmp/Documents", name: "Documents")], nil, canonical("/tmp/Documents")),
            ("Spreadsheets", singleArchive, nil, "Spreadsheets"),
            ("Spreadsheets", multi, nil, "Spreadsheets"),
            ("/Users/test/Downloads/AyuGram Desktop/Documents", [StorageLocation(path: "/Users/test/Documents", name: "Documents")], URL(fileURLWithPath: "/Users/test/Downloads/AyuGram Desktop", isDirectory: true), canonical("/Users/test/Documents")),
            ("/Users/test/Downloads/MyFolder/Archive/2025", [StorageLocation(path: "/Users/test/Archive", name: "Archive")], URL(fileURLWithPath: "/Users/test/Downloads/MyFolder", isDirectory: true), canonical("/Users/test/Archive/2025")),
            ("/Users/test/Downloads/MyFolder/RandomFolder", [StorageLocation(path: "/Users/test/Archive", name: "Archive")], URL(fileURLWithPath: "/Users/test/Downloads/MyFolder", isDirectory: true), "RandomFolder"),
            ("/Users/test/Documents/Documents/Documents", [StorageLocation(path: "/Users/test/Downloads", name: "Downloads")], URL(fileURLWithPath: "/Users/test/Documents/Documents", isDirectory: true), "Documents"),
            ("/Users/test/Archive/Reports", [StorageLocation(path: "/Users/test/Archive", name: "Archive")], URL(fileURLWithPath: "/Users/test/Downloads", isDirectory: true), canonical("/Users/test/Archive/Reports")),
        ]
        for c in cases {
            let plan = OrganizationPlan(suggestions: [FolderSuggestion(folderName: c.folder, files: [file])])
            let out = StorageDestinationNormalizer.normalize(plan: plan, allowedStorageLocations: c.locations, sourceDirectoryURL: c.sourceDir)
            XCTAssertEqual(out.suggestions.first?.folderName, c.expected, c.folder)
        }

        // Does not implicitly map to an existing storage subfolder without explicit storage intent.
        let docsRoot = tempRoot.appendingPathComponent("Documents", isDirectory: true)
        try FileManager.default.createDirectory(at: docsRoot.appendingPathComponent("AyuGram Desktop", isDirectory: true), withIntermediateDirectories: true)
        let implicit = StorageDestinationNormalizer.normalize(
            plan: OrganizationPlan(suggestions: [FolderSuggestion(folderName: "AyuGramDesktop", files: [file])]),
            allowedStorageLocations: [StorageLocation(path: docsRoot.path, name: "Documents")]
        )
        XCTAssertEqual(implicit.suggestions.first?.folderName, "AyuGramDesktop")

        // Mixed plan keeps explicit storage path and leaves local sibling relative.
        let mixed = StorageDestinationNormalizer.normalize(
            plan: OrganizationPlan(suggestions: [
                FolderSuggestion(folderName: "/tmp/archive-root/Invoices", files: [file]),
                FolderSuggestion(folderName: "LocalStuff", files: [file])
            ]),
            allowedStorageLocations: singleArchive
        )
        XCTAssertEqual(mixed.suggestions[0].folderName, canonical("/tmp/archive-root/Invoices"))
        XCTAssertEqual(mixed.suggestions[1].folderName, "LocalStuff")
    }

    @MainActor
    func testApplyRevalidatesAndRejectsUnapprovedStoragePath() async throws {
        let sourceDir = tempRoot.appendingPathComponent("Source", isDirectory: true)
        let file = try write("Source/todo.txt", contents: "todo")
        let organizer = FolderOrganizer()
        organizer.currentPlan = OrganizationPlan(suggestions: [FolderSuggestion(folderName: "/tmp/not-approved", files: [file])])

        do {
            try await organizer.apply(at: sourceDir, dryRun: true)
            XCTFail("Expected validation failure for unapproved absolute destination")
        } catch ValidationError.invalidStorageLocation {
        }
    }

    @MainActor
    func testPersistedLocationsDeferLoadAndBuildPromptContext() async throws {
        let manager = StorageLocationsManager(userDefaults: defaults)
        manager.clearAll()
        defer { manager.clearAll() }

        let archive = tempRoot.appendingPathComponent("Archive", isDirectory: true)
        try FileManager.default.createDirectory(at: archive, withIntermediateDirectories: true)
        manager.addLocation(StorageLocation(path: archive.path, name: "Long-term Archive", description: "Completed projects"))

        let reloaded = StorageLocationsManager(userDefaults: defaults)
        XCTAssertFalse(reloaded.hasLoadedPersistedState)
        XCTAssertTrue(reloaded.locations.isEmpty)
        await reloaded.loadPersistedState()
        XCTAssertTrue(reloaded.hasLoadedPersistedState)
        XCTAssertEqual(reloaded.locations.map(\.path), [archive.path])

        let rawContext = await reloaded.generatePromptContext()
        let context = try XCTUnwrap(rawContext)
        XCTAssertTrue(context.contains("VALID_STORAGE_PATHS"))
        XCTAssertTrue(context.contains("Exact path: \(archive.path)"))
        XCTAssertTrue(context.contains("Purpose: Completed projects"))
    }

    @MainActor
    func testStorageLocationsRefuseLaunchAgentsFolder() {
        let manager = StorageLocationsManager()
        let launchAgents = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents", isDirectory: true)
        XCTAssertThrowsError(try manager.addLocation(url: launchAgents)) { error in
            XCTAssertEqual(error as? StorageLocationError, .protectedLocation)
        }
    }

    @MainActor
    func testAddDuplicateAndRefreshLocationFromURL() async throws {
        let manager = StorageLocationsManager(userDefaults: defaults)
        manager.clearAll()
        defer { manager.clearAll() }

        let archive = tempRoot.appendingPathComponent("Archive", isDirectory: true)
        try FileManager.default.createDirectory(at: archive, withIntermediateDirectories: true)

        try manager.addLocation(url: archive, customName: "Archive")
        XCTAssertEqual(manager.locations.count, 1)
        XCTAssertEqual(manager.locations.first?.path, StorageLocationPathResolver.canonicalPath(archive.path))
        XCTAssertNotNil(manager.locations.first?.bookmarkData)
        XCTAssertEqual(manager.locations.first?.accessStatus, .valid)

        XCTAssertThrowsError(try manager.addLocation(url: archive)) { error in
            XCTAssertEqual(error as? StorageLocationError, .duplicateLocation)
        }
        XCTAssertEqual(manager.locations.count, 1)

        await manager.refreshAccessStatus()
        await manager.refreshAccessStatus()
        XCTAssertEqual(manager.locations.first?.accessStatus, .valid)
        XCTAssertEqual(manager.enabledLocations.count, 1)
    }
}
