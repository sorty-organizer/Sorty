import SwiftUI
import UniformTypeIdentifiers
import Combine
import AppKit

// MARK: - Auxiliary Windows
// Each method opens (or refocuses) one auxiliary window hosting its SwiftUI view.
extension AppState {
    private func presentAuxiliaryWindow<Content: View>(
        controller: ReferenceWritableKeyPath<AppState, NSWindowController?>,
        title: String,
        size: NSSize,
        rootView: Content,
        reuseOnlyIfVisible: Bool = false,
        replaceContentOnReuse: Bool = false,
        movableByBackground: Bool = true,
        preferredContentSizing: Bool = false,
        playHaptic: Bool = true
    ) {
        let makeHostingView = { () -> NSHostingView<Content> in
            let view = NSHostingView(rootView: rootView)
            if preferredContentSizing {
                view.sizingOptions = [.preferredContentSize]
            }
            return view
        }

        if let existing = self[keyPath: controller]?.window,
           (!reuseOnlyIfVisible || existing.isVisible) {
            if replaceContentOnReuse {
                existing.contentView = makeHostingView()
            }
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            if playHaptic { HapticFeedbackManager.shared.selection() }
            return
        }

        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.contentView = makeHostingView()
        window.title = title
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = movableByBackground
        window.isReleasedWhenClosed = false
        if #available(macOS 26.0, *) {
            window.backgroundColor = .clear
            window.isOpaque = false
        }
        window.center()

        let windowController = NSWindowController(window: window)
        self[keyPath: controller] = windowController
        windowController.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        if playHaptic { HapticFeedbackManager.shared.selection() }
    }

    public func showAbout() {
        presentAuxiliaryWindow(
            controller: \.aboutWindowController,
            title: "About Sorty",
            size: NSSize(width: 420, height: 510),
            rootView: AboutView(openAccreditations: { [weak self] in
                self?.showAccreditations(entryPoint: .about)
            }),
            playHaptic: false
        )
    }

    public func showBugReport() {
        // Keep the window height steady while the Sentry panel opens.
        // The analytics-off window stays compact because that panel is hidden.
        let showsSentryOption = AnalyticsManager.shared.consent == .granted
        presentAuxiliaryWindow(
            controller: \.bugReportWindowController,
            title: "Send Feedback",
            size: NSSize(width: 560, height: showsSentryOption ? 620 : 520),
            rootView: BugReportView(
                diagnosticConfig: { [weak self] in self?.settingsViewModel?.config },
                onClose: { [weak self] in self?.bugReportWindowController?.close() }
            ),
            reuseOnlyIfVisible: true,
            movableByBackground: false,
            preferredContentSizing: true
        )
    }

    public func showInternetAccessPolicy(entryPoint: InternetAccessPolicyEntryPoint = .appMenu) {
        presentAuxiliaryWindow(
            controller: \.internetAccessPolicyWindowController,
            title: "Internet Access Policy",
            size: NSSize(width: 760, height: 560),
            rootView: InternetAccessPolicyView(
                showBackButton: entryPoint == .about,
                onBack: entryPoint == .about ? { [weak self] in
                    self?.internetAccessPolicyWindowController?.close()
                    self?.showAbout()
                    HapticFeedbackManager.shared.selection()
                } : nil
            ),
            replaceContentOnReuse: true
        )
    }

    public func showAccreditations(entryPoint: AccreditationsEntryPoint = .help) {
        presentAuxiliaryWindow(
            controller: \.accreditationsWindowController,
            title: "Sorty Accreditations",
            size: NSSize(width: 380, height: 500),
            rootView: AccreditationsView(
                showBackButton: entryPoint == .about,
                onBack: entryPoint == .about ? { [weak self] in
                    self?.accreditationsWindowController?.close()
                    self?.showAbout()
                    HapticFeedbackManager.shared.selection()
                } : nil
            ),
            replaceContentOnReuse: true
        )
    }

    public func showThanksForUsingSorty() {
        presentAuxiliaryWindow(
            controller: \.thanksWindowController,
            title: "Thanks for Using Sorty",
            size: NSSize(
                width: ThanksForUsingSortyView.preferredWindowWidth,
                height: ThanksForUsingSortyView.preferredWindowHeight
            ),
            rootView: ThanksForUsingSortyView(),
            reuseOnlyIfVisible: true
        )
    }
}
