import Foundation
import Combine

/// Session-scoped runtime counters for the hover pipeline. Unlike the
/// historical data in `HistoryStore`, these counters reset every app launch —
/// they're here so the Dashboard can show at-a-glance "how well is the
/// position cache working" without requiring a whole disk-persisted metrics
/// schema.
@MainActor
final class HoverMetrics: ObservableObject {
    static let shared = HoverMetrics()

    /// Position-cache (layer ①) hits since app launch. A hit means the
    /// hover pipeline skipped AX/OCR entirely because the cursor was inside
    /// a paragraph rect previously captured in the same window.
    @Published private(set) var positionCacheHits: Int = 0
    @Published private(set) var positionCacheMisses: Int = 0

    /// Timestamp of the last overlay-painted hover translation. Used by the
    /// Walkthrough's "Try It (Hover)" step to gate the Continue button: that
    /// step records the time when it opens and enables Continue only once
    /// `lastHoverSuccessAt` has advanced past it.
    @Published private(set) var lastHoverSuccessAt: Date?

    func recordPositionCacheHit() { positionCacheHits += 1 }
    func recordPositionCacheMiss() { positionCacheMisses += 1 }
    func noteHoverSuccess() { lastHoverSuccessAt = Date() }

    func resetForTesting() {
        positionCacheHits = 0
        positionCacheMisses = 0
        lastHoverSuccessAt = nil
    }
}
