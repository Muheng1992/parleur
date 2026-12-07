import AppKit
import SwiftUI

/// NSHostingController subclass that keeps its view tree fully transparent.
///
/// **Why this exists.** On macOS 14+, the AppKit/SwiftUI bridge auto-injects
/// `NSVisualEffectView` instances as vibrancy backdrops inside SwiftUI hosting
/// trees — even when the SwiftUI content is supposed to be transparent.
/// Setting `layer.backgroundColor = .clear` on the controller's view does
/// nothing for these injected subviews, so a translucent grey rectangle
/// shows through the rounded corners of any borderless transparent NSPanel
/// (hover overlay, toast, quick switcher).
///
/// We strip those subviews out on every layout pass and force layer-level
/// transparency. References to this pattern in the wild: numerous
/// menu-bar / Spotlight-clone apps that need a truly clear panel surface.
final class TransparentHostingController<Content: View>: NSHostingController<Content> {

    override func viewWillAppear() {
        super.viewWillAppear()
        applyTransparency()
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        applyTransparency()
    }

    private func applyTransparency() {
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.clear.cgColor
        view.layer?.isOpaque = false
        TransparentHostingSurgery.strip(from: view)
    }
}

/// `NSHostingView` counterpart used by `ToastPresenter`, which assigns the
/// hosting view directly to `panel.contentView` (no controller).
final class TransparentHostingView<Content: View>: NSHostingView<Content> {

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        applyTransparency()
    }

    override func layout() {
        super.layout()
        applyTransparency()
    }

    private func applyTransparency() {
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        layer?.isOpaque = false
        TransparentHostingSurgery.strip(from: self)
    }
}

/// Shared helper. Recursively removes any `NSVisualEffectView` from a
/// view subtree. Reverse iteration so removal during enumeration is safe.
enum TransparentHostingSurgery {
    static func strip(from view: NSView) {
        for sub in view.subviews.reversed() {
            if sub is NSVisualEffectView {
                sub.removeFromSuperview()
            } else {
                strip(from: sub)
            }
        }
    }
}
