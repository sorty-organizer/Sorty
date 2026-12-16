import XCTest
@testable import SortyLib
@testable import SortyCore
@testable import SortyLearnings

private final class ProfileImportTestKeychain: LearningsKeychainStore, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: String] = [:]

    func get(key: String) -> String? { lock.lock(); defer { lock.unlock() }; return values[key] }
    func itemStatus(key: String) -> LearningsKeyStatus { lock.lock(); defer { lock.unlock() }; return values[key] == nil ? .notFound : .found }
    func save(key: String, value: String) -> Bool { lock.lock(); defer { lock.unlock() }; values[key] = value; return true }
    func delete(key: String) -> Bool { lock.lock(); defer { lock.unlock() }; values.removeValue(forKey: key); return true }
}

@MainActor
final class LearningsManagerTests: XCTestCase {
    private var manager: LearningsManager!
    private var testDefaults: UserDefaults!
    private var testDefaultsSuiteName: String!

    override func setUp() async throws {
        testDefaultsSuiteName = "LearningsManagerTests.\(UUID().uuidString)"
        testDefaults = UserDefaults(suiteName: testDefaultsSuiteName)
        testDefaults.removePersistentDomain(forName: testDefaultsSuiteName)
        manager = LearningsManager(userDefaults: testDefaults)
        manager.currentProfile = LearningsProfile()
        manager.modelDirectories = []
        await manager.grantConsent()
    }

    override func tearDown() async throws {
        manager.modelDirectories = []
        manager = nil
        testDefaults.removePersistentDomain(forName: testDefaultsSuiteName)
        testDefaults = nil
        testDefaultsSuiteName = nil
    }

    // MARK: - Examples, Feedback & Local Inference

    func testLabeledExamplesAndRenameFeedbackConventions() async throws {
        manager.addLabeledExample(srcPath: "/Downloads/a.pdf", dstPath: "/Finance/a.pdf", action: .accept)
        manager.addLabeledExample(srcPath: "/Downloads/b.pdf", dstPath: "/Finance/b.pdf", action: .accept)
        manager.addLabeledExample(srcPath: "/test/r.txt", dstPath: "/test/r.txt", action: .reject)
        manager.addLabeledExample(srcPath: "/test/e.txt", dstPath: "/custom/e.txt", action: .edit)
        XCTAssertEqual(manager.currentProfile?.positiveExamples.count, 2)
        XCTAssertEqual(manager.currentProfile?.rejections.count, 1)
        XCTAssertEqual(manager.currentProfile?.corrections.count, 1)

        await manager.runLocalRuleInference()
        XCTAssertFalse(manager.currentProfile?.inferredRules.isEmpty ?? true)

        // Repeated rename feedback produces a folder-scoped convention; a matching rejection weakens only that convention.
        manager.currentProfile = LearningsProfile(consentGranted: true)
        manager.recordRenameFeedback(originalName: "scan-1.pdf", suggestedName: "2026-05-01 Acme Invoice.pdf", finalName: "2026-05-01 Acme Invoice.pdf", folderPath: "/Clients/Acme", action: .accept, confidence: 0.92)
        manager.recordRenameFeedback(originalName: "scan-2.pdf", suggestedName: "2026-06-02 Beta Invoice.pdf", finalName: "2026-06-02 Beta Invoice.pdf", folderPath: "/Clients/Acme", action: .edit, confidence: 0.81)
        XCTAssertTrue(manager.generatePromptContext(forFolder: "/Clients/Acme").contains("YYYY-MM-DD {name} Invoice.pdf"))
        XCTAssertFalse(manager.generatePromptContext(forFolder: "/Personal").contains("YYYY-MM-DD {name} Invoice.pdf"))

        manager.recordRenameFeedback(originalName: "scan-3.pdf", suggestedName: "2026-07-03 Gamma Invoice.pdf", finalName: nil, folderPath: "/Clients/Acme", action: .reject, confidence: 0.9)
        let weakened = manager.generatePromptContext(forFolder: "/Clients/Acme")
        XCTAssertFalse(weakened.contains("YYYY-MM-DD {name} Invoice.pdf"))
        XCTAssertFalse(weakened.contains("AVOID"))

        // Repeated .app rename rejections create a protected naming rule.
        for name in ["Export One.app", "Export Two.app"] {
            manager.recordRenameFeedback(originalName: name, suggestedName: "Renamed \(name)", finalName: nil, folderPath: "/Builds/Exports", action: .reject, confidence: 0.8)
        }
        XCTAssertTrue(manager.generatePromptContext(forFolder: "/Builds/Exports").contains("Never rename exported .app bundles in this folder"))
    }

    func testCorrectionInferenceMergeStrengtheningAndLegacyAvoidCleanup() async throws {
        // Post-organization changes & preview edits infer narrow folder-scoped rules; unattributed rejections never create avoid rules.
        let changes = ["clip-a.mov", "clip-b.mov"].map { DirectoryChange(originalPath: "/Projects/Media/\($0)", newPath: "/Projects/Footage/\($0)", wasAIOrganized: true) }
        let inferred = await LocalRuleInferenceEngine().inferRules(from: LearningsProfile(postOrganizationChanges: changes))
        let movRule = try XCTUnwrap(inferred.first { $0.pattern == ".*\\.mov$" })
        XCTAssertEqual(movRule.scope, .folder("/Projects"))
        XCTAssertTrue(movRule.explanation.contains("Footage"))

        let unattributed = await LocalRuleInferenceEngine().inferRules(from: LearningsProfile(rejections: [
            LabeledExample(srcPath: "/Projects/Media/one.mov", dstPath: "/Projects/Media/one.mov", action: .reject),
            LabeledExample(srcPath: "/Projects/Media/two.mov", dstPath: "/Projects/Media/two.mov", action: .reject),
        ]))
        XCTAssertFalse(unattributed.contains(where: \.isAvoidRule))

        // Re-inference merges into existing rule without duplicating and preserves user-disabled state; removes legacy local-avoid-*.
        var profile = LearningsProfile(consentGranted: true)
        profile.postOrganizationChanges = [
            DirectoryChange(originalPath: "/tmp/src/alpha.pdf", newPath: "/tmp/dest/Documents/alpha.pdf", wasAIOrganized: true),
            DirectoryChange(originalPath: "/tmp/src/beta.pdf", newPath: "/tmp/dest/Documents/beta.pdf", wasAIOrganized: true),
        ]
        profile.inferredRules = [InferredRule(id: "local-avoid-mov-old", pattern: ".*\\.mov$", template: "AVOID:Media/{filename}", explanation: "Legacy")]
        manager.currentProfile = profile
        await manager.runLocalRuleInference()

        XCTAssertFalse(manager.currentProfile?.inferredRules.contains { $0.id.hasPrefix("local-avoid-") } ?? true)
        let firstRule = try XCTUnwrap(manager.currentProfile?.inferredRules.first { $0.pattern == ".*\\.pdf$" })
        await manager.setRuleEnabled(ruleId: firstRule.id, enabled: false)
        manager.currentProfile?.postOrganizationChanges.append(DirectoryChange(originalPath: "/tmp/src/gamma.pdf", newPath: "/tmp/dest/Documents/gamma.pdf", wasAIOrganized: true))
        await manager.runLocalRuleInference()

        let matching = manager.currentProfile?.inferredRules.filter { "\($0.pattern)|\($0.template)" == "\(firstRule.pattern)|\(firstRule.template)" } ?? []
        XCTAssertEqual(matching.count, 1)
        XCTAssertEqual(matching[0].id, firstRule.id)
        XCTAssertGreaterThan(matching[0].supportCount, firstRule.supportCount)
        XCTAssertFalse(matching[0].isEnabled)
    }

    // MARK: - Rule Eligibility, Scoring, Lifecycle & Relevance

    func testRuleEligibilityConfidenceScoringAndAutoDisable() async {
        let now = Date()
        let active = InferredRule(pattern: ".*", template: "A/{filename}", explanation: "active")
        var disabled = active; disabled.isEnabled = false
        var rejected = active; rejected.status = .rejected
        var cooling = active; cooling.cooldownUntil = now.addingTimeInterval(3600)
        var expired = active; expired.cooldownUntil = now.addingTimeInterval(-3600)
        XCTAssertTrue(active.isEligible(at: now))
        XCTAssertFalse(disabled.isEligible(at: now))
        XCTAssertFalse(rejected.isEligible(at: now))
        XCTAssertFalse(cooling.isEligible(at: now))
        XCTAssertTrue(expired.isEligible(at: now))

        let proven = InferredRule(pattern: ".*\\.pdf$", template: "D/{filename}", priority: 60, explanation: "p", successCount: 10, failureCount: 0, supportCount: 5)
        let unused = InferredRule(pattern: ".*\\.pdf$", template: "M/{filename}", priority: 60, explanation: "u", supportCount: 5)
        let failing = InferredRule(pattern: ".*\\.pdf$", template: "A/{filename}", priority: 60, explanation: "f", successCount: 0, failureCount: 10, supportCount: 5)
        XCTAssertGreaterThan(proven.effectiveConfidence(at: now), unused.effectiveConfidence(at: now))
        XCTAssertGreaterThan(unused.effectiveConfidence(at: now), failing.effectiveConfidence(at: now))

        let stale = InferredRule(pattern: ".*", template: "B/{filename}", priority: 60, explanation: "s", lastAppliedAt: now.addingTimeInterval(-120 * 86_400))
        let fresh = InferredRule(pattern: ".*", template: "B/{filename}", priority: 60, explanation: "f", lastAppliedAt: now)
        XCTAssertLessThan(stale.effectiveConfidence(), fresh.effectiveConfidence())

        let avoid = InferredRule(pattern: ".*\\.png$", template: "AVOID:Documents/{filename}", priority: -35, explanation: "avoid")
        XCTAssertTrue(avoid.isAvoidRule)
        XCTAssertEqual(avoid.avoidedFolderName, "Documents")

        // Pending approval -> reject cooldown -> approve clears cooldown; auto-disable on high failure rate.
        let ruleID = UUID().uuidString
        var profile = LearningsProfile(consentGranted: true)
        profile.inferredRules = [
            InferredRule(id: ruleID, pattern: ".*\\.csv$", template: "Data/{filename}", priority: 50, explanation: "CSV rule", status: .pendingApproval),
            InferredRule(id: "fail-rule", pattern: ".*\\.txt$", template: "Text/{filename}", priority: 50, explanation: "Text", successCount: 1, failureCount: 0),
        ]
        manager.currentProfile = profile
        XCTAssertFalse(manager.getActiveRules().contains { $0.id == ruleID })
        XCTAssertTrue(manager.generatePromptContext().contains("awaiting approval"))

        await manager.rejectRule(ruleId: ruleID, cooldownDays: 7)
        XCTAssertEqual(manager.currentProfile?.inferredRules.first { $0.id == ruleID }?.status, .cooldown)
        await manager.approveRule(ruleId: ruleID)
        let approved = manager.currentProfile?.inferredRules.first { $0.id == ruleID }
        XCTAssertEqual(approved?.status, .active)
        XCTAssertNil(approved?.cooldownUntil)

        for _ in 0..<5 { manager.recordRuleFailure(ruleId: "fail-rule") }
        XCTAssertFalse(manager.currentProfile?.inferredRules.first { $0.id == "fail-rule" }?.isEnabled ?? true)
    }

    func testScopingStrengthFloorRelevanceBoostAndPrivacyConsent() async {
        // Path overlap rejects sibling prefix matches and normalizes nested paths.
        XCTAssertFalse(LearningsManager.foldersOverlap("/Users/test/WorkBackup", "/Users/test/Work"))
        XCTAssertTrue(LearningsManager.foldersOverlap("/Users/test/Work/Sub", "/Users/test/Work"))
        XCTAssertTrue(LearningsManager.isPath("/Users/test/Work/Sub/../Sub", withinOrEqualTo: "/Users/test/Work"))

        // Substring false positive guard ("moved" != .mov).
        let movedRule = InferredRule(pattern: ".*", template: "{category}/{filename}", priority: 10, explanation: "User moved file")
        XCTAssertEqual(LearningsManager.ruleRelevanceBoost(movedRule, fileNames: ["clip.mov"]), 0)

        // Strength floor keeps top 5 + batch-relevant lower-priority rule wins a slot + persona/folder scoping.
        let personaID = UUID()
        var profile = LearningsProfile(consentGranted: true)
        profile.inferredRules = (0..<8).map { i in
            InferredRule(id: "r-\(i)", pattern: ".*\\.misc\(i)$", template: "M\(i)/{filename}", priority: 50, explanation: "Misc \(i)", status: .active)
        } + [
            InferredRule(id: "r-invoice", pattern: "Invoice.*\\.pdf$", template: "Finance/{filename}", priority: 48, explanation: "Organize invoices by year", status: .active),
            InferredRule(id: "r-work", pattern: ".*\\.bak$", template: "Backup/{filename}", priority: 95, explanation: "Backup dumps", scope: .folder("/Users/test/WorkBackup"), status: .active),
            InferredRule(id: "r-persona", pattern: ".*\\.doc$", template: "Persona/{filename}", priority: 95, explanation: "Persona rule", scope: .activePersona(personaID), status: .active),
        ]
        profile.sessions = [
            OrganizationSession(folderPath: "/Users/test/Work/Sub", folderPatterns: [.init(relativePath: "Invoices", folderName: "Invoices", fileCount: 4, fileExtensions: ["pdf"])], reaction: .accepted),
            OrganizationSession(folderPath: "/Users/test/WorkBackup", folderPatterns: [.init(relativePath: "BackupDumps", folderName: "BackupDumps", fileCount: 4, fileExtensions: ["bak"])], reaction: .accepted),
        ]
        manager.currentProfile = profile
        manager.learningStrength = 0

        XCTAssertEqual(manager.getActiveRules(forFolder: "/Users/test/Work").count, 5)
        let workCtx = manager.generatePromptContext(forFolder: "/Users/test/Work", fileNames: ["Invoice_2026.pdf"])
        XCTAssertTrue(workCtx.contains("Organize invoices by year"))
        XCTAssertTrue(workCtx.contains("Invoices"))
        XCTAssertFalse(workCtx.contains("BackupDumps"))
        XCTAssertFalse(workCtx.contains("Persona rule"))

        let personaCtx = manager.generatePromptContext(forFolder: "/Users/test/Work", personaId: personaID)
        XCTAssertTrue(personaCtx.contains("Persona rule"))

        // Withdrawing consent clears prompt context and updates summary state.
        await manager.withdrawConsent()
        XCTAssertTrue(manager.generatePromptContext().isEmpty)
        XCTAssertEqual(manager.summary.state, .noConsent)
    }

    // MARK: - Exclusions, Retention & Delete-All

    func testExclusionsPruneHistoryAndRetentionPreservesOpaqueEvidence() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let expiredEx = LabeledExample(id: "exp", srcPath: "/old.txt", dstPath: "/Archive/old.txt", timestamp: now.addingTimeInterval(-40 * 86_400))
        let freshEx = LabeledExample(id: "fresh", srcPath: "/Users/test/Documents/new.txt", dstPath: "/Archive/new.txt", timestamp: now.addingTimeInterval(-5 * 86_400))
        let tempEx = LabeledExample(id: "temp", srcPath: "/Users/test/Temp/file.txt", dstPath: "/Archive/file.txt", timestamp: now)

        var profile = LearningsProfile(consentGranted: true)
        profile.positiveExamples = [expiredEx, freshEx, tempEx]
        profile.inferredRules = [
            InferredRule(pattern: "old", template: "A/{filename}", exampleIds: [expiredEx.id], explanation: "Expired"),
            InferredRule(pattern: "temp", template: "A/{filename}", exampleIds: [tempEx.id], explanation: "Temp"),
            InferredRule(pattern: "opaque", template: "F/{filename}", explanation: "LLM opaque", evidenceIds: ["Example prose"]),
        ]
        profile.regenerationPreferenceEvidence = [
            RegenerationPreferenceEvidence(id: "old-regen", timestamp: now.addingTimeInterval(-40 * 86_400), folderPath: "/Old", acceptedVersion: 2, attempts: []),
            RegenerationPreferenceEvidence(id: "new-regen", timestamp: now.addingTimeInterval(-2 * 86_400), folderPath: "/New", acceptedVersion: 2, attempts: []),
        ]
        manager.currentProfile = profile

        // Exclusion normalization, case-insensitive dedupe, pruning, and ignore on future writes.
        await manager.addLearningExclusion("  ./Temp//  ")
        await manager.addLearningExclusion("temp")
        XCTAssertEqual(manager.currentProfile?.learningExclusionPatterns, ["Temp"])
        XCTAssertFalse(manager.currentProfile?.positiveExamples.contains { $0.id == "temp" } ?? true)
        XCTAssertFalse(manager.currentProfile?.inferredRules.contains { $0.pattern == "temp" } ?? true)
        manager.addLabeledExample(srcPath: "/Users/test/Temp/ignored.txt", dstPath: "/Archive/ignored.txt", action: .accept)
        XCTAssertFalse(manager.currentProfile?.positiveExamples.contains { $0.srcPath.contains("Temp") } ?? true)

        // Retention removes expired records & dependent rules while preserving opaque-evidence rules.
        manager.dataRetentionDays = 30
        await manager.applyDataRetentionPolicy(now: now)
        XCTAssertEqual(manager.currentProfile?.positiveExamples.map(\.id), ["fresh"])
        XCTAssertEqual(manager.currentProfile?.inferredRules.map(\.pattern), ["opaque"])
        XCTAssertEqual(manager.currentProfile?.regenerationPreferenceEvidence.map(\.id), ["new-regen"])

        // deleteStoredFiles wipes the entire learnings directory recursively.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("LearningsDel-\(UUID().uuidString)", isDirectory: true)
        let nested = dir.appendingPathComponent("Jobs/pending.json")
        try FileManager.default.createDirectory(at: nested.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("sensitive".utf8).write(to: nested)
        try LearningsFileManager.deleteStoredFiles(fileManager: .default, directory: dir)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.path))
    }

    // MARK: - Profile Archive Export / Import & Integrity

    func testProfileArchiveExportImportMergeAndTamperRejection() async throws {
        let storageDir = FileManager.default.temporaryDirectory.appendingPathComponent("SortyImport-\(UUID().uuidString)")
        let prevKeychain = LearningsKeychain.shared
        LearningsFileManager.storageDirectoryOverride = storageDir
        LearningsKeychain.shared = ProfileImportTestKeychain()
        defer {
            try? LearningsFileManager.deleteAllData()
            LearningsFileManager.storageDirectoryOverride = nil
            LearningsKeychain.shared = prevKeychain
        }

        var exported = LearningsProfile(consentGranted: false)
        exported.corrections = [LabeledExample(id: "imp-1", srcPath: "/Downloads/draft.txt", dstPath: "/Projects/draft.txt", action: .edit)]
        manager.currentProfile = exported
        manager.learningStrength = 0.7
        manager.dataRetentionDays = 90
        let archiveData = try manager.makeProfileArchiveData(appVersion: "1.2.3", buildVersion: "456")

        // Tampering with profile payload without updating SHA-256 digest must fail with .inconsistentArchive.
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        let archive = try dec.decode(LearningsProfileArchive.self, from: archiveData)
        XCTAssertEqual(archive.schemaVersion, 2)
        XCTAssertEqual(archive.profileDigestSHA256.count, 64)
        var tamperedProfile = archive.profile
        tamperedProfile.positiveExamples.append(LabeledExample(srcPath: "/b.txt", dstPath: "/A/b.txt"))
        let tampered = LearningsProfileArchive(
            schemaVersion: archive.schemaVersion, exportedAt: archive.exportedAt, appVersion: archive.appVersion,
            buildVersion: archive.buildVersion, profileCreatedAt: archive.profileCreatedAt, summary: archive.summary,
            settings: archive.settings, profileDigestSHA256: archive.profileDigestSHA256, profile: tamperedProfile
        )
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        do {
            _ = try await manager.importProfile(data: enc.encode(tampered))
            XCTFail("Expected integrity failure")
        } catch LearningsProfileTransferError.inconsistentArchive {
        }

        // Valid import merges with existing records, restores settings, and preserves existing consent.
        var existing = LearningsProfile(consentGranted: true, consentDate: Date())
        existing.positiveExamples = [LabeledExample(id: "ext-1", srcPath: "/Desktop/a.jpg", dstPath: "/Photos/a.jpg")]
        manager.currentProfile = existing
        manager.learningStrength = 0.2
        let result = try await manager.importProfile(data: archiveData)
        XCTAssertEqual(result.importedRecordCount, 1)
        XCTAssertEqual(manager.currentProfile?.corrections.first?.id, "imp-1")
        XCTAssertEqual(manager.currentProfile?.positiveExamples.first?.id, "ext-1")
        XCTAssertEqual(manager.currentProfile?.consentGranted, true)
        XCTAssertEqual(manager.learningStrength, 0.7)
    }

    // MARK: - Model Directories

    func testModelDirectoryManagementSelectionAndFailedRescanPreservation() async throws {
        let dirA = FileManager.default.temporaryDirectory.appendingPathComponent("RefA-\(UUID().uuidString)", isDirectory: true)
        let dirB = FileManager.default.temporaryDirectory.appendingPathComponent("RefB-\(UUID().uuidString)", isDirectory: true)
        let dirC = FileManager.default.temporaryDirectory.appendingPathComponent("RefC-\(UUID().uuidString)", isDirectory: true)
        for d in [dirA, dirB, dirC] { try FileManager.default.createDirectory(at: d.appendingPathComponent("Projects"), withIntermediateDirectories: true) }
        defer { [dirA, dirB, dirC].forEach { try? FileManager.default.removeItem(at: $0) } }

        XCTAssertTrue(manager.addModelDirectory(path: dirA.path))
        XCTAssertFalse(manager.addModelDirectory(path: dirA.path))
        let idA = try XCTUnwrap(manager.modelDirectories.first?.id)
        await manager.rescanModelDirectory(id: idA)
        let goodSnapshot = try XCTUnwrap(manager.modelDirectories.first?.scanSnapshot)
        try FileManager.default.removeItem(at: dirA)
        await manager.rescanModelDirectory(id: idA)
        XCTAssertEqual(manager.modelDirectories.first?.scanSnapshot, goodSnapshot)

        // Selection chooses at most 2 deterministic relevant snapshots and skips unrelated/disabled/v1.
        func makeRef(_ id: String, url: URL, cat: FileCategory, ext: String, enabled: Bool = true, version: Int = ReferenceDirectorySnapshot.currentVersion) -> ReferenceModelDirectory {
            ReferenceModelDirectory(
                id: id, path: url.path, displayName: id, isEnabled: enabled,
                scanSnapshot: ReferenceDirectorySnapshot(version: version, scannedAt: Date(), folderHierarchy: [], namingConventions: [], fileCategoryDistribution: [cat: 3], fileExtensionDistribution: [ext: 3], totalFolderCount: 1, totalFileCount: 3)
            )
        }
        manager.modelDirectories = [
            makeRef("charlie", url: dirB, cat: .photo, ext: "jpg"),
            makeRef("alpha", url: dirB, cat: .photo, ext: "jpg"),
            makeRef("bravo", url: dirC, cat: .photo, ext: "jpg"),
            makeRef("disabled", url: dirC, cat: .photo, ext: "jpg", enabled: false),
            makeRef("legacy", url: dirC, cat: .photo, ext: "jpg", version: 1),
            makeRef("music", url: dirC, cat: .music, ext: "mp3"),
        ]
        let photoSel = try XCTUnwrap(manager.selectModelDirectoryContext(for: [FileItem(path: "/in/a.jpg", name: "a", extension: "jpg")]))
        XCTAssertEqual(photoSel.directoryIDs, ["alpha", "bravo"])
        XCTAssertNil(manager.selectModelDirectoryContext(for: [FileItem(path: "/in/doc.pdf", name: "doc", extension: "pdf")]))
    }

    // MARK: - Regeneration Diffing, Exclusion Monitor, Session Feedback & Observer

    func testRegenerationPreferenceDifferAndTwoRunInferenceThreshold() async throws {
        let file = FileItem(id: UUID(), path: "/Downloads/report.pdf", name: "report", extension: "pdf")
        let unorg = OrganizationPlan(unorganizedFiles: [file], version: 1)
        let rejected = OrganizationPlan(suggestions: [FolderSuggestion(folderName: "Documents", files: [file])], version: 2)
        let accepted = OrganizationPlan(suggestions: [FolderSuggestion(folderName: "Work", subfolders: [FolderSuggestion(folderName: "Reports", files: [file])])], version: 3)

        XCTAssertNil(PlanPreferenceDiffer.compare(rejectedPlans: [accepted], acceptedPlan: accepted, folderPath: "/Downloads"))
        let evidence = try XCTUnwrap(PlanPreferenceDiffer.compare(rejectedPlans: [unorg, rejected], acceptedPlan: accepted, folderPath: "/Downloads"))
        XCTAssertEqual(evidence.attempts.count, 2)
        XCTAssertTrue(evidence.attempts[0].fileChanges[0].wasRejectedAsUnorganized)
        XCTAssertEqual(evidence.attempts[1].fileChanges[0].acceptedDestination, "Work/Reports")

        // Local inference requires 2 separate runs of regeneration evidence.
        let singleChange = evidence.attempts[1]
        let run1 = RegenerationPreferenceEvidence(id: "r1", folderPath: "/Downloads", acceptedVersion: 3, attempts: [singleChange])
        let run2 = RegenerationPreferenceEvidence(id: "r2", folderPath: "/Downloads", acceptedVersion: 3, attempts: [singleChange])
        let engine = LocalRuleInferenceEngine()
        let oneRunRules = await engine.inferRules(from: LearningsProfile(regenerationPreferenceEvidence: [run1]))
        let twoRunRules = await engine.inferRules(from: LearningsProfile(regenerationPreferenceEvidence: [run1, run2]))
        XCTAssertFalse(oneRunRules.contains { $0.id.hasPrefix("local-regeneration-") })
        XCTAssertEqual(twoRunRules.first { $0.id.hasPrefix("local-regeneration-") }?.template, "Work/Reports/{filename}")

        // Legacy profile without regenerationPreferenceEvidence key decodes cleanly.
        var dict = try XCTUnwrap(JSONSerialization.jsonObject(with: try JSONEncoder().encode(LearningsProfile())) as? [String: Any])
        dict.removeValue(forKey: "regenerationPreferenceEvidence")
        XCTAssertTrue(try JSONDecoder().decode(LearningsProfile.self, from: JSONSerialization.data(withJSONObject: dict)).regenerationPreferenceEvidence.isEmpty)
    }

    func testRunExclusionInstructionsMonitorFeedbackAndContinuousObserver() async throws {
        // One-run exclusion phrase detection.
        XCTAssertTrue(LearningsManager.instructionsExcludeCurrentRun("Don't learn from this organization"))
        XCTAssertTrue(LearningsManager.instructionsExcludeCurrentRun("Skip learning for this rename"))
        XCTAssertFalse(LearningsManager.instructionsExcludeCurrentRun("Don't learn from moves in my Temp folder"))

        // LearningExclusionMonitor warns on 3/5 exclusions and respects cooldown.
        let monitor = LearningExclusionMonitor(userDefaults: testDefaults)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        for excluded in [true, false, true, false] {
            XCTAssertNil(monitor.recordDecision(wasExcluded: excluded, reviewTarget: .persona, now: now))
        }
        let concern = monitor.recordDecision(wasExcluded: true, reviewTarget: .instructions, now: now)
        XCTAssertEqual(concern?.excludedRunCount, 3)
        XCTAssertEqual(concern?.reviewTarget, .persona)
        XCTAssertNil(monitor.recordDecision(wasExcluded: true, reviewTarget: .persona, now: now.addingTimeInterval(60)))

        // ContinuousLearningObserver: unreviewed expiry does not reinforce until explicit feedback; excluded run/instruction skips session.
        let historyDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: historyDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: historyDir) }
        let history = OrganizationHistory(userDefaults: testDefaults, storageDirectory: historyDir)
        await history.loadPersistedState()
        let observer = ContinuousLearningObserver(learningsManager: manager, history: history)

        let rule = InferredRule(id: "rule-inv", pattern: ".*\\.pdf$", template: "/Users/test/Finance/{filename}", priority: 90, explanation: "Invoices")
        manager.currentProfile?.inferredRules = [rule]
        let op = FileSystemManager.FileOperation(type: .moveFile, sourcePath: "/Users/test/Downloads/inv.pdf", destinationPath: "/Users/test/Finance/inv.pdf")
        observer.startSession(folderPath: "/Users/test", historyEntryId: "h-1", operations: [op])
        observer.recordRuleApplication(destinationPath: "/Users/test/Finance/inv.pdf", ruleId: rule.id)
        await Task.yield()
        observer.endSession()
        observer.handleMonitoringWindowExpired(for: "/Users/test")
        XCTAssertEqual(manager.currentProfile?.positiveExamples.count, 0)
        XCTAssertEqual(manager.currentProfile?.inferredRules.first?.successCount, 0)

        manager.recordSessionOutcomeFeedback(sessionId: "h-1", outcome: .useful, reason: "Great")
        observer.handleMonitoringWindowExpired(for: "/Users/test")
        XCTAssertEqual(manager.currentProfile?.positiveExamples.count, 1)
        XCTAssertEqual(manager.currentProfile?.inferredRules.first?.successCount, 1)

        // Not-useful feedback creates steering prompt; paused ignores feedback.
        manager.currentProfile?.sessions.append(OrganizationSession(id: "s-2", folderPath: "/Work", reaction: .inProgress))
        manager.recordSessionOutcomeFeedback(sessionId: "s-2", outcome: .notUseful, folderPath: "/Work", reason: "Wrong folders")
        XCTAssertTrue(manager.currentProfile?.steeringPrompts.contains { $0.prompt.contains("Wrong folders") && $0.sessionId == "s-2" } ?? false)

        manager.sessionLearningPaused = true
        manager.currentProfile?.sessions.append(OrganizationSession(id: "s-3", folderPath: "/Work", reaction: .inProgress))
        manager.recordSessionOutcomeFeedback(sessionId: "s-3", outcome: .useful, folderPath: "/Work")
        XCTAssertEqual(manager.currentProfile?.sessions.first { $0.id == "s-3" }?.reaction, .inProgress)
        manager.sessionLearningPaused = false

        // Excluded run / instruction discards open session.
        let beforeCount = manager.currentProfile?.sessions.count ?? 0
        observer.startSession(folderPath: "/Users/test", historyEntryId: "h-ex", learningExcluded: true)
        XCTAssertEqual(manager.currentProfile?.sessions.count, beforeCount)
        observer.startSession(folderPath: "/Users/test", historyEntryId: "h-open")
        observer.trackAdditionalInstruction("Don't learn from this organization", forFolder: "/Users/test")
        XCTAssertNil(observer.currentSession)
        XCTAssertEqual(manager.currentProfile?.sessions.count, beforeCount)

        // Inline learning moment once-per-session & feedback draft validation.
        let moment = InlineLearningMoment(sessionId: "m-1", folderPath: "/Projects", prompt: "Where?", options: ["A", "B"], kind: .folderPlacement)
        observer.pendingLearningMoment = moment
        XCTAssertEqual(observer.consumePendingLearningMoment()?.id, moment.id)
        observer.pendingLearningMoment = moment
        XCTAssertNil(observer.consumePendingLearningMoment())

        var draft = SessionFeedbackDraft(outcome: .notUseful)
        XCTAssertFalse(draft.canSubmit)
        draft.selectedChip = "Wrong folders"
        XCTAssertTrue(draft.canSubmit)
        draft.freeText = "  split my invoices  "
        XCTAssertEqual(draft.resolvedReason, "split my invoices")
    }

    func testFileLearningsAttributionResolverAndFileCategories() {
        let pdf = FileItem(path: "/tmp/Invoices/receipt-2026.pdf", name: "receipt-2026", extension: "pdf", size: 2048)
        XCTAssertFalse(FileLearningsAttributionResolver.resolve(file: pdf, suggestion: FolderSuggestion(folderName: "Invoices", files: [pdf]), profile: LearningsProfile()).hasContent)

        let directRule = InferredRule(id: "r-1", pattern: ".*\\.pdf$", template: "Invoices/{filename}", priority: 85, explanation: "PDF receipts", supportCount: 4, evidenceIds: ["Moved PDFs"], evidenceDescription: "Moved PDFs")
        let profile = LearningsProfile(inferredRules: [directRule])

        let direct = FileLearningsAttributionResolver.resolve(file: pdf, suggestion: FolderSuggestion(folderName: "Invoices", files: [pdf], ruleId: "r-1"), profile: profile)
        XCTAssertEqual(direct.scope, LearningsAttributionScope.fileRuleMatch)
        XCTAssertEqual(direct.items.filter { $0.kind == LearningsAttributionKind.ruleEvidence }.count, 1)

        let tagged = FileLearningsAttributionResolver.resolve(file: pdf, suggestion: FolderSuggestion(folderName: "Invoices", files: [pdf], semanticTags: ["rule:r-1"]), profile: profile)
        XCTAssertEqual(tagged.rule?.id, "r-1")

        let heuristic = FileLearningsAttributionResolver.resolve(file: pdf, suggestion: FolderSuggestion(folderName: "Invoices", files: [pdf]), profile: profile)
        XCTAssertEqual(heuristic.rule?.id, "r-1")

        XCTAssertEqual(FileCategory.from(extension: "JPEG"), .photo)
        XCTAssertEqual(FileCategory.from(extension: "mp3"), .music)
        XCTAssertEqual(FileCategory.from(extension: "pdf"), .document)
        XCTAssertEqual(FileCategory.from(extension: "xyz"), .other)
    }
}
