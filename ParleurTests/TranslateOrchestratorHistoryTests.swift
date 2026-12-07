import XCTest
import AppKit
@testable import Parleur

@MainActor
final class TranslateOrchestratorHistoryTests: XCTestCase {
    // MARK: - Fakes (mirror shapes from TranslateOrchestratorTests)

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
        var result: Result<String, TranslationError> = .success("嗨")
        func translate(_ request: TranslationRequest) async throws -> TranslationResult {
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

    // MARK: - Harness

    private var pasteboard: NSPasteboard!
    private var historyFileURL: URL!
    private var history: HistoryStore!

    override func setUp() {
        super.setUp()
        pasteboard = NSPasteboard(name: NSPasteboard.Name(
            rawValue: "parleur-orch-history-\(UUID().uuidString)"
        ))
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
    ) -> (TranslateOrchestrator, FakeProvider) {
        let pb = pasteboard!
        pb.clearContents()
        pb.setString("ORIGINAL_CLIPBOARD", forType: .string)

        let copySynth = FakeSynthesizer(onPostCopy: {
            if let src = sourceText {
                pb.clearContents()
                pb.setString(src, forType: .string)
            }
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
            notify: { _, _ in }
        )
        return (orch, provider)
    }

    // MARK: - Recording tests

    func testSuccessRecordsTranslationWithNilErrorMessage() async {
        let (orch, _) = makeOrchestrator(sourceText: "  hello  ", providerResult: .success("嗨"))
        await orch.run()
        XCTAssertEqual(history.records.count, 1)
        let rec = history.records[0]
        XCTAssertEqual(rec.sourceText, "hello", "source should be trimmed input")
        XCTAssertEqual(rec.targetText, "嗨")
        XCTAssertNil(rec.errorMessage)
        XCTAssertEqual(rec.provider, EngineSelection.current.rawValue)
        XCTAssertEqual(rec.targetTag, AppSettings.shared.targetTag)
        XCTAssertGreaterThanOrEqual(rec.durationMs, 0)
    }

    func testProviderErrorRecordsFailureWithMessage() async {
        let (orch, _) = makeOrchestrator(
            sourceText: "hello",
            providerResult: .failure(.rateLimited)
        )
        await orch.run()
        XCTAssertEqual(history.records.count, 1)
        let rec = history.records[0]
        XCTAssertEqual(rec.sourceText, "hello")
        XCTAssertEqual(rec.targetText, "")
        XCTAssertEqual(rec.errorMessage, TranslationError.rateLimited.userMessage)
        XCTAssertEqual(rec.provider, EngineSelection.current.rawValue)
    }

    func testNoSelectionDoesNotRecord() async {
        let (orch, _) = makeOrchestrator(sourceText: nil)
        await orch.run()
        XCTAssertEqual(history.records.count, 0)
    }

    func testSecureInputDoesNotRecord() async {
        let (orch, _) = makeOrchestrator(sourceText: "hello", secureInputActive: true)
        await orch.run()
        XCTAssertEqual(history.records.count, 0)
    }

    func testEmptyStringDoesNotRecord() async {
        let (orch, _) = makeOrchestrator(sourceText: "   ")
        await orch.run()
        XCTAssertEqual(history.records.count, 0)
    }

    func testNoAccessibilityDoesNotRecord() async {
        let (orch, _) = makeOrchestrator(sourceText: "hello", accessibilityTrusted: false)
        await orch.run()
        XCTAssertEqual(history.records.count, 0)
    }

    func testCancelledDoesNotRecord() async {
        final class GatedProvider: TranslationProvider, @unchecked Sendable {
            let entered: XCTestExpectation
            private var continuation: CheckedContinuation<Void, Error>?
            init(entered: XCTestExpectation) { self.entered = entered }
            func translate(_ request: TranslationRequest) async throws -> TranslationResult {
                entered.fulfill()
                try await withTaskCancellationHandler {
                    try await withCheckedThrowingContinuation { c in self.continuation = c }
                } onCancel: { [self] in
                    continuation?.resume(throwing: CancellationError())
                }
                return TranslationResult(translatedText: "unreachable")
            }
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
        let entered = expectation(description: "provider entered")
        let gated = GatedProvider(entered: entered)
        let ax = FakeAccessibility()
        let orch = TranslateOrchestrator(
            capture: capture,
            synthesizer: FakeSynthesizer(),
            provider: gated,
            accessibility: ax,
            settings: AppSettings.shared,
            history: history,
            notify: { _, _ in }
        )

        async let run: Void = orch.run()
        await fulfillment(of: [entered], timeout: 2.0)
        orch.cancelForTesting()
        await run

        XCTAssertEqual(history.records.count, 0)
    }
}
