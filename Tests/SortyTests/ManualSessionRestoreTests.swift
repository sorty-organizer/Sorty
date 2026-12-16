import XCTest
@testable import SortyCore
@testable import SortyLib
@testable import SortyOrganizer

/// Restart recovery for Full Disk Access relaunch: ready/completed/interrupted sessions,
/// legacy prompt-marker sanitization, write coalescing, and stale/corrupt snapshot guards.
@MainActor
final class ManualSessionRestoreTests: XCTestCase {
    private var tempDirectory: URL!
    private var sessionURL: URL!

    override func setUp() async throws {
        tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ManualSessionRestore-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
        sessionURL = tempDirectory.appendingPathComponent("ManualSession.json")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: tempDirectory)
        tempDirectory = nil
        sessionURL = nil
    }

    private func makeOrganizer() -> FolderOrganizer {
        let organizer = FolderOrganizer()
        organizer.isManualSessionPersistenceEnabled = true
        organizer.manualSessionURLForTesting = sessionURL
        return organizer
    }

    private func makePlan() -> OrganizationPlan {
        OrganizationPlan(suggestions: [FolderSuggestion(folderName: "Receipts", files: [])], notes: "test plan")
    }

    func testStateRoundTripsSelectedDirectoryResetAndDisabledDefault() async {
        // Disabled by default.
        let defaultOrg = FolderOrganizer()
        XCTAssertFalse(defaultOrg.isManualSessionPersistenceEnabled)
        defaultOrg.persistManualSession(directory: tempDirectory, plan: makePlan(), stateHint: .ready, instructions: "")
        let defaultRestored = await defaultOrg.restorePersistedManualSession()
        XCTAssertNil(defaultRestored)

        // Ready plan round-trips with directory, state, and instructions; reset clears file.
        let plan = makePlan()
        let writer = makeOrganizer()
        writer.persistManualSession(directory: tempDirectory, plan: plan, stateHint: .ready, instructions: "sort receipts")
        let ready = makeOrganizer()
        let restoredReady = await ready.restorePersistedManualSession()
        XCTAssertEqual(restoredReady?.standardizedFileURL.path, tempDirectory.standardizedFileURL.path)
        XCTAssertEqual(ready.currentDirectory?.standardizedFileURL.path, tempDirectory.standardizedFileURL.path)
        XCTAssertEqual(ready.currentPlan?.id, plan.id)
        XCTAssertEqual(ready.state, .ready)
        XCTAssertEqual(ready.customInstructions, "sort receipts")

        writer.reset()
        XCTAssertFalse(FileManager.default.fileExists(atPath: sessionURL.path))
        let afterReset = await makeOrganizer().restorePersistedManualSession()
        XCTAssertNil(afterReset)

        // Interrupted, completed, and selected-directory-only states.
        writer.persistManualSession(directory: tempDirectory, plan: nil, stateHint: .interrupted, instructions: "")
        let interrupted = makeOrganizer()
        let restoredInterrupted = await interrupted.restorePersistedManualSession()
        XCTAssertNotNil(restoredInterrupted)
        XCTAssertNil(interrupted.currentPlan)
        XCTAssertEqual(interrupted.state, .idle)

        writer.persistManualSession(directory: tempDirectory, plan: plan, stateHint: .completed, instructions: "")
        let completed = makeOrganizer()
        _ = await completed.restorePersistedManualSession()
        XCTAssertEqual(completed.state, .completed)
        XCTAssertEqual(completed.currentPlan?.id, plan.id)

        writer.persistSelectedDirectoryForRestart(tempDirectory)
        let dirOnly = makeOrganizer()
        let restoredDirOnly = await dirOnly.restorePersistedManualSession()
        XCTAssertNotNil(restoredDirOnly)
        XCTAssertNil(dirOnly.currentPlan)
        XCTAssertEqual(dirOnly.state, .idle)
    }

    func testLiveOrganizeRunAndLegacyVsVersionedInstructionSanitization() async throws {
        // Live organize run saves only direct user instructions; reset keeps user instructions intact.
        let organizer = makeOrganizer()
        try Data("Receipt".utf8).write(to: tempDirectory.appendingPathComponent("receipt.txt"))
        let config = AIConfig(provider: .openAI, apiKey: "test", model: "gpt-4o")
        try await organizer.configure(with: config)
        let client = MockAIClient(config: config)
        await client.setHandler { files in
            OrganizationPlan(suggestions: [FolderSuggestion(folderName: "Receipts", files: files, reasoning: "Receipts")])
        }
        organizer.setAIClientForTesting(client)
        try await organizer.organize(directory: tempDirectory, customPrompt: "sort receipts")

        let relaunched = makeOrganizer()
        _ = await relaunched.restorePersistedManualSession()
        XCTAssertEqual(relaunched.customInstructions, "sort receipts")
        XCTAssertEqual(relaunched.state, .ready)
        relaunched.reset()
        XCTAssertEqual(relaunched.customInstructions, "sort receipts")

        // Legacy unversioned snapshots strip generated context blocks; versioned snapshots preserve literal markers.
        let exclusion = "IMPORTANT: The following patterns are STRICTLY EXCLUDED and must NOT be moved, renamed, or modified:"
        let legacyCases: [(String, String)] = [
            ("<user_instructions>\nsort receipts\n</user_instructions>\n\n" + exclusion + "\n- private", "sort receipts"),
            ("<user_instructions>\n<user_instructions>\nsort receipts\n</user_instructions>\n" + exclusion + "\n</user_instructions>", "sort receipts"),
            ("<user_instructions>\n" + exclusion + "\n- private\n</user_instructions>", ""),
            (exclusion + "\n- private", ""),
            ("## SOURCE FOLDER CONTEXT\nInternal file inventory", ""),
            ("## ORGANIZATION LOCATIONS\nApproved storage", ""),
            ("DUPLICATE FILES DETECTED:\nInternal duplicate list", ""),
            ("sort receipts", "sort receipts")
        ]
        for (leaked, expected) in legacyCases {
            let writer = makeOrganizer()
            writer.persistManualSession(directory: tempDirectory, plan: makePlan(), stateHint: .ready, instructions: leaked)
            var snapshot = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: sessionURL)) as? [String: Any])
            snapshot.removeValue(forKey: "instructionsFormatVersion")
            try JSONSerialization.data(withJSONObject: snapshot).write(to: sessionURL)

            let reader = makeOrganizer()
            _ = await reader.restorePersistedManualSession()
            XCTAssertEqual(reader.customInstructions, expected)
        }

        let literalMarkers = "  Keep <user_instructions> as a filename.\n## SOURCE FOLDER CONTEXT is my folder name.  "
        let versionedWriter = makeOrganizer()
        versionedWriter.persistManualSession(directory: tempDirectory, plan: makePlan(), stateHint: .ready, instructions: literalMarkers)
        let versionedReader = makeOrganizer()
        _ = await versionedReader.restorePersistedManualSession()
        XCTAssertEqual(versionedReader.customInstructions, literalMarkers)
    }

    func testCoalescingMissingDirectoryActiveWorkGuardAndCorruptSnapshot() async throws {
        let organizer = makeOrganizer()
        let plan = makePlan()
        organizer.persistManualSession(directory: tempDirectory, plan: plan, stateHint: .ready, instructions: "sort receipts")
        let firstData = try Data(contentsOf: sessionURL)

        try await Task.sleep(for: .milliseconds(20))
        organizer.persistManualSession(directory: tempDirectory, plan: plan, stateHint: .ready, instructions: "sort receipts")
        XCTAssertEqual(try Data(contentsOf: sessionURL), firstData)

        organizer.persistManualSession(directory: tempDirectory, plan: plan, stateHint: .completed, instructions: "sort receipts")
        XCTAssertNotEqual(try Data(contentsOf: sessionURL), firstData)

        // Restore must not clobber active work.
        let active = makeOrganizer()
        active.currentDirectory = tempDirectory
        let clobbered = await active.restorePersistedManualSession()
        XCTAssertNil(clobbered)
        XCTAssertNil(active.currentPlan)

        // Missing directory discards snapshot file.
        let missing = tempDirectory.appendingPathComponent("gone-\(UUID().uuidString)")
        organizer.persistManualSession(directory: missing, plan: makePlan(), stateHint: .ready, instructions: "")
        let missingReader = makeOrganizer()
        let restoredMissing = await missingReader.restorePersistedManualSession()
        XCTAssertNil(restoredMissing)
        XCTAssertNil(missingReader.currentDirectory)
        XCTAssertFalse(FileManager.default.fileExists(atPath: sessionURL.path))

        // Corrupt JSON returns nil cleanly.
        try Data("not-json".utf8).write(to: sessionURL)
        let corruptReader = makeOrganizer()
        let restoredCorrupt = await corruptReader.restorePersistedManualSession()
        XCTAssertNil(restoredCorrupt)
        XCTAssertNil(corruptReader.currentDirectory)
    }
}
