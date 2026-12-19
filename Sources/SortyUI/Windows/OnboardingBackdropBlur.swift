import AppKit
import QuartzCore
import SwiftUI

/// Shares the onboarding screen backdrop with guided skill setup, leaving the
/// host window clear while softening the rest of its screen.
package struct OnboardingScreenBackdropBlurPresenter: NSViewRepresentable {
    @SortyHotReload private var hotReload
    let isVisible: Bool
    var opacity: CGFloat = 0.86

    package init(isVisible: Bool, opacity: CGFloat = 0.86) {
        self.isVisible = isVisible
        self.opacity = opacity
    }

    package func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    package func makeNSView(context: Context) -> NSView {
        let view = OnboardingScreenTrackingView()
        view.onWindowChanged = { window in
            context.coordinator.attach(to: window)
        }
        context.coordinator.setVisible(isVisible, opacity: opacity)
        return view
    }

    package func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.setVisible(isVisible, opacity: opacity)
        context.coordinator.attach(to: nsView.window)
    }

    package static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.dismiss()
    }

    @MainActor
    package final class Coordinator: OnboardingScreenPanelLifecycle {
        private var isVisible = false
        private var opacity: CGFloat = 0.86

        func setVisible(_ isVisible: Bool, opacity: CGFloat) {
            guard self.isVisible != isVisible || self.opacity != opacity else { return }
            self.isVisible = isVisible
            self.opacity = opacity
            updatePanelFrame()
        }

        func attach(to window: NSWindow?) {
            // Window notifications handle geometry changes; ordinary view updates must not re-order the screen panel.
            attachHostWindow(
                window,
                includeResize: true,
                makePanel: { makeBackdropPanel() },
                onGeometryChange: { [weak self] in self?.updatePanelFrame() },
                onReveal: { [weak self] in self?.updatePanelFrame() }
            )
        }

        private func makeBackdropPanel() -> NSPanel {
            let panel = makeOverlayPanel()
            // AppKit NSPanel cannot use the SwiftUI `systemLiquidGlassBackground`
            // modifier, so the fullscreen panel uses an AppKit behind-window
            // material directly.
            let backdrop = NSVisualEffectView()
            backdrop.material = .underWindowBackground
            backdrop.blendingMode = .behindWindow
            backdrop.state = .active
            panel.contentView = backdrop
            return panel
        }

        private func updatePanelFrame() {
            guard let window = hostWindow,
                  isVisible,
                  // Read live app state instead of a value snapshotted at
                  // init, which can predate this runloop's activation.
                  NSApp.isActive,
                  window.isVisible,
                  !window.isMiniaturized,
                  !window.styleMask.contains(.fullScreen),
                  let screen = window.screen ?? NSScreen.main else {
                hidePanelImmediately()
                return
            }

            // The material composites on the window server; a synchronous
            // display of a screen-sized view would stall this reveal frame.
            if panel?.frame != screen.frame {
                panel?.setFrame(screen.frame, display: false)
            }
            panel?.order(.below, relativeTo: window.windowNumber)
            fadeInPanelIfNeeded()
        }

        private func fadeInPanelIfNeeded() {
            guard let panel, abs(panel.alphaValue - opacity) > 0.001 else { return }
            let duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.9

            NSAnimationContext.runAnimationGroup { context in
                context.duration = duration
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                panel.animator().alphaValue = opacity
            }
        }
    }
}
