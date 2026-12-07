import Foundation
import AppKit

/// Pure function that picks the overlay panel's frame given an anchor rect
/// (the paragraph bounds) and a desired overlay size. Extracted to keep the
/// edge-flipping logic testable.
///
/// ## Placement rules
/// Tries four positions in priority order so the overlay never covers the
/// paragraph the user is reading:
///   1. **Below** the anchor (preferred)
///   2. **Above** the anchor if below doesn't fit vertically
///   3. **Right** of the anchor if neither vertical placement fits
///   4. **Left** of the anchor if right doesn't fit
///   5. **Clamp** inside the visible frame as a last resort
///
/// Coordinates: Cocoa screen coordinates (origin = bottom-left).
enum HoverOverlayPositioner {
    /// Space between the anchor rect and the overlay edge.
    static let gap: CGFloat = 8

    enum Direction { case below, above, right, left }

    /// Compute overlay frame.
    ///
    /// - Parameters:
    ///   - anchor: paragraph bounds (Cocoa coords).
    ///   - size: desired overlay size.
    ///   - screens: available screens; pass `NSScreen.screens` in production.
    ///     Must be non-empty.
    static func frame(
        anchor: CGRect,
        size: CGSize,
        screens: [NSScreen]
    ) -> CGRect {
        guard !screens.isEmpty else {
            return CGRect(origin: .zero, size: size)
        }

        // Pick the screen whose frame contains the anchor's center (fallback
        // to main screen).
        let center = CGPoint(x: anchor.midX, y: anchor.midY)
        let screen = screens.first { $0.frame.contains(center) }
            ?? screens.first { $0.frame.intersects(anchor) }
            ?? screens[0]

        let visible = screen.visibleFrame

        for direction in [Direction.below, .above, .right, .left] {
            if let rect = place(
                direction: direction,
                anchor: anchor,
                size: size,
                visible: visible
            ) {
                return rect
            }
        }

        // Last resort: clamp anchor-aligned position inside visible frame.
        // May overlap the anchor, but stays on screen — better than off-screen.
        let x = clamp(anchor.minX, min: visible.minX, max: visible.maxX - size.width)
        let y = clamp(anchor.minY, min: visible.minY, max: visible.maxY - size.height)
        return CGRect(x: x, y: y, width: size.width, height: size.height)
    }

    /// Try to place the overlay at `direction` relative to `anchor` without
    /// spilling outside `visible`. Returns nil if it doesn't fit.
    private static func place(
        direction: Direction,
        anchor: CGRect,
        size: CGSize,
        visible: CGRect
    ) -> CGRect? {
        let x: CGFloat
        let y: CGFloat

        switch direction {
        case .below:
            // Cocoa Y grows up, so "visually below" means smaller Y.
            y = anchor.minY - gap - size.height
            guard y >= visible.minY else { return nil }
            x = clamp(anchor.minX, min: visible.minX, max: visible.maxX - size.width)

        case .above:
            y = anchor.maxY + gap
            guard y + size.height <= visible.maxY else { return nil }
            x = clamp(anchor.minX, min: visible.minX, max: visible.maxX - size.width)

        case .right:
            x = anchor.maxX + gap
            guard x + size.width <= visible.maxX else { return nil }
            // Align overlay top with anchor top so it reads naturally next to
            // the paragraph, then clamp vertically.
            let idealY = anchor.maxY - size.height
            y = clamp(idealY, min: visible.minY, max: visible.maxY - size.height)

        case .left:
            x = anchor.minX - gap - size.width
            guard x >= visible.minX else { return nil }
            let idealY = anchor.maxY - size.height
            y = clamp(idealY, min: visible.minY, max: visible.maxY - size.height)
        }

        return CGRect(x: x, y: y, width: size.width, height: size.height)
    }

    private static func clamp(_ value: CGFloat, min lo: CGFloat, max hi: CGFloat) -> CGFloat {
        // If the visible frame is smaller than the overlay (shouldn't happen
        // on real Macs), hi < lo — just return lo so we at least anchor to
        // the top-left corner of visible instead of inverting.
        if hi < lo { return lo }
        return Swift.max(lo, Swift.min(value, hi))
    }
}
