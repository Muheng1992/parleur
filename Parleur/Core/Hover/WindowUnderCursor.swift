import AppKit
import Foundation

/// Finds the topmost application window whose frame contains a given cursor
/// point. Used by `VisionOCRProbe` to constrain screenshots to "just the
/// window the user is hovering over" — avoiding cross-app text bleed and
/// cutting OCR cost.
///
/// Excludes:
///   - The Dock, menu bar, and other system UI
///   - Our own app's windows (including the hover overlay) — we definitely
///     don't want to OCR the overlay we just rendered
///   - Minimized / off-screen windows
///
/// Returns the result in Cocoa coordinates (origin = bottom-left of primary
/// screen) to match the rest of the hover pipeline.
enum WindowUnderCursor {
    struct Info {
        let windowID: CGWindowID
        /// Window frame in Cocoa coordinates.
        let frame: CGRect
        let ownerName: String?
        let ownerPID: pid_t?
    }

    static func find(at cocoaPoint: CGPoint) -> Info? {
        let quartzPoint = CocoaToQuartz.convert(cocoaPoint: cocoaPoint)

        guard let raw = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else { return nil }

        let ownPID = ProcessInfo.processInfo.processIdentifier

        for dict in raw {
            guard
                let layer = dict[kCGWindowLayer as String] as? Int,
                layer == 0  // filter out status bar, dock, menu bar (non-zero layers)
            else { continue }

            guard
                let ownerPID = dict[kCGWindowOwnerPID as String] as? Int32,
                ownerPID != ownPID
            else { continue }

            guard
                let boundsDict = dict[kCGWindowBounds as String] as? [String: Any],
                let quartzRect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary)
            else { continue }

            if !quartzRect.contains(quartzPoint) { continue }

            guard let windowID = dict[kCGWindowNumber as String] as? UInt32 else { continue }

            let ownerName = dict[kCGWindowOwnerName as String] as? String
            return Info(
                windowID: CGWindowID(windowID),
                frame: CocoaToQuartz.convertFromQuartz(rect: quartzRect),
                ownerName: ownerName,
                ownerPID: ownerPID
            )
        }

        return nil
    }
}
