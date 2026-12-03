//
//  HUDNotificationOverlay.swift
//  Sorty
//
//  A subtle bottom-left HUD notification overlay with liquid glass styling
//

import SwiftUI

/// HUD notification overlay that appears at the bottom-left of the window
public struct HUDNotificationOverlay: View {
    @SortyHotReload private var hotReload
    @ObservedObject private var notificationManager: NotificationManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    
    public init() {
        self._notificationManager = ObservedObject(wrappedValue: NotificationManager.shared)
    }
    
    public var body: some View {
        VStack {
            Spacer()
            
            HStack {
                if let notification = notificationManager.currentHUDNotification {
                    HUDNotificationCard(
                        notification: notification,
                        queuedCount: notificationManager.hudNotificationQueue.count,
                        onShowNext: {
                            notificationManager.showNextHUDNotification()
                        },
                        onDismissAll: {
                            notificationManager.dismissAllHUDNotifications()
                        }
                    ) {
                        notificationManager.dismissHUD()
                    }
                    .transition(.asymmetric(
                        insertion: .scale(scale: 0.92).combined(with: .opacity).combined(with: .offset(x: -20)),
                        removal: .scale(scale: 0.95).combined(with: .opacity).combined(with: .offset(x: -10))
                    ))
                }
                
                Spacer()
            }
            .padding(.leading, 20)
            .padding(.bottom, 20)
        }
        .allowsHitTesting(notificationManager.currentHUDNotification != nil)
        .animation(
            reduceMotion ? nil : .sortySpringStandard,
            value: notificationManager.currentHUDNotification?.id
        )
        .ignoresSafeArea()
        .zIndex(1000)
    }
}

/// Individual HUD notification card with liquid glass styling
struct HUDNotificationCard: View {
    @SortyHotReload private var hotReload
    let notification: HUDNotification
    let queuedCount: Int
    let onShowNext: () -> Void
    let onDismissAll: () -> Void
    let onDismiss: () -> Void
    
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false
    @State private var progressRemaining: CGFloat = 1.0
    
    private let autoDismissSeconds = NotificationManager.transientHUDDuration
    private var queuedSummary: String {
        queuedCount == 1 ? "1 more" : "\(queuedCount) more"
    }

    private var supportsLiquidGlass: Bool {
        if #available(macOS 26.0, *) {
            true
        } else {
            false
        }
    }

    /// Long single-action titles (e.g. "Open Provider Settings") squeeze the
    /// title/message column in the fixed-width card and truncate the message.
    /// Keep short actions inline, stack long ones below the text instead.
    private var usesInlineAction: Bool {
        guard supportsLiquidGlass,
              notification.actions.count == 1,
              let title = notification.actions.first?.title
        else { return false }
        return title.count <= 14
    }
    
    var body: some View {
        notificationContent
        .onHover { hovering in
            withAnimation(reduceMotion ? nil : .sortyQuick) {
                isHovered = hovering
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: SortyDesignSystem.Radius.xl, style: .continuous))
        .onTapGesture {
            activateCard()
        }
        .onAppear {
            startProgressAnimation()
        }
        .onChange(of: notification.id) { _, _ in
            startProgressAnimation()
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(notification.title): \(notification.message)")
        .accessibilityHint(accessibilityHint)
        .accessibilityActions {
            if notification.defaultAction != nil || !notification.isPersistent {
                Button(notification.defaultAction != nil ? "Open notification" : "Dismiss notification") {
                    activateCard()
                }
            }
        }
    }

    private func activateCard() {
        if let defaultAction = notification.defaultAction {
            HapticFeedbackManager.shared.tap()
            defaultAction()
        } else if !notification.isPersistent {
            onDismiss()
        }
    }

    private func startProgressAnimation() {
        guard !notification.isPersistent else {
            progressRemaining = 1
            return
        }

        progressRemaining = 1
        withAnimation(reduceMotion ? nil : .linear(duration: autoDismissSeconds)) {
            progressRemaining = 0
        }
    }

    private var accessibilityHint: String {
        if queuedCount > 0 {
            return "\(queuedSummary) queued. Use the notification controls to show next or clear all."
        }
        if notification.defaultAction != nil {
            return "Opens the notification"
        }
        return notification.isPersistent ? "" : "Dismisses the notification"
    }

    private var notificationContent: some View {
        HStack(spacing: 10) {
            Capsule(style: .continuous)
                .fill(notification.iconColor)
                .frame(width: 3)
                .padding(.vertical, 10)

            VStack(alignment: .leading, spacing: 10) {
                HUDNotificationHeader(
                    notification: notification,
                    isHovered: isHovered,
                    showsInlineAction: usesInlineAction,
                    onDismiss: onDismiss
                )

                if !usesInlineAction, !notification.actions.isEmpty {
                    HUDNotificationActionGrid(actions: notification.actions)
                }

                if queuedCount > 0 {
                    HUDNotificationQueueControls(
                        summary: queuedSummary,
                        queuedCount: queuedCount,
                        onShowNext: onShowNext,
                        onDismissAll: onDismissAll
                    )
                }
            }
            .padding(.trailing, 12)
            .padding(.vertical, 10)
        }
        .padding(.leading, 12)
        .frame(width: 420)
        .fixedSize(horizontal: false, vertical: true)
        // Single glass surface: hudFallbackBackground already applies the
        // sanctioned liquid-glass background (or a solid fallback when
        // transparency is reduced). A second glass layer here doubles the
        // backdrop sampling cost and draws a visible inner edge.
        .hudFallbackBackground(cornerRadius: SortyDesignSystem.Radius.xl)
        .overlay(alignment: .bottom) {
            if !notification.isPersistent {
                HUDNotificationProgress(
                    color: notification.iconColor,
                    remaining: progressRemaining
                )
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: SortyDesignSystem.Radius.xl, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: SortyDesignSystem.Radius.xl, style: .continuous)
                .stroke(
                    Color.white.opacity(0.18),
                    lineWidth: 1
                )
        )
        .shadow(color: notification.iconColor.opacity(0.12), radius: 12, x: 0, y: 6)
        .shadow(color: .black.opacity(0.12), radius: 8, x: 0, y: 4)
    }
}

private struct HUDNotificationHeader: View {
    @SortyHotReload private var hotReload
    let notification: HUDNotification
    let isHovered: Bool
    let showsInlineAction: Bool
    let onDismiss: () -> Void

    private var inlineAction: HUDNotificationAction? {
        showsInlineAction && notification.actions.count == 1 ? notification.actions.first : nil
    }

    var body: some View {
        HStack(spacing: 12) {
            // Sized for wide badged symbols (folder + gear) so they keep
            // breathing room inside the glass circle.
            Image(systemName: notification.icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(notification.iconColor)
                // Badged symbols render about 1.4pt right and 0.4-1pt low of
                // the frame center (measured ink bounds and mass at 14pt), so
                // pull them back toward the circle's center.
                .offset(
                    x: notification.icon.contains(".badge.") ? -1.2 : 0,
                    y: notification.icon.contains(".badge.") ? -0.7 : 0
                )
                .frame(width: 32, height: 32)
                .symbolReplaceTransition(animationValue: notification.icon)
                .systemLiquidGlassBackground(cornerRadius: 16)

            VStack(alignment: .leading, spacing: 2) {
                Text(notification.title)
                    .font(.headline)
                    .fontWeight(.semibold)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .numericTextTransition(animationValue: notification.title)

                Text(notification.message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .numericTextTransition(animationValue: notification.message)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let inlineAction {
                Button(role: inlineAction.role) {
                    inlineAction.action()
                } label: {
                    HUDNotificationActionLabel(action: inlineAction, fillsWidth: false)
                }
                .buttonStyle(.plain)
                .fixedSize(horizontal: true, vertical: false)
            }

            if isHovered && !notification.isPersistent {
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .transition(.opacity)
            }
        }
    }
}

private struct HUDFallbackBackground: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    let cornerRadius: CGFloat

    @ViewBuilder
    func body(content: Content) -> some View {
        if reduceTransparency {
            content.background(
                Color(nsColor: .windowBackgroundColor),
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
        } else {
            // Sanctioned liquid-glass API; on macOS <26 it renders the
            // content without glass, which is preferable to a raw material.
            content.systemLiquidGlassBackground(cornerRadius: cornerRadius)
        }
    }
}

private extension View {
    func hudFallbackBackground(cornerRadius: CGFloat) -> some View {
        modifier(HUDFallbackBackground(cornerRadius: cornerRadius))
    }
}

private struct HUDNotificationActionGrid: View {
    @SortyHotReload private var hotReload
    let actions: [HUDNotificationAction]

    // Pairs of actions per row; a trailing odd action (e.g. "Never show again"
    // below "Try Faster Model" + "Cancel") gets its own row and fills it.
    private var rows: [[HUDNotificationAction]] {
        stride(from: 0, to: actions.count, by: 2).map { start in
            Array(actions[start..<min(start + 2, actions.count)])
        }
    }

    var body: some View {
        VStack(spacing: 8) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 8) {
                    // Identity by stable action id, never the row offset: an
                    // action list that reorders mid-flight must keep each
                    // button's state instead of recycling it by position.
                    ForEach(row, id: \.id) { action in
                        actionButton(action)
                    }
                }
            }
        }
    }

    private func actionButton(_ action: HUDNotificationAction) -> some View {
        Button(role: action.role) {
            action.action()
        } label: {
            HUDNotificationActionLabel(action: action, fillsWidth: true)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
    }
}

private struct HUDNotificationQueueControls: View {
    @SortyHotReload private var hotReload
    let summary: String
    let queuedCount: Int
    let onShowNext: () -> Void
    let onDismissAll: () -> Void

    var body: some View {
        Divider()
            .opacity(0.5)

        HStack(spacing: 8) {
            Label {
                Text(summary)
                    .numericTextTransition(animationValue: queuedCount)
            } icon: {
                Image(systemName: "rectangle.stack")
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .lineLimit(1)

            Spacer(minLength: 8)

            queueButton("Next", systemImage: "arrow.right", accessibilityLabel: "Show next HUD notification", action: onShowNext)
            queueButton("Clear all", systemImage: "xmark.circle", accessibilityLabel: "Clear all HUD notifications", action: onDismissAll)
        }
    }

    private func queueButton(
        _ title: String,
        systemImage: String,
        accessibilityLabel: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .labelStyle(.iconOnly)
                .font(.system(size: 12, weight: .semibold))
        }
        .buttonStyle(.plain)
        .frame(width: 28, height: 28)
        .systemLiquidGlassBackground(cornerRadius: SortyDesignSystem.Radius.md)
        .accessibilityLabel(accessibilityLabel)
    }
}

private struct HUDNotificationProgress: View {
    @SortyHotReload private var hotReload
    let color: Color
    let remaining: CGFloat

    // How dismissal reads: the bar shrinks by width, not scaleEffect. Scaling
    // re-rasterizes the layer every frame of the countdown; a width change
    // only relayouts this 2pt strip.
    var body: some View {
        GeometryReader { geometry in
            Capsule()
                .fill(color.opacity(0.4))
                .frame(width: max(0, geometry.size.width * min(max(remaining, 0), 1)), alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: 2)
        .padding(.horizontal, 6)
        .padding(.bottom, 4)
    }
}

private struct HUDNotificationActionLabel: View {
    @SortyHotReload private var hotReload
    let action: HUDNotificationAction
    let fillsWidth: Bool
    @Environment(\.isEnabled) private var isEnabled

    private var isDestructive: Bool {
        action.role == .destructive
    }

    private var accent: Color {
        isDestructive ? SortyDesignSystem.Colors.error : SortyDesignSystem.Colors.resolvedAccent
    }

    var body: some View {
        HStack(spacing: 6) {
            if let systemImage = action.systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 11, weight: .semibold))
            }

            Text(action.title)
                .font(.callout.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.82)
        }
        .foregroundStyle(isDestructive ? SortyDesignSystem.Colors.error : .primary)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: 30, alignment: .center)
        .systemLiquidGlassBackground(cornerRadius: SortyDesignSystem.Radius.md)
        .overlay {
            RoundedRectangle(cornerRadius: SortyDesignSystem.Radius.md, style: .continuous)
                .strokeBorder(accent.opacity(isDestructive ? 0.28 : 0.22), lineWidth: 1)
        }
        .opacity(isEnabled ? 1 : 0.5)
        .contentShape(RoundedRectangle(cornerRadius: SortyDesignSystem.Radius.md, style: .continuous))
    }
}

#Preview("HUD Overlay") {
    ZStack {
        Color.gray.opacity(0.3)
        HUDNotificationOverlay()
    }
    .frame(width: 800, height: 600)
    .onAppear {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 500_000_000)
            NotificationManager.shared.showInfo(title: "Test Notification", message: "This is a preview notification to verify the HUD is working correctly!")
        }
    }
}
