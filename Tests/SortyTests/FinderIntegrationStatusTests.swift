import CoreServices
import Foundation
import XCTest
@testable import SortyCore
@testable import SortyFileSystem
@testable import SortyLib

final class FinderIntegrationStatusTests: XCTestCase {
    private let preferredPath = "/Users/test/Applications/Sorty.app/Contents/PlugIns/SortyFinderSync.appex"
    private let stalePath = "/Applications/Sorty.app/Contents/PlugIns/SortyFinderSync.appex"

    func testRegistrationParsingDeduplicationHostEligibilityAndHeartbeatRecency() {
        let output = """
        +    com.sorty.app.SortyFinderSync(1.1.2)\tUUID-1\t2026-03-07 02:42:55 +0000\t\(preferredPath)
        -    com.sorty.app.SortyFinderSync(1.1.2)\tUUID-2\t2026-03-07 02:42:55 +0000\t\(stalePath)
             com.sorty.app.SortyFinderSync(1.1.2)\tUUID-3\t2026-03-07 02:42:55 +0000\t/private/tmp/Sorty.app/Contents/PlugIns/SortyFinderSync.appex
        """
        let entries = ExtensionCommunication.parseFinderSyncRegistrationEntries(from: output)
        XCTAssertEqual(entries.count, 3)
        XCTAssertEqual(entries.first { $0.path == preferredPath }?.isEnabled, true)
        XCTAssertEqual(entries.first { $0.path == stalePath }?.isEnabled, false)
        XCTAssertNil(entries.first { $0.path.contains("/private/tmp/") }?.isEnabled)

        let dupOutput = """
             com.sorty.app.SortyFinderSync(1.1.2)\tUUID-1\t2026-03-07 02:42:55 +0000\t\(preferredPath)
        +    com.sorty.app.SortyFinderSync(1.1.2)\tUUID-2\t2026-03-07 02:42:55 +0000\t\(preferredPath)
        """
        let deduped = ExtensionCommunication.parseFinderSyncRegistrationEntries(from: dupOutput)
        XCTAssertEqual(deduped.count, 1)
        XCTAssertEqual(deduped.first?.isEnabled, true)

        XCTAssertTrue(ExtensionCommunication.isFinderSyncRegistrationHostEligible(appBundlePath: "/Applications/Sorty.app", homeDirectoryPath: "/Users/test"))
        XCTAssertTrue(ExtensionCommunication.isFinderSyncRegistrationHostEligible(appBundlePath: "/Users/test/Applications/Sorty.app", homeDirectoryPath: "/Users/test"))
        XCTAssertFalse(ExtensionCommunication.isFinderSyncRegistrationHostEligible(appBundlePath: "/Users/test/Code Projects/Sorty/releases/Sorty.app", homeDirectoryPath: "/Users/test"))

        let oldHeartbeat = ExtensionCommunication.FinderSyncRuntimeHeartbeat(event: "launch", bundleIdentifier: "com.sorty.app.SortyFinderSync", path: preferredPath, reportedAt: Date().addingTimeInterval(-300))
        let freshHeartbeat = ExtensionCommunication.FinderSyncRuntimeHeartbeat(event: "launch", bundleIdentifier: "com.sorty.app.SortyFinderSync", path: preferredPath, reportedAt: Date())
        XCTAssertFalse(oldHeartbeat.isRecent)
        XCTAssertTrue(freshHeartbeat.isRecent)
    }

    func testFinderSyncDiagnosticsAndAutoRepairMatrix() {
        let freshHeartbeat = ExtensionCommunication.FinderSyncRuntimeHeartbeat(
            event: "launch",
            bundleIdentifier: "com.sorty.app.SortyFinderSync",
            path: preferredPath,
            reportedAt: Date()
        )
        let workspaceBuildPath = "/Users/test/Code Projects/Sorty/releases/Sorty.app/Contents/PlugIns/SortyFinderSync.appex"

        // Diagnostics state matrix.
        let registered = ExtensionCommunication.finderSyncDiagnostics(entries: [.init(path: preferredPath, isEnabled: true)], preferredPath: preferredPath, heartbeat: nil)
        XCTAssertEqual(registered.kind, .registered)
        XCTAssertTrue(registered.isOperational)
        XCTAssertEqual(registered.setupState, .registered)
        XCTAssertFalse(ExtensionCommunication.shouldAutoRepairFinderSync(diagnostics: registered, currentPath: preferredPath))
        XCTAssertTrue(ExtensionCommunication.shouldAutoRepairFinderSync(diagnostics: registered, currentPath: workspaceBuildPath))

        let verifiedByHeartbeat = ExtensionCommunication.finderSyncDiagnostics(entries: [.init(path: preferredPath, isEnabled: true)], preferredPath: preferredPath, heartbeat: freshHeartbeat)
        XCTAssertEqual(verifiedByHeartbeat.kind, .verified)
        XCTAssertEqual(verifiedByHeartbeat.setupState, .enabled)
        XCTAssertFalse(ExtensionCommunication.shouldAutoRepairFinderSync(diagnostics: verifiedByHeartbeat, currentPath: preferredPath))

        let verifiedByProcess = ExtensionCommunication.finderSyncDiagnostics(entries: [.init(path: preferredPath, isEnabled: true)], preferredPath: preferredPath, heartbeat: nil, runningProcessPath: preferredPath)
        XCTAssertEqual(verifiedByProcess.kind, .verified)
        XCTAssertEqual(verifiedByProcess.setupState, .enabled)

        let activeElsewhereEntry = ExtensionCommunication.finderSyncDiagnostics(entries: [.init(path: stalePath, isEnabled: true)], preferredPath: preferredPath, heartbeat: nil)
        XCTAssertEqual(activeElsewhereEntry.kind, .activeElsewhere)
        XCTAssertEqual(activeElsewhereEntry.activePath, stalePath)
        XCTAssertFalse(activeElsewhereEntry.isOperational)

        let activeElsewhereProcess = ExtensionCommunication.finderSyncDiagnostics(entries: [.init(path: preferredPath, isEnabled: true)], preferredPath: preferredPath, heartbeat: nil, runningProcessPath: stalePath)
        XCTAssertEqual(activeElsewhereProcess.kind, .activeElsewhere)
        XCTAssertEqual(activeElsewhereProcess.activePath, stalePath)

        let duplicateStale = ExtensionCommunication.finderSyncDiagnostics(
            entries: [.init(path: preferredPath, isEnabled: true), .init(path: stalePath, isEnabled: true)],
            preferredPath: preferredPath,
            heartbeat: nil
        )
        XCTAssertEqual(duplicateStale.kind, .needsCleanup)
        XCTAssertEqual(duplicateStale.problemPaths, [stalePath])
        XCTAssertFalse(duplicateStale.isOperational)

        let disabled = ExtensionCommunication.finderSyncDiagnostics(entries: [.init(path: preferredPath, isEnabled: false)], preferredPath: preferredPath, heartbeat: nil)
        XCTAssertEqual(disabled.kind, .disabled)
        XCTAssertFalse(disabled.isOperational)
        for current in [preferredPath, stalePath] {
            XCTAssertFalse(ExtensionCommunication.shouldAutoRepairFinderSync(diagnostics: disabled, currentPath: current))
        }

        XCTAssertEqual(ExtensionCommunication.finderSyncDiagnostics(entries: [], preferredPath: preferredPath, heartbeat: nil).kind, .notRegistered)
        XCTAssertEqual(ExtensionCommunication.finderSyncDiagnostics(entries: [], preferredPath: nil, heartbeat: nil).kind, .missing)
        XCTAssertEqual(ExtensionCommunication.finderSyncDiagnostics(entries: [.init(path: preferredPath, isEnabled: nil)], preferredPath: preferredPath, heartbeat: nil).kind, .indeterminate)
    }

    func testBackgroundAgentValidationAndPermissionProbes() throws {
        XCTAssertTrue(
            LoginItemManager.backgroundAgentConfigurationIssues(
                label: LoginItemManager.backgroundAgentServiceLabel,
                bundleProgram: LoginItemManager.backgroundAgentBundleProgram,
                mainAppServiceLabel: "com.sorty.app"
            ).isEmpty
        )
        XCTAssertTrue(
            LoginItemManager.backgroundAgentConfigurationIssues(
                label: "com.sorty.app",
                bundleProgram: "Contents/MacOS/Sorty",
                mainAppServiceLabel: "com.sorty.app"
            ).contains("Background agent label collides with the main app service label")
        )
        XCTAssertTrue(
            LoginItemManager.backgroundAgentConfigurationIssues(
                label: "",
                bundleProgram: "Contents/MacOS/Sorty",
                mainAppServiceLabel: "com.sorty.app"
            ).contains("Background agent label is missing")
        )
        XCTAssertTrue(
            LoginItemManager.backgroundAgentConfigurationIssues(
                label: LoginItemManager.backgroundAgentServiceLabel,
                bundleProgram: "MacOS/WrongApp",
                mainAppServiceLabel: "com.sorty.app"
            ).contains("Background agent BundleProgram must remain Contents/MacOS/Sorty")
        )

        // Finder automation permission targets read-only GetData, never OpenApplication.
        XCTAssertEqual(FinderAutomation.permissionEventClass, AEEventClass(kAECoreSuite))
        XCTAssertEqual(FinderAutomation.permissionEventID, AEEventID(kAEGetData))
        XCTAssertNotEqual(FinderAutomation.permissionEventID, AEEventID(kAEOpenApplication))

        // Full Disk Access probe reads an actual file and rejects missing paths.
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let readable = directory.appendingPathComponent("probe.txt")
        try Data("ok".utf8).write(to: readable)
        XCTAssertTrue(FullDiskAccessProbe.hasReadAccess(toAny: [readable.path]))
        XCTAssertFalse(FullDiskAccessProbe.hasReadAccess(toAny: [directory.appendingPathComponent("missing").path]))
    }
}
