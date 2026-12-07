import AppKit
import SwiftUI

// WHY: A lightweight in-app HUD shown while the orchestrator is mid-flight.
// Uses an NSPanel so it floats over every other window without stealing focus
// (.nonactivatingPanel). Positioned at the top-center of the main screen,
// mimicking the system volume/brightness HUDs so the user's muscle memory
// knows where to look.
@MainActor
final class ToastPresenter {
    static let shared = ToastPresenter()

    private var panel: NSPanel?
    private var hideTimer: Timer?

    private init() {}

    func showLoading(_ message: String = "Thinking…") {
        show(ToastView(kind: .loading, message: message), autoHide: nil)
    }

    /// Update the message inside an already-visible loading toast. No-op
    /// if no toast is up yet. Used to push progress updates like
    /// "Thinking 2 of 5…" as a serial run moves paragraph by paragraph.
    func updateLoadingText(_ message: String) {
        guard panel != nil else { return }
        showLoading(message)
    }

    func showSuccess(_ message: String = "Done", duration: TimeInterval = 0.8) {
        show(ToastView(kind: .success, message: message), autoHide: duration)
    }

    func showError(_ message: String, duration: TimeInterval = 2.4) {
        show(ToastView(kind: .error, message: message), autoHide: duration)
    }

    /// Neutral message — used by `NotificationPresenter.post` so info-level
    /// notifications float over the active Space instead of yanking the user
    /// out of full-screen via NSAlert.runModal. No icon, default chrome,
    /// auto-hides like success/error toasts.
    func showMessage(_ message: String, duration: TimeInterval = 2.6) {
        show(ToastView(kind: .message, message: message), autoHide: duration)
    }

    func hide() {
        hideTimer?.invalidate()
        hideTimer = nil
        guard let panel = panel else { return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.18
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            panel.orderOut(nil)
            self?.panel = nil
        })
    }

    private func show<Content: View>(_ content: Content, autoHide: TimeInterval?) {
        hideTimer?.invalidate()
        hideTimer = nil

        // Wrap the toast content in AppearanceHost so the SwiftUI inside
        // re-renders when the user flips theme while a toast is up.
        let wrapped = AppearanceHost(AppSettings.shared) { content }
        // TransparentHostingView strips the auto-injected NSVisualEffectView
        // backdrops macOS 14+ adds to SwiftUI hosting trees, killing the
        // grey rectangle behind the rounded toast.
        let hosting = TransparentHostingView(rootView: wrapped)
        let size = hosting.intrinsicContentSize

        let panel: NSPanel
        if let existing = self.panel {
            existing.contentView = hosting
            existing.setContentSize(size)
            panel = existing
        } else {
            panel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: size.width, height: size.height),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.isFloatingPanel = true
            panel.level = .statusBar
            panel.backgroundColor = .clear
            panel.isOpaque = false
            // Window-server shadow on the rounded card's opaque pixels.
            // SwiftUI .shadow was clipping to the hosting view's bounds and
            // bleeding a grey rectangle through the corner cutouts.
            panel.hasShadow = true
            panel.ignoresMouseEvents = true
            panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
            panel.contentView = hosting
            self.panel = panel
        }
        // Clear hosting + contentView layer fills so panel.appearance can't
        // paint a gray rectangle behind the SwiftUI rounded card.
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView?.wantsLayer = true
        panel.contentView?.layer?.backgroundColor = NSColor.clear.cgColor
        // Theme follows AppearanceHost's SwiftUI .preferredColorScheme.
        // Don't touch panel.appearance — see HoverOverlayWindow for why.

        positionAtTopCenter(panel, size: size)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            panel.animator().alphaValue = 1
        }

        if let autoHide = autoHide {
            hideTimer = Timer.scheduledTimer(withTimeInterval: autoHide, repeats: false) { [weak self] _ in
                Task { @MainActor in self?.hide() }
            }
        }
    }

    private func positionAtTopCenter(_ panel: NSPanel, size: NSSize) {
        let screen = NSScreen.main ?? NSScreen.screens.first
        guard let frame = screen?.visibleFrame else { return }
        let x = frame.midX - size.width / 2
        // WHY: Sit ~60 px below the menu bar so we don't collide with the
        // notch on recent MacBooks.
        let y = frame.maxY - size.height - 60
        panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
    }
}

/// Toast HUD: rounded card
/// (radius 10), monospaced 11pt copy, ivory pulse for loading. Adaptive
/// (uses `floatBg` / `floatFg` so it inverts cleanly between Mac light
/// and dark, with the dark variant matching the landing demo literally).
private struct ToastView: View {
    enum Kind { case loading, success, error, message }

    let kind: Kind
    let message: String

    var body: some View {
        HStack(spacing: 8) {
            // Neutral .message has no leading icon — keeps the toast tight
            // for app-name + body strings posted by NotificationPresenter.
            if kind != .message {
                indicator
                    .frame(width: 8, height: 8)
            }
            Text(message)
                .font(.system(size: 11.5, weight: .regular, design: .monospaced))
                .tracking(0.4)
                .foregroundStyle(HT.Colors.floatFg)
                // .message can carry a translation result body or multi-line
                // info; allow more wrap room than the icon-led toasts.
                .lineLimit(kind == .message ? 6 : 2)
        }
        .padding(.leading, kind == .message ? 16 : 14)
        .padding(.trailing, 16)
        .padding(.vertical, 10)
        .frame(minWidth: 220, maxWidth: 480, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: HT.Radius.r4)
                .fill(kind == .error ? HT.Colors.floatBgError : HT.Colors.floatBg)
        )
        .overlay(
            RoundedRectangle(cornerRadius: HT.Radius.r4)
                .stroke(HT.Colors.floatLine, lineWidth: 1)
        )
        // Shadow drawn at the NSPanel level (panel.hasShadow = true) — it
        // follows the rounded contentView's opaque pixels and isn't
        // clipped by the hosting view's bounds.
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var indicator: some View {
        switch kind {
        case .loading:
            PulseDot()
                .foregroundStyle(HT.Colors.accent)
        case .success:
            Image(systemName: "checkmark")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(HT.Colors.ok)
        case .error:
            Image(systemName: "exclamationmark")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(HT.Colors.err)
        case .message:
            EmptyView()
        }
    }
}

/// 6×6 ivory dot with an outward ring pulse. Mirrors the
/// `.writing-toast .pulse` keyframes in landing/styles.css.
private struct PulseDot: View {
    @State private var pulse = false

    var body: some View {
        ZStack {
            Circle()
                .stroke(lineWidth: 1.5)
                .scaleEffect(pulse ? 2.6 : 0.7)
                .opacity(pulse ? 0 : 0.45)
                .animation(
                    .easeOut(duration: 1.4).repeatForever(autoreverses: false),
                    value: pulse
                )
            Circle()
                .frame(width: 6, height: 6)
        }
        .onAppear { pulse = true }
    }
}
