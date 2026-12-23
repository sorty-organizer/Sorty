import AppKit
import Foundation
import SwiftUI
import Beam

struct UnifiedDuplicateGroupDetailView: View {
    @SortyHotReload private var hotReload
    let group: UnifiedDuplicateGroup
    let settings: DuplicateSettings
    let onDelete: ([FileItem]) -> Void
    @State private var selectedKeepFileId: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            groupOverview

            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(sortedFiles, id: \.id) { file in
                        UnifiedFileDetailRow(
                            file: file,
                            isRecommended: file.id == effectiveKeepFileId,
                            recommendation: recommendationLabel(for: file),
                            onKeep: {
                                HapticFeedbackManager.shared.selection()
                                selectedKeepFileId = file.id
                            },
                            onDelete: {
                                onDelete([file])
                            }
                        )
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(NSColor.windowBackgroundColor))
        .onAppear {
            selectedKeepFileId = preferredKeepFileId()
        }
        .onChange(of: group.id) { _, _ in
            selectedKeepFileId = preferredKeepFileId()
        }
        .onChange(of: settings.defaultKeepStrategy) { _, _ in
            selectedKeepFileId = preferredKeepFileId()
        }
    }

    private var groupOverview: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                overviewTitle
                Spacer(minLength: 8)
            }

            Text(group.isExact ? "Exact copies" : "Similar files can differ. Review each version before removing it.")
                .font(.callout)
                .foregroundStyle(.secondary)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { primaryActionButton; savings }
                VStack(alignment: .leading, spacing: 8) { savings; primaryActionButton }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 20)
        .overlay(alignment: .bottom) {
            Divider()
        }
    }

    private var removalCandidates: [FileItem] {
        guard let keep = effectiveKeepFileId else { return [] }
        return group.files.filter { $0.id != keep }
    }

    private var savings: some View {
        let bytes = removalCandidates.reduce(Int64.zero) { $0 + $1.size }
        let amount = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        return Text("\(amount) recoverable")
            .foregroundStyle(.secondary)
            .font(.callout)
    }

    private var overviewTitle: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !group.isExact || group.confidenceLevel == .low {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        overviewBadges
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        overviewBadges
                    }
                }
            }

            Text(group.displayName)
                .font(.title3.weight(.semibold))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .layoutPriority(1)
    }

    @ViewBuilder
    private var overviewBadges: some View {
        if !group.isExact {
            Text(group.groupTypeLabel)
                .sortyBadge(tint: SortyDesignSystem.Colors.info)
        }

        if group.confidenceLevel == .low {
            confidenceBadge
        }
    }

    private var confidenceBadge: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(SortyDesignSystem.Colors.warning)
                .frame(width: 6, height: 6)
            Text(group.confidenceLevel.rawValue)
        }
        .sortyBadge(tint: SortyDesignSystem.Colors.warning)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var primaryActionButton: some View {
        let count = removalCandidates.count
        let noun = group.isExact ? (count == 1 ? "Copy" : "Copies") : (count == 1 ? "Version" : "Versions")
        Button("Remove \(count) Other \(noun)") {
            let files = removalCandidates
            if !files.isEmpty { onDelete(files) }
        }
        .buttonStyle(.sortyBordered(intent: .destructive, size: .small))
        .disabled(count == 0)
        .accessibilityIdentifier("RemoveOtherCopies")
    }

    private var sortedFiles: [FileItem] {
        // Put recommended file first, then sort by date
        let recommendedId = effectiveKeepFileId
        return group.files.sorted { f1, f2 in
            if f1.id == recommendedId { return true }
            if f2.id == recommendedId { return false }
            let d1 = f1.creationDate ?? Date.distantPast
            let d2 = f2.creationDate ?? Date.distantPast
            return d1 < d2
        }
    }

    private func recommendationLabel(for file: FileItem) -> String? {
        guard file.id == effectiveKeepFileId else { return nil }

        if selectedKeepFileId == file.id {
            return nil
        }

        switch group.recommendation {
        case .keepHighestResolution:
            return "Highest Res"
        case .keepNewest:
            return "Newest"
        case .keepOldest:
            return "Original"
        case .keepLargest:
            return "Largest"
        case .archiveOlderVersions:
            return "Latest Draft"
        case .manualReview, .none:
            return "Recommended"
        }
    }

    private var effectiveKeepFileId: UUID? {
        if let selectedKeepFileId,
           group.files.contains(where: { $0.id == selectedKeepFileId }) {
            return selectedKeepFileId
        }
        return preferredKeepFileId()
    }

    private func preferredKeepFileId() -> UUID? {
        if group.isExact {
            return keepFile(using: settings.defaultKeepStrategy)?.id
        }
        if let recommended = group.recommendedFileId,
           group.files.contains(where: { $0.id == recommended }) {
            return recommended
        }

        return keepFile(using: settings.defaultKeepStrategy)?.id
    }

    private func keepFile(using strategy: KeepStrategy) -> FileItem? {
        switch strategy {
        case .newest:
            return group.files.max { comparableDate(for: $0) < comparableDate(for: $1) }
        case .oldest:
            return group.files.min { comparableDate(for: $0) < comparableDate(for: $1) }
        case .largest:
            return group.files.max { $0.size < $1.size }
        case .smallest:
            return group.files.min { $0.size < $1.size }
        case .shortestPath:
            return group.files.min { $0.path.count < $1.path.count }
        }
    }

    private func comparableDate(for file: FileItem) -> Date {
        file.modificationDate ?? file.creationDate ?? .distantPast
    }
}
