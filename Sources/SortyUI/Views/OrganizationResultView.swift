//
//  OrganizationResultView.swift
//  Sorty
//
//  Display for organization results and stats
//

import AppKit
import SwiftUI

package struct OrganizationResultView: View {
    @SortyHotReload private var hotReload
    let stats: GenerationStats
    var duplicatesFound: Int = 0

    package init(stats: GenerationStats, duplicatesFound: Int = 0) {
        self.stats = stats
        self.duplicatesFound = duplicatesFound
    }
    
    package var body: some View {
        VStack(spacing: 0) {
            GenerationStatsView(stats: stats, duplicatesFound: duplicatesFound)
        }
        .padding()
    }
}

struct GenerationStatsView: View {
    @SortyHotReload private var hotReload
    let stats: GenerationStats
    var duplicatesFound: Int = 0
    @State private var isExpanded = false
    
    private var gridColumns: [GridItem] {
        [
            GridItem(.flexible(minimum: 10, maximum: .infinity), spacing: 16),
            GridItem(.flexible(minimum: 10, maximum: .infinity), spacing: 16),
            GridItem(.flexible(minimum: 10, maximum: .infinity), spacing: 16)
        ]
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Button {
                HapticFeedbackManager.shared.light()
                withAnimation(.sortySnappy) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chart.bar.doc.horizontal")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(SortyDesignSystem.Colors.resolvedAccent)
                    
                    Text("Stats for Nerds")
                        .font(.headline)
                        .foregroundStyle(.primary)
                    
                    Spacer()
                    
                    Text(stats.compactModelName)
                        .sortyBadge(tint: SortyDesignSystem.Colors.resolvedAccent)
                    
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .symbolReplaceTransition(animationValue: isExpanded)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 4)
            .onHover { hovering in
                if hovering {
                    HapticFeedbackManager.shared.selection()
                }
            }
            .accessibilityLabel(
                Text(
                    isExpanded
                        ? "Stats for nerds. Collapse for details"
                        : "Stats for nerds. Expand for details"
                )
            )

            if isExpanded {
                let dups = duplicatesFound > 0 ? duplicatesFound : (stats.duplicatesFound ?? 0)
                let items: [NerdStatGridItem] = [
                    .init("clock.fill", SortyDesignSystem.Colors.info, "AI Time", GenerationStats.formatDuration(stats.duration)),
                    .init("bolt.fill", SortyDesignSystem.Colors.resolvedAccent, "Throughput", String(format: "%.1f", stats.tps), "t/s"),
                    .init("timer", SortyDesignSystem.Colors.info, "TTFT", GenerationStats.formatDuration(stats.ttft)),
                    .init("text.bubble", SortyDesignSystem.Colors.resolvedAccent, "Response", GenerationStats.formatCount(stats.responseTokens), "tok"),
                    stats.promptTokens.map { .init("text.alignleft", SortyDesignSystem.Colors.resolvedAccent, "Prompt", GenerationStats.formatCount($0), "tok") },
                    stats.totalContextTokens.map { .init("sum", SortyDesignSystem.Colors.resolvedAccent, "Context", GenerationStats.formatCount($0), "tok") },
                    stats.filesScanned.map { .init("doc.text.magnifyingglass", SortyDesignSystem.Colors.resolvedAccent, "Files Reviewed", GenerationStats.formatCount($0), "files") },
                    stats.formattedTotalFileSize.map { .init("internaldrive", .gray, "Data Volume", $0) },
                    stats.scanDuration.map { .init("stopwatch", SortyDesignSystem.Colors.info, "Scan Time", GenerationStats.formatDuration($0)) },
                    stats.hasBillableCost ? .init("dollarsign.circle.fill", SortyDesignSystem.Colors.success, "Estimated Cost", GenerationStats.formatCost(stats.computedCost)) : nil,
                    stats.provider.map { .init("network", .secondary, "Provider", $0) },
                    dups > 0 ? .init("square.on.square", SortyDesignSystem.Colors.warning, "Duplicates", GenerationStats.formatCount(dups), "files") : nil,
                ].compactMap { $0 }

                NerdStatGrid(columns: gridColumns, spacing: 16, items: items)
            }
        }
        .sortyCard()
        .accessibilityElement(children: .contain)
    }
}

package struct NerdStatGridItem: Identifiable {
    package let id: String
    package let icon: String
    package let color: Color
    package let title: String
    package let value: String
    package let unit: String?

    package init(_ icon: String, _ color: Color, _ title: String, _ value: String, _ unit: String? = nil) {
        self.id = title
        self.icon = icon
        self.color = color
        self.title = title
        self.value = value
        self.unit = unit
    }
}

package struct NerdStatGrid: View {
    let columns: [GridItem]
    let spacing: CGFloat
    let items: [NerdStatGridItem]

    package init(columns: [GridItem], spacing: CGFloat, items: [NerdStatGridItem]) {
        self.columns = columns
        self.spacing = spacing
        self.items = items
    }

    package var body: some View {
        LazyVGrid(columns: columns, spacing: spacing) {
            ForEach(items) { item in
                NerdStatPillExpanded(
                    icon: item.icon,
                    color: item.color,
                    title: item.title,
                    value: item.value,
                    unit: item.unit
                )
            }
        }
    }
}

public struct NerdStatPill: View {
    @SortyHotReload private var hotReload
    public let title: String?
    public let icon: String
    public let value: String
    public let unit: String?
    public let color: Color
    
    public init(title: String? = nil, icon: String, value: String, unit: String?, color: Color) {
        self.title = title
        self.icon = icon
        self.value = value
        self.unit = unit
        self.color = color
    }
    
    private var copyText: String {
        let displayValue = [value, unit].compactMap { $0 }.joined(separator: " ")
        guard let title else { return displayValue }
        return "\(title): \(displayValue)"
    }

    public var body: some View {
        Button(action: copyToPasteboard) {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 10))
                .foregroundStyle(color)
            
            Text(value)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(.primary)
                .numericTextTransition(animationValue: value)
            
            if let unit = unit {
                Text(unit)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .sortyBadge(tint: color)
        }
        .buttonStyle(.plain)
        .help("Copy \(copyText)")
        .accessibilityLabel("Copy \(copyText)")
        .accessibilityHint("Copies this statistic to the clipboard")
    }

    private func copyToPasteboard() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(copyText, forType: .string)
        HapticFeedbackManager.shared.success()
    }
}

public struct NerdStatPillExpanded: View {
    @SortyHotReload private var hotReload
    public let icon: String
    public let color: Color
    public let title: String
    public let value: String
    public let unit: String?
    
    public init(icon: String, color: Color, title: String, value: String, unit: String?) {
        self.icon = icon
        self.color = color
        self.title = title
        self.value = value
        self.unit = unit
    }

    private var copyText: String {
        let displayValue = [value, unit].compactMap { $0 }.joined(separator: " ")
        return "\(title): \(displayValue)"
    }
    
    public var body: some View {
        Button(action: copyToPasteboard) {
        HStack(spacing: 8) {
            ZStack {
                Circle()
                    .fill(color.opacity(0.15))
                    .frame(width: 24, height: 24)
                
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(color)
            }
            
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(value)
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                        .numericTextTransition(animationValue: value)
                    
                    if let unit = unit {
                        Text(unit)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.tertiary)
                    }
                }
                
                Text(LocalizedStringKey(title))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
            }
            
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .sortyInsetSurface(cornerRadius: SortyDesignSystem.Radius.lg)
        }
        .buttonStyle(.plain)
        .help("Copy \(copyText)")
        .accessibilityLabel("Copy \(copyText)")
        .accessibilityHint("Copies this statistic to the clipboard")
    }

    private func copyToPasteboard() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(copyText, forType: .string)
        HapticFeedbackManager.shared.success()
    }
}

package struct NerdStatCard: View {
    @SortyHotReload private var hotReload
    let icon: String
    let iconColor: Color
    let title: String
    let value: String
    let unit: String?
    let description: String

    package init(
        icon: String,
        iconColor: Color,
        title: String,
        value: String,
        unit: String?,
        description: String
    ) {
        self.icon = icon
        self.iconColor = iconColor
        self.title = title
        self.value = value
        self.unit = unit
        self.description = description
    }
    
    package var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(iconColor)
                
                Text(LocalizedStringKey(title))
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                    .tracking(0.5)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
            }
            
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(value)
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .numericTextTransition(animationValue: value)
                    
                    if let unit = unit {
                        Text(unit)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.tertiary)
                    }
                }
                
                Text(LocalizedStringKey(description))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 112 - 24, alignment: .topLeading)
        .sortyCard(padding: 12)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title): \(value) \(unit ?? "")")
    }
}
