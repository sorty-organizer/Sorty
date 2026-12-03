import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Settings
extension LearningsView {
    var referenceDirectoriesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Teach Sorty with example folders")
                        .font(.subheadline.bold())
                    Text(
                        "Add folders that are already organized well. Sorty uses a matching example only when the files in a preview are similar. Representative filenames may be sent to your selected AI provider. Sorty never changes the example folder."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                if !manager.modelDirectories.isEmpty {
                    Text("\(manager.modelDirectories.filter(\.isEnabled).count) active")
                        .sortyBadge(tint: SortyDesignSystem.Colors.resolvedAccent)
                        .numericTextTransition(
                            animationValue: manager.modelDirectories.filter(\.isEnabled).count
                        )
                    Button {
                        presentFileImporter(.modelDirectories)
                    } label: {
                        Label("Add Folder", systemImage: "plus")
                            .font(.caption.bold())
                    }
                    .buttonStyle(.sortyProminent(size: .small))
                    .accessibilityIdentifier("AddModelDirectoryButton")
                }
            }

            if manager.modelDirectories.isEmpty {
                VStack(spacing: 10) {
                    if let image = SortyResources.image(named: "TeachSortyExampleFolders") {
                        Image(nsImage: image)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFit()
                            .frame(width: 72, height: 72)
                            .opacity(emptyExampleFoldersHasAppeared ? 1 : 0)
                            .scaleEffect(emptyExampleFoldersHasAppeared ? 1 : 0.8)
                            .animation(
                                reduceMotion
                                    ? .sortyQuick
                                    : .sortySpringStandard.delay(0.1),
                                value: emptyExampleFoldersHasAppeared
                            )
                            .accessibilityHidden(true)
                    }
                    Text("No reference directories")
                        .font(.subheadline.bold())
                        .opacity(emptyExampleFoldersHasAppeared ? 1 : 0)
                        .offset(y: emptyExampleFoldersHasAppeared ? 0 : 8)
                        .animation(
                            reduceMotion
                                ? .sortyQuick
                                : .sortySpringStandard.delay(0.2),
                            value: emptyExampleFoldersHasAppeared
                        )
                    Button {
                        presentFileImporter(.modelDirectories)
                    } label: {
                        Label("Add Folder", systemImage: "plus")
                            .font(.caption.bold())
                    }
                    .buttonStyle(.sortyProminent(size: .small))
                    .accessibilityIdentifier("EmptyStateAddModelDirectoryButton")
                    .opacity(emptyExampleFoldersHasAppeared ? 1 : 0)
                    .offset(y: emptyExampleFoldersHasAppeared ? 0 : 10)
                    .animation(
                        reduceMotion
                            ? .sortyQuick
                            : .sortySpringStandard.delay(0.3),
                        value: emptyExampleFoldersHasAppeared
                    )
                }
                .padding(20)
                .frame(maxWidth: .infinity)
                .sortyInsetSurface(cornerRadius: SortyDesignSystem.Radius.lg)
                .clipShape(RoundedRectangle(cornerRadius: SortyDesignSystem.Radius.lg, style: .continuous))
                .task {
                    guard !emptyExampleFoldersHasAppeared else { return }
                    if !reduceMotion {
                        try? await Task.sleep(for: .milliseconds(100))
                    }
                    guard !Task.isCancelled else { return }
                    emptyExampleFoldersHasAppeared = true
                }
            } else {
                VStack(spacing: 6) {
                    ForEach(manager.modelDirectories) { directory in
                        ModelDirectoryRow(directory: directory, manager: manager)
                    }
                }
            }
        }
        .sortyCard(padding: 20)
    }

    // MARK: - Helpers

    func presentFileImporter(_ importer: ActiveFileImporter) {
        HapticFeedbackManager.shared.tap()
        activeFileImporter = importer
        isShowingFileImporter = true
    }

    func requestSensitiveAction(
        reason: String,
        pendingAction: PendingControlAction? = nil,
        onSuccess: @escaping @MainActor () -> Void
    ) {
        if let pendingAction {
            guard self.pendingControlAction == nil else { return }
            showPendingControlAction(pendingAction)
        }

        if !FeatureFlags.sensitiveActionAuthenticationEnabled {
            onSuccess()
            return
        }

        Task { @MainActor in
            let didAuthenticate = await SecurityManager.shared.authenticateForSensitiveAction(
                reason: reason)
            guard didAuthenticate else {
                HapticFeedbackManager.shared.error()
                if pendingAction != nil {
                    finishPendingControlAction(
                        title: "Authentication cancelled",
                        message: "No changes were made.",
                        icon: "xmark.circle.fill",
                        iconColor: SortyDesignSystem.Colors.warning
                    )
                }
                return
            }
            onSuccess()
        }
    }

    // MARK: - Export / Import

    func exportProfile() {
        guard manager.currentProfile != nil else { return }
        let panel = NSSavePanel()
        let learningsType = UTType(filenameExtension: "learnings", conformingTo: .json) ?? .json
        panel.allowedContentTypes = [learningsType]
        panel.nameFieldStringValue =
            "learnings_profile_\(Date().formatted(date: .numeric, time: .omitted).replacingOccurrences(of: "/", with: "-")).learnings"
        panel.message = "Export Learning Profile"

        if panel.runModal() == .OK, let url = panel.url {
            do {
                let summary = try manager.exportProfile(to: url)
                HapticFeedbackManager.shared.success()
                NotificationManager.shared.showHUDInfo(
                    title: "Learning profile exported",
                    message: "Saved \(summary.totalRecordCount) learning records with profile settings and integrity metadata.",
                    icon: "checkmark.circle.fill",
                    iconColor: SortyDesignSystem.Colors.success
                )
            } catch {
                DebugLogger.log("Failed to export profile: \(error)")
                HapticFeedbackManager.shared.error()
                manager.error = "Export failed: \(error.localizedDescription)"
            }
        }
    }

    func handleModelDirectoryImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            var addedCount = 0
            var duplicateCount = 0
            var limitReached = false
            for url in urls {
                let hasScopedAccess = url.startAccessingSecurityScopedResource()
                defer { if hasScopedAccess { url.stopAccessingSecurityScopedResource() } }
                switch manager.addModelDirectoryWithResult(url: url) {
                case .added:
                    addedCount += 1
                case .duplicate:
                    duplicateCount += 1
                case .activeLimitReached:
                    limitReached = true
                }
            }
            if addedCount > 0 {
                HapticFeedbackManager.shared.success()
                NotificationManager.shared.showHUDInfo(
                    title: addedCount == 1 ? "Example folder added" : "Example folders added",
                    message: "Sorty is scanning \(addedCount) folder\(addedCount == 1 ? "" : "s") now.",
                    icon: "folder.badge.plus",
                    iconColor: SortyDesignSystem.Colors.resolvedAccent
                )
            } else if limitReached {
                HapticFeedbackManager.shared.error()
                NotificationManager.shared.showHUDInfo(
                    title: "Five example folders active",
                    message: "Pause or remove one before adding another.",
                    icon: "exclamationmark.triangle.fill",
                    iconColor: SortyDesignSystem.Colors.warning
                )
            } else if duplicateCount > 0 {
                HapticFeedbackManager.shared.error()
                NotificationManager.shared.showHUDInfo(
                    title: "Folder already added",
                    message: "Sorty is already learning from that folder.",
                    icon: "folder.badge.questionmark",
                    iconColor: SortyDesignSystem.Colors.warning
                )
            } else {
                HapticFeedbackManager.shared.error()
            }
        case .failure(let error):
            DebugLogger.log("Model directory import failed: \(error)")
            HapticFeedbackManager.shared.error()
        }
    }

    func handleProfileImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            Task {
                do {
                    let importResult = try await manager.importProfile(from: url)
                    HapticFeedbackManager.shared.success()
                    NotificationManager.shared.showHUDInfo(
                        title: "Learning profile imported",
                        message: importResult.summaryMessage,
                        icon: "checkmark.circle.fill",
                        iconColor: SortyDesignSystem.Colors.success
                    )
                } catch {
                    DebugLogger.log("Failed to import profile: \(error)")
                    HapticFeedbackManager.shared.error()
                    manager.error = "Import failed: \(error.localizedDescription)"
                }
            }
        case .failure(let error):
            DebugLogger.log("Import failed: \(error)")
        }
    }
}
