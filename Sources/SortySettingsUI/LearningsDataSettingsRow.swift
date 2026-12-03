import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// One Privacy-card row for the Learnings profile: how long records are kept,
/// plus a menu to import, export, or delete the profile.
struct LearningsDataSettingsRow: View {
    @SortyHotReload private var hotReload
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var learningsManager: LearningsManager
    @State private var isImportingProfile = false
    @State private var isConfirmingDelete = false

    private static let profileType = UTType(filenameExtension: "learnings", conformingTo: .json) ?? .json

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Keep Learning Records")
                    .font(.subheadline.weight(.medium))
                Text("Older learning records are removed after this period")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)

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

            profileMenu
        }
        .padding(.vertical, 4)
        .settingsFocusableSetting(.privacyLearningsData)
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

    /// Import, export, and delete are rare, so they sit behind one menu
    /// instead of three buttons.
    private var profileMenu: some View {
        Menu {
            Button("Import Learnings Profile…", systemImage: "square.and.arrow.down") {
                appState.authenticateForSensitiveAction(
                    reason: "Authenticate to import a learnings profile."
                ) {
                    isImportingProfile = true
                }
            }
            Button("Export Learnings Profile…", systemImage: "square.and.arrow.up") {
                appState.authenticateForSensitiveAction(
                    reason: "Authenticate to export your learnings profile."
                ) {
                    exportProfile()
                }
            }
            Divider()
            Button("Delete All Learning Data…", systemImage: "trash", role: .destructive) {
                appState.authenticateForSensitiveAction(
                    reason: "Authenticate to delete all learning data."
                ) {
                    HapticFeedbackManager.shared.error()
                    isConfirmingDelete = true
                }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: 15))
                .foregroundStyle(.secondary)
                .contentShape(Circle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Import, export, or delete your learnings profile")
        .accessibilityLabel("Learnings profile actions")
        .accessibilityIdentifier("SettingsLearningsProfileMenu")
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
