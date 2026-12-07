import AppKit
import Combine
import Foundation

/// Coordinates hover mode: modifier state × cursor motion × AX/OCR probe
/// × translation × overlay presentation, driven by macOS-level monitors.
///
/// State machine:
///     idle              ← modifier released, no overlay
///     armed             ← modifier held, waiting for a new block
///     probing(block)    ← debounce elapsed; probing the cursor position
///     showing(block)    ← translation in-flight or completed; overlay visible
///
/// Request ordering: a monotonically-increasing `requestSeq` is captured in
/// every async probe + translate; late-arriving responses compare it against
/// the current seq and drop themselves if stale. Mirrors Chrome ext's
/// `requestSeq` pattern.
@MainActor
final class HoverSessionController: ObservableObject {

    // MARK: - Dependencies

    private let modifierMonitor = HoverModifierMonitor()
    private let cursorMonitor = HoverCursorMonitor()
    private let escMonitor = HoverEscapeMonitor()
    private let resolver: BlockResolver
    private let translator: ReadTranslationService
    private let overlay: HoverOverlayWindow
    private let highlight: HoverHighlightWindow
    private let settings: AppSettings
    private let positionCache = HoverPositionCache()
    /// Injected clipboard-capture service. On modifier press the session
    /// first tries to read an existing text selection via this service; if
    /// there is one, it translates that (selection mode) and bypasses hover.
    /// If the selection capture returns nil, hover mode takes over as
    /// before.
    private let capture: ClipboardCaptureService

    // MARK: - State

    private var requestSeq: Int = 0
    private var lastBlockIdentity: String?
    /// The anchor rect of the paragraph currently shown in the overlay.
    /// Used to short-circuit `onCursorMoved` when the user is just moving
    /// within the same paragraph: no debounce, no probe, no cache lookup —
    /// the whole pipeline exits at the earliest possible point. Nil when
    /// no paragraph is currently being shown (pre-probe, overlay hidden,
    /// or modifier released).
    private var lastShownAnchorRect: CGRect?
    private var debounceItem: DispatchWorkItem?
    /// Resolver (AX / OCR) Task. Cancelled on every new probe so we don't
    /// stack up OCR runs — resolver work is cheap to redo.
    private var probeTask: Task<Void, Never>?
    /// Translation Task. NOT cancelled on every new probe. Only cancelled
    /// when a different block is confirmed under the cursor; otherwise the
    /// user drifts their mouse within a paragraph and every in-flight
    /// translation gets killed before it completes.
    private var translateTask: Task<Void, Never>?
    private var lastCursor: CGPoint = .zero
    private var isRunning: Bool = false
    /// Monotonic counter bumped each time the modifier is pressed. Async
    /// tasks that were kicked off by press N should drop themselves if the
    /// current generation has advanced — e.g. the user released modifier
    /// before the selection capture returned, or re-pressed and started a
    /// fresh attempt.
    private var pressGeneration: Int = 0
    /// Selection-mode in-flight Task. Cancelled on modifier release so the
    /// session doesn't paint a stale selection translation after the user
    /// let go of the modifier.
    private var selectionTask: Task<Void, Never>?

    private var settingsObservers: Set<AnyCancellable> = []

    // MARK: - Init

    init(
        provider: TranslationProvider,
        settings: AppSettings,
        capture: ClipboardCaptureService,
        overlay: HoverOverlayWindow? = nil,
        highlight: HoverHighlightWindow? = nil
    ) {
        self.settings = settings
        self.capture = capture
        self.overlay = overlay ?? HoverOverlayWindow()
        self.highlight = highlight ?? HoverHighlightWindow()
        self.translator = ReadTranslationService(provider: provider)
        self.resolver = BlockResolver(
            ocrEnabled: { [weak settings] in
                // Read latest toggle on every call — settings are @MainActor
                // but this runs off-main, so fall back to UserDefaults directly.
                UserDefaults.standard.object(forKey: "hoverOCREnabled") as? Bool ?? true
            }
        )

        modifierMonitor.modifier = HoverModifier(rawOrDefault: settings.hoverModifier)
        modifierMonitor.onChange = { [weak self] pressed in
            self?.onModifierChanged(pressed: pressed)
        }
        cursorMonitor.onMove = { [weak self] point in
            self?.onCursorMoved(to: point)
        }
        escMonitor.onEscape = { [weak self] in
            self?.onEscape()
        }

        observeSettings()
    }

    // MARK: - Lifecycle

    /// Start listening. Safe to call multiple times.
    func start() {
        guard !isRunning else { return }
        guard settings.hoverEnabled else { return }
        guard modifierMonitor.modifier != .disabled else { return }
        isRunning = true
        modifierMonitor.start()
        escMonitor.start()
        // Cursor monitor is gated by modifier state to avoid waking up on every
        // pixel of motion.
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        cancelInFlight()
        cursorMonitor.stop()
        modifierMonitor.stop()
        escMonitor.stop()
        overlay.hide()
        highlight.hide()
        lastBlockIdentity = nil
        lastShownAnchorRect = nil
    }

    // MARK: - Settings reactivity

    private func observeSettings() {
        settings.$hoverEnabled
            .removeDuplicates()
            .sink { [weak self] enabled in
                if enabled { self?.start() } else { self?.stop() }
            }
            .store(in: &settingsObservers)

        settings.$hoverModifier
            .removeDuplicates()
            .sink { [weak self] raw in
                guard let self else { return }
                self.modifierMonitor.modifier = HoverModifier(rawOrDefault: raw)
                // Restart so the monitor picks up the new modifier cleanly.
                if self.isRunning {
                    self.stop()
                    self.start()
                }
            }
            .store(in: &settingsObservers)
    }

    // MARK: - Event handling

    private func onModifierChanged(pressed: Bool) {
        HoverLog.session.info("modifier \(pressed ? "pressed" : "released", privacy: .public)")
        if pressed {
            pressGeneration += 1
            let generation = pressGeneration
            lastCursor = NSEvent.mouseLocation
            for (i, scr) in NSScreen.screens.enumerated() {
                HoverLog.session.info("screen[\(i)] frame=\(scr.frame.debugDescription, privacy: .public) visible=\(scr.visibleFrame.debugDescription, privacy: .public) scale=\(scr.backingScaleFactor)")
            }

            // Start hover IMMEDIATELY. Previously this was gated behind the
            // ⌘C selection probe (up to 75ms), which stacked with the
            // two-key modifier's natural press latency and made the feature
            // feel sluggish. Now the two paths race: hover is already
            // working within a frame, and if the selection capture later
            // returns a non-empty result (because the user DID have a text
            // selection when they pressed), it takes over by cancelling the
            // hover work and entering selection mode.
            cursorMonitor.start()
            scheduleProbe()

            selectionTask?.cancel()
            selectionTask = Task { [weak self] in
                guard let self else { return }
                do {
                    if let selected = try await self.capture.captureExistingSelection() {
                        guard self.pressGeneration == generation,
                              self.modifierMonitor.isPressed else {
                            HoverLog.session.info("selection capture stale — dropped")
                            return
                        }
                        HoverLog.session.info("selection captured len=\(selected.count)")
                        self.enterSelectionMode(text: selected, generation: generation)
                    }
                } catch {
                    HoverLog.session.error("selection capture threw: \(error.localizedDescription, privacy: .private)")
                }
                // No selection → hover is already running, nothing to do.
            }
        } else {
            selectionTask?.cancel()
            selectionTask = nil
            cursorMonitor.stop()
            cancelInFlight()
            overlay.hide()
            highlight.hide()
            lastBlockIdentity = nil
            lastShownAnchorRect = nil
        }
    }

    // MARK: - Selection mode

    /// One-shot selection translate. The user pressed modifier while text
    /// was selected in the frontmost app; translate that text and show
    /// the overlay. The overlay's lifecycle follows the modifier (released
    /// → overlay cleared), matching hover UX.
    private func enterSelectionMode(text: String, generation: Int) {
        // Cancel any in-flight hover work so we don't paint on top of
        // a pending hover result, and so our overlay isn't immediately
        // replaced by a hover probe.
        cancelInFlight()
        cursorMonitor.stop()
        // Null out hover-state so any late hover translation that slips
        // past the cancellation drops itself via its identity check.
        lastBlockIdentity = nil
        lastShownAnchorRect = nil
        highlight.hide()

        let anchor = Self.selectionAnchor(
            cursor: lastCursor,
            width: 1,
            height: 18
        )
        let targetTag = settings.readTargetTag
        overlay.showLoading(
            near: anchor,
            sourceSnippet: String(text.prefix(60)),
            targetTag: targetTag
        )
        let translator = self.translator

        translateTask?.cancel()
        let startedAt = DispatchTime.now()
        let providerId = TranslateOrchestrator.activeProvider(for: .readingAX)
        let modelId = TranslateOrchestrator.activeModelId(for: .readingAX)
        HoverLog.translate.info(
            "[stream] selection start provider=\(providerId, privacy: .public) model=\(modelId, privacy: .public) srcLen=\(text.count)"
        )
        translateTask = Task { [weak self] in
            do {
                let outcome = try await translator.translateStreaming(
                    text: text,
                    targetTag: targetTag,
                    intent: .readingAX
                )
                var accumulated = ""
                var firstByteAt: DispatchTime? = nil
                var deltaCount = 0
                var lastUIUpdateAt = DispatchTime.now()
                let uiThrottleNs: UInt64 = 33_000_000
                for try await delta in outcome.stream {
                    if firstByteAt == nil {
                        firstByteAt = DispatchTime.now()
                        let ttfb = Self.elapsedMs(from: startedAt, to: firstByteAt!)
                        HoverLog.translate.info(
                            "[stream] selection ttfb=\(ttfb)ms cached=\(outcome.wasCacheHit) provider=\(providerId, privacy: .public) model=\(modelId, privacy: .public)"
                        )
                    }
                    deltaCount += 1
                    accumulated += delta
                    // Skip the streaming UI for cache hits — they yield once
                    // with the full text and should appear instantly without
                    // a transitional state flash.
                    if outcome.wasCacheHit { continue }
                    let now = DispatchTime.now()
                    let sinceUI = now.uptimeNanoseconds &- lastUIUpdateAt.uptimeNanoseconds
                    guard sinceUI >= uiThrottleNs else { continue }
                    lastUIUpdateAt = now
                    let snapshot = accumulated
                    await MainActor.run {
                        guard let self else { return }
                        guard self.pressGeneration == generation,
                              self.modifierMonitor.isPressed else { return }
                        self.overlay.showStreaming(
                            partial: snapshot,
                            sourceSnippet: text,
                            targetTag: targetTag,
                            near: anchor
                        )
                    }
                }
                let final = accumulated
                guard !final.isEmpty else { throw TranslationError.emptyResponse }
                let totalMs = Self.elapsedMs(from: startedAt, to: DispatchTime.now())
                let ttfbMs = firstByteAt.map { Self.elapsedMs(from: startedAt, to: $0) } ?? -1
                HoverLog.translate.info(
                    "[stream] selection done provider=\(providerId, privacy: .public) model=\(modelId, privacy: .public) total=\(totalMs)ms ttfb=\(ttfbMs)ms deltas=\(deltaCount) cached=\(outcome.wasCacheHit) srcLen=\(text.count) outLen=\(final.count)"
                )
                await MainActor.run {
                    guard let self else { return }
                    guard self.pressGeneration == generation,
                          self.modifierMonitor.isPressed else {
                        HoverLog.session.info("selection translate dropped — modifier released")
                        return
                    }
                    self.overlay.showSuccess(
                        translated: final,
                        sourceSnippet: text,
                        targetTag: targetTag,
                        latencyMs: totalMs,
                        near: anchor
                    )
                    HoverMetrics.shared.noteHoverSuccess()
                    HoverLog.session.info("selection overlay painted cached=\(outcome.wasCacheHit)")

                    // Cache hits already exist in history — don't double-record.
                    // Cache misses must record so a second selection of the same
                    // text hits the cache instead of re-streaming.
                    guard !outcome.wasCacheHit else { return }
                    HistoryStore.shared.record(TranslationRecord(
                        id: UUID(),
                        timestamp: Date(),
                        sourceText: text,
                        targetText: final,
                        targetTag: targetTag,
                        model: TranslateOrchestrator.activeModelId(for: .readingAX),
                        provider: TranslateOrchestrator.activeProvider(for: .readingAX),
                        durationMs: totalMs,
                        sourceApp: nil,
                        errorMessage: nil,
                        mode: "reading-selection"
                    ))
                }
            } catch is CancellationError {
                return
            } catch {
                let totalMs = Self.elapsedMs(from: startedAt, to: DispatchTime.now())
                await MainActor.run {
                    guard let self else { return }
                    guard self.pressGeneration == generation,
                          self.modifierMonitor.isPressed else { return }
                    let msg = Self.errorMessage(for: error)
                    self.overlay.showError(msg, near: anchor)

                    // Mirror hover-mode parity: surface failures in history so
                    // the dashboard reflects them.
                    HistoryStore.shared.record(TranslationRecord(
                        id: UUID(),
                        timestamp: Date(),
                        sourceText: text,
                        targetText: "",
                        targetTag: targetTag,
                        model: TranslateOrchestrator.activeModelId(for: .readingAX),
                        provider: TranslateOrchestrator.activeProvider(for: .readingAX),
                        durationMs: totalMs,
                        sourceApp: nil,
                        errorMessage: msg,
                        mode: "reading-selection"
                    ))
                }
            }
        }
    }

    /// Anchor rect for positioning the selection-mode overlay. We don't
    /// have the selected text's bounding rect (AX could give it but we
    /// went with the clipboard route for maximum app coverage), so we
    /// synthesise a small rect around the cursor so the overlay positioner
    /// has something to place against. Same approach as write-mode
    /// feedback uses elsewhere.
    static func selectionAnchor(cursor: CGPoint, width: CGFloat, height: CGFloat) -> CGRect {
        CGRect(
            x: cursor.x - width / 2,
            y: cursor.y - height / 2,
            width: width,
            height: height
        )
    }

    private func onCursorMoved(to point: CGPoint) {
        lastCursor = point
        // WHY early exit: if the cursor is still inside the paragraph whose
        // translation is already on screen, there is nothing to do — no new
        // block to resolve, no translation to refresh, no debounce to reset.
        // Without this, every pixel of cursor jitter within a paragraph
        // restarts the debounce timer and re-runs the probe pipeline (even
        // though position cache would no-op it at the end).
        if let shown = lastShownAnchorRect, shown.contains(point) {
            return
        }
        scheduleProbe()
    }

    private func onEscape() {
        cancelInFlight()
        overlay.hide()
        highlight.hide()
        lastBlockIdentity = nil
        lastShownAnchorRect = nil
    }

    // MARK: - Probe / translate pipeline

    private func scheduleProbe() {
        debounceItem?.cancel()
        let delay = max(100, min(settings.hoverDelayMs, 600))
        let item = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                self?.runProbe()
            }
        }
        debounceItem = item
        DispatchQueue.main.asyncAfter(
            deadline: .now() + .milliseconds(delay),
            execute: item
        )
    }

    private func runProbe() {
        guard modifierMonitor.isPressed else { return }

        let point = lastCursor
        let seq = nextSeq()
        let resolver = self.resolver
        let currentIdentity = lastBlockIdentity  // capture snapshot
        // WHY clock here: this is the instant the hover pipeline first starts
        // "doing work" after debounce. Measuring from here to overlay paint
        // gives end-to-end "trigger → seen" latency, which is what users
        // actually feel (debounce is intentional idle-wait, not latency).
        let probeStartedAt = DispatchTime.now()

        // Position cache (layer ①): does the cursor fall inside a paragraph
        // we already resolved for this window within TTL? If yes, we skip
        // the entire AX/OCR pipeline — the whole probe becomes a hash-set
        // lookup instead of ~320ms of Vision work.
        let windowInfo = WindowUnderCursor.find(at: point)
        let windowID = windowInfo?.windowID ?? 0
        if let cached = positionCache.lookup(cursor: point, windowID: windowID) {
            HoverLog.session.info(
                "runProbe seq=\(seq) posCache=HIT windowID=\(windowID) text=\(cached.text.prefix(40), privacy: .private)"
            )
            handleResolvedBlock(
                cached,
                seq: seq,
                currentIdentity: currentIdentity,
                probeStartedAt: probeStartedAt
            )
            return
        }

        HoverLog.session.info(
            "runProbe seq=\(seq) posCache=MISS windowID=\(windowID) point=(\(point.x), \(point.y))"
        )

        // Cancel any *resolver* in flight — cheap to redo. Do NOT touch
        // translateTask here: if the new probe resolves to the same block,
        // we want the existing translate to keep going.
        probeTask?.cancel()
        probeTask = Task { [weak self] in
            guard let block = await resolver.resolve(cocoaPoint: point) else {
                HoverLog.session.info("runProbe seq=\(seq): no block — hiding overlay")
                await MainActor.run {
                    self?.overlay.hide()
                    self?.highlight.hide()
                    self?.lastBlockIdentity = nil
                    self?.lastShownAnchorRect = nil
                    self?.translateTask?.cancel()
                }
                return
            }
            HoverLog.session.info("runProbe seq=\(seq): got block source=\(block.source.rawValue, privacy: .public) anchor=\(block.anchorRect.debugDescription, privacy: .public) screenIdx=\(block.screenIndex ?? -1) text=\(block.text.prefix(40), privacy: .private)")

            await MainActor.run {
                guard let self else { return }
                // Populate position cache with the freshly resolved block so
                // a re-hover in the same spot hits instead of re-OCR'ing.
                self.positionCache.store(block: block, windowID: windowID)
                self.handleResolvedBlock(
                    block,
                    seq: seq,
                    currentIdentity: currentIdentity,
                    probeStartedAt: probeStartedAt
                )
            }
        }
    }

    /// Shared tail for "we have a HoverBlock — either from cache or probe":
    /// if it matches the block we were already showing, just nudge the
    /// highlight; otherwise tear down the old translation and start a new
    /// one. Centralising this keeps the cache-hit path bit-for-bit consistent
    /// with the cache-miss path (same overlay behaviour, same identity
    /// check, same teardown of stale translations).
    private func handleResolvedBlock(
        _ block: HoverBlock,
        seq: Int,
        currentIdentity: String?,
        probeStartedAt: DispatchTime
    ) {
        if block.identity == currentIdentity {
            // Same block as last probe — keep any in-flight translation
            // alive; just refresh the highlight position. Refresh the
            // shown-anchor rect too in case the latest capture nudged the
            // bbox slightly (OCR re-capture jitter), so the onCursorMoved
            // early-exit reflects the current extent.
            lastShownAnchorRect = block.anchorRect
            highlight.show(at: block.anchorRect)
            return
        }

        // Different block from what we were showing. Take over.
        translateTask?.cancel()
        lastBlockIdentity = block.identity
        lastShownAnchorRect = block.anchorRect
        // WHY block.anchorRect: the overlay must stay outside the paragraph
        // the user is reading. Feeding the paragraph bbox (not a tiny rect
        // around the cursor) lets the positioner choose below / above /
        // right / left of the full paragraph and never cover it.
        let snippet = String(block.text.prefix(60))
        overlay.showLoading(
            near: block.anchorRect,
            sourceSnippet: snippet,
            targetTag: settings.readTargetTag
        )
        highlight.show(at: block.anchorRect)
        translateTask = startTranslate(
            block: block,
            probeStartedAt: probeStartedAt
        )
    }

    private func startTranslate(
        block: HoverBlock,
        probeStartedAt: DispatchTime
    ) -> Task<Void, Never> {
        let translator = self.translator
        let targetTag = settings.readTargetTag
        let intent: TranslationIntent = (block.source == .ocr) ? .readingOCR : .readingAX
        let modeTag: String = (block.source == .ocr) ? "reading-ocr" : "reading-ax"
        let providerId = TranslateOrchestrator.activeProvider(for: intent)
        let modelId = TranslateOrchestrator.activeModelId(for: intent)
        let blockIdentity = block.identity
        let text = block.text
        let translateStartedAt = DispatchTime.now()
        HoverLog.translate.info(
            "[stream] start intent=\(String(describing: intent), privacy: .public) provider=\(providerId, privacy: .public) model=\(modelId, privacy: .public) srcLen=\(text.count)"
        )

        return Task { [weak self] in
            do {
                let outcome = try await translator.translateStreaming(
                    text: text,
                    targetTag: targetTag,
                    intent: intent
                )
                var accumulated = ""
                var firstByteAt: DispatchTime? = nil
                var deltaCount = 0
                var lastUIUpdateAt = DispatchTime.now()
                // Cap UI updates at ~30fps. Without this every token does a
                // full SwiftUI relayout (Text + GeometryReader + ScrollView)
                // plus an NSPanel.setFrame, which on heavy streams pegs the
                // main actor and stretches perceived latency well past the
                // model's actual streaming time.
                let uiThrottleNs: UInt64 = 33_000_000
                for try await delta in outcome.stream {
                    if firstByteAt == nil {
                        firstByteAt = DispatchTime.now()
                        let ttfb = Self.elapsedMs(from: translateStartedAt, to: firstByteAt!)
                        HoverLog.translate.info(
                            "[stream] ttfb=\(ttfb)ms cached=\(outcome.wasCacheHit) provider=\(providerId, privacy: .public) model=\(modelId, privacy: .public)"
                        )
                    }
                    deltaCount += 1
                    accumulated += delta
                    // Cache hits yield once with full text — let the loop
                    // finish and surface them through the success path
                    // without flashing the streaming overlay state.
                    if outcome.wasCacheHit { continue }
                    let now = DispatchTime.now()
                    let sinceUI = now.uptimeNanoseconds &- lastUIUpdateAt.uptimeNanoseconds
                    guard sinceUI >= uiThrottleNs else { continue }
                    lastUIUpdateAt = now
                    let snapshot = accumulated
                    await MainActor.run {
                        guard let self else { return }
                        guard self.lastBlockIdentity == blockIdentity else { return }
                        self.overlay.showStreaming(
                            partial: snapshot,
                            sourceSnippet: text,
                            targetTag: targetTag,
                            near: block.anchorRect
                        )
                    }
                }
                let finalText = accumulated
                guard !finalText.isEmpty else { throw TranslationError.emptyResponse }
                let endedAt = DispatchTime.now()
                let totalMs = Self.elapsedMs(from: probeStartedAt, to: endedAt)
                let apiMs = Self.elapsedMs(from: translateStartedAt, to: endedAt)
                let probeMs = max(0, totalMs - apiMs)
                let ttfbMs = firstByteAt.map { Self.elapsedMs(from: translateStartedAt, to: $0) } ?? -1
                let postFirstByteMs = firstByteAt.map { Self.elapsedMs(from: $0, to: endedAt) } ?? -1
                HoverLog.translate.info(
                    "[stream] done provider=\(providerId, privacy: .public) model=\(modelId, privacy: .public) total=\(totalMs)ms probe=\(probeMs)ms api=\(apiMs)ms ttfb=\(ttfbMs)ms postFirstByte=\(postFirstByteMs)ms deltas=\(deltaCount) cached=\(outcome.wasCacheHit) mode=\(modeTag, privacy: .public) srcLen=\(text.count) outLen=\(finalText.count)"
                )
                await MainActor.run {
                    guard let self else { return }
                    guard self.lastBlockIdentity == blockIdentity else {
                        HoverLog.session.info("translate dropped: block changed")
                        return
                    }
                    self.overlay.showSuccess(
                        translated: finalText,
                        sourceSnippet: text,
                        targetTag: targetTag,
                        latencyMs: totalMs,
                        near: block.anchorRect
                    )
                    HoverLog.session.info("overlay.showSuccess painted; panel visible=\(self.overlay.isVisible)")
                    // Walkthrough's "Try It (Hover)" step watches this to
                    // know the user actually triggered hover mode —
                    // gates the Continue button on a fresh success event.
                    HoverMetrics.shared.noteHoverSuccess()

                    // Record to history: every *network* hover translation
                    // so Dashboard can show hover timing at-a-glance. Skip
                    // cache hits — they are instant AND the source row
                    // already exists (that's how the cache answered).
                    guard !outcome.wasCacheHit else { return }
                    HistoryStore.shared.record(TranslationRecord(
                        id: UUID(),
                        timestamp: Date(),
                        sourceText: text,
                        targetText: finalText,
                        targetTag: targetTag,
                        model: TranslateOrchestrator.activeModelId(for: intent),
                        provider: TranslateOrchestrator.activeProvider(for: intent),
                        durationMs: totalMs,
                        sourceApp: nil,
                        errorMessage: nil,
                        mode: modeTag
                    ))
                }
            } catch is CancellationError {
                HoverLog.translate.info("translate cancelled")
                return
            } catch {
                let endedAt = DispatchTime.now()
                let totalMs = Self.elapsedMs(from: probeStartedAt, to: endedAt)
                HoverLog.translate.error(
                    "translate failed after total=\(totalMs)ms mode=\(modeTag, privacy: .public): \(error.localizedDescription, privacy: .private)"
                )
                await MainActor.run {
                    guard let self else { return }
                    guard self.lastBlockIdentity == blockIdentity else { return }
                    let msg = Self.errorMessage(for: error)
                    self.overlay.showError(msg, near: block.anchorRect)

                    // Surface hover failures in history so the dashboard's
                    // Failures tile counts them, matching write-mode parity.
                    HistoryStore.shared.record(TranslationRecord(
                        id: UUID(),
                        timestamp: Date(),
                        sourceText: text,
                        targetText: "",
                        targetTag: targetTag,
                        model: TranslateOrchestrator.activeModelId(for: intent),
                        provider: TranslateOrchestrator.activeProvider(for: intent),
                        durationMs: totalMs,
                        sourceApp: nil,
                        errorMessage: msg,
                        mode: modeTag
                    ))
                }
            }
        }
    }

    private static func elapsedMs(from started: DispatchTime, to ended: DispatchTime) -> Int {
        let delta = ended.uptimeNanoseconds &- started.uptimeNanoseconds
        return Int(delta / 1_000_000)
    }

    private func nextSeq() -> Int {
        requestSeq += 1
        return requestSeq
    }

    private func isCurrent(seq: Int) -> Bool {
        seq == requestSeq
    }

    private func handleStale(seq: Int, fallback: (HoverSessionController) -> Void) {
        guard isCurrent(seq: seq) else { return }
        fallback(self)
    }

    private func cancelInFlight() {
        debounceItem?.cancel()
        debounceItem = nil
        probeTask?.cancel()
        probeTask = nil
        translateTask?.cancel()
        translateTask = nil
    }

    private static func errorMessage(for error: Error) -> String {
        if let t = error as? TranslationError {
            switch t {
            case .noApiKey: return "Add your API key in Parleur → API."
            case .invalidApiKey: return "API key rejected."
            case .rateLimited: return "Provider rate-limited. Try again shortly."
            case .network: return "Network error."
            case .apiError(let status): return "Provider error (\(status))."
            case .emptyResponse: return "Empty response from provider."
            case .providerUnavailable: return "Translation provider unavailable. Try again shortly."
            case .cliNotFound, .cliFailed: return t.userMessage
            }
        }
        return "Translation failed."
    }
}
