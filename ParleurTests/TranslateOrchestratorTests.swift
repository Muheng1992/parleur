import XCTest
import AppKit
@testable import Parleur

@MainActor
final class TranslateOrchestratorTests: XCTestCase {
    // MARK: - Fakes

    final class FakeSynthesizer: KeyEventSynthesizing {
        var onPostCopy: () -> Void
        var onPostPaste: () -> Void
        var postCopyCalls = 0
        var postPasteCalls = 0

        init(onPostCopy: @escaping () -> Void = {}, onPostPaste: @escaping () -> Void = {}) {
            self.onPostCopy = onPostCopy
            self.onPostPaste = onPostPaste
        }
        func postCopy() throws { postCopyCalls += 1; onPostCopy() }
        func postPaste() throws { postPasteCalls += 1; onPostPaste() }
        func postSelectAll() throws {}
        func postDelete() throws {}
        func typeText(_ s: String) throws {}
        func postBeginningOfLine() throws {}
        func postSelectToEndOfLine() throws {}
    }

    final class FakeProvider: TranslationProvider, @unchecked Sendable {
        var result: Result<String, TranslationError> = .success("翻譯結果")
        var calls = 0
        var lastRequest: TranslationRequest?

        func translate(_ request: TranslationRequest) async throws -> TranslationResult {
            calls += 1
            lastRequest = request
            switch result {
            case .success(let s): return TranslationResult(translatedText: s)
            case .failure(let e): throw e
            }
        }
    }

    @MainActor
    final class FakeAccessibility: AccessibilityChecking {
        var isTrusted: Bool = true
        func refresh() {}
        func promptAndOpenSettings() {}
    }

    // MARK: - Test harness

    private var pasteboard: NSPasteboard!
    private var notifications: [(String, String)] = []
    private var historyFileURL: URL!
    private var history: HistoryStore!

    override func setUp() {
        super.setUp()
        pasteboard = NSPasteboard(name: NSPasteboard.Name(rawValue: "parleur-orch-\(UUID().uuidString)"))
        notifications = []
        historyFileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("hover-history-\(UUID().uuidString).json")
        history = HistoryStore(fileURL: historyFileURL)
    }

    override func tearDown() {
        pasteboard.releaseGlobally()
        pasteboard = nil
        try? FileManager.default.removeItem(at: historyFileURL)
        historyFileURL = nil
        history = nil
        super.tearDown()
    }

    private func makeOrchestrator(
        sourceText: String? = "hello",
        providerResult: Result<String, TranslationError> = .success("嗨"),
        accessibilityTrusted: Bool = true,
        secureInputActive: Bool = false
    ) -> (TranslateOrchestrator, ClipboardCaptureService, FakeSynthesizer, FakeProvider, FakeAccessibility) {
        let pb = pasteboard!
        // Pre-seed pasteboard with some baseline content so snapshot() has something.
        pb.clearContents()
        pb.setString("ORIGINAL_CLIPBOARD", forType: .string)

        let copySynth = FakeSynthesizer(onPostCopy: {
            if let src = sourceText {
                pb.clearContents()
                pb.setString(src, forType: .string)
            }
            // if sourceText is nil → do not bump changeCount → capture throws noSelection
        })
        let capture = ClipboardCaptureService(
            pasteboard: pb,
            synthesizer: copySynth,
            secureInputProbe: { secureInputActive }
        )
        let pasteSynth = FakeSynthesizer()
        let provider = FakeProvider()
        provider.result = providerResult
        let ax = FakeAccessibility()
        ax.isTrusted = accessibilityTrusted

        let orch = TranslateOrchestrator(
            capture: capture,
            synthesizer: pasteSynth,
            provider: provider,
            accessibility: ax,
            settings: AppSettings.shared,
            history: history,
            notify: { [weak self] title, body in
                self?.notifications.append((title, body))
            }
        )
        return (orch, capture, pasteSynth, provider, ax)
    }

    // MARK: - Tests

    func testSuccessPathWritesTranslationAndPastes() async {
        let (orch, _, pasteSynth, provider, _) = makeOrchestrator(
            sourceText: "hi",
            providerResult: .success("嗨")
        )

        await orch.run()

        XCTAssertEqual(provider.calls, 1)
        XCTAssertEqual(provider.lastRequest?.text, "hi")
        XCTAssertEqual(pasteSynth.postPasteCalls, 1)
        XCTAssertEqual(orch.lastTranslation, "嗨")
        // After restore, pasteboard string should be the originally captured text
        // ("hi" was the pasteboard contents when snapshot was taken? No — snapshot was
        // taken BEFORE postCopy wrote "hi", so snapshot holds "ORIGINAL_CLIPBOARD").
        XCTAssertEqual(pasteboard.string(forType: .string), "ORIGINAL_CLIPBOARD")
        XCTAssertTrue(notifications.isEmpty, "Success path should not notify")
    }

    func testBusyHotkeyIsSilentlyIgnored() async {
        // WHY: Rewritten from the original 150 ms-sleep version. The old test
        // relied on timing, which could let run1 finish before run2 was fired,
        // making the single-flight guard a no-op.  Here we gate the provider
        // on an explicit continuation that we control — run1 is PROVABLY
        // in-flight when run2 is dispatched.
        final class GatedProvider: TranslationProvider, @unchecked Sendable {
            var calls = 0
            let entered: XCTestExpectation
            private var continuation: CheckedContinuation<Void, Never>?

            init(entered: XCTestExpectation) { self.entered = entered }

            func translate(_ request: TranslationRequest) async throws -> TranslationResult {
                calls += 1
                entered.fulfill()
                await withCheckedContinuation { c in self.continuation = c }
                return TranslationResult(translatedText: "done")
            }

            func release() { continuation?.resume(); continuation = nil }
        }

        let pb = pasteboard!
        pb.clearContents()
        pb.setString("ORIGINAL", forType: .string)
        let copySynth = FakeSynthesizer(onPostCopy: {
            pb.clearContents()
            pb.setString("hi", forType: .string)
        })
        let capture = ClipboardCaptureService(
            pasteboard: pb,
            synthesizer: copySynth,
            secureInputProbe: { false }
        )
        let ax = FakeAccessibility()
        let entered = expectation(description: "provider entered")
        let gated = GatedProvider(entered: entered)
        let orch = TranslateOrchestrator(
            capture: capture,
            synthesizer: FakeSynthesizer(),
            provider: gated,
            accessibility: ax,
            settings: AppSettings.shared,
            history: history,
            notify: { [weak self] t, b in self?.notifications.append((t, b)) }
        )

        async let first: Void = orch.run()
        // Wait until run1 has entered the provider (currentTask is set and suspended).
        await fulfillment(of: [entered], timeout: 2.0)

        // Measure that the second run() returns nearly instantly (no work done).
        let start = Date()
        await orch.run()
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertLessThan(elapsed, 0.05,
                          "Second run() must return immediately when the first is in-flight, elapsed=\(elapsed)")
        XCTAssertEqual(gated.calls, 1,
                       "Second concurrent run() must not call the provider")

        // Release run1 so it can finish; otherwise the test would hang.
        gated.release()
        await first

        XCTAssertEqual(gated.calls, 1)
        XCTAssertTrue(notifications.isEmpty)
    }

    func testCancelMidFlightRestoresPasteboardAndSuppressesPaste() async {
        // WHY: Exercises the CancellationError branch of performRun. The real
        // cancel trigger is a global NSEvent monitor (Esc keyDown), which
        // cannot run under XCTest — so we drive it through the internal
        // `cancelForTesting()` hook that simply forwards to currentTask.cancel().
        final class GatedProvider: TranslationProvider, @unchecked Sendable {
            var calls = 0
            let entered: XCTestExpectation
            private var continuation: CheckedContinuation<Void, Error>?

            init(entered: XCTestExpectation) { self.entered = entered }

            func translate(_ request: TranslationRequest) async throws -> TranslationResult {
                calls += 1
                entered.fulfill()
                // Suspend forever until cancelled — withCheckedThrowingContinuation
                // lets cancellation propagate as CancellationError.
                try await withTaskCancellationHandler {
                    try await withCheckedThrowingContinuation { c in
                        self.continuation = c
                    }
                } onCancel: { [self] in
                    // Resume with CancellationError on task cancel.
                    continuation?.resume(throwing: CancellationError())
                }
                return TranslationResult(translatedText: "unreachable")
            }
        }

        let pb = pasteboard!
        pb.clearContents()
        pb.setString("ORIGINAL_CLIPBOARD", forType: .string)
        let copySynth = FakeSynthesizer(onPostCopy: {
            pb.clearContents()
            pb.setString("hi", forType: .string)
        })
        let capture = ClipboardCaptureService(
            pasteboard: pb,
            synthesizer: copySynth,
            secureInputProbe: { false }
        )
        let pasteSynth = FakeSynthesizer()
        let entered = expectation(description: "provider entered (pre-cancel)")
        let gated = GatedProvider(entered: entered)
        let ax = FakeAccessibility()
        let orch = TranslateOrchestrator(
            capture: capture,
            synthesizer: pasteSynth,
            provider: gated,
            accessibility: ax,
            settings: AppSettings.shared,
            history: history,
            notify: { [weak self] t, b in self?.notifications.append((t, b)) }
        )

        async let run: Void = orch.run()
        await fulfillment(of: [entered], timeout: 2.0)

        // Hitting "Esc" from the test's perspective.
        orch.cancelForTesting()
        await run

        XCTAssertEqual(gated.calls, 1)
        XCTAssertEqual(pasteSynth.postPasteCalls, 0, "Paste must be suppressed on cancel")
        XCTAssertNil(orch.lastTranslation, "lastTranslation must remain nil on cancel")
        XCTAssertFalse(orch.isRunning, "isRunning must reset to false after cancel")
        XCTAssertTrue(notifications.isEmpty, "Cancel path must emit no notification")
        XCTAssertEqual(pb.string(forType: .string), "ORIGINAL_CLIPBOARD",
                       "Pasteboard must be restored on cancel")
    }

    func testNoAccessibilityShortCircuitsBeforeSnapshot() async {
        let (orch, _, pasteSynth, provider, _) = makeOrchestrator(
            sourceText: "hi",
            accessibilityTrusted: false
        )

        await orch.run()

        XCTAssertEqual(provider.calls, 0)
        XCTAssertEqual(pasteSynth.postPasteCalls, 0)
        XCTAssertEqual(notifications.count, 1)
        XCTAssertEqual(notifications.first?.0, "Something went wrong")
        XCTAssertTrue(notifications.first?.1.contains("Accessibility permission required") ?? false)
    }

    func testSecureInputShortCircuitsViaCaptureError() async {
        let (orch, _, pasteSynth, provider, _) = makeOrchestrator(
            sourceText: "hi",
            secureInputActive: true
        )

        await orch.run()

        XCTAssertEqual(provider.calls, 0)
        XCTAssertEqual(pasteSynth.postPasteCalls, 0)
        XCTAssertEqual(notifications.count, 1)
        XCTAssertEqual(notifications.first?.0, "Something went wrong")
        XCTAssertEqual(notifications.first?.1, "Secure input is active — can't translate here")
        // Pasteboard should still hold the original snapshot (restore called).
        XCTAssertEqual(pasteboard.string(forType: .string), "ORIGINAL_CLIPBOARD")
    }

    func testNoSelectionRestoresAndNotifies() async {
        // sourceText: nil means postCopy does not bump changeCount.
        let (orch, _, pasteSynth, provider, _) = makeOrchestrator(sourceText: nil)

        await orch.run()

        XCTAssertEqual(provider.calls, 0)
        XCTAssertEqual(pasteSynth.postPasteCalls, 0)
        XCTAssertEqual(notifications.count, 1)
        XCTAssertEqual(notifications.first?.0, "Parleur")
        XCTAssertEqual(notifications.first?.1, "Select text first, then press the shortcut")
        XCTAssertEqual(pasteboard.string(forType: .string), "ORIGINAL_CLIPBOARD")
    }

    func testEmptySelectionErrorsAsEmptyString() async {
        let (orch, _, pasteSynth, provider, _) = makeOrchestrator(sourceText: "   ")

        await orch.run()

        XCTAssertEqual(provider.calls, 0)
        XCTAssertEqual(pasteSynth.postPasteCalls, 0)
        XCTAssertEqual(notifications.count, 1)
        XCTAssertEqual(notifications.first?.1, "Selection was empty")
        XCTAssertEqual(pasteboard.string(forType: .string), "ORIGINAL_CLIPBOARD")
    }

    func testProviderErrorForwardsUserMessageAndRestores() async {
        let (orch, _, pasteSynth, provider, _) = makeOrchestrator(
            sourceText: "hello",
            providerResult: .failure(.rateLimited)
        )

        await orch.run()

        XCTAssertEqual(provider.calls, 1)
        XCTAssertEqual(pasteSynth.postPasteCalls, 0,
                       "Paste should not occur if translation fails")
        XCTAssertEqual(notifications.count, 1)
        XCTAssertEqual(notifications.first?.0, "Something went wrong")
        XCTAssertEqual(notifications.first?.1, "Rate limited — try again shortly")
        XCTAssertEqual(pasteboard.string(forType: .string), "ORIGINAL_CLIPBOARD")
    }
}
