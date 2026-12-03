import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Privacy controls for the Learnings profile: how long records are kept, and
/// moving the profile in or out of Sorty. Lives beside the Privacy card.
struct LearningsDataSettingsCard: View {
    @SortyHotReload private var hotReload
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var learningsManager: LearningsManager
    @State private var isImportingProfile = false
    @State private var isConfirmingDelete = false

    private static let profileType = UTType(filenameExtension: "learnings", conformingTo: .json) ?? .json

    var body: some View {
        SettingsCard(title: "Learnings Data", icon: "brain.head.profile", color: .pink) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 16) {
                    rowLabel(
                        title: "Keep Learning Records",
                        description: "Older records are removed automatically after this period"
                    )
                    Spacer()
                    Picker("Keep Learning Records", selection: $learningsManager.dataRetentionDays) {
                        Text("30 days").tag(30)
                        Text("90 days").tag(90)
                        Text("1 year").tag(365)
                        Text("Forever").tag(0)
                    }
                    .pickerStyle(.menu)
                    .tint(.primary)
                    .labelsHidden()
                    .fixedSize()
                    .onChange(of: learningsManager.dataRetentionDays) {
                        HapticFeedbackManager.shared.selection()
                    }
                }
                .settingsFocusableSetting(.privacyLearningsRetention)

                Divider()

                HStack(alignment: .center, spacing: 16) {
                    rowLabel(
                        title: "Learnings Profile",
                        description: "Move your learning profile to another Mac, or delete it"
                    )
                    Spacer()
                    HStack(spacing: 8) {
                        Button("Import") {
                            appState.authenticateForSensitiveAction(
                                reason: "Authenticate to import a learnings profile."
                            ) {
                                HapticFeedbackManager.shared.tap()
                                isImportingProfile = true
                            }
                        }
                        .accessibilityIdentifier("SettingsImportLearningsButton")

                        Button("Export") {
                            appState.authenticateForSensitiveAction(
                                reason: "Authenticate to export your learnings profile."
                            ) {
                                exportProfile()
                            }
                        }
                        .accessibilityIdentifier("SettingsExportLearningsButton")

                        Button(role: .destructive) {
                            appState.authenticateForSensitiveAction(
                                reason: "Authenticate to delete all learning data."
                            ) {
                                HapticFeedbackManager.shared.error()
                                isConfirmingDelete = true
                            }
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                        .buttonStyle(.sortyBordered(intent: .destructive, size: .small))
                        .accessibilityHint("Permanently deletes all learning data")
                        .accessibilityIdentifier("SettingsDeleteLearningsButton")
                    }
                    .buttonStyle(.sortyBordered(size: .small))
                    // Keep button labels on one line; the description wraps instead.
                    .fixedSize()
                }
                .settingsFocusableSetting(.privacyLearningsProfile)
            }
        }
        .settingsFocusable(.privacyLearningsData)
        .fileImporter(
            isPresented: $isImportingProfile,
            allowedContentTypes: [Self.profileType],
            allowsMultipleSelection: false
        ) { result in
            guard case .success(let urls) = result, let url = urls.first else { return }
            importProfile(from: url)
        }
        .alert("Delete All Learning Data?", isPresented: $isConfirmingDelete) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive, action: deleteAllData)
        } message: {
            Text("This permanently deletes your learnings profile, consent, and learning settings. This cannot be undone.")
        }
    }

    private func rowLabel(title: String, description: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(LocalizedStringKey(title))
                .font(.subheadline.weight(.medium))
            Text(LocalizedStringKey(description))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func exportProfile() {
        Task { @MainActor in
            // Settings can open before the Learnings dashboard ever loads the profile.
            if learningsManager.currentProfile == nil {
                await learningsManager.loadProfileIfNeededForCollectionAsync()
            }
            guard learningsManager.currentProfile != nil else {
                HapticFeedbackManager.shared.error()
                NotificationManager.shared.showHUDInfo(
                    title: "Nothing to Export",
                    message: "Sorty doesn't have a learning profile to export yet.",
                    icon: "info.circle.fill",
                    iconColor: SortyDesignSystem.Colors.warning
                )
                return
            }

            let panel = NSSavePanel()
            panel.allowedContentTypes = [Self.profileType]
            panel.nameFieldStringValue =
                "learnings_profile_\(Date().formatted(date: .numeric, time: .omitted).replacingOccurrences(of: "/", with: "-")).learnings"
            panel.message = "Export Learning Profile"
            guard panel.runModal() == .OK, let url = panel.url else { return }

            do {
                let summary = try learningsManager.exportProfile(to: url)
                HapticFeedbackManager.shared.success()
                NotificationManager.shared.showHUDInfo(
                    title: "Learning Profile Exported",
                    message: "Saved \(summary.totalRecordCount) learning records with profile settings and integrity metadata.",
                    icon: "checkmark.circle.fill",
                    iconColor: SortyDesignSystem.Colors.success
                )
            } catch {
                HapticFeedbackManager.shared.error()
                NotificationManager.shared.showError(message: "Export failed: \(error.userFacingMessage)")
            }
        }
    }

    private func importProfile(from url: URL) {
        Task { @MainActor in
            do {
                let result = try await learningsManager.importProfile(from: url)
                HapticFeedbackManager.shared.success()
                NotificationManager.shared.showHUDInfo(
                    title: "Learning Profile Imported",
                    message: result.summaryMessage,
                    icon: "checkmark.circle.fill",
                    iconColor: SortyDesignSystem.Colors.success
                )
            } catch {
                HapticFeedbackManager.shared.error()
                NotificationManager.shared.showError(message: "Import failed: \(error.userFacingMessage)")
            }
        }
    }

    private func deleteAllData() {
        Task { @MainActor in
            if await learningsManager.clearAllData() {
                HapticFeedbackManager.shared.success()
                NotificationManager.shared.showHUDInfo(
                    title: "Learnings Data Deleted",
                    message: "Your learnings profile, consent, and learning settings were removed.",
                    icon: "checkmark.circle.fill",
                    iconColor: SortyDesignSystem.Colors.success
                )
            } else {
                HapticFeedbackManager.shared.error()
                NotificationManager.shared.showError(
                    message: learningsManager.error ?? "Sorty could not delete all learnings data."
                )
            }
        }
    }
}
