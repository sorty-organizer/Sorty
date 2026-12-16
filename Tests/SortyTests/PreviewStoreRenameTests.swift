import Combine
import XCTest
@testable import SortyCore
@testable import SortyLearnings
@testable import SortyLib
@testable import SortyPreviewUI

@MainActor
final class PreviewStoreRenameTests: XCTestCase {
    private func makeFile(_ name: String, ext: String = "txt", folder: String = "/tmp") -> FileItem {
        FileItem(path: "\(folder)/\(name).\(ext)", name: name, extension: ext, size: 100, isDirectory: false)
    }

    func testRenameSanitizationDuplicatesUserCreditNoOpAndRejectReapply() {
        let fileA = makeFile("draft_a")
        let fileB = makeFile("draft_b")
        let noopFile = makeFile("notes")
        let folder = FolderSuggestion(folderName: "Docs", files: [fileA, fileB, noopFile])
        let store = PreviewStore(plan: OrganizationPlan(suggestions: [folder]))

        store.updateRename(fileID: fileA.id, folderID: folder.id, newName: "  final:name.pdf  ", isUserEdited: true)
        XCTAssertEqual(store.plan.suggestions[0].renameMapping(for: fileA)?.suggestedName, "final-name.txt")
        XCTAssertEqual(store.plan.suggestions[0].renameMapping(for: fileA)?.isUserEdited, true)

        // Duplicate target allowed; AI regeneration clears user-edit flag.
        store.updateRename(fileID: fileB.id, folderID: folder.id, newName: "final-name.txt")
        XCTAssertEqual(store.plan.suggestions[0].renameMapping(for: fileB)?.suggestedName, "final-name.txt")
        store.updateRename(fileID: fileA.id, folderID: folder.id, newName: "regenerated.txt")
        XCTAssertNil(store.plan.suggestions[0].renameMapping(for: fileA)?.isUserEdited)

        // No-op rename does not create a mapping.
        store.updateRename(fileID: noopFile.id, folderID: folder.id, newName: "notes.txt")
        XCTAssertNil(store.plan.suggestions[0].renameMapping(for: noopFile))

        // Per-file reject clears suggestion, and re-applying restores it.
        store.rejectRename(fileID: fileA.id, folderID: folder.id)
        store.rejectRename(fileID: fileB.id, folderID: folder.id)
        XCTAssertFalse(store.plan.suggestions[0].renameMapping(for: fileA)?.hasRename ?? true)
        XCTAssertNil(store.plan.suggestions[0].renameMapping(for: fileA)?.suggestedName)
        XCTAssertFalse(store.plan.suggestions[0].renameMapping(for: fileB)?.hasRename ?? true)

        store.updateRename(fileID: fileA.id, folderID: folder.id, newName: "final_a.txt")
        XCTAssertEqual(store.plan.suggestions[0].renameMapping(for: fileA)?.suggestedName, "final_a.txt")
    }

    func testConfidenceBandsAndMediumOptIn() {
        let lowFile = makeFile("image", ext: "jpg")
        let mediumFile = makeFile("invoice", ext: "pdf")
        let highFile = makeFile("receipt", ext: "pdf")

        let low = FileRenameMapping(originalFile: lowFile, suggestedName: "Possible Sunset.jpg", renameReason: "Unsure", renameConfidence: 0.2)
        let medium = FileRenameMapping(originalFile: mediumFile, suggestedName: "2026-05 Vendor Invoice.pdf", renameReason: "Title", renameConfidence: 0.6)
        let high = FileRenameMapping(originalFile: highFile, suggestedName: "2026-05 Receipt.pdf", renameReason: "Body", renameConfidence: 0.9)

        XCTAssertEqual(low.confidenceBand, .low)
        XCTAssertFalse(low.shouldApplyRename)
        XCTAssertEqual(medium.confidenceBand, .medium)
        XCTAssertFalse(medium.shouldApplyRename)
        XCTAssertEqual(high.confidenceBand, .high)
        XCTAssertTrue(high.shouldApplyRename)

        let folder = FolderSuggestion(
            folderName: "Mixed",
            files: [lowFile, mediumFile, highFile],
            fileRenameMappings: [low, medium, high]
        )
        let store = PreviewStore(plan: OrganizationPlan(suggestions: [folder]))

        let storedLow = store.plan.suggestions[0].renameMapping(for: lowFile)
        XCTAssertTrue(storedLow?.isAutoSkippedForLowConfidence ?? false)
        XCTAssertEqual(storedLow?.finalFilename, lowFile.displayName)

        store.setRenameSelected(fileID: mediumFile.id, folderID: folder.id, isSelected: true)
        let storedMedium = store.plan.suggestions[0].renameMapping(for: mediumFile)
        XCTAssertTrue(storedMedium?.shouldApplyRename ?? false)
        XCTAssertEqual(storedMedium?.finalFilename, "2026-05 Vendor Invoice.pdf")
    }

    func testLearningsAttributionOnRenameAndPlacementRejection() async {
        let suite = "PreviewStoreRenameTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let manager = LearningsManager(userDefaults: defaults)
        manager.currentProfile = LearningsProfile()
        await manager.grantConsent()

        let usedRule = InferredRule(id: "footage-rule", pattern: ".*\\.mov$", template: "Footage/{filename}", explanation: "MOV")
        let unrelatedRule = InferredRule(id: "pdf-rule", pattern: ".*\\.pdf$", template: "Documents/{filename}", explanation: "PDF")
        manager.currentProfile?.inferredRules = [usedRule, unrelatedRule]

        let scan = makeFile("scan")
        let clip = makeFile("clip", ext: "mov")
        let loose = makeFile("loose")
        let docsFolder = FolderSuggestion(folderName: "Docs", files: [scan])
        let footageFolder = FolderSuggestion(folderName: "Footage", files: [clip], ruleId: usedRule.id)

        let store = PreviewStore(plan: OrganizationPlan(suggestions: [docsFolder, footageFolder], unorganizedFiles: [loose]))
        store.learningsManager = manager

        // First typed name is learned once; re-editing it does not double count; unorganized rename counts.
        store.updateRename(fileID: scan.id, folderID: docsFolder.id, newName: "Lease.txt", isUserEdited: true)
        XCTAssertEqual(store.editsCapturedCount, 1)
        store.updateRename(fileID: scan.id, folderID: docsFolder.id, newName: "Lease 2026.txt", isUserEdited: true)
        XCTAssertEqual(store.editsCapturedCount, 1)
        store.updateUnorganizedRename(fileID: loose.id, newName: "Receipt.txt")
        XCTAssertEqual(store.editsCapturedCount, 2)

        // Placement rejection weakens only the attributed rule.
        store.moveFileToUnorganized(fileID: clip.id)
        XCTAssertEqual(manager.currentProfile?.inferredRules.first { $0.id == usedRule.id }?.failureCount, 1)
        XCTAssertEqual(manager.currentProfile?.inferredRules.first { $0.id == unrelatedRule.id }?.failureCount, 0)
    }

    func testLargePlanAndUnorganizedSectionStartCollapsedAndBoundRows() {
        let folderFiles = (0..<3_000).map { makeFile("file-\($0)") }
        let mappings = folderFiles.map { FileRenameMapping(originalFile: $0, suggestedName: "renamed-\($0.displayName)") }
        let folder = FolderSuggestion(folderName: "Documents", files: folderFiles, fileRenameMappings: mappings)
        let folderStore = PreviewStore(plan: OrganizationPlan(suggestions: [folder]))

        XCTAssertEqual(folderStore.flattenedRows.count, 1)
        XCTAssertTrue(folderStore.renameMappings.isEmpty)
        folderStore.toggleFolder(id: folder.id.uuidString)
        XCTAssertEqual(folderStore.flattenedRows.count, 502)
        XCTAssertEqual(folderStore.renameMappings.count, 500)
        if case .remainingFiles(let count) = folderStore.flattenedRows.last?.type {
            XCTAssertEqual(count, 2_500)
        } else {
            XCTFail("Expected bounded remainder row")
        }

        let unorganizedStore = PreviewStore(plan: OrganizationPlan(unorganizedFiles: (0..<3_000).map { makeFile("u-\($0)") }))
        XCTAssertEqual(unorganizedStore.flattenedRows.count, 1)
        unorganizedStore.toggleFolder(id: PreviewStore.unorganizedSectionID)
        XCTAssertEqual(unorganizedStore.flattenedRows.count, 502)
        if case .remainingFiles(let count) = unorganizedStore.flattenedRows.last?.type {
            XCTAssertEqual(count, 2_500)
        } else {
            XCTFail("Expected bounded remainder row")
        }
    }

    func testRowIdentityMoveDestinationsAndExactUpdateNoOp() {
        let first = makeFile("first")
        let second = makeFile("second")
        let third = makeFile("third")
        let folderID = UUID()
        let planID = UUID()

        let initialPlan = OrganizationPlan(
            id: planID,
            suggestions: [FolderSuggestion(id: folderID, folderName: "Documents", files: [first, second, third])],
            unorganizedFiles: [first, second, third]
        )
        let store = PreviewStore(plan: initialPlan)

        // Exact update publishes nothing and keeps rows intact.
        let originalRows = store.flattenedRows
        var publications = 0
        let cancellable = store.objectWillChange.sink { publications += 1 }
        store.updatePlan(initialPlan)
        XCTAssertEqual(store.flattenedRows, originalRows)
        XCTAssertEqual(publications, 0)
        withExtendedLifetime(cancellable) {}

        let folderSecondID = store.flattenedRows.first {
            if case .file(let f, _) = $0.type { return f.id == second.id }
            return false
        }?.id
        let unorganizedSecondID = store.flattenedRows.first {
            if case .unorganizedFile(let f) = $0.type { return f.id == second.id }
            return false
        }?.id
        XCTAssertEqual(store.moveDestinations.map(\.name), ["Documents"])

        let revisedFolder = FolderSuggestion(
            id: folderID,
            folderName: "Documents",
            files: [second, third],
            subfolders: [FolderSuggestion(folderName: "Invoices")]
        )
        store.updatePlan(OrganizationPlan(id: planID, suggestions: [revisedFolder], unorganizedFiles: [second, third], version: 2))

        XCTAssertEqual(
            store.flattenedRows.first { if case .file(let f, _) = $0.type { return f.id == second.id }; return false }?.id,
            folderSecondID
        )
        XCTAssertEqual(
            store.flattenedRows.first { if case .unorganizedFile(let f) = $0.type { return f.id == second.id }; return false }?.id,
            unorganizedSecondID
        )
        XCTAssertEqual(store.moveDestinations.map(\.name), ["Documents", "Documents/Invoices"])
    }

    func testPlanSelectionForApplyAndPlanDiff() {
        let current = OrganizationPlan(notes: "current")
        let historical = OrganizationPlan(notes: "historical")
        XCTAssertEqual(
            PreviewView.planForApply(editablePlan: current, history: [historical], viewingHistoryIndex: 0).notes,
            "historical"
        )
        XCTAssertEqual(
            PreviewView.planForApply(editablePlan: current, history: [historical], viewingHistoryIndex: nil).notes,
            "current"
        )

        let report = makeFile("report", ext: "pdf")
        let moveRenameTagDiff = OrganizationPlanDiff(
            from: OrganizationPlan(suggestions: [FolderSuggestion(folderName: "Inbox", files: [report])]),
            to: OrganizationPlan(suggestions: [
                FolderSuggestion(
                    folderName: "Reports",
                    files: [report],
                    fileRenameMappings: [FileRenameMapping(originalFile: report, suggestedName: "annual-report.pdf", isSelected: true)],
                    fileTagMappings: [FileTagMapping(originalFile: report, tags: ["Work"])]
                )
            ]),
            fromLabel: "Preview 1",
            toLabel: "Preview 2"
        )
        XCTAssertEqual(Set(moveRenameTagDiff.changes.map(\.kind)), [.moved, .renamed, .tags])
        XCTAssertEqual(moveRenameTagDiff.changes(for: .moved).first?.before, "Inbox")
        XCTAssertEqual(moveRenameTagDiff.changes(for: .moved).first?.after, "Reports")
        XCTAssertEqual(moveRenameTagDiff.changes(for: .renamed).first?.after, "annual-report.pdf")

        let photo = makeFile("photo", ext: "jpg")
        let loosePlan = OrganizationPlan(unorganizedFiles: [photo])
        let organizedPlan = OrganizationPlan(suggestions: [FolderSuggestion(folderName: "Photos", files: [photo])])
        XCTAssertEqual(
            OrganizationPlanDiff(from: loosePlan, to: organizedPlan, fromLabel: "P1", toLabel: "P2").changes.map(\.kind),
            [.organized]
        )
        XCTAssertEqual(
            OrganizationPlanDiff(from: organizedPlan, to: loosePlan, fromLabel: "P2", toLabel: "Edited").changes.map(\.kind),
            [.unorganized]
        )
    }
}
