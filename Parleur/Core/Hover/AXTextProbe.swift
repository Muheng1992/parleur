import ApplicationServices
import AppKit
import Foundation

/// Extracts text from the UI element directly under a screen point via the
/// Accessibility API. Returns nil when the hit element isn't a usable text
/// node — the caller (`BlockResolver`) then falls through to Vision OCR.
///
/// ## Why no climbing / aggregation
///
/// Earlier iterations of this file tried to walk the AX tree upward to find a
/// "paragraph-sized" ancestor. That approach consistently fails on web
/// content: browsers don't expose paragraph boundaries in the AX tree, so
/// walking up either hits `AXWebArea` / `AXArticle` (whose AXValue is the
/// whole document) or walks past it. Aggregating children at an intermediate
/// level does the wrong thing too — it merges unrelated paragraphs or
/// toolbar labels.
///
/// The correct primitive on macOS for "text under mouse" is the hit element
/// itself. For browsers and native text views, the hit is usually a line- or
/// sentence-level `AXStaticText` whose value is already the right size. If
/// the hit is too small (an inline code span, a button label), we bail and
/// let OCR handle it.
///
/// Coordinates: takes *Cocoa screen coords* (origin = bottom-left) for the
/// cursor point — we flip internally because `AXUIElementCopyElementAtPosition`
/// expects Quartz coords (origin = top-left of the primary screen).
struct AXTextProbe {

    /// Min length for an AX hit to be considered useful. Anything shorter is
    /// almost always an icon label, button caption, or inline code snippet
    /// that's not worth a translation. Let OCR handle those.
    private let minLen = 20
    /// Max length we accept from AX. Over this, we're almost certainly
    /// looking at a whole-document value (AXArticle / AXWebArea) that got
    /// returned by a badly-tagged container; let OCR pick the actual
    /// paragraph instead.
    private let maxLen = 4000

    func probe(cocoaPoint: CGPoint) -> HoverBlock? {
        let quartzPoint = CocoaToQuartz.convert(cocoaPoint: cocoaPoint)

        let systemWide = AXUIElementCreateSystemWide()
        var hit: AXUIElement?
        let err = AXUIElementCopyElementAtPosition(
            systemWide,
            Float(quartzPoint.x),
            Float(quartzPoint.y),
            &hit
        )
        guard err == .success, let element = hit else {
            HoverLog.ax.debug("AX copyElementAtPosition failed: err=\(err.rawValue, privacy: .public)")
            return nil
        }

        let role = Self.role(of: element) ?? "?"
        if Self.stopRoles.contains(role) {
            HoverLog.ax.debug("AX stopRole hit: \(role, privacy: .public)")
            return nil
        }

        guard let rawText = Self.stringValue(of: element) else {
            HoverLog.ax.debug("AX no string value for role=\(role, privacy: .public)")
            return nil
        }
        let cleaned = Self.normalize(rawText)
        guard cleaned.count >= minLen, cleaned.count <= maxLen else {
            HoverLog.ax.debug("AX text length out of range: role=\(role, privacy: .public) count=\(cleaned.count)")
            return nil
        }

        let anchor = Self.frame(of: element) ?? CGRect(
            x: cocoaPoint.x - 2, y: cocoaPoint.y - 10, width: 4, height: 20
        )

        HoverLog.ax.info("AX hit role=\(role, privacy: .public) len=\(cleaned.count) anchor=\(anchor.debugDescription, privacy: .public)")
        return HoverBlock(
            text: cleaned,
            anchorRect: anchor,
            source: .ax,
            screenIndex: Self.screenIndex(for: anchor)
        )
    }

    // MARK: - AX helpers

    private static let stopRoles: Set<String> = [
        "AXScrollArea", "AXWebArea", "AXWindow", "AXApplication",
        "AXToolbar", "AXTabGroup", "AXOutline", "AXSplitGroup"
    ]

    private static func stringValue(of element: AXUIElement) -> String? {
        var raw: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXSelectedTextAttribute as CFString, &raw) == .success,
           let s = raw as? String, !s.isEmpty {
            return s
        }
        raw = nil
        if AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &raw) == .success,
           let s = raw as? String, !s.isEmpty {
            return s
        }
        return nil
    }

    private static func role(of element: AXUIElement) -> String? {
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &raw) == .success else {
            return nil
        }
        return raw as? String
    }

    /// Returns the element's screen-space frame in **Cocoa** coords.
    private static func frame(of element: AXUIElement) -> CGRect? {
        var posRaw: CFTypeRef?
        var sizeRaw: CFTypeRef?
        let posOk = AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posRaw) == .success
        let sizeOk = AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRaw) == .success
        guard posOk, sizeOk, let posVal = posRaw, let sizeVal = sizeRaw else {
            return nil
        }

        var origin = CGPoint.zero
        var size = CGSize.zero
        AXValueGetValue(posVal as! AXValue, .cgPoint, &origin)  // swiftlint:disable:this force_cast
        AXValueGetValue(sizeVal as! AXValue, .cgSize, &size)  // swiftlint:disable:this force_cast

        let quartzRect = CGRect(origin: origin, size: size)
        return CocoaToQuartz.convertFromQuartz(rect: quartzRect)
    }

    private static func normalize(_ s: String) -> String {
        s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func screenIndex(for rect: CGRect) -> Int? {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        return NSScreen.screens.firstIndex(where: { $0.frame.contains(center) })
    }
}

// MARK: - Coordinate conversion

/// Bridges between Cocoa screen coords (origin = bottom-left of primary
/// screen, Y grows up — used by `NSScreen`, `NSEvent.mouseLocation`) and
/// Quartz coords (origin = top-left of primary screen, Y grows down — used
/// by CoreGraphics, `AXUIElementCopyElementAtPosition`, `CGWindowListCreateImage`).
///
/// Both systems share the X axis. Flip is:
///     cocoaY = primaryHeight - quartzY - height
///     quartzY = primaryHeight - cocoaY
enum CocoaToQuartz {
    static func convert(cocoaPoint: CGPoint) -> CGPoint {
        guard let primary = NSScreen.screens.first ?? NSScreen.main else {
            return cocoaPoint
        }
        let primaryHeight = primary.frame.size.height
        return CGPoint(x: cocoaPoint.x, y: primaryHeight - cocoaPoint.y)
    }

    static func convertFromQuartz(rect: CGRect) -> CGRect {
        guard let primary = NSScreen.screens.first ?? NSScreen.main else {
            return rect
        }
        let primaryHeight = primary.frame.size.height
        let cocoaY = primaryHeight - rect.origin.y - rect.size.height
        return CGRect(x: rect.origin.x, y: cocoaY, width: rect.size.width, height: rect.size.height)
    }
}
