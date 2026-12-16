import XCTest
@testable import SortyLib
@testable import SortyCore

final class SortyUninstallerTests: XCTestCase {
    private var temporaryHomes: [URL] = []

    override func tearDownWithError() throws {
        for url in temporaryHomes {
            try? FileManager.default.removeItem(at: url)
        }
        temporaryHomes.removeAll()
        try super.tearDownWithError()
    }

    func testSkillHandoffRejectsCleanupLocationsIncludingSymlinks() throws {
        let fm = FileManager.default
        let safeDir = makeTemporaryHome(fileManager: fm)
        let safeSkill = safeDir.appendingPathComponent("sorty", isDirectory: true)
        try fm.createDirectory(at: safeSkill, withIntermediateDirectories: true)

        let tempCleanupDir = fm.temporaryDirectory.appendingPathComponent("sorty-skill-handoff-\(UUID().uuidString)", isDirectory: true)
        temporaryHomes.append(tempCleanupDir)
        let unsafeSkill = tempCleanupDir.appendingPathComponent("sorty", isDirectory: true)
        try fm.createDirectory(at: unsafeSkill, withIntermediateDirectories: true)

        let cleanupAlias = safeDir.appendingPathComponent("cleanup-alias", isDirectory: true)
        try fm.createSymbolicLink(at: cleanupAlias, withDestinationURL: tempCleanupDir)

        let cases: [(URL, Bool)] = [
            (safeSkill, true),
            (fm.homeDirectoryForCurrentUser.appendingPathComponent(".codex/skills/sorty"), true),
            (fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Sorty/skills/sorty"), false),
            (unsafeSkill, false),
            (cleanupAlias.appendingPathComponent("sorty"), false),
            (Bundle.main.bundleURL, false)
        ]
        for (location, canPreserve) in cases {
            XCTAssertEqual(SortyUninstaller.canPreserveSkill(at: location), canPreserve, location.path)
        }
    }

    func testFilesystemCleanupRemovesSortyStateUnderHomeDirectory() throws {
        let fm = FileManager.default
        let home = makeTemporaryHome(fileManager: fm)

        for rel in [
            "Library/Application Support/Sorty",
            "Library/Application Support/com.sorty.app",
            "Library/Caches/com.sorty.app",
            "Library/Logs/Sorty",
            "Library/Logs/DiagnosticReports",
            "Library/Containers/com.sorty.app",
            "Library/Containers/com.sorty.app.SortyFinderSync",
            "Library/Group Containers/group.com.sorty.app",
            "Library/LaunchAgents",
            "Library/Preferences/ByHost",
        ] {
            try fm.createDirectory(at: home.appendingPathComponent(rel, isDirectory: true), withIntermediateDirectories: true)
        }

        // Owned vs unowned Quick Action workflows.
        let ownedWorkflow = home.appendingPathComponent("Library/Services/Organize with Sorty.workflow", isDirectory: true)
        let unrelatedWorkflow = home.appendingPathComponent("Library/Services/Watch with Sorty.workflow", isDirectory: true)
        try createApplicationBundle(at: ownedWorkflow, bundleIdentifier: "com.sorty.workflow.organize", fileManager: fm)
        try createApplicationBundle(at: unrelatedWorkflow, bundleIdentifier: "com.example.unrelated", fileManager: fm)

        // Dangling owned symlink.
        let danglingSymlink = home.appendingPathComponent("Library/Caches/Sorty", isDirectory: true)
        try fm.createSymbolicLink(at: danglingSymlink, withDestinationURL: home.appendingPathComponent("missing-target"))

        let ownedFiles = [
            "Library/LaunchAgents/com.sorty.app.background-agent.plist",
            "Library/LaunchAgents/com.sorty.app.plist",
            "Library/Preferences/com.sorty.app.plist",
            "Library/Preferences/ByHost/com.sorty.app.1234.plist",
            "Library/Logs/DiagnosticReports/Sorty_2026-07-10.ips",
            "Library/Group Containers/group.com.sorty.app/preferences.json",
        ]
        let preservedFiles = [
            "Library/Group Containers/group.com.sorty.app/.com.apple.containermanagerd.metadata.plist",
            "Library/Preferences/ByHost/com.example.app.1234.plist",
        ]
        for rel in ownedFiles + preservedFiles {
            fm.createFile(atPath: home.appendingPathComponent(rel).path, contents: Data("sorty".utf8))
        }

        let result = SortyUninstaller.removeFilesystemState(homeDirectory: home, fileManager: fm)

        XCTAssertTrue(result.failed.isEmpty)
        for rel in ownedFiles {
            XCTAssertFalse(fm.fileExists(atPath: home.appendingPathComponent(rel).path), rel)
        }
        for rel in preservedFiles {
            XCTAssertTrue(fm.fileExists(atPath: home.appendingPathComponent(rel).path), rel)
        }
        XCTAssertFalse(fm.fileExists(atPath: ownedWorkflow.path))
        XCTAssertTrue(fm.fileExists(atPath: unrelatedWorkflow.path))
        XCTAssertTrue(result.removed.contains(danglingSymlink.path))
        XCTAssertFalse((try? danglingSymlink.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true)
        for path in result.removed {
            XCTAssertFalse(fm.fileExists(atPath: path), "Expected removed path to be gone: \(path)")
        }
    }

    func testContainerCleanupRetainsProtectedDirectoriesButRemovesSavedData() throws {
        let fm = FileManager.default
        let home = makeTemporaryHome(fileManager: fm).resolvingSymlinksInPath()
        let directories = [
            home.appendingPathComponent("Library/Containers/com.sorty.app.SortyFinderSync/Data"),
            home.appendingPathComponent("Library/Group Containers/group.com.sorty.app/Widget"),
        ]
        let externalDir = home.appendingPathComponent("Documents")
        try fm.createDirectory(at: externalDir, withIntermediateDirectories: true)
        let externalFile = externalDir.appendingPathComponent("keep.txt")
        try Data("user document".utf8).write(to: externalFile)

        for directory in directories {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data("saved data".utf8).write(to: directory.appendingPathComponent("snapshot.json"))
            try fm.createSymbolicLink(at: directory.appendingPathComponent("Documents"), withDestinationURL: externalDir)
            try runChmod(["+a", "everyone deny delete", directory.path])
        }
        defer { directories.forEach { try? runChmod(["-N", $0.path], assertZero: false) } }

        let result = SortyUninstaller.removeFilesystemState(homeDirectory: home, fileManager: fm)
        XCTAssertTrue(result.failed.isEmpty, "\(result.failed)")
        for directory in directories {
            XCTAssertTrue(fm.fileExists(atPath: directory.path))
            XCTAssertTrue(try fm.contentsOfDirectory(atPath: directory.path).isEmpty)
        }
        XCTAssertEqual(try Data(contentsOf: externalFile), Data("user document".utf8))

        // An undeletable saved file reports failure while siblings still clean up.
        let protectedFile = directories[0].appendingPathComponent("credentials.json")
        let removableFile = directories[0].appendingPathComponent("cache.json")
        try Data("protected data".utf8).write(to: protectedFile)
        try Data("cache".utf8).write(to: removableFile)
        try runChmod(["+a", "everyone deny delete", protectedFile.path])
        defer { try? runChmod(["-N", protectedFile.path], assertZero: false) }

        let blocked = SortyUninstaller.removeFilesystemState(homeDirectory: home, fileManager: fm)
        XCTAssertEqual(
            Set(blocked.failed.keys.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path }),
            [protectedFile.resolvingSymlinksInPath().path]
        )
        XCTAssertTrue(fm.fileExists(atPath: protectedFile.path))
        XCTAssertFalse(fm.fileExists(atPath: removableFile.path))
    }

    func testCleanupRetainsProtectedApplicationScriptScaffolding() throws {
        let fm = FileManager.default
        let home = makeTemporaryHome(fileManager: fm).resolvingSymlinksInPath()
        let scripts = home.appendingPathComponent("Library/Application Scripts/group.com.sorty.app")
        let container = home.appendingPathComponent("Library/Group Containers/group.com.sorty.app")
        let link = container.appendingPathComponent("Library/Application Scripts/group.com.sorty.app")
        try fm.createDirectory(at: scripts, withIntermediateDirectories: true)
        try fm.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: link, withDestinationURL: scripts)
        let directLink = scripts.deletingLastPathComponent().appendingPathComponent("com.sorty.app")
        try fm.createSymbolicLink(at: directLink, withDestinationURL: scripts)
        let savedFile = scripts.appendingPathComponent("saved.scpt")
        let snapshot = container.appendingPathComponent("overview-snapshot.json")
        try Data("saved script".utf8).write(to: savedFile)
        try Data("saved snapshot".utf8).write(to: snapshot)

        for path in [scripts, link, directLink] {
            try runChmod(["-h", "+a", "everyone deny delete", path.path])
        }
        defer { [link, directLink, scripts].forEach { try? runChmod(["-h", "-N", $0.path], assertZero: false) } }

        let result = SortyUninstaller.removeFilesystemState(homeDirectory: home, fileManager: fm)
        XCTAssertTrue(result.failed.isEmpty, "\(result.failed)")
        XCTAssertTrue(fm.fileExists(atPath: scripts.path))
        for path in [link, directLink] {
            XCTAssertEqual(try fm.destinationOfSymbolicLink(atPath: path.path), scripts.path)
        }
        XCTAssertFalse(fm.fileExists(atPath: savedFile.path))
        XCTAssertFalse(fm.fileExists(atPath: snapshot.path))
    }

    func testTemporaryItemCandidatesOnlyIncludeSortyOwnedPrefixes() throws {
        let fm = FileManager.default
        let directory = makeTemporaryHome(fileManager: fm)
        let owned = [
            directory.appendingPathComponent("sorty-codex-request.txt"),
            directory.appendingPathComponent("Sorty_Logs_2026.zip"),
            directory.appendingPathComponent("SortyNotificationIcon-123.png"),
        ]
        let unrelated = directory.appendingPathComponent("sorting-notes.txt")
        for item in owned + [unrelated] {
            fm.createFile(atPath: item.path, contents: Data())
        }

        let candidates = SortyUninstaller.temporaryItemCandidates(temporaryDirectory: directory, fileManager: fm)
        XCTAssertEqual(
            Set(candidates.map { $0.resolvingSymlinksInPath().path }),
            Set(owned.map { $0.resolvingSymlinksInPath().path })
        )
    }

    func testApplicationBundleCandidatesRequireOwnedBundleIdentity() throws {
        let fm = FileManager.default
        let home = makeTemporaryHome(fileManager: fm)
        let current = home.appendingPathComponent("Downloads/Sorty's App.app", isDirectory: true)
        let staged = home.appendingPathComponent("Applications/Sorty's App.app", isDirectory: true)
        let unrecorded = home.appendingPathComponent("System Applications/Sorty's App.app", isDirectory: true)
        let unowned = home.appendingPathComponent("Applications/Unrelated.app", isDirectory: true)
        for app in [current, staged, unrecorded] {
            try createApplicationBundle(at: app, bundleIdentifier: "com.sorty.app", fileManager: fm)
        }
        try createApplicationBundle(at: unowned, bundleIdentifier: "com.example.unrelated", fileManager: fm)

        let ownedResult = SortyUninstaller.applicationBundleCandidates(
            currentApplicationURL: current,
            additionalApplicationURLs: [staged, unowned],
            fileManager: fm
        )
        XCTAssertEqual(Set(ownedResult.map(\.path)), Set([current.path, staged.path]))
        XCTAssertFalse(ownedResult.map(\.path).contains(unrecorded.path))

        XCTAssertTrue(
            SortyUninstaller.applicationBundleCandidates(
                currentApplicationURL: unowned,
                additionalApplicationURLs: [staged],
                fileManager: fm
            ).isEmpty
        )
    }

    func testExternalRemovalCandidatesRequireExactOwnedAppMovedToTrash() throws {
        let fm = FileManager.default
        let home = makeTemporaryHome(fileManager: fm)
        let trashedSorty = home.appendingPathComponent(".Trash/Sorty.app", isDirectory: true)
        let otherApp = home.appendingPathComponent(".Trash/Other.app", isDirectory: true)
        let movedElsewhere = home.appendingPathComponent("Desktop/Sorty.app", isDirectory: true)

        try createApplicationBundle(at: trashedSorty, bundleIdentifier: "com.sorty.app", fileManager: fm)
        try createApplicationBundle(at: otherApp, bundleIdentifier: "com.example.other", fileManager: fm)
        try createApplicationBundle(at: movedElsewhere, bundleIdentifier: "com.sorty.app", fileManager: fm)

        XCTAssertTrue(SortyUninstaller.externalRemovalApplicationBundleCandidates(movedApplicationURL: movedElsewhere, homeDirectory: home, fileManager: fm).isEmpty)
        XCTAssertTrue(SortyUninstaller.externalRemovalApplicationBundleCandidates(movedApplicationURL: otherApp, homeDirectory: home, fileManager: fm).isEmpty)
        XCTAssertEqual(
            SortyUninstaller.externalRemovalApplicationBundleCandidates(movedApplicationURL: trashedSorty, homeDirectory: home, fileManager: fm).map(\.path),
            [trashedSorty.path]
        )
    }

    func testPostTerminationRemovalRejectsUnsafeRootTargets() {
        let safeTarget = URL(fileURLWithPath: "/tmp/Sorty's $pecial App.app", isDirectory: true)
        let arguments = SortyUninstaller.postTerminationRemovalArguments(
            processIdentifier: 42,
            readyURL: URL(fileURLWithPath: "/tmp/sorty-uninstall-ready-test"),
            targetURLs: [URL(fileURLWithPath: "/"), URL(fileURLWithPath: "/Applications"), safeTarget]
        )

        XCTAssertFalse(arguments[1].contains(safeTarget.path))
        XCTAssertEqual(Array(arguments.dropFirst(5)), [safeTarget.path])
    }

    func testPostTerminationRemovalDeletesTargetWithShellMetacharacters() throws {
        let fm = FileManager.default
        let directory = makeTemporaryHome(fileManager: fm)
        let target = directory.appendingPathComponent("Sorty's $pecial App.app", isDirectory: true)
        let ready = directory.appendingPathComponent("sorty-uninstall-ready-test")
        try fm.createDirectory(at: target, withIntermediateDirectories: true)
        try Data("sorty".utf8).write(to: target.appendingPathComponent("payload"))
        try Data("ready".utf8).write(to: ready)

        let sleeper = Process()
        sleeper.executableURL = URL(fileURLWithPath: "/bin/sleep")
        sleeper.arguments = ["0.2"]
        try sleeper.run()

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = SortyUninstaller.postTerminationRemovalArguments(
            processIdentifier: sleeper.processIdentifier,
            readyURL: ready,
            targetURLs: [target]
        )
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let started = Date()
        try process.run()
        sleeper.waitUntilExit()
        process.waitUntilExit()

        XCTAssertEqual(process.terminationStatus, 0)
        XCTAssertLessThan(Date().timeIntervalSince(started), 10)
        XCTAssertFalse(fm.fileExists(atPath: target.path))
        XCTAssertFalse(fm.fileExists(atPath: ready.path))
    }

    func testPostQuitRemovalLeavesDeniedContainerDataButRemovesAppAndAccessibleFiles() throws {
        let fm = FileManager.default
        let home = makeTemporaryHome(fileManager: fm).resolvingSymlinksInPath()
        let finderContainer = home.appendingPathComponent("Library/Containers/com.sorty.app.SortyFinderSync")
        let finderData = finderContainer.appendingPathComponent("Data")
        let groupContainer = home.appendingPathComponent("Library/Group Containers/group.com.sorty.app")
        let widgetFile = groupContainer.appendingPathComponent("Widget/overview-snapshot.json")
        let accessibleFile = groupContainer.appendingPathComponent("settings.json")
        let app = home.appendingPathComponent("Sorty.app")
        let ready = home.appendingPathComponent("ready")
        for directory in [finderData, widgetFile.deletingLastPathComponent(), app] {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        for file in [finderData.appendingPathComponent("saved.json"), widgetFile, accessibleFile] {
            try Data("saved data".utf8).write(to: file)
        }
        let restrictions = [(finderData, "everyone deny list,search"), (widgetFile, "everyone deny delete")]
        defer { restrictions.forEach { try? runChmod(["-N", $0.0.path], assertZero: false) } }
        for (path, restriction) in restrictions {
            try runChmod(["+a", restriction, path.path])
        }

        let plan = SortyUninstaller.planFilesystemRemoval(candidates: [finderContainer, groupContainer], fileManager: fm)
        XCTAssertEqual(Set(plan.failed.keys), [finderContainer.path])
        try Data("ready".utf8).write(to: ready)
        let sleeper = Process()
        sleeper.executableURL = URL(fileURLWithPath: "/bin/sleep")
        sleeper.arguments = ["0.2"]
        try sleeper.run()
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/bin/sh")
        helper.arguments = SortyUninstaller.postTerminationRemovalArguments(
            processIdentifier: sleeper.processIdentifier,
            readyURL: ready,
            targetURLs: [app],
            bestEffortURLs: plan.targets
        )
        helper.standardOutput = FileHandle.nullDevice
        helper.standardError = FileHandle.nullDevice
        try helper.run()
        sleeper.waitUntilExit()
        helper.waitUntilExit()

        XCTAssertEqual(helper.terminationStatus, 0)
        XCTAssertFalse(fm.fileExists(atPath: app.path))
        XCTAssertFalse(fm.fileExists(atPath: accessibleFile.path))
        XCTAssertEqual(try Data(contentsOf: widgetFile), Data("saved data".utf8))
        XCTAssertTrue(fm.fileExists(atPath: finderContainer.path))
    }

    private func runChmod(_ arguments: [String], assertZero: Bool = true) throws {
        let chmod = Process()
        chmod.executableURL = URL(fileURLWithPath: "/bin/chmod")
        chmod.arguments = arguments
        try chmod.run()
        chmod.waitUntilExit()
        if assertZero {
            XCTAssertEqual(chmod.terminationStatus, 0)
        }
    }

    private func makeTemporaryHome(fileManager: FileManager) -> URL {
        let home = fileManager.temporaryDirectory
            .appendingPathComponent("SortyUninstallerTests-\(UUID().uuidString)", isDirectory: true)
        temporaryHomes.append(home)
        try? fileManager.createDirectory(at: home, withIntermediateDirectories: true)
        return home
    }

    private func createApplicationBundle(at applicationURL: URL, bundleIdentifier: String, fileManager: FileManager) throws {
        let contentsURL = applicationURL.appendingPathComponent("Contents", isDirectory: true)
        try fileManager.createDirectory(at: contentsURL, withIntermediateDirectories: true)
        let data = try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleIdentifier": bundleIdentifier],
            format: .xml,
            options: 0
        )
        try data.write(to: contentsURL.appendingPathComponent("Info.plist"))
    }
}
