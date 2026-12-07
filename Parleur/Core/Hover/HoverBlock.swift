import Foundation
import CoreGraphics

/// A single paragraph-ish block of text captured at the hover point.
///
/// `anchorRect` uses Cocoa screen coordinates (origin = bottom-left of the
/// primary screen) to match what `NSScreen` and `NSEvent.mouseLocation` return.
/// Callers that pass Quartz coordinates (origin = top-left) must flip first.
struct HoverBlock: Equatable {
    enum Source: String { case ax, ocr }

    let text: String
    let anchorRect: CGRect
    let source: Source
    /// Screen index the anchor belongs to (`NSScreen.screens.firstIndex(where:)`).
    let screenIndex: Int?

    /// Stable identity used to decide whether a new probe result represents
    /// "the same block as before" (→ skip re-translate).
    ///
    /// History: an earlier version included the anchor rect so identical
    /// strings appearing in multiple places wouldn't collide. That was
    /// wrong for OCR: the clusterer produces slightly different bounding
    /// boxes between captures of the same visual paragraph, so the rect
    /// would churn even though the user is still on the same paragraph,
    /// and we'd cancel/restart the translation on every mouse wiggle.
    ///
    /// Using a text prefix is stable across OCR re-captures of the same
    /// paragraph. The false-positive case (same string in two places) is
    /// benign — we'd just show the cached translation, which is correct.
    var identity: String {
        let snippet = text.prefix(80)
        return "\(source.rawValue)|\(snippet)"
    }
}
