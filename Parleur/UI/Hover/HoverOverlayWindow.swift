import AppKit
import SwiftUI
import Combine

/// Borderless, non-activating floating panel that renders `HoverOverlayView`.
///
/// WHY `NSPanel` with `.nonactivatingPanel`: stays visible while the user
/// interacts with another app (Safari, Preview, …) without stealing focus.
/// `.floating` level puts it above normal windows but below system HUDs.
///
/// Sizing: uses `NSHostingController` with `.preferredContentSize` sizing
/// option (macOS 14+). SwiftUI view pins itself to `HoverOverlayView.contentWidth`
/// and lets height grow with content; the controller reflects that in
/// `preferredContentSize`, and we resize the panel to match.
@MainActor
final class HoverOverlayWindow {
    private let panel: NSPanel
    private let viewModel = HoverOverlayViewModel()
    private let hosting: TransparentHostingController<AppearanceHost<HoverOverlayView>>
    private var preferredSizeObservation: NSKeyValueObservation?
    private var pendingAnchor: CGRect?

    init() {
        let vm = viewModel
        let settings = AppSettings.shared
        let root = AppearanceHost(settings) { HoverOverlayView(model: vm) }
        // TransparentHostingController strips out the NSVisualEffectView
        // backdrops that macOS 14+ auto-injects into SwiftUI hosting trees,
        // and forces layer.backgroundColor = clear. Without this the
        // borderless panel shows a translucent grey rectangle through the
        // rounded corners of the SwiftUI card.
        let controller = TransparentHostingController(rootView: root)
        if #available(macOS 14.0, *) {
            controller.sizingOptions = [.preferredContentSize]
        }
        self.hosting = controller

        let panel = NSPanel(
            contentRect: CGRect(x: 0, y: 0, width: HoverOverlayView.contentWidth, height: 80),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        // Window-server-level shadow follows the contentView's opaque pixel
        // shape (i.e., the SwiftUI rounded card). Replaces SwiftUI .shadow,
        // which was clipped by the hosting view's bounds and produced a
        // rectangular grey halo through the rounded corners.
        panel.hasShadow = true
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .ignoresCycle,
            .transient
        ]
        panel.contentViewController = controller
        panel.isReleasedWhenClosed = false
        // Intentionally NOT setting panel.appearance — on a borderless
        // transparent NSPanel that paints a themed opaque backing rect
        // behind the rounded card. Theme follows AppearanceHost's SwiftUI
        // .preferredColorScheme() instead, which only affects the SwiftUI
        // tree and leaves the panel chrome fully transparent.
        controller.view.wantsLayer = true
        controller.view.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView?.wantsLayer = true
        panel.contentView?.layer?.backgroundColor = NSColor.clear.cgColor
        self.panel = panel

        // Observe the SwiftUI-driven preferredContentSize and resize + reposition
        // whenever content changes (loading → success, or success text changes).
        preferredSizeObservation = controller.observe(\.preferredContentSize, options: [.new, .initial]) { [weak self] _, _ in
            Task { @MainActor in self?.repositionFromPreferredSize() }
        }
    }

    deinit {
        preferredSizeObservation?.invalidate()
    }

    // MARK: - API

    func showLoading(near anchor: CGRect, sourceSnippet: String, targetTag: String) {
        pendingAnchor = anchor
        viewModel.state = .loading(
            sourceSnippet: sourceSnippet,
            targetLangDisplayName: LanguageCatalog.displayName(for: targetTag)
        )
        repositionFromPreferredSize()
    }

    func showStreaming(
        partial: String,
        sourceSnippet: String,
        targetTag: String,
        near anchor: CGRect
    ) {
        pendingAnchor = anchor
        viewModel.state = .streaming(
            partial: partial,
            sourceSnippet: sourceSnippet,
            targetTag: targetTag
        )
        repositionFromPreferredSize()
    }

    func showSuccess(
        translated: String,
        sourceSnippet: String,
        targetTag: String,
        latencyMs: Int?,
        near anchor: CGRect
    ) {
        pendingAnchor = anchor
        viewModel.state = .success(
            translated: translated,
            sourceSnippet: sourceSnippet,
            targetTag: targetTag,
            latencyMs: latencyMs
        )
        repositionFromPreferredSize()
    }

    func showError(_ message: String, near anchor: CGRect) {
        pendingAnchor = anchor
        viewModel.state = .error(message: message)
        repositionFromPreferredSize()
    }

    func hide() {
        panel.orderOut(nil)
    }

    var isVisible: Bool { panel.isVisible }

    // MARK: - Internal

    private func repositionFromPreferredSize() {
        guard let anchor = pendingAnchor else { return }

        // Fallback for macOS 13 where sizingOptions isn't available — measure
        // directly via fittingSize.
        var size = hosting.preferredContentSize
        if size.width < 1 || size.height < 1 {
            hosting.view.layoutSubtreeIfNeeded()
            size = hosting.view.fittingSize
        }
        // Guard against bogus (0,0) before first layout.
        guard size.width > 1, size.height > 1 else { return }

        let screens = NSScreen.screens
        let activeScreens = screens.isEmpty ? [NSScreen.main].compactMap { $0 } : screens
        let frame = HoverOverlayPositioner.frame(
            anchor: anchor,
            size: size,
            screens: activeScreens
        )
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
    }
}
