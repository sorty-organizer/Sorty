import AppKit
import QuartzCore

/// Shared lifetime for noninteractive onboarding screen panels. Subclasses
/// retain their own geometry, content, ordering, and fade-in policies.
@MainActor
package class OnboardingScreenPanelLifecycle {
    package weak var hostWindow: NSWindow?
    package var panel: NSPanel?
    package var observers: [NSObjectProtocol] = []
    package var pendingDismissal: DispatchWorkItem?
    package var isHostClosing = false

    package init() {}

    package final func dismiss() {
        dismiss(immediately: isHostClosing)
    }

    package final func hostWillClose() {
        isHostClosing = true
        dismiss(immediately: true)
    }

    package final func dismiss(immediately: Bool) {
        removeObservers()
        dismissPanel(immediately: immediately)
        hostWindow = nil
    }

    package final func dismissPanel(immediately: Bool = false) {
        guard let panel else { return }
        pendingDismissal?.cancel()
        let duration = immediately || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.8

        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.animator().alphaValue = 0
        }

        let dismissal = DispatchWorkItem { [weak panel] in
            guard self.panel === panel else { return }
            panel?.orderOut(nil)
            panel?.close()
            self.panel = nil
            self.pendingDismissal = nil
        }
        pendingDismissal = dismissal
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: dismissal)
    }

    package final func hidePanelImmediately() {
        panel?.orderOut(nil)
        panel?.alphaValue = 0
    }

    package final func removeObservers() {
        let center = NotificationCenter.default
        observers.forEach(center.removeObserver)
        observers.removeAll()
    }

    package final func makeOverlayPanel(clearBackground: Bool = false) -> NSPanel {
        let panel = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        if clearBackground {
            panel.backgroundColor = .clear
        }
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = true
        panel.isReleasedWhenClosed = false
        panel.level = .normal
        panel.alphaValue = 0
        panel.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .ignoresCycle,
            .stationary
        ]
        return panel
    }

    package final func attachHostWindow(
        _ window: NSWindow?,
        includeResize: Bool = false,
        makePanel: () -> NSPanel,
        onGeometryChange: @escaping @MainActor () -> Void,
        onReveal: @escaping @MainActor () -> Void
    ) {
        guard hostWindow !== window else { return }

        removeObservers()
        pendingDismissal?.cancel()
        pendingDismissal = nil
        isHostClosing = false
        hostWindow = window

        guard let window else {
            dismissPanel()
            return
        }

        if panel == nil {
            panel = makePanel()
        }

        let center = NotificationCenter.default
        var installed: [NSObjectProtocol] = [
            center.addMainActorObserver(forName: NSWindow.didMoveNotification, object: window) { onGeometryChange() },
            center.addMainActorObserver(forName: NSWindow.didChangeScreenNotification, object: window) { onGeometryChange() },
            center.addMainActorObserver(forName: NSWindow.willEnterFullScreenNotification, object: window) { [weak self] in self?.hidePanelImmediately() },
            center.addMainActorObserver(forName: NSWindow.didExitFullScreenNotification, object: window) { onReveal() },
            center.addMainActorObserver(forName: NSWindow.didMiniaturizeNotification, object: window) { [weak self] in self?.hidePanelImmediately() },
            center.addMainActorObserver(forName: NSWindow.didDeminiaturizeNotification, object: window) { onReveal() },
            center.addMainActorObserver(forName: NSWindow.willCloseNotification, object: window) { [weak self] in self?.hostWillClose() },
            center.addMainActorObserver(forName: NSApplication.didResignActiveNotification, object: nil) { [weak self] in self?.hidePanelImmediately() },
            center.addMainActorObserver(forName: NSApplication.didBecomeActiveNotification, object: nil) { onReveal() }
        ]
        if includeResize {
            installed.append(
                center.addMainActorObserver(forName: NSWindow.didResizeNotification, object: window) { onGeometryChange() }
            )
        }
        observers = installed
        onReveal()
    }
}

final class OnboardingScreenTrackingView: NSView {
    var onWindowChanged: ((NSWindow?) -> Void)?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        onWindowChanged?(window)
    }
}
