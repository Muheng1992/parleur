import AppKit

/// Draws a thin red outline around the rect that the probe actually
/// captured, so the user can see what AX / OCR picked up. Bounded to the
/// same screen as the anchor; click-through so it doesn't interfere with
/// hovering.
///
/// This is a debugging aid but kept always-on — hover mode is most
/// useful when the user trusts WHAT is being translated, and the box
/// answers that directly.
@MainActor
final class HoverHighlightWindow {
    private let panel: NSPanel
    private let shapeLayer: CAShapeLayer
    private let containerView: NSView

    init() {
        let panel = NSPanel(
            contentRect: CGRect(x: 0, y: 0, width: 10, height: 10),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hasShadow = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
        panel.isReleasedWhenClosed = false

        let view = NSView()
        view.wantsLayer = true
        let shape = CAShapeLayer()
        // Soft neutral grey — visible on both light and dark backgrounds
        // without competing with the actual content for attention.
        shape.strokeColor = NSColor(white: 0.6, alpha: 0.5).cgColor
        shape.fillColor = NSColor.clear.cgColor
        shape.lineWidth = 1
        shape.lineDashPattern = [4, 3]
        view.layer?.addSublayer(shape)
        panel.contentView = view

        self.panel = panel
        self.shapeLayer = shape
        self.containerView = view
    }

    /// Show a dashed red outline at `rect` (Cocoa screen coords).
    ///
    /// The outline sits EXACTLY on `rect` (no outward padding) so it feels
    /// tight around the captured content. The stroke is light (55% opacity,
    /// 1px line, short dashes) so it informs without being visually heavy.
    func show(at rect: CGRect) {
        guard rect.width > 2, rect.height > 2 else { hide(); return }
        panel.setFrame(rect, display: false)

        let local = CGRect(x: 0, y: 0, width: rect.width, height: rect.height)
        shapeLayer.frame = local
        // Inset by half the line width so the stroke sits *inside* the rect
        // bounds instead of overshooting by half a line on each edge.
        shapeLayer.path = CGPath(
            rect: local.insetBy(dx: 0.5, dy: 0.5),
            transform: nil
        )

        panel.orderFrontRegardless()
    }

    func hide() {
        panel.orderOut(nil)
    }

    var isVisible: Bool { panel.isVisible }
}
