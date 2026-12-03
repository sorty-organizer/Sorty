import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Dashboard
extension LearningsView {
    // MARK: - What Sorty Has Learned

    var whatSortyHasLearnedSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("What Sorty has learned")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
            }

            if let profile = manager.currentProfile {
                let profileSummary = LearningsProfileArchiveSummary(profile: profile)
                let metrics = learningDataMetrics(for: profileSummary)
                let totalRecordCount = profileSummary.totalRecordCount

                if totalRecordCount == 0 {
                    emptyLearningsPlaceholder
                } else {
                    learningDataSummary(
                        metrics: metrics,
                        totalRecordCount: totalRecordCount,
                        hasActivePatterns: profile.inferredRules.contains { $0.isEnabled }
                    )
                }
            } else {
                emptyLearningsPlaceholder
            }
        }
    }

    func learningDataMetrics(
        for summary: LearningsProfileArchiveSummary
    ) -> [LearningDataMetric] {
        return [
            LearningDataMetric(
                category: .patterns,
                count: summary.inferredRules
            ),
            LearningDataMetric(
                category: .sessions,
                count: summary.sessions
            ),
            LearningDataMetric(
                category: .feedback,
                count: summary.feedbackCount
            ),
            LearningDataMetric(
                category: .instructions,
                count: summary.instructionCount
            ),
            LearningDataMetric(
                category: .supportingData,
                count: summary.supportingDataCount
            ),
        ].filter { $0.count > 0 }
    }

    func learningDataSummary(
        metrics: [LearningDataMetric],
        totalRecordCount: Int,
        hasActivePatterns: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(totalRecordCount.formatted()) stored learning record\(totalRecordCount == 1 ? "" : "s")")
                    .font(.subheadline.bold())
                Text(
                    hasActivePatterns
                        ? "Sorty uses its active patterns when organizing."
                        : "Sorty has learning evidence saved, but has not formed an active pattern from it yet."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 125), spacing: 8)],
                alignment: .leading,
                spacing: 8
            ) {
                ForEach(metrics) { metric in
                    Button {
                        HapticFeedbackManager.shared.light()
                        selectedLearningRecordsCategory = metric.category
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: metric.category.systemImage)
                                .foregroundStyle(metric.category.color)
                                .frame(width: 16)
                                .accessibilityHidden(true)
                            Text("\(metric.count.formatted()) \(metric.category.title(for: metric.count))")
                                .font(.caption.bold())
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right")
                                .font(.caption2.bold())
                                .foregroundStyle(.tertiary)
                                .accessibilityHidden(true)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(RoundedRectangle(cornerRadius: SortyDesignSystem.Radius.md, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .sortyInsetSurface()
                    .accessibilityHint("Shows the stored \(metric.category.title.lowercased()) records")
                }
            }
        }
        .sortyCard()
    }

    func learningRecordsDetailSheet(
        category: LearningRecordsCategory,
        profile: LearningsProfile
    ) -> some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Image(systemName: category.systemImage)
                        .font(.title2)
                        .foregroundStyle(category.color)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(category.title)
                            .font(.title2.bold())
                        Text("Stored locally in your Learnings profile")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Done") {
                        selectedLearningRecordsCategory = nil
                    }
                    .buttonStyle(.sortyProminent(size: .small))
                }
                .padding(20)

                Divider()

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        learningRecordsList(category: category, profile: profile)
                    }
                    .padding(20)
                }
            }
            .navigationTitle(category.title)
        }
        .frame(minWidth: 560, idealWidth: 640, minHeight: 420, idealHeight: 560)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(category.title) learning records")
    }
}
