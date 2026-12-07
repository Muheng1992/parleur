import Foundation
import AppKit

@MainActor
final class TranslateOrchestrator: ObservableObject {
    @Published private(set) var isRunning: Bool = false
    @Published private(set) var lastTranslation: String?
    /// User-facing progress label, e.g. "Thinking 2 of 5…". Nil when no
    /// run is in flight; a plain "Thinking…" when only one paragraph is
    /// being processed.
    @Published private(set) var progressDescription: String?

    /// Enough state from the most recent successful run to rerun it with a
    /// different conversation setting. Stored on success; consumed by
    /// `regenerateLastRun()` when the Quick Switcher is closed after a
    /// setting change. Cleared after ~5 minutes so a stale setting change
    /// doesn't accidentally re-translate something the user has moved on
    /// from.
    struct LastRun {
        let source: String
        let targetTag: String
        let timestamp: Date
    }
    private var lastRun: LastRun?

    private let capture: ClipboardCaptureService
    private let synthesizer: KeyEventSynthesizing
    private let provider: TranslationProvider
    private let accessibility: AccessibilityChecking
    private let settings: AppSettings
    private let history: HistoryStore
    private let notify: (String, String) -> Void
    /// Floating panel that shows the per-paragraph streaming progress next
    /// to the cursor while the model emits tokens. Hidden before paste so
    /// the user sees a clean handoff back to the source app.
    private let streamingOverlay: HoverOverlayWindow

    private var currentTask: Task<Void, Never>?
    private var escMonitor: Any?

    init(
        capture: ClipboardCaptureService,
        synthesizer: KeyEventSynthesizing,
        provider: TranslationProvider,
        accessibility: AccessibilityChecking,
        settings: AppSettings,
        history: HistoryStore,
        notify: @escaping (String, String) -> Void,
        streamingOverlay: HoverOverlayWindow? = nil
    ) {
        self.capture = capture
        self.synthesizer = synthesizer
        self.provider = provider
        self.accessibility = accessibility
        self.settings = settings
        self.history = history
        self.notify = notify
        self.streamingOverlay = streamingOverlay ?? HoverOverlayWindow()
    }

    // WHY: Internal test hook. The real cancel path is driven by the global
    // NSEvent monitor (Esc keyDown), which needs a live event loop and cannot
    // run under XCTest. This shim lets tests exercise the orchestrator's
    // cancel-handling branch without touching the monitor wiring.
    // AI-CAUTION: Do NOT call from production code — callers must use Esc.
    internal func cancelForTesting() {
        currentTask?.cancel()
    }

    /// Re-translate the most recent successful run using the CURRENT
    /// conversation setting. Updates the clipboard and posts a toast
    /// telling the user to ⌘V to replace. Does NOT auto-paste — the
    /// user may have moved focus to another app / field between the
    /// original run and the setting change, and auto-pasting there
    /// would be destructive.
    ///
    /// No-op when there's no recent run, when a translate is already
    /// in flight, or when the last run is older than 5 minutes.
    func regenerateLastRun() async {
        guard currentTask == nil else { return }
        guard let run = lastRun else { return }
        guard Date().timeIntervalSince(run.timestamp) < 300 else {
            lastRun = nil
            return
        }

        let setting = settings.conversationSetting.trimmingCharacters(in: .whitespacesAndNewlines)
        let settingOrNil: String? = setting.isEmpty ? nil : setting
        let activePreset = Self.resolveActivePreset(forInstruction: settingOrNil)

        ToastPresenter.shared.showLoading("Regenerating…")

        do {
            let result = try await provider.translate(
                TranslationRequest(
                    text: run.source,
                    targetTag: run.targetTag,
                    intent: .write,
                    conversationSetting: settingOrNil,
                    preset: activePreset
                )
            )
            capture.writeString(result.translatedText)
            lastTranslation = result.translatedText
            ToastPresenter.shared.showSuccess("Copied — ⌘V to replace", duration: 2.5)

            history.record(TranslationRecord(
                id: UUID(),
                timestamp: Date(),
                sourceText: run.source,
                targetText: result.translatedText,
                targetTag: run.targetTag,
                model: Self.activeModelId(for: .write),
                provider: Self.activeProvider(for: .write),
                durationMs: 0,
                sourceApp: nil,
                errorMessage: nil,
                mode: "write",
                conversationSetting: settingOrNil,
                promptsVersion: BundledCatalog.snapshot().prompts.version
            ))
        } catch {
            ToastPresenter.shared.showError("Couldn't regenerate")
        }
    }

    func run() async {
        // WHY: single-flight — if a translation is already running, silently ignore
        // additional hotkey presses rather than stacking work.
        if currentTask != nil { return }

        let task = Task { @MainActor in
            await self.performRun()
        }
        currentTask = task
        await task.value
        currentTask = nil
    }

    private func performRun() async {
        isRunning = true
        progressDescription = "Thinking…"
        // Capture cursor location ONCE at trigger time. NSEvent.mouseLocation
        // is in screen coordinates (origin bottom-left), which is what the
        // overlay positioner expects. Capturing here (rather than per-token)
        // pins the panel to where the user was looking when they hit ⌘⇧T,
        // even if the mouse drifts during translation.
        let cursorAtTrigger = NSEvent.mouseLocation
        let overlayAnchor = CGRect(
            x: cursorAtTrigger.x - 0.5,
            y: cursorAtTrigger.y - 9,
            width: 1,
            height: 18
        )
        // WHY: Esc (keycode 53) cancels the running task globally, mirroring the
        // browser extension's UX.
        let monitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return }
            if event.keyCode == 53 {
                Task { @MainActor in
                    self.currentTask?.cancel()
                }
            }
        }
        escMonitor = monitor

        defer {
            if let m = escMonitor {
                NSEvent.removeMonitor(m)
            }
            escMonitor = nil
            isRunning = false
            progressDescription = nil
            // Belt-and-braces: hide the streaming overlay on every exit path
            // (success, error, cancellation). Success path also hides explicitly
            // before paste — the defer just guarantees it never lingers.
            streamingOverlay.hide()
        }

        guard accessibility.isTrusted else {
            ToastPresenter.shared.hide()
            notify("Something went wrong", OrchestratorError.noAccessibility.userMessage)
            return
        }

        let snap = capture.snapshot()
        var trimmed = ""
        var providerStart: DispatchTime?
        // Snapshot the conversation setting once per run so every paragraph
        // in a multi-segment translation sees the same setting even if the
        // user opens the Quick Switcher mid-run and changes it.
        let activeConversationSetting: String? = {
            let s = settings.conversationSetting.trimmingCharacters(in: .whitespacesAndNewlines)
            return s.isEmpty ? nil : s
        }()
        // Resolve the active built-in preset enum at request-construction
        // time (here, on @MainActor) so providers running off-main can
        // pass an immutable Sendable value into RegisterRules without
        // touching the @MainActor-isolated PresetLibrary themselves.
        let activePreset = Self.resolveActivePreset(forInstruction: activeConversationSetting)
        // History mode tag for write-mode records. Kept as a bare "write"
        // rather than splitting by register — register is now encoded in
        // conversationSetting, and ParagraphPlanner uses that as its cache
        // key instead of this tag.
        let currentMode = "write"

        do {
            let capRes = try await capture.capture()
            try Task.checkCancellation()

            trimmed = capRes.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                throw OrchestratorError.emptyString
            }

            let started = DispatchTime.now()
            providerStart = started

            // WHY: Split captured text into paragraphs and skip any that are
            // already-translated or cached in history. Critical for the
            // auto-⌘A fallback path in Word, where every hotkey press
            // captures the whole document — without this cache, re-translating
            // paragraphs the user has already translated burns tokens.
            //
            // Filtering by conversation setting keeps a "friend" rendering
            // out of the cache when the user is now on "client", since the
            // two settings meaningfully reshape register / honorifics /
            // pronouns and the cached output would be wrong for the new
            // setting.
            let paragraphs = ParagraphPlanner.split(trimmed)
            // Wave 2: pin the cache to the catalog version that's about
            // to render this run's prompts. A bumped version invalidates
            // older cached translations so users see the new prompt's
            // output rather than a stale cached one.
            let activePromptsVersion = BundledCatalog.snapshot().prompts.version
            let segments = ParagraphPlanner.plan(
                paragraphs: paragraphs,
                history: history.records,
                targetTag: settings.targetTag,
                requireConversationSetting: activeConversationSetting,
                requirePromptsVersion: activePromptsVersion
            )
            let needsTranslation = ParagraphPlanner.uncachedCount(segments)

            // WHY (serial + sliding window): translate one paragraph at a
            // time so the NEXT paragraph's context includes the JUST-COMPLETED
            // translation of the previous paragraph. This keeps pronouns,
            // tone, and terminology consistent across a multi-paragraph
            // translation. Window size = 1 (one paragraph before + one after).
            // Trade-off: the cold-start case (N new paragraphs) takes ~N×
            // single-paragraph latency; the common case (1 new paragraph per
            // hotkey press) is identical to parallel in cost.
            var translations: [Int: String] = [:]
            let needsTranslationIndices = segments.enumerated()
                .compactMap { (i, seg) -> Int? in
                    if case .needsTranslation = seg.kind { return i } else { return nil }
                }

            // Pre-roll: show the loading state ONCE before the first
            // paragraph's network round-trip lands. Paragraphs 2..N keep
            // building on top of paragraph 1's translation in the same
            // streaming state — never resetting back to loading — so the
            // panel content only grows downward and the user doesn't
            // perceive a "flash" between segments.
            if let firstIndex = needsTranslationIndices.first {
                let firstSnippet = String(
                    segments[firstIndex]
                        .original
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                        .prefix(60)
                )
                streamingOverlay.showLoading(
                    near: overlayAnchor,
                    sourceSnippet: firstSnippet,
                    targetTag: settings.targetTag
                )
            }

            for (ordinal, index) in needsTranslationIndices.enumerated() {
                try Task.checkCancellation()
                if needsTranslationIndices.count > 1 {
                    progressDescription = "Thinking \(ordinal + 1) of \(needsTranslationIndices.count)…"
                }
                let seg = segments[index]
                let trimmedPara = seg.original.trimmingCharacters(in: .whitespacesAndNewlines)
                let before = Self.contextText(segments: segments, translations: translations, at: index - 1)
                let after = Self.contextText(segments: segments, translations: translations, at: index + 1)
                let snippet = String(trimmedPara.prefix(60))

                let providerId = Self.activeProvider(for: .write)
                let modelId = Self.activeModelId(for: .write)
                let paraStartedAt = DispatchTime.now()
                HoverLog.translate.info(
                    "[stream] write paragraph=\(ordinal + 1)/\(needsTranslationIndices.count) provider=\(providerId, privacy: .public) model=\(modelId, privacy: .public) srcLen=\(trimmedPara.count)"
                )
                let stream = provider.translateStreaming(
                    TranslationRequest(
                        text: trimmedPara,
                        targetTag: settings.targetTag,
                        intent: .write,
                        contextBefore: before,
                        contextAfter: after,
                        conversationSetting: activeConversationSetting,
                        preset: activePreset
                    )
                )
                var accumulated = ""
                var firstByteAt: DispatchTime? = nil
                var deltaCount = 0
                var lastUIUpdateAt = DispatchTime.now()
                let uiThrottleNs: UInt64 = 33_000_000
                for try await delta in stream {
                    try Task.checkCancellation()
                    if firstByteAt == nil {
                        firstByteAt = DispatchTime.now()
                        let ttfb = Self.elapsedMs(from: paraStartedAt, to: firstByteAt!)
                        HoverLog.translate.info(
                            "[stream] write paragraph=\(ordinal + 1) ttfb=\(ttfb)ms"
                        )
                    }
                    deltaCount += 1
                    accumulated += delta
                    let now = DispatchTime.now()
                    let sinceUI = now.uptimeNanoseconds &- lastUIUpdateAt.uptimeNanoseconds
                    guard sinceUI >= uiThrottleNs else { continue }
                    lastUIUpdateAt = now
                    let progressText = Self.renderProgress(
                        segments: segments,
                        completedTranslations: translations,
                        currentIndex: index,
                        currentPartial: accumulated
                    )
                    streamingOverlay.showStreaming(
                        partial: progressText,
                        sourceSnippet: snippet,
                        targetTag: settings.targetTag,
                        near: overlayAnchor
                    )
                }
                let paraTotalMs = Self.elapsedMs(from: paraStartedAt, to: DispatchTime.now())
                let paraTtfbMs = firstByteAt.map { Self.elapsedMs(from: paraStartedAt, to: $0) } ?? -1
                HoverLog.translate.info(
                    "[stream] write paragraph=\(ordinal + 1) done total=\(paraTotalMs)ms ttfb=\(paraTtfbMs)ms deltas=\(deltaCount) outLen=\(accumulated.count)"
                )
                // The stream can finish empty under cancellation (provider
                // task cancelled before yielding any chunk). Re-check
                // cancellation BEFORE the empty-response guard so we don't
                // mis-classify the cancel as a translation failure and toast
                // the user.
                try Task.checkCancellation()
                guard !accumulated.isEmpty else { throw TranslationError.emptyResponse }
                translations[index] = accumulated
            }
            try Task.checkCancellation()
            // Hide before paste so the floating panel doesn't visually steal
            // attention from the destination app at the moment of ⌘V. Defer
            // would also hide, but only after paste — this gives a cleaner
            // hand-off to the user's actual cursor.
            streamingOverlay.hide()

            let finalText = ParagraphPlanner.reassemble(segments: segments, translations: translations)
            let result = TranslationResult(translatedText: finalText)

            capture.writeString(result.translatedText)
            if capRes.usedSelectAllFallback {
                // WHY: Re-⌘A to select the whole field/document before paste.
                // ⌘← + ⇧⌘→ was tried but that only selects one VISUAL LINE in
                // Word — disastrous when the reassembled text spans multiple
                // paragraphs (the paste clobbers one line with several,
                // producing duplicates). ⌘A is coarse but correct for Word,
                // Notes, Mail. Notion's block-scoped ⌘A means the paste
                // appends rather than replacing — documented limitation.
                try synthesizer.postSelectAll()
                try await Task.sleep(nanoseconds: 60_000_000)
                try Task.checkCancellation()
            }
            try synthesizer.postPaste()
            // WHY: 120 ms lets the frontmost app consume ⌘V before we clobber the
            // pasteboard with the restore. Shorter values drop paste reliability.
            try await Task.sleep(nanoseconds: 120_000_000)
            capture.restore(snap)
            lastTranslation = result.translatedText

            // Remember the source + target for a potential regenerate-on-
            // setting-change. Pill → Quick Switcher → Done with a changed
            // setting triggers `regenerateLastRun()`, which reuses these.
            lastRun = LastRun(
                source: trimmed,
                targetTag: settings.targetTag,
                timestamp: Date()
            )

            // Hide the loading toast on the post-run path. The SettingPill
            // already shows the active mode full-time, so we don't need a
            // second transient HUD here.
            ToastPresenter.shared.hide()

            let durationMs = Self.elapsedMs(from: started)
            // WHY: record one history entry per NEWLY translated paragraph so
            // next invocation's paragraph-level cache can skip them. If nothing
            // new was translated (all cached/already-translated), skip recording
            // entirely — we already have those entries.
            if translations.isEmpty {
                // pass — all cached / already translated
            } else {
                for (index, translated) in translations {
                    let sourceParagraph = segments[index].original.trimmingCharacters(in: .whitespacesAndNewlines)
                    history.record(TranslationRecord(
                        id: UUID(),
                        timestamp: Date(),
                        sourceText: sourceParagraph,
                        targetText: translated,
                        targetTag: settings.targetTag,
                        model: Self.activeModelId(for: .write),
                        provider: Self.activeProvider(for: .write),
                        durationMs: durationMs,
                        sourceApp: nil,
                        errorMessage: nil,
                        mode: currentMode,
                        conversationSetting: activeConversationSetting,
                        promptsVersion: activePromptsVersion
                    ))
                }
            }
        } catch is CancellationError {
            capture.restore(snap)
            ToastPresenter.shared.hide()
        } catch let e as ClipboardCaptureError {
            capture.restore(snap)
            ToastPresenter.shared.hide()
            switch e {
            case .secureInputActive:
                notify("Something went wrong", OrchestratorError.secureInputActive.userMessage)
            case .noSelection:
                notify("Parleur", OrchestratorError.noSelection.userMessage)
            }
        } catch let e as OrchestratorError {
            capture.restore(snap)
            ToastPresenter.shared.hide()
            switch e {
            case .emptyString:
                notify("Parleur", e.userMessage)
            default:
                notify("Something went wrong", e.userMessage)
            }
        } catch let e as TranslationError {
            HoverLog.translate.error(
                "[stream] write failed kind=\(String(describing: e), privacy: .public) provider=\(Self.activeProvider(for: .write), privacy: .public) model=\(Self.activeModelId(for: .write), privacy: .public)"
            )
            capture.restore(snap)
            ToastPresenter.shared.hide()
            notify("Something went wrong", OrchestratorError.translationFailed(e).userMessage)

            let durationMs = providerStart.map { Self.elapsedMs(from: $0) } ?? 0
            history.record(TranslationRecord(
                id: UUID(),
                timestamp: Date(),
                sourceText: trimmed,
                targetText: "",
                targetTag: settings.targetTag,
                model: Self.activeModelId(for: .write),
                provider: Self.activeProvider(for: .write),
                durationMs: durationMs,
                sourceApp: nil,
                errorMessage: e.userMessage,
                mode: "write",
                conversationSetting: activeConversationSetting
            ))
        } catch {
            HoverLog.translate.error(
                "[stream] write unknown error: \(error.localizedDescription, privacy: .private)"
            )
            capture.restore(snap)
            ToastPresenter.shared.hide()
            notify("Something went wrong", OrchestratorError.unknown(error).userMessage)
        }
    }

    private static func elapsedMs(from started: DispatchTime, to ended: DispatchTime) -> Int {
        let delta = ended.uptimeNanoseconds &- started.uptimeNanoseconds
        return Int(delta / 1_000_000)
    }

    private static func elapsedMs(from started: DispatchTime) -> Int {
        let delta = DispatchTime.now().uptimeNanoseconds &- started.uptimeNanoseconds
        return Int(delta / 1_000_000)
    }

    /// Builds the streaming overlay's running-text from segment 0 up to (and
    /// including) the segment currently being streamed. Earlier paragraphs
    /// surface their final translation (or cached one); the current paragraph
    /// surfaces its in-flight `currentPartial`; later paragraphs are simply
    /// not rendered yet — so the panel grows monotonically segment by segment
    /// and never flashes back to a "loading" state between paragraphs.
    static func renderProgress(
        segments: [ParagraphPlanner.Segment],
        completedTranslations: [Int: String],
        currentIndex: Int,
        currentPartial: String
    ) -> String {
        var working = completedTranslations
        working[currentIndex] = currentPartial
        let upToCurrent = Array(segments.prefix(currentIndex + 1))
        return ParagraphPlanner.reassemble(segments: upToCurrent, translations: working)
    }

    /// Returns the CURRENT rendered text at `at` — used to build sliding-window
    /// context for the paragraph currently being translated. Out-of-bounds,
    /// blank segments return nil (no context). `needsTranslation` segments
    /// that have already been translated during this run return the fresh
    /// translation from `translations`; ones still pending return the source
    /// form (the model can usually work with mixed-language context).
    private static func contextText(
        segments: [ParagraphPlanner.Segment],
        translations: [Int: String],
        at index: Int
    ) -> String? {
        guard index >= 0, index < segments.count else { return nil }
        let seg = segments[index]
        switch seg.kind {
        case .blank:
            return nil
        case .cachedTranslation(let cached):
            return cached
        case .alreadyTranslated:
            return seg.original
        case .needsTranslation:
            return translations[index] ?? seg.original
        }
    }

    // WHY internal (not private): the hover pipeline records history too now
    // and needs the same resolution for model/provider strings; duplicating a
    // two-liner would drift.
    /// 寫進歷史紀錄的 provider / model。所有 intent 走同一條路由。
    static func activeProvider(for intent: TranslationIntent) -> String {
        EngineSelection.current.rawValue
    }

    static func activeModelId(for intent: TranslationIntent) -> String {
        EngineSelection.current.modelId
    }

    /// Resolve the user's free-form `conversationSetting` text back to a
    /// built-in `ConversationPreset` enum case via the preset library's
    /// instruction-text match. Returns nil for empty strings, custom
    /// strings, or strings that match a custom (non-built-in) preset —
    /// `RegisterRules` only knows about built-in cases.
    ///
    /// AI-CAUTION: Must be called from @MainActor. `PresetLibrary.shared`
    /// is `@MainActor`; the orchestrator is also `@MainActor`, so the
    /// resolution happens at request-construction time and the resolved
    /// enum (Sendable) gets passed down into the provider.
    @MainActor
    static func resolveActivePreset(forInstruction text: String?) -> ConversationPreset? {
        guard let text = text, !text.isEmpty else { return nil }
        guard let id = PresetLibrary.shared.matchID(forInstruction: text) else { return nil }
        return PresetLibrary.builtin(forID: id)
    }
}
