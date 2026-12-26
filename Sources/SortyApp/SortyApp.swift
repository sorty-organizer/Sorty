//
//  SortyApp.swift
//  Sorty
//
//  Created on macOS
//

import Darwin
import SwiftUI
import os

#if canImport(SortyLib)
    import SortyLib
#endif

private enum SortyAppLog {
    static func log(_ message: @autoclosure () -> String) {
        #if canImport(SortyLib)
        LogManager.shared.log(message(), level: .debug, category: "SortyApp")
        #else
        Logger(subsystem: "com.sorty.app", category: "SortyApp").debug("\(message())")
        #endif
    }
}

@MainActor
private final class ApplicationRemovalMonitor {
    private let originalApplicationURL: URL
    private let fileDescriptor: Int32
    private let onMovedToTrash: @MainActor @Sendable (URL?) async -> Bool
    private var source: DispatchSourceFileSystemObject?
    private var hasHandledRemoval = false
    private var isHandlingRemoval = false

    init?(onMovedToTrash: @escaping @MainActor @Sendable (URL?) async -> Bool) {
        let applicationURL = Bundle.main.bundleURL.standardizedFileURL
        let descriptor = open(applicationURL.path, O_EVTONLY)
        guard descriptor >= 0 else { return nil }

        originalApplicationURL = applicationURL
        fileDescriptor = descriptor
        self.onMovedToTrash = onMovedToTrash
    }

    func start() {
        guard source == nil else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fileDescriptor,
            eventMask: [.delete, .rename, .revoke],
            queue: .main
        )
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                self?.handleFileSystemEvent()
            }
        }
        source.setCancelHandler { [fileDescriptor] in
            close(fileDescriptor)
        }
        self.source = source
        source.resume()
    }

    private func handleFileSystemEvent() {
        guard !hasHandledRemoval, !isHandlingRemoval,
              !FileManager.default.fileExists(atPath: originalApplicationURL.path) else {
            return
        }

        isHandlingRemoval = true
        let movedURL = currentPathForOpenApplicationBundle()
        Task { @MainActor in
            hasHandledRemoval = await onMovedToTrash(movedURL)
            isHandlingRemoval = false
        }
    }

    private func currentPathForOpenApplicationBundle() -> URL? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard fcntl(fileDescriptor, F_GETPATH, &buffer) == 0 else { return nil }
        let path = String(
            decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) },
            as: UTF8.self
        )
        return URL(fileURLWithPath: path, isDirectory: true)
            .standardizedFileURL
    }
}

@MainActor
private final class BuildAutoCloseMonitor {
    private let fileDescriptor: Int32
    private let onRequest: @MainActor @Sendable () -> Void
    private var source: DispatchSourceFileSystemObject?

    init?(containerURL: URL, onRequest: @escaping @MainActor @Sendable () -> Void) {
        let descriptor = open(containerURL.path, O_EVTONLY)
        guard descriptor >= 0 else { return nil }

        fileDescriptor = descriptor
        self.onRequest = onRequest
    }

    func start() {
        guard source == nil else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fileDescriptor,
            eventMask: [.write, .rename, .delete, .revoke],
            queue: .main
        )
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                self?.onRequest()
            }
        }
        source.setCancelHandler { [fileDescriptor] in
            close(fileDescriptor)
        }
        self.source = source
        source.resume()
    }
}

@MainActor
class SortyAppDelegate: NSObject, NSApplicationDelegate {
    private static let confirmQuitWhileOrganizingKey = "confirmQuitWhileOrganizing"
    private static let buildAutoCloseRequestFileName = ".build-auto-close-request"
    private static let appGroupIdentifier = "group.com.sorty.app"
    @MainActor static var forceQuit = false
    private var recoveryWindowController: NSWindowController?
    private var applicationRemovalMonitor: ApplicationRemovalMonitor?
    private var buildAutoCloseMonitor: BuildAutoCloseMonitor?
    private var buildAutoCloseContainerURL: URL?
    private var cacheEvictionTask: Task<Void, Never>?
    private var memoryPressureSource: DispatchSourceMemoryPressure?
    private var lastWarningEviction: ContinuousClock.Instant?
    private let launchStartedAt = Date()
    private var applicationObservers: [NSObjectProtocol] = []

    var launchDuration: TimeInterval {
        Date().timeIntervalSince(launchStartedAt)
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Apple requires the notification center delegate before launch
        // finishes; without it, actions that cold-launch Sorty are dropped.
        // This only installs the delegate, with no permission prompts or
        // analytics, and leaves the manager itself lazily constructed.
        #if canImport(SortyLib)
            NotificationManager.installNotificationCenterDelegateIfNeeded()
        #endif

        // Keep pre-frame work minimal: NotificationManager and other services
        // start lazily after the first frame (see scheduleIdleStartupWorkIfNeeded).
        ApplicationMover.offerToMoveToApplicationsIfNeeded()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        applicationRemovalMonitor = ApplicationRemovalMonitor { [weak self] movedApplicationURL in
            await self?.finishExternalUninstall(movedApplicationURL: movedApplicationURL) ?? false
        }
        applicationRemovalMonitor?.start()
        configureBuildAutoCloseMonitor()
    }

    override init() {
        super.init()
        configureMemoryPressureEviction()
        applicationObservers.append(NotificationCenter.default.addObserver(
            forName: .forceQuitSorty,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                SortyAppDelegate.forceQuit = true
            }
        })
        applicationObservers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.scheduleCacheEviction()
            }
        })
        applicationObservers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.cacheEvictionTask?.cancel()
                self?.cacheEvictionTask = nil
            }
        })
    }

    /// Watches the app-group container for a build-script quit request. The
    /// container lookup talks to the container manager and can stall for tens
    /// of milliseconds, so it runs off the main thread after launch instead of
    /// inside the delegate initializer.
    private func configureBuildAutoCloseMonitor() {
        let appGroupIdentifier = Self.appGroupIdentifier
        Task { @MainActor [weak self] in
            let containerURL = await Task.detached(priority: .utility) {
                FileManager.default.containerURL(
                    forSecurityApplicationGroupIdentifier: appGroupIdentifier
                )
            }.value
            guard let self, let containerURL else { return }

            self.buildAutoCloseContainerURL = containerURL
            self.buildAutoCloseMonitor = BuildAutoCloseMonitor(containerURL: containerURL) { [weak self] in
                self?.finishBuildRequestedQuitIfSafe()
            }
            self.buildAutoCloseMonitor?.start()
            self.finishBuildRequestedQuitIfSafe()
        }
    }

    private func configureMemoryPressureEviction() {
        let source = DispatchSource.makeMemoryPressureSource(
            eventMask: [.warning, .critical],
            queue: .main
        )
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self, let flags = self.memoryPressureSource?.data else { return }
                // Avoid a purge and re-decode cycle on every repeated warning.
                // Critical pressure always releases transient caches immediately.
                let now = ContinuousClock.now
                if !flags.contains(.critical), let lastWarningEviction = self.lastWarningEviction,
                   now - lastWarningEviction < .seconds(15) { return }
                self.lastWarningEviction = now
                self.clearImageCaches()
            }
        }
        memoryPressureSource = source
        source.resume()
    }

    private func scheduleCacheEviction() {
        cacheEvictionTask?.cancel()
        cacheEvictionTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .seconds(60))
            } catch {
                return
            }
            guard !NSApp.isActive else { return }
            self?.clearImageCaches()
            self?.cacheEvictionTask = nil
        }
    }

    var onEvictTransientCaches: (@MainActor () -> Void)?

    private func clearImageCaches() {
        cacheEvictionTask?.cancel()
        cacheEvictionTask = nil
        FileThumbnailProvider.shared.clearCache()
        SortyResources.clearImageCache()
        #if canImport(SortyLib)
            FileThumbnailView.clearIconCache()
            AnalysisIconProvider.clearCache()
            onEvictTransientCaches?()
            Task(priority: .utility) {
                await ContentAnalyzer.evictSharedCacheMemory()
            }
        #endif
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if Self.forceQuit {
            Self.forceQuit = false
            return .terminateNow
        }

        #if canImport(SortyLib)
            guard shouldWarnBeforeQuitForActiveAutomation,
                let warningContext = quitWarningContext
            else {
                return .terminateNow
            }

            return presentQuitWarning(for: warningContext)
        #else
            return .terminateNow
        #endif
    }

    private func finishExternalUninstall(movedApplicationURL: URL?) async -> Bool {
        #if canImport(SortyLib)
            // The uninstaller removes the analytics queue, so send first.
            AnalyticsManager.shared.captureWorkflow(
                workflow: "app",
                stage: "deleted",
                outcome: "success",
                properties: ["source": "moved_to_trash"]
            )
            await AnalyticsManager.shared.flushBeforeExit()
            guard let report = await Task.detached(priority: .userInitiated, operation: {
                SortyUninstaller.runAfterExternalApplicationRemoval(
                    movedApplicationURL: movedApplicationURL
                )
            }).value else { return false }
            if report.didScheduleApplicationRemoval {
                Self.forceQuit = true
                NSApp.terminate(nil)
                return true
            }

            let failedItems = report.blockingFailureDescriptions.joined(separator: ", ")
            let detail = failedItems.isEmpty
                ? "macOS couldn't finish removing Sorty."
                : "Sorty couldn't remove its \(failedItems)."
            AnalyticsManager.shared.captureWorkflow(
                workflow: "app",
                stage: "delete",
                outcome: "failed",
                properties: [
                    "source": "moved_to_trash",
                    "count_bucket": AnalyticsManager.countBucket(report.blockingFailureDescriptions.count),
                ]
            )
            let alert = NSAlert()
            alert.alertStyle = .critical
            alert.messageText = "Sorty Could Not Finish Uninstalling"
            alert.informativeText = "\(detail) Restore Sorty from Trash, reopen it, and use Help > Uninstall Sorty."
            alert.addButton(withTitle: "OK")
            alert.runModal()
            return true
        #else
            return false
        #endif
    }

    #if canImport(SortyLib)
        /// Lets a local build dismiss an app-modal picker once no organization is active.
        /// Real organization work remains protected by the normal quit warning.
        private func finishBuildRequestedQuitIfSafe() {
            guard shouldAllowBuildRequestedQuit,
                !FolderOrganizer.hasRunningOrganizations
            else {
                return
            }

            NSApp.abortModal()
            NSApp.terminate(nil)
        }

        private enum QuitWarningContext {
            case runningActivities(Int)
            case watchedFolders(Int)
        }

        private var shouldWarnBeforeQuitForActiveAutomation: Bool {
            let defaults = UserDefaults.standard
            if defaults.object(forKey: Self.confirmQuitWhileOrganizingKey) == nil {
                return true
            }
            return defaults.bool(forKey: Self.confirmQuitWhileOrganizingKey)
        }

        private var shouldAllowBuildRequestedQuit: Bool {
            guard let containerURL = buildAutoCloseContainerURL else { return false }

            return FileManager.default.fileExists(
                atPath: containerURL.appendingPathComponent(Self.buildAutoCloseRequestFileName).path
            )
        }

        private var quitWarningContext: QuitWarningContext? {
            if shouldAllowBuildRequestedQuit && !FolderOrganizer.hasRunningOrganizations {
                return nil
            }

            if FolderOrganizer.hasRunningOrganizations {
                return .runningActivities(FolderOrganizer.runningOrganizationCount)
            }

            // Running work above still warns. Idle monitoring resumes after the
            // relaunch, and a prompt here would stall Sparkle's install.
            guard !SparkleUpdateManager.isRelaunchingForUpdate,
                  shouldContinueRunningWhenLastWindowCloses else {
                return nil
            }

            let watchedCount = activeWatchedAutoOrganizeFolderCount
            guard watchedCount > 0 else {
                return nil
            }

            return .watchedFolders(watchedCount)
        }

        private var activeWatchedAutoOrganizeFolderCount: Int {
            #if canImport(SortyLib)
            AppRelocationService.activeWatchedAutoOrganizeFolderCount()
            #else
            0
            #endif
        }

        private var shouldContinueRunningWhenLastWindowCloses: Bool {
            let defaults = UserDefaults.standard
            let keepInBackground = defaults.bool(forKey: "keepInBackground")
            let showMenuBarExtra = defaults.bool(forKey: "showMenuBarExtra")
            return keepInBackground || showMenuBarExtra
        }

        private func presentQuitWarning(for context: QuitWarningContext)
            -> NSApplication.TerminateReply
        {
            let alert = NSAlert()
            let backgroundHint =
                shouldContinueRunningWhenLastWindowCloses
                ? " To keep automation running, close the window instead of quitting."
                : ""

            alert.alertStyle = .warning
            switch context {
            case .runningActivities(let runningCount):
                let areIs = runningCount == 1 ? "is" : "are"
                let noun = runningCount == 1 ? "activity" : "activities"
                let activitySummary =
                    runningCount == 1
                    ? "An organize, rename, or watched-folder activity is"
                    : "\(runningCount) organize, rename, or watched-folder activities are"
                alert.messageText = "Quit Sorty while \(noun) \(areIs) running?"
                alert.informativeText =
                    "\(activitySummary) still in progress. Quitting now will interrupt active work and stop watched-folder automations until Sorty is reopened.\(backgroundHint)"

            case .watchedFolders(let watchedCount):
                let areIs = watchedCount == 1 ? "is" : "are"
                let noun = watchedCount == 1 ? "watched folder" : "watched folders"
                alert.messageText = "Quit Sorty and stop watched-folder automation?"
                alert.informativeText =
                    "\(watchedCount) \(noun) \(areIs) currently active for auto-organization. Quitting now will stop monitoring until Sorty is reopened.\(backgroundHint)"
            }

            alert.addButton(withTitle: "Quit Sorty")
            alert.addButton(withTitle: "Cancel")

            let dontAskAgainCheckbox = NSButton(
                checkboxWithTitle: "Don't ask again before quitting during activity",
                target: nil,
                action: nil
            )
            dontAskAgainCheckbox.state = .off
            alert.accessoryView = dontAskAgainCheckbox

            let response = alert.runModal()
            if response == .alertFirstButtonReturn {
                if dontAskAgainCheckbox.state == .on {
                    UserDefaults.standard.set(false, forKey: Self.confirmQuitWhileOrganizingKey)
                }
                return .terminateNow
            }

            return .terminateCancel
        }
    #endif

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        let keepInBackground = UserDefaults.standard.bool(forKey: "keepInBackground")
        let showMenuBarExtra = UserDefaults.standard.bool(forKey: "showMenuBarExtra")

        return !keepInBackground && !showMenuBarExtra
    }

    @MainActor
    func updateActivationPolicy(hideDockIcon: Bool) {
        if hideDockIcon {
            NSApp.setActivationPolicy(.accessory)
        } else {
            NSApp.setActivationPolicy(.regular)
        }
    }

    func presentRecoveryWindow<Content: View>(rootView: Content) {
        guard recoveryWindowController == nil else {
            recoveryWindowController?.showWindow(nil)
            return
        }

        let hostingController = NSHostingController(rootView: rootView)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1100, height: 750),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Sorty"
        window.contentViewController = hostingController
        window.center()

        let controller = NSWindowController(window: window)
        recoveryWindowController = controller
        controller.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func scheduleRecoveryWindow(rootView: @escaping @MainActor () -> AnyView) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(750))
            let hasMainWindow = NSApplication.shared.windows.contains { window in
                window.canBecomeMain && (window.isVisible || window.isMiniaturized)
            }
            guard !hasMainWindow else { return }
            presentRecoveryWindow(rootView: rootView())
        }
    }
}

@MainActor
private enum ApplicationMover {
    private static var isMoving = false
    private static let suggestionIdentifier = "move-to-applications"
    private static let suggestionDismissalKey = "hasDismissedMoveToApplicationsSuggestion"
    private static let onboardingCompletionKey = "hasCompletedOnboarding"

    static func offerToMoveToApplicationsIfNeeded() {
        // Defer until onboarding completes so the HUD never covers setup.
        // The SortyApp onboarding-completion observer re-invokes this.
        if !UserDefaults.standard.bool(forKey: onboardingCompletionKey) {
            SortyAppLog.log("SortyMove: skipping suggestion (onboarding not complete)")
            return
        }
        let sourceURL = AppRelocationService.originalBundleURL()
        #if DEBUG
            // Do not nag when launching directly from the build output. A copied
            // debug app should behave like a distributed app.
            //   SORTY_FORCE_MOVE_SUGGESTION=1 make dev
            let forceForTesting =
                ProcessInfo.processInfo.environment["SORTY_FORCE_MOVE_SUGGESTION"] == "1"
                || UserDefaults.standard.bool(forKey: "forceMoveToApplicationsSuggestion")
            if !forceForTesting, isDevelopmentBuildLocation(sourceURL) {
                SortyAppLog.log("SortyMove: skipping suggestion (development build location)")
                return
            }
        #endif
        if ProcessInfo.processInfo.arguments.contains("--release-launch-smoke-test") {
            return
        }
        if ProcessInfo.processInfo.arguments.contains("--uitesting") {
            return
        }
        if UserDefaults.standard.bool(forKey: suggestionDismissalKey) {
            SortyAppLog.log("SortyMove: skipping suggestion (dismissed)")
            return
        }
        let bundlePath = sourceURL.path
        guard !isInApplicationsFolder(sourceURL) else {
            SortyAppLog.log("SortyMove: skipping suggestion (already in Applications: \(bundlePath))")
            return
        }
        SortyAppLog.log("SortyMove: scheduling suggestion for \(bundlePath)")

        // Let the main window and HUD overlay appear before suggesting.
        // Re-check onboarding here: a launch that skipped scheduling invokes
        // this again on completion, and a restart into onboarding must not pop.
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            if UserDefaults.standard.bool(forKey: suggestionDismissalKey) {
                return
            }
            guard UserDefaults.standard.bool(forKey: onboardingCompletionKey) else { return }
            guard !AppRelocationService.isInApplicationsFolder(AppRelocationService.originalBundleURL()) else { return }
            SortyAppLog.log("SortyMove: showing suggestion HUD")
            AnalyticsManager.shared.captureWorkflow(workflow: "app", stage: "move_suggested", outcome: "started")
            suggestMoveToApplications()
        }
    }

    private static func isDevelopmentBuildLocation(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        if path.contains("/DerivedData/") || path.contains("/.build/") {
            return true
        }

        let repositoryURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .standardizedFileURL
        return path.hasPrefix(repositoryURL.path + "/")
    }

    private static func suggestMoveToApplications() {
        #if canImport(SortyLib)
            let sourceURL = AppRelocationService.originalBundleURL()
            NotificationManager.shared.showHUDInfo(
                title: "Move Sorty to Applications?",
                message:
                    "Sorty runs fine from here, but moving it to Applications keeps updates and Finder features reliable.",
                icon: "folder.fill.badge.plus",
                iconColor: SortyDesignSystem.Colors.info,
                identifier: suggestionIdentifier,
                isPersistent: true,
                actions: [
                    HUDNotificationAction(
                        title: "Move to Applications",
                        systemImage: "arrow.down.app.fill"
                    ) {
                        HapticFeedbackManager.shared.success()
                        NotificationManager.shared.dismissHUD(identifier: suggestionIdentifier)
                        moveAndRelaunch(from: sourceURL)
                    },
                    HUDNotificationAction(
                        title: "Not Now",
                        systemImage: "clock"
                    ) {
                        HapticFeedbackManager.shared.tap()
                        AnalyticsManager.shared.captureWorkflow(workflow: "app", stage: "move_not_now", outcome: "success")
                        NotificationManager.shared.dismissHUD(identifier: suggestionIdentifier)
                    },
                    HUDNotificationAction(title: "Don't Ask Again") {
                        HapticFeedbackManager.shared.selection()
                        UserDefaults.standard.set(true, forKey: suggestionDismissalKey)
                        AnalyticsManager.shared.captureWorkflow(workflow: "app", stage: "move_dismissed", outcome: "success")
                        NotificationManager.shared.dismissHUD(identifier: suggestionIdentifier)
                    },
                ]
            )
        #endif
    }

    private static func isInApplicationsFolder(_ url: URL) -> Bool {
        AppRelocationService.isInApplicationsFolder(url)
    }


    private static func moveAndRelaunch(from sourceURL: URL) {
        guard !isMoving else { return }
        isMoving = true
        let destinationURL = AppRelocationService.destinationForMove(from: sourceURL)
        // Move instead of copying so the downloaded app is not left behind,
        // then strip quarantine so the installed app launches without
        // Gatekeeper translocation (which would re-trigger this prompt).
        Task {
            defer { isMoving = false }
            let analytics = AnalyticsManager.shared
            analytics.captureWorkflow(workflow: "app", stage: "move_started", outcome: "started")
            switch await AppRelocationService.move(source: sourceURL, destination: destinationURL) {
            case .moved:
                analytics.captureWorkflow(workflow: "app", stage: "moved", outcome: "success")
                await analytics.flushBeforeExit()
                relaunch(at: destinationURL)
                quitImmediately()
            case .cancelled:
                analytics.captureWorkflow(workflow: "app", stage: "move", outcome: "cancelled")
            case let .failed(message, reason):
                analytics.captureWorkflow(
                    workflow: "app",
                    stage: "move",
                    outcome: "failed",
                    properties: ["failure_reason": reason]
                )
                presentMoveFailure(message: message, reason: reason, sourceURL: sourceURL)
            }
        }
    }

    /// Explains a failed move and offers the manual route: Finder can always
    /// move the app, and App Management access lets the next attempt replace
    /// an existing copy.
    private static func presentMoveFailure(message: String, reason: String, sourceURL: URL) {
        let offersAppManagement = reason == "replace_blocked"
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Sorty couldn’t be moved"
        alert.informativeText = message
        alert.addButton(withTitle: "Show in Finder")
        if offersAppManagement {
            alert.addButton(withTitle: "Open App Management")
        }
        alert.addButton(withTitle: "Not Now")
        let handleResponse: @MainActor (NSApplication.ModalResponse) -> Void = { response in
            switch response {
            case .alertFirstButtonReturn:
                NSWorkspace.shared.open(URL(fileURLWithPath: AppRelocationService.applicationsPath, isDirectory: true))
                NSWorkspace.shared.activateFileViewerSelecting([sourceURL])
            case .alertSecondButtonReturn where offersAppManagement:
                openAppManagementSettings()
            default:
                break
            }
        }
        if let window = NSApp.mainWindow, window.isVisible, window.attachedSheet == nil {
            alert.beginSheetModal(for: window, completionHandler: handleResponse)
        } else {
            ModalAlertPresenter.present(alert, completion: handleResponse)
        }
    }

    private static func openAppManagementSettings() {
        let candidates = [
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AppBundles",
            "x-apple.systempreferences:com.apple.preference.security?Privacy_AppBundles",
        ]
        for candidate in candidates {
            if let url = URL(string: candidate), NSWorkspace.shared.open(url) { return }
        }
    }

    /// Waits for this instance to exit, then opens the moved copy. Opening
    /// while the old instance is still running would just re-activate it.
    private static func relaunch(at destinationURL: URL) {
        AppRelocationService.relaunch(at: destinationURL)
    }

    private static func quitImmediately() {
        SortyAppDelegate.forceQuit = true
        NSApplication.shared.terminate(nil)
    }

}

@main
struct SortyApp: App {
    @NSApplicationDelegateAdaptor(SortyAppDelegate.self) private var appDelegate
    @AppStorage("showMenuBarExtra") private var showMenuBarExtra = true
    @AppStorage("keepInBackground") private var keepInBackground = false
    @AppStorage("hideDockIcon") private var hideDockIcon = false
    @AppStorage("launchAtLogin") private var launchAtLogin = false
    @AppStorage("finderIntegrationEnabled") private var finderIntegrationEnabled = true
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false

    @StateObject private var settingsViewModel: SettingsViewModel
    @StateObject private var personaManager: PersonaManager
    @StateObject private var customPersonaStore: CustomPersonaStore
    @StateObject private var watchedFoldersManager: WatchedFoldersManager
    @StateObject private var storageLocationsManager: StorageLocationsManager
    @StateObject private var exclusionRules: ExclusionRulesManager
    @StateObject private var extensionListener: ExtensionListener
    @StateObject private var deeplinkHandler: DeeplinkHandler
    @StateObject private var learningsManager: LearningsManager
    @StateObject private var automationManager: AutomationManager
    @StateObject private var codexAuthManager: CodexCLIAuthManager
    @StateObject private var notificationSettings: NotificationSettingsManager
    @StateObject private var loginItemManager: LoginItemManager
    @StateObject private var namingPresetManager: NamingPresetManager
    @StateObject private var steeringPromptManager: SteeringPromptManager
    @StateObject private var menuBarController: MenuBarController
    @StateObject private var updateManager: SparkleUpdateManager
    @StateObject private var organizationHistory: OrganizationHistory
    @State private var automationOrganizer: FolderOrganizer?

    @State private var coordinator: AppCoordinator?
    @State private var hasConfiguredGlobals = false
    @State private var hasConfiguredOperationalServices = false
    @State private var operationalServicesTask: Task<Void, Never>?
    @State private var idleStartupTask: Task<Void, Never>?

    private var widgetSyncManager: SortyWidgetSyncManager { .shared }
    private static let launchSignpostLog = OSLog(subsystem: "com.sorty.app", category: .pointsOfInterest)

    /// Attributes manager construction in Instruments and logs slow debug constructors.
    private static func timedLaunchInit<T>(_ name: StaticString, _ make: () -> T) -> T {
        let signpostID = OSSignpostID(log: launchSignpostLog)
        os_signpost(.begin, log: launchSignpostLog, name: "Manager initialization", signpostID: signpostID, "%{public}@", String(describing: name))
        defer {
            os_signpost(.end, log: launchSignpostLog, name: "Manager initialization", signpostID: signpostID)
        }
        #if DEBUG
            let start = CFAbsoluteTimeGetCurrent()
            let value = make()
            let elapsedMS = (CFAbsoluteTimeGetCurrent() - start) * 1000
            if elapsedMS > 1 {
                SortyAppLog.log("SortyLaunch: \(name) init took \(elapsedMS)ms")
            }
            return value
        #else
            return make()
        #endif
    }

    init() {
        let launchInitStart = CFAbsoluteTimeGetCurrent()
        _settingsViewModel = StateObject(wrappedValue: Self.timedLaunchInit("SettingsViewModel") { SettingsViewModel() })
        _personaManager = StateObject(wrappedValue: Self.timedLaunchInit("PersonaManager") { PersonaManager() })
        _customPersonaStore = StateObject(wrappedValue: Self.timedLaunchInit("CustomPersonaStore") { CustomPersonaStore() })
        _watchedFoldersManager = StateObject(wrappedValue: Self.timedLaunchInit("WatchedFoldersManager") { WatchedFoldersManager() })
        _storageLocationsManager = StateObject(wrappedValue: Self.timedLaunchInit("StorageLocationsManager") { StorageLocationsManager() })
        _exclusionRules = StateObject(wrappedValue: Self.timedLaunchInit("ExclusionRulesManager") { ExclusionRulesManager() })
        _extensionListener = StateObject(wrappedValue: Self.timedLaunchInit("ExtensionListener") { ExtensionListener() })
        _deeplinkHandler = StateObject(wrappedValue: Self.timedLaunchInit("DeeplinkHandler") { DeeplinkHandler.shared })
        _learningsManager = StateObject(wrappedValue: Self.timedLaunchInit("LearningsManager") { LearningsManager() })
        _automationManager = StateObject(wrappedValue: Self.timedLaunchInit("AutomationManager") { AutomationManager() })
        _notificationSettings = StateObject(wrappedValue: Self.timedLaunchInit("NotificationSettingsManager") { NotificationSettingsManager.shared })
        _loginItemManager = StateObject(wrappedValue: Self.timedLaunchInit("LoginItemManager") { LoginItemManager.shared })
        _namingPresetManager = StateObject(wrappedValue: Self.timedLaunchInit("NamingPresetManager") { NamingPresetManager.shared })
        _steeringPromptManager = StateObject(wrappedValue: Self.timedLaunchInit("SteeringPromptManager") { SteeringPromptManager.shared })
        _menuBarController = StateObject(wrappedValue: Self.timedLaunchInit("MenuBarController") { MenuBarController() })
        _updateManager = StateObject(wrappedValue: Self.timedLaunchInit("SparkleUpdateManager") { SparkleUpdateManager() })

        _organizationHistory = StateObject(wrappedValue: Self.timedLaunchInit("OrganizationHistory") { OrganizationHistory() })
        _codexAuthManager = StateObject(wrappedValue: Self.timedLaunchInit("CodexCLIAuthManager") { CodexCLIAuthManager() })

        UserDefaults.standard.register(defaults: [
            "showMenuBarExtra": true,
            "keepInBackground": false,
            "hideDockIcon": false,
            "launchAtLogin": false,
            "confirmQuitWhileOrganizing": true,
            "finderIntegrationEnabled": true,
        ])

        // UI-test seeding stays off the init path; the harness task seeds
        // after first paint before any persisted-state load.

        #if DEBUG
            SortyAppLog.log("SortyLaunch: SortyApp.init total \((CFAbsoluteTimeGetCurrent() - launchInitStart) * 1000)ms")
        #endif
    }

    @SceneBuilder
    var body: some Scene {
        productionScenes
#if DEBUG
        accentPrototypeScenes
#endif

        MenuBarExtra(
            isInserted: Binding(
                get: { showMenuBarExtra || keepInBackground },
                set: { isInserted in
                    // AppKit reports insertion during scene updates, including
                    // unchanged values. Avoid feeding those back into AppStorage.
                    guard showMenuBarExtra != isInserted else { return }
                    showMenuBarExtra = isInserted
                }
            )
        ) {
            MenuBarView()
                .tint(SortyDesignSystem.Colors.resolvedAccent)
                .accentColor(SortyDesignSystem.Colors.resolvedAccent)
                .environmentObject(watchedFoldersManager)
                .environmentObject(loginItemManager)
                .environmentObject(notificationSettings)
                .environmentObject(menuBarController)
                .task {
                    await configureGlobalsIfNeeded()
                }
        } label: {
            MenuBarLabel()
                .environmentObject(menuBarController)
        }
        .menuBarExtraStyle(.window)
    }

    @SceneBuilder
    private var productionScenes: some Scene {
        WindowGroup("Sorty", id: "main") {
            mainWindowContent(launchRequest: .constant(nil))
        }
        .windowStyle(.automatic)
        .defaultSize(width: 1100, height: 750)
        .windowResizability(.contentMinSize)
        .defaultLaunchBehavior(.presented)

        WindowGroup(for: WindowLaunchRequest.self) { launchRequest in
            mainWindowContent(launchRequest: launchRequest)
        }
        .windowStyle(.automatic)
        .defaultSize(width: 1100, height: 750)
        .windowResizability(.contentMinSize)
        .commands {
            SortyCommands()
        }
    }

    #if DEBUG
    @SceneBuilder
    private var accentPrototypeScenes: some Scene {
        accentPrototypeWindow("Rose", id: "accent-rose", color: Color(red: 0.85, green: 0.235, blue: 0.353))
        accentPrototypeWindow("Indigo", id: "accent-indigo", color: Color(red: 0.31, green: 0.35, blue: 0.80))
        accentPrototypeWindow("Teal", id: "accent-teal", color: Color(red: 0.02, green: 0.50, blue: 0.54))
        accentPrototypeWindow("Emerald", id: "accent-emerald", color: Color(red: 0.08, green: 0.52, blue: 0.35))
        accentPrototypeWindow("Amber", id: "accent-amber", color: Color(red: 0.78, green: 0.40, blue: 0.04))
        accentPrototypeWindow("Violet", id: "accent-violet", color: Color(red: 0.54, green: 0.26, blue: 0.73))
    }

    private func accentPrototypeWindow(_ name: String, id: String, color: Color) -> some Scene {
        WindowGroup("Sorty · \(name)", id: id) {
            // Debug-only prototypes, never registered in Release.
            if ProcessInfo.processInfo.environment["SORTY_ACCENT_PROTOTYPE"] == "1" {
                mainWindowContent(launchRequest: .constant(nil), accent: color)
                    .environment(\.isAccentPrototypeWindow, true)
            }
        }
        .windowStyle(.automatic)
        .defaultSize(width: 900, height: 680)
        .defaultLaunchBehavior(.suppressed)
    }
    #endif

    @ViewBuilder
    private func mainWindowContent(
        launchRequest: Binding<WindowLaunchRequest?>,
        accent: Color? = nil
    ) -> some View {
        mainWindowIntegrationHandlers(
            mainWindowConfigurationHandlers(
                mainWindowRootView(launchRequest: launchRequest, accent: accent)
            )
        )
    }

    private func mainWindowConfigurationHandlers<Content: View>(_ content: Content) -> some View {
        content
            .onAppear {
                appDelegate.scheduleRecoveryWindow {
                    AnyView(mainWindowContent(launchRequest: .constant(nil)))
                }
            }
            .task {
                await configureGlobalsIfNeeded()
            }
            .onChange(of: settingsViewModel.config) { _, newConfig in
                Task { @MainActor in
                    if let automationOrganizer {
                        try? await automationOrganizer.configure(with: newConfig)
                    }
                }
            }
            .onChange(of: hideDockIcon) { _, newValue in
                appDelegate.updateActivationPolicy(hideDockIcon: newValue)
            }
    }

    private func mainWindowIntegrationHandlers<Content: View>(_ content: Content) -> some View {
        content
            .onChange(of: finderIntegrationEnabled) { _, newValue in
                if newValue, hasCompletedOnboarding {
                    ExtensionCommunication.beginMonitoringFinderSyncRuntime()
                }
            }
            .onChange(of: hasCompletedOnboarding) { _, isComplete in
                if isComplete {
                    ApplicationMover.offerToMoveToApplicationsIfNeeded()
                }
                Task {
                    if isComplete {
                        await configureOperationalServicesIfNeeded()
                    }
                    guard isComplete, finderIntegrationEnabled else { return }
                    ExtensionCommunication.beginMonitoringFinderSyncRuntime()
                }
            }
            .onChange(of: watchedFoldersManager.activeFolderCount) { _, _ in
                // Debounced downstream: operational services are single-flight
                // and widget sync coalesces bursts (250ms) with a content-
                // equality skip, so rapid hydration publishes cost one pass.
                // Skip entirely before globals hydration to avoid pre-frame I/O.
                guard hasConfiguredGlobals else { return }
                if watchedFoldersManager.activeFolderCount > 0 {
                    Task {
                        await configureOperationalServicesIfNeeded()
                        await configureAutomationIfNeeded()
                    }
                }
                widgetSyncManager.scheduleSync(
                    watchedFoldersManager: watchedFoldersManager,
                    storageLocationsManager: storageLocationsManager
                )
            }
            .onChange(of: storageLocationsManager.locations) { _, _ in
                guard hasConfiguredGlobals else { return }
                widgetSyncManager.scheduleSync(
                    watchedFoldersManager: watchedFoldersManager,
                    storageLocationsManager: storageLocationsManager
                )
            }
    }

    private func mainWindowRootView(
        launchRequest: Binding<WindowLaunchRequest?>,
        accent: Color?
    ) -> some View {
        MainWindowRootView(
            launchRequest: launchRequest.wrappedValue,
            coordinator: coordinator,
            history: organizationHistory,
            updateManager: updateManager,
            personaManager: personaManager,
            customPersonaStore: customPersonaStore,
            watchedFoldersManager: watchedFoldersManager,
            storageLocationsManager: storageLocationsManager,
            exclusionRules: exclusionRules,
            deeplinkHandler: deeplinkHandler,
            automationManager: automationManager,
            menuBarController: menuBarController,
            extensionListener: extensionListener,
            notificationSettings: notificationSettings,
            loginItemManager: loginItemManager,
            namingPresetManager: namingPresetManager,
            steeringPromptManager: steeringPromptManager,
            learningsManager: learningsManager,
            startTelemetry: {
                ReliabilityManager.shared.startIfAuthorized()
                AnalyticsManager.shared.startIfAuthorized(launchDuration: appDelegate.launchDuration)
                // Forward watched-folder lifecycle events (the manager itself
                // cannot depend on the analytics stack).
                WatchedFoldersManager.eventReporter = { event in
                    AnalyticsManager.shared.captureFeature(
                        feature: event.feature,
                        subfeature: event.subfeature,
                        action: event.action,
                        outcome: event.outcome,
                        properties: event.properties.mapValues { $0 as Any }
                    )
                }
                // AI clients in SortyAI cannot depend on shared infra here,
                // so inject the live stores once at startup.
                AIKeychain.shared = LiveAIKeychainStore()
                if hasConfiguredOperationalServices {
                    ReliabilityManager.shared.finishLaunchSpan()
                }
            }
        )
        .tint(accent ?? SortyDesignSystem.Colors.resolvedAccent)
        .accentColor(accent ?? SortyDesignSystem.Colors.resolvedAccent)
        .environmentObject(settingsViewModel)
        .environmentObject(personaManager)
        .environmentObject(customPersonaStore)
        .environmentObject(watchedFoldersManager)
        .environmentObject(storageLocationsManager)
        .environmentObject(exclusionRules)
        .environmentObject(extensionListener)
        .environmentObject(deeplinkHandler)
        .environmentObject(learningsManager)
        .environmentObject(automationManager)
        .environmentObject(codexAuthManager)
        .environmentObject(notificationSettings)
        .environmentObject(loginItemManager)
        .environmentObject(namingPresetManager)
        .environmentObject(steeringPromptManager)
        .environmentObject(menuBarController)
    }

    @MainActor
    private func configureGlobalsIfNeeded() async {
        guard !hasConfiguredGlobals else { return }
        hasConfiguredGlobals = true

        // Offer scene rendering a scheduling opportunity before hydration.
        // A yield alone does not establish that a frame reached the display.
        await Task.yield()
        SortyUninstaller.discardLegacyRequest()
        LiveLearningsServices.configure()
        LiveSortyFSServices.configure()
        LiveOrganizerServices.configure()

        // Harness/UI-test seeding runs here, not in `init`, so file and
        // defaults writes never block scene creation. Seeding stays before
        // loads so hydrated state observes the seeded values.
        configureUITestStateIfNeeded()

        // Harness mode: skip heavy initialization for fast iteration
        if FeatureFlags.harnessMode {
            await settingsViewModel.loadPersistedState()
            configureHarnessMode()
            return
        }

        async let settingsLoad: Void = settingsViewModel.loadPersistedState()
        async let watchedFoldersLoad: Void = watchedFoldersManager.loadPersistedState()
        async let exclusionLoad: Void = exclusionRules.loadPersistedState()
        async let personaLoad: Void = personaManager.loadPersistedState()
        async let customPersonaLoad: Void = customPersonaStore.loadPersistedState()
        async let namingPresetLoad: Void = namingPresetManager.loadPersistedState()
        async let steeringPromptLoad: Void = steeringPromptManager.loadPersistedState()
        async let notificationLoad: Void = notificationSettings.loadPersistedState()
        _ = await (
            settingsLoad,
            watchedFoldersLoad,
            exclusionLoad,
            personaLoad,
            customPersonaLoad,
            namingPresetLoad,
            steeringPromptLoad,
            notificationLoad
        )

        appDelegate.onEvictTransientCaches = { [weak organizationHistory] in
            organizationHistory?.evictDetailCache()
        }
        appDelegate.updateActivationPolicy(hideDockIcon: hideDockIcon)
        loginItemManager.startUp()
        syncLoginItemState()

        if hasCompletedOnboarding || watchedFoldersManager.activeFolderCount > 0 {
            Task { await configureOperationalServicesIfNeeded() }
        }
        scheduleIdleStartupWorkIfNeeded()

        if ProcessInfo.processInfo.environment["XCUITEST_NOTIFICATION_ACTION"] == "showDetails" {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 800_000_000)
                NotificationCenter.default.post(name: .showOrganizationDetails, object: nil)
            }
        }
    }

    @MainActor
    private func configureOperationalServicesIfNeeded() async {
        guard !hasConfiguredOperationalServices else { return }
        if let operationalServicesTask {
            await operationalServicesTask.value
            return
        }

        let task = Task { @MainActor in
            await configureOperationalServices()
        }
        operationalServicesTask = task
        await task.value
        operationalServicesTask = nil
        hasConfiguredOperationalServices = true
    }

    @MainActor
    private func configureOperationalServices() async {

        async let historyLoad: Void = organizationHistory.loadPersistedState()
        async let storageLocationsLoad: Void = storageLocationsManager.loadPersistedState()
        async let learningsLoad: Void = learningsManager.loadPersistedState()
        _ = await (historyLoad, storageLocationsLoad, learningsLoad)

        await watchedFoldersManager.restoreSecurityScopedAccess()
        await storageLocationsManager.restoreSecurityScopedAccess()
        widgetSyncManager.startIfNeeded(
            watchedFoldersManager: watchedFoldersManager,
            storageLocationsManager: storageLocationsManager
        )

        if hasCompletedOnboarding, finderIntegrationEnabled {
            ExtensionCommunication.beginMonitoringFinderSyncRuntime()
        }

        if watchedFoldersManager.activeFolderCount > 0 {
            await configureAutomationIfNeeded()
        }
        ReliabilityManager.shared.finishLaunchSpan()
    }

    @MainActor
    private func configureAutomationIfNeeded() async {
        let automationOrganizer: FolderOrganizer
        if let existing = self.automationOrganizer {
            automationOrganizer = existing
        } else {
            let created = FolderOrganizer(history: organizationHistory)
            self.automationOrganizer = created
            coordinator = AppCoordinator(
                organizer: created,
                watchedFoldersManager: watchedFoldersManager,
                learningsManager: learningsManager,
                exclusionRules: exclusionRules
            )
            automationOrganizer = created
        }

        automationOrganizer.exclusionRules = exclusionRules
        automationOrganizer.personaManager = personaManager
        automationOrganizer.customPersonaStore = customPersonaStore
        automationOrganizer.storageLocationsManager = storageLocationsManager
        automationOrganizer.learningsManager = learningsManager
        automationOrganizer.automationManager = automationManager

        automationManager.startUp()
        try? await automationOrganizer.configure(with: settingsViewModel.config)
        menuBarController.configure(
            settings: settingsViewModel,
            automationOrganizer: automationOrganizer
        )
    }

    @MainActor
    private func scheduleIdleStartupWorkIfNeeded() {
        guard idleStartupTask == nil else { return }
        idleStartupTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(30))
            guard !Task.isCancelled else { return }

            // Deferred touch: NotificationManager construction and its system
            // permission setup stay off the launch path until 30s idle.
            #if canImport(SortyLib)
                _ = NotificationManager.shared
            #endif
            AnalyticsManager.shared.reloadExperimentalFeatures()
            if hasCompletedOnboarding, finderIntegrationEnabled {
                _ = await ExtensionCommunication.prepareFinderIntegrationAsync()
            }

            try? await Task.sleep(for: .seconds(15))
            guard !Task.isCancelled else { return }
            updateManager.checkOnLaunchIfNeeded(minimumInterval: 24 * 60 * 60)
        }
    }

    @MainActor
    private func configureHarnessMode() {
        appDelegate.updateActivationPolicy(hideDockIcon: false)
    }

    @MainActor
    private func syncLoginItemState() {
        loginItemManager.syncServiceRegistration(
            launchAtLogin: launchAtLogin,
            keepInBackground: keepInBackground,
            showMenuBarExtra: showMenuBarExtra
        )
    }

    private func configureUITestStateIfNeeded() {
        guard ProcessInfo.processInfo.arguments.contains("--uitesting") else { return }

        let env = ProcessInfo.processInfo.environment
        let defaults = UserDefaults.standard
        let aiConfigKey = "aiConfig"

        defaults.set(
            env["XCUITEST_DISABLE_STORED_PROVIDER_CREDENTIALS"] == "1",
            forKey: "uitestDisableStoredProviderCredentials"
        )
        defaults.set(
            env["XCUITEST_ASSUME_FILES_PERMISSION"] == "1",
            forKey: "uitestAssumeFilesAndFoldersPermission"
        )
        defaults.removeObject(forKey: "uitestProviderHealthCheckFailedOnce")

        if env["XCUITEST_FORCE_MAIN_APP"] == "1" {
            defaults.set(true, forKey: "hasCompletedOnboarding")
            defaults.set(true, forKey: "hasCompletedSkillIntroduction")
            defaults.set(BuildInfo.version, forKey: "completedOnboardingVersion")
            defaults.set(false, forKey: "requiresSetupRepair")
            defaults.set(AnalyticsConsent.denied.rawValue, forKey: AnalyticsManager.consentDefaultsKey)
        }

        if let healthCheckMode = env["XCUITEST_PROVIDER_HEALTHCHECK"], !healthCheckMode.isEmpty {
            defaults.set(healthCheckMode, forKey: "uitestProviderHealthCheckMode")
        } else {
            defaults.removeObject(forKey: "uitestProviderHealthCheckMode")
        }

        if env["XCUITEST_FORCE_ONBOARDING"] == "1" {
            defaults.removeObject(forKey: "lastLaunchedVersion")
            defaults.set(false, forKey: "hasCompletedOnboarding")
            defaults.set(false, forKey: "hasCompletedSkillIntroduction")
            defaults.set(false, forKey: "requiresSetupRepair")
            defaults.removeObject(forKey: "setupRepairMessage")

            var config = AIConfig.default
            config.provider = .openAICompatible
            config.apiKey = nil
            config.apiURL = AIProvider.openAICompatible.defaultAPIURL
            config.requiresAPIKey = true
            if let encoded = try? JSONEncoder().encode(config) {
                defaults.set(encoded, forKey: aiConfigKey)
            }
        }

        if env["XCUITEST_FORCE_SETUP_REPAIR"] == "1" {
            defaults.set(BuildInfo.version, forKey: "lastLaunchedVersion")
            defaults.set(true, forKey: "hasCompletedOnboarding")
            defaults.set(true, forKey: "hasCompletedSkillIntroduction")
            defaults.set(true, forKey: "requiresSetupRepair")
            defaults.set(
                "Finish setting up your provider before organizing files.",
                forKey: "setupRepairMessage"
            )

            var config = AIConfig.default
            config.provider = .openAICompatible
            config.apiKey = nil
            config.apiURL = AIProvider.openAICompatible.defaultAPIURL
            config.requiresAPIKey = true
            if let encoded = try? JSONEncoder().encode(config) {
                defaults.set(encoded, forKey: aiConfigKey)
            }
        }

        if let consentValue = env["XCUITEST_LEARNINGS_CONSENT"] {
            defaults.set(consentValue == "1", forKey: "learnings_consent_granted")
        }

        if let setupCompleteValue = env["XCUITEST_LEARNINGS_SETUP_COMPLETE"] {
            defaults.set(setupCompleteValue == "1", forKey: "learnings_initial_setup_complete")
        }

        if env["XCUITEST_SEED_LEARNINGS_PROFILE"] == "active_rule" {
            defaults.set(true, forKey: "learnings_consent_granted")

            var seededProfile = LearningsProfile()
            seededProfile.consentGranted = true
            seededProfile.sessions = [
                OrganizationSession(
                    id: "ui-seed-session",
                    folderPath: "/tmp",
                    historyEntryId: "ui-seed-history"
                )
            ]
            seededProfile.inferredRules = [
                InferredRule(
                    pattern: ".*\\.pdf$",
                    template: "Documents/{filename}",
                    priority: 80,
                    explanation: "Seeded UI test rule",
                    scope: .folder("/tmp"),
                    status: .active
                )
            ]

            try? LearningsFileManager.save(profile: seededProfile)
        }

        if let historySeed = env["XCUITEST_SEED_HISTORY_ENTRY"] {
            let appSupport = FileManager.default.urls(
                for: .applicationSupportDirectory, in: .userDomainMask
            ).first
            let historyDirectory = appSupport?.appendingPathComponent(
                "Sorty/History", isDirectory: true)
            let historyURL = historyDirectory?.appendingPathComponent("organization-history.json")
            let backupHistoryURL = historyDirectory?.appendingPathComponent(
                "organization-history.json.bak")

            if let historyDirectory {
                try? FileManager.default.createDirectory(
                    at: historyDirectory, withIntermediateDirectories: true)
            }

            let seededEntries: [OrganizationHistoryEntry]
            if historySeed == "filter_set" {
                seededEntries = [
                    OrganizationHistoryEntry(
                        directoryPath: "/tmp/completed-manual",
                        filesOrganized: 4,
                        foldersCreated: 2,
                        status: .completed,
                        source: .manual
                    ),
                    OrganizationHistoryEntry(
                        directoryPath: "/tmp/failed-manual",
                        filesOrganized: 0,
                        foldersCreated: 0,
                        success: false,
                        status: .failed,
                        source: .manual
                    ),
                    OrganizationHistoryEntry(
                        directoryPath: "/tmp/skipped-manual",
                        filesOrganized: 0,
                        foldersCreated: 0,
                        success: false,
                        status: .skipped,
                        source: .manual
                    ),
                    OrganizationHistoryEntry(
                        directoryPath: "/tmp/cancelled-manual",
                        filesOrganized: 0,
                        foldersCreated: 0,
                        success: false,
                        status: .cancelled,
                        source: .manual
                    ),
                    OrganizationHistoryEntry(
                        directoryPath: "/tmp/completed-watched",
                        filesOrganized: 3,
                        foldersCreated: 1,
                        status: .completed,
                        source: .watchedFolder
                    ),
                ]
            } else {
                seededEntries = [
                    OrganizationHistoryEntry(
                        id: UUID(uuidString: "11111111-2222-3333-4444-555555555555") ?? UUID(),
                        timestamp: Date(),
                        directoryPath: "/tmp",
                        filesOrganized: 4,
                        foldersCreated: 2,
                        success: true,
                        status: .completed,
                        source: .manual
                    )
                ]
            }

            if let data = try? JSONEncoder().encode(seededEntries) {
                if let historyURL {
                    try? data.write(to: historyURL)
                }
                if let backupHistoryURL {
                    try? data.write(to: backupHistoryURL)
                }
            }
        }
    }
}
