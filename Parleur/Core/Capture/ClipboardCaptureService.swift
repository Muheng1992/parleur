import Foundation
import AppKit
import Carbon

@MainActor
final class ClipboardCaptureService: TextCaptureService {
    private let pasteboard: NSPasteboard
    private let synthesizer: KeyEventSynthesizing
    private let secureInputProbe: () -> Bool

    init(
        pasteboard: NSPasteboard = .general,
        synthesizer: KeyEventSynthesizing = KeyEventSynthesizer(),
        secureInputProbe: @escaping () -> Bool = { IsSecureEventInputEnabled() }
    ) {
        self.pasteboard = pasteboard
        self.synthesizer = synthesizer
        self.secureInputProbe = secureInputProbe
    }

    /// Read whatever text the frontmost app currently has selected, without
    /// any ⌘A fallback. Returns nil if the selection is empty (or the app
    /// doesn't respond to ⌘C within ~75ms), instead of throwing. Used by
    /// the hover-read pipeline to decide between "translate the user's
    /// selection" vs "fall through to hover-on-paragraph" — the latter
    /// must not be blocked or delayed by heroics.
    ///
    /// Still takes a pasteboard snapshot before ⌘C and restores it after,
    /// so the user's clipboard contents survive the probe even in the
    /// success case.
    func captureExistingSelection() async throws -> String? {
        if secureInputProbe() {
            throw ClipboardCaptureError.secureInputActive
        }
        let snap = snapshot()
        let captured = try await tryCopyAndRead(pollIterations: 15)
        restore(snap)
        guard let text = captured, !text.isEmpty else { return nil }
        return text
    }

    func capture() async throws -> CaptureResult {
        if secureInputProbe() {
            throw ClipboardCaptureError.secureInputActive
        }

        // WHY: Try a plain ⌘C first to respect any existing selection. If
        // nothing was selected (changeCount did not bump), fall back to
        // ⌘A + ⌘C so the user can hit the hotkey without pre-selecting to
        // translate the entire focused field. noSelection only fires if both
        // attempts fail — i.e. the focused view can't respond to ⌘A either.
        if let captured = try await tryCopyAndRead() {
            return CaptureResult(text: captured, usedSelectAllFallback: false)
        }

        try synthesizer.postSelectAll()
        // WHY: let the app process ⌘A before issuing ⌘C.
        try await Task.sleep(nanoseconds: 30_000_000)
        try Task.checkCancellation()

        if let captured = try await tryCopyAndRead() {
            return CaptureResult(text: captured, usedSelectAllFallback: true)
        }

        throw ClipboardCaptureError.noSelection
    }

    private func tryCopyAndRead(pollIterations: Int = 30) async throws -> String? {
        let startCount = pasteboard.changeCount
        try synthesizer.postCopy()

        // WHY: Poll up to `pollIterations` × 5 ms for the frontmost app to
        // write the selection to the pasteboard. Write mode uses the full
        // 150 ms because missing a selection there means the user's hotkey
        // does nothing; read mode (hover selection) uses 75 ms because
        // missing just falls through to the hover path.
        for _ in 0..<pollIterations {
            try await Task.sleep(nanoseconds: 5_000_000)
            try Task.checkCancellation()
            if pasteboard.changeCount != startCount {
                return pasteboard.string(forType: .string) ?? ""
            }
        }
        return nil
    }

    func snapshot() -> [NSPasteboardItem] {
        let items = pasteboard.pasteboardItems ?? []
        return items.map { item -> NSPasteboardItem in
            let copy = NSPasteboardItem()
            for type in item.types {
                // WHY: data(forType:) can return nil for types that refuse to render
                // (e.g. promises that have not been fulfilled). Skip silently.
                if let data = item.data(forType: type) {
                    copy.setData(data, forType: type)
                }
            }
            return copy
        }
    }

    func restore(_ snapshot: [NSPasteboardItem]) {
        // WHY: writeObjects is atomic re: changeCount — a single bump regardless
        // of how many items we restore.
        pasteboard.clearContents()
        pasteboard.writeObjects(snapshot)
    }

    func writeString(_ s: String) {
        pasteboard.clearContents()
        pasteboard.setString(s, forType: .string)
    }
}
