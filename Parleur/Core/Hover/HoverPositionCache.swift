import AppKit
import Foundation

/// Layer ① of the hover cache stack: given `(windowID, cursor point)`, has
/// a previous probe in *this same window* already resolved a paragraph
/// whose bounds contain this point? If yes, the entire AX/OCR pipeline is
/// skipped — we already know the text.
///
/// Complements the translation cache inside `ReadTranslationService`
/// (layer ③): that one keys on the paragraph text, so it only saves the
/// API round-trip *after* OCR has produced the text. This cache saves
/// OCR itself, the expensive stage at ~320ms per probe.
///
/// ## Invalidation
///  - **TTL** (`entryTTL`, default 5s): scrolled content in any modern
///    reader becomes stale within a few seconds; a short TTL keeps the
///    risk of serving a translation that no longer matches what the user
///    sees very small and self-healing.
///  - **LRU** (`maxEntries`, default 50): bounded memory; oldest access
///    evicted when over capacity.
///  - **Window-scoped**: all entries carry a `CGWindowID`, so the lookup
///    naturally ignores cache from other apps / other tabs without any
///    cross-window invalidation bookkeeping.
///
/// Thread isolation: MainActor-only. Both the session controller and the
/// Dashboard observers already run there.
@MainActor
final class HoverPositionCache {
    private struct Entry {
        let block: HoverBlock
        let windowID: CGWindowID
        let capturedAt: Date
        var lastAccessed: Date
    }

    private var entries: [Entry] = []
    private let maxEntries: Int
    private let entryTTL: TimeInterval
    private let metrics: HoverMetrics

    init(
        maxEntries: Int = 50,
        entryTTL: TimeInterval = 5.0,
        metrics: HoverMetrics = .shared
    ) {
        self.maxEntries = maxEntries
        self.entryTTL = entryTTL
        self.metrics = metrics
    }

    /// Find a non-expired entry whose paragraph rect contains `cursor`
    /// within the specified `windowID`. Updates the LRU timestamp of the
    /// returned entry. Records hit/miss on `HoverMetrics` so the Dashboard
    /// can reflect the live cache rate.
    func lookup(cursor: CGPoint, windowID: CGWindowID) -> HoverBlock? {
        let now = Date()
        pruneExpired(now: now)
        if let idx = entries.firstIndex(where: {
            $0.windowID == windowID && $0.block.anchorRect.contains(cursor)
        }) {
            entries[idx].lastAccessed = now
            metrics.recordPositionCacheHit()
            return entries[idx].block
        }
        metrics.recordPositionCacheMiss()
        return nil
    }

    /// Store a freshly-resolved block. No-op if an entry with identical
    /// `(windowID, block identity)` is already cached — avoids duplicates
    /// when the resolver returns the same paragraph for jittering cursors.
    func store(block: HoverBlock, windowID: CGWindowID) {
        let now = Date()
        if entries.contains(where: {
            $0.windowID == windowID && $0.block.identity == block.identity
        }) {
            return
        }
        entries.append(Entry(
            block: block,
            windowID: windowID,
            capturedAt: now,
            lastAccessed: now
        ))
        if entries.count > maxEntries {
            evictLeastRecentlyUsed()
        }
    }

    func clearAll() {
        entries.removeAll()
    }

    // MARK: - Internal bookkeeping

    private func pruneExpired(now: Date) {
        entries.removeAll { now.timeIntervalSince($0.capturedAt) > entryTTL }
    }

    private func evictLeastRecentlyUsed() {
        guard let oldest = entries.enumerated().min(by: {
            $0.element.lastAccessed < $1.element.lastAccessed
        }) else { return }
        entries.remove(at: oldest.offset)
    }
}
