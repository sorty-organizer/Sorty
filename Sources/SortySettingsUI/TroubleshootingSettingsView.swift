//
//  TroubleshootingSettingsView.swift
//  Sorty
//
//  Troubleshooting settings section
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers
import Beam
import SortyFileSystem

struct TroubleshootingSettingsView: View {
    @SortyHotReload private var hotReload
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var learningsManager: LearningsManager

    @State private var cacheSize: String = "Calculating..."
    @State private var isClearingCache = false
    @State private var cacheSizeTask: Task<Void, Never>?
    @State private var showingResetConfirmation = false
    @State private var showingDeleteDataConfirmation = false

    var body: some View {
        VStack(spacing: 16) {
            SettingsCard(title: "Maintenance", icon: "wrench.and.screwdriver", color: .orange) {
                HStack(spacing: 10) {
                    MaintenanceActionTile(
                        title: "Cache",
                        description: "Clear temporary files and cached app data.",
                        detail: cacheSize,
                        icon: "internaldrive",
                        color: SortyDesignSystem.Colors.warning,
                        buttonTitle: isClearingCache ? "Clearing…" : "Clear",
                        buttonIcon: "trash",
                        focusTarget: .troubleshootingCache,
                        isBusy: isClearingCache
                    ) {
                        clearCache()
                    }
                    .accessibilityIdentifier("ClearCacheButton")

                    MaintenanceActionTile(
                        title: "Learnings Data",
                        description: "Delete recorded patterns and personalizations.",
                        detail: nil,
                        icon: "brain.head.profile",
                        color: SortyDesignSystem.Colors.resolvedAccent,
                        buttonTitle: "Delete All",
                        buttonIcon: "trash",
                        focusTarget: .troubleshootingLearnings
                    ) {
                        showingDeleteDataConfirmation = true
                    }

                    MaintenanceActionTile(
                        title: "All Sorty Data",
                        description: "Erase settings, history, learnings, credentials, and caches.",
                        detail: nil,
                        icon: "arrow.counterclockwise",
                        color: SortyDesignSystem.Colors.error,
                        buttonTitle: appState.isDeletingUsageData ? "Erasing…" : "Erase All",
                        buttonIcon: "trash",
                        focusTarget: .troubleshootingReset,
                        isBusy: appState.isDeletingUsageData
                    ) {
                        showingResetConfirmation = true
                    }
                    .accessibilityIdentifier("EraseAllDataButton")
                }
            }
            .settingsFocusable(.troubleshootingMaintenance)
            .onAppear {
                calculateCacheSize()
            }
            .onDisappear {
                cacheSizeTask?.cancel()
            }
            .alert("Delete All Learning Data?", isPresented: $showingDeleteDataConfirmation) {
                Button("Cancel", role: .cancel) {}
                Button("Delete", role: .destructive) {
                    Task {
                        let didClear = await learningsManager.clearAllData()
                        if didClear {
                            HapticFeedbackManager.shared.success()
                        } else {
                            HapticFeedbackManager.shared.error()
                        }
                    }
                }
            } message: {
                Text("This will permanently delete all your learning data. This cannot be undone.")
            }
            .alert("Erase All Sorty Data?", isPresented: $showingResetConfirmation) {
                Button("Keep Data", role: .cancel) {}
                Button("Erase All Data", role: .destructive) {
                    appState.deleteUsageData()
                }
            } message: {
                Text("This permanently removes Sorty settings, history, learnings, saved credentials, and caches from this Mac. You'll return to onboarding. This cannot be undone.")
            }

            SupportReportsCard()
        }
    }

    private func calculateCacheSize() {
        // Cancel any in-flight scan so a stale result can never overwrite a newer one.
        cacheSizeTask?.cancel()
        let directories = cacheDirectories
        cacheSizeTask = Task.detached(priority: .utility) {
            let size = CacheMaintenance.totalSize(of: directories)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard !Task.isCancelled else { return }
                cacheSize = CacheMaintenance.formatBytes(size)
            }
        }
    }

    private func clearCache() {
        guard !isClearingCache else { return }
        isClearingCache = true
        cacheSizeTask?.cancel()
        cacheSize = "Clearing…"
        HapticFeedbackManager.shared.tap()

        Task {
            // File I/O runs off the main actor so a large cache never freezes Settings.
            let deletionErrors = await Task.detached(priority: .userInitiated) {
                CacheMaintenance.clear()
            }.value

            URLCache.shared.removeAllCachedResponses()
            FileThumbnailProvider.shared.clearCache()
            ImageVisionAnalyzer.clearSharedCache()

            isClearingCache = false
            calculateCacheSize()

            if let error = deletionErrors.first {
                HapticFeedbackManager.shared.error()
                NotificationManager.shared.showError(
                    message: "Some cached data could not be cleared: \(error.userFacingMessage)"
                )
            } else {
                HapticFeedbackManager.shared.success()
            }
        }
    }

    private var cacheDirectories: [URL] {
        CacheMaintenance.cacheDirectories()
    }
}


// MARK: - Components





#Preview {
    TroubleshootingSettingsView()
        .environmentObject(SettingsViewModel())
        .environmentObject(NotificationSettingsManager.shared)
        .environmentObject(AppState())
        .environmentObject(LearningsManager())
        .frame(width: 560, height: 300)
}
