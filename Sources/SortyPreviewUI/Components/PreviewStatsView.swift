//
//  PreviewStatsView.swift
//  Sorty
//
//  Stats display component with "Stats for Nerds" collapsible section
//

import AppKit
import SwiftUI

struct PreviewStatsView: View {
    @SortyHotReload private var hotReload
    let stats: GenerationStats?
    let showStatsForNerds: Bool
    let estimatedTimeRemaining: TimeInterval?
    let currentFile: Int
    let totalFiles: Int
    let stage: String
    
    @AppStorage("statsForNerdsExpanded") private var isExpanded = false
    @State private var isHovering = false
    
    var body: some View {
        VStack(spacing: 0) {
            if let stats = stats, showStatsForNerds {
                // Collapsible stats row
                HStack(spacing: 12) {
                    Button(action: toggleExpandedStats) {
                        HStack(spacing: 12) {
                        Image(systemName: "chart.bar.doc.horizontal")
                            .font(.system(size: 12))
                            .foregroundStyle(SortyDesignSystem.Colors.resolvedAccent)
                        
                        Text("Stats for nerds")
                            .font(.subheadline)
                            .fontWeight(.medium)
                        
                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.tertiary)
                            .symbolReplaceTransition(animationValue: isExpanded)
                        }
                    }
                    .buttonStyle(.plain)
                    .help(isExpanded ? "Collapse detailed generation metrics" : "Expand for detailed generation metrics")
                    .accessibilityLabel("Stats for nerds. \(isExpanded ? "Collapse" : "Expand") for details")
                    .accessibilityIdentifier("statsForNerdsToggle")

                    Spacer(minLength: 0)

                    // Summary pills
                    HStack(spacing: 12) {
                        if stats.estimatedTimeSaved > 0 {
                            NerdStatPill(
                                title: "Estimated Time Saved",
                                icon: "clock.arrow.circlepath",
                                value: GenerationStats.formatDuration(stats.estimatedTimeSaved),
                                unit: nil,
                                color: SortyDesignSystem.Colors.resolvedAccent
                            )
                        }

                        if let fileCount = stats.filesScanned ?? (totalFiles > 0 ? totalFiles : nil) {
                            NerdStatPill(title: "Files Reviewed", icon: "doc.text.magnifyingglass", value: GenerationStats.formatCount(fileCount), unit: "files", color: SortyDesignSystem.Colors.resolvedAccent)
                        }

                        if let totalContextTokens = stats.totalContextTokens {
                            NerdStatPill(title: "Context", icon: "sum", value: GenerationStats.formatCount(totalContextTokens), unit: "ctx", color: SortyDesignSystem.Colors.resolvedAccent)
                        } else {
                            NerdStatPill(title: "Response", icon: "text.bubble", value: GenerationStats.formatCount(stats.responseTokens), unit: "resp", color: SortyDesignSystem.Colors.resolvedAccent)
                        }

                        NerdStatPill(title: "AI Time", icon: "clock.fill", value: GenerationStats.formatDuration(stats.duration), unit: nil, color: SortyDesignSystem.Colors.info)

                        if stats.hasBillableCost {
                            NerdStatPill(title: "Estimated Cost", icon: "dollarsign.circle", value: GenerationStats.formatCost(stats.computedCost), unit: nil, color: SortyDesignSystem.Colors.success)
                        }
                        
                        // Time remaining estimate
                        if let estimatedTime = estimatedTimeRemaining, estimatedTime > 0 {
                            NerdStatPill(
                                title: "Time Remaining",
                                icon: "hourglass",
                                value: GenerationStats.formatDuration(estimatedTime),
                                unit: "left",
                                color: SortyDesignSystem.Colors.resolvedAccent
                            )
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: SortyDesignSystem.Radius.lg, style: .continuous)
                        .fill(Color.primary.opacity(isHovering ? 0.05 : 0))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                )
                .onHover { hovering in
                    withAnimation(.sortyFade) {
                        isHovering = hovering
                    }
                }
                
                // Expanded detailed stats
                if isExpanded {
                    Divider()
                        .padding(.horizontal, 16)
                    
                    detailedStatsView(stats: stats)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                }
            } else if !showStatsForNerds && estimatedTimeRemaining != nil {
                // Simple progress with time estimate when stats are hidden
                HStack {
                    Spacer()
                    if let estimatedTime = estimatedTimeRemaining {
                        Label(GenerationStats.formatDuration(estimatedTime) + " remaining", systemImage: "hourglass")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .numericTextTransition(animationValue: estimatedTime)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
        }
        .sortyCard(padding: 0)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .contextMenu {
            if let stats = stats {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(statsSummaryText(stats), forType: .string)
                    HapticFeedbackManager.shared.success()
                } label: {
                    Label("Copy Stats", systemImage: "doc.on.clipboard")
                }
            }
        }
    }

    private func toggleExpandedStats() {
        HapticFeedbackManager.shared.selection()
        withAnimation(.sortySnappy) {
            isExpanded.toggle()
        }
    }

    private func statsSummaryText(_ stats: GenerationStats) -> String {
        var lines: [String] = []
        lines.append("Model: \(stats.model)")
        if let provider = stats.provider { lines.append("Provider: \(provider)") }
        lines.append("AI time: \(GenerationStats.formatDuration(stats.duration))")
        lines.append("TTFT: \(GenerationStats.formatDuration(stats.ttft))")
        lines.append("Throughput: \(String(format: "%.1f", stats.tps)) tok/s")
        if let promptTokens = stats.promptTokens { lines.append("Prompt tokens: \(GenerationStats.formatCount(promptTokens))") }
        lines.append("Response tokens: \(GenerationStats.formatCount(stats.responseTokens))")
        if let totalContextTokens = stats.totalContextTokens { lines.append("Total context: \(GenerationStats.formatCount(totalContextTokens))") }
        if let filesScanned = stats.filesScanned { lines.append("Files reviewed: \(GenerationStats.formatCount(filesScanned))") }
        if let size = stats.formattedTotalFileSize { lines.append("Data volume: \(size)") }
        if let scanDuration = stats.scanDuration { lines.append("Scan duration: \(GenerationStats.formatDuration(scanDuration))") }
        if let retryCount = stats.retryCount, retryCount > 0 { lines.append("Retries: \(retryCount)") }
        if stats.hasBillableCost { lines.append("Estimated cost: \(GenerationStats.formatCost(stats.computedCost))") }
        if stats.estimatedTimeSaved > 0 { lines.append("Estimated time saved: \(GenerationStats.formatDuration(stats.estimatedTimeSaved))") }
        return lines.joined(separator: "\n")
    }
    
    private func detailedStatsView(stats: GenerationStats) -> some View {
        let accent = SortyDesignSystem.Colors.resolvedAccent
        let columns = Array(repeating: GridItem(.flexible(minimum: 10, maximum: .infinity), spacing: 12), count: 4)
        let items: [NerdStatGridItem] = [
            .init("clock.fill", SortyDesignSystem.Colors.info, "AI Time", GenerationStats.formatDuration(stats.duration)),
            .init("bolt.fill", accent, "Throughput", String(format: "%.1f", stats.tps), "tok/s"),
            .init("timer", SortyDesignSystem.Colors.success, "TTFT", GenerationStats.formatDuration(stats.ttft)),
            stats.promptTokens.map { .init("text.alignleft", accent, "Prompt", GenerationStats.formatCount($0), "tok") },
            .init("text.bubble", accent, "Response", GenerationStats.formatCount(stats.responseTokens), "tok"),
            stats.totalContextTokens.map { .init("sum", accent, "Context", GenerationStats.formatCount($0), "tok") },
            stats.filesScanned.map { .init("doc.text.magnifyingglass", accent, "Files Reviewed", GenerationStats.formatCount($0), "files") },
            stats.formattedTotalFileSize.map { .init("internaldrive", accent, "Data Volume", $0) },
            stats.scanDuration.map { .init("stopwatch", accent, "Scan Duration", GenerationStats.formatDuration($0)) },
            stats.hasBillableCost ? .init("dollarsign.circle", SortyDesignSystem.Colors.success, "Estimated Cost", GenerationStats.formatCost(stats.computedCost)) : nil,
            (stats.duplicatesFound ?? 0) > 0 ? .init("doc.on.doc", SortyDesignSystem.Colors.error, "Duplicates", GenerationStats.formatCount(stats.duplicatesFound!), "files") : nil,
            (stats.retryCount ?? 0) > 0 ? .init("arrow.clockwise", accent, "Retries", GenerationStats.formatCount(stats.retryCount!)) : nil,
            stats.estimatedTimeSaved > 0 ? .init("sparkles", SortyDesignSystem.Colors.warning, "Est. Time Saved", GenerationStats.formatDuration(stats.estimatedTimeSaved)) : nil,
            stats.provider.map { .init("network", .secondary, "Provider", $0) },
            .init("cpu", .primary, "Model", stats.model),
        ].compactMap { $0 }

        return NerdStatGrid(columns: columns, spacing: 12, items: items)
    }
}

// MARK: - Previews

#Preview("Preview Stats - Collapsed") {
    PreviewStatsView(
        stats: GenerationStats(
            duration: 1.5,
            tps: 45.2,
            ttft: 0.3,
            totalTokens: 1250,
            model: "gpt-4o",
            filesScanned: 42,
            promptTokens: 850,
            provider: "OpenAI"
        ),
        showStatsForNerds: true,
        estimatedTimeRemaining: nil,
        currentFile: 0,
        totalFiles: 42,
        stage: "Analyzing"
    )
    .frame(width: 800)
}

#Preview("Preview Stats - Expanded") {
    PreviewStatsView(
        stats: GenerationStats(
            duration: 1.5,
            tps: 45.2,
            ttft: 0.3,
            totalTokens: 1250,
            model: "gpt-4o",
            filesScanned: 42,
            promptTokens: 850,
            provider: "OpenAI"
        ),
        showStatsForNerds: true,
        estimatedTimeRemaining: 120,  // 2 minutes
        currentFile: 20,
        totalFiles: 42,
        stage: "Moving files"
    )
    .frame(width: 800)
}

#Preview("Preview Stats - Hidden") {
    PreviewStatsView(
        stats: nil,
        showStatsForNerds: false,
        estimatedTimeRemaining: 45,
        currentFile: 10,
        totalFiles: 50,
        stage: "Organizing"
    )
    .frame(width: 800)
}
