import Foundation

/// Result of a capture attempt. `usedSelectAllFallback` tells the orchestrator
/// whether we auto-triggered ⌘A because the user had no pre-selection — the
/// orchestrator uses this flag to re-select before ⌘V in apps (like Notion's
/// contenteditable) that clear the selection after ⌘C, which would otherwise
/// cause the paste to insert instead of replace.
struct CaptureResult: Equatable {
    let text: String
    let usedSelectAllFallback: Bool
}

protocol TextCaptureService: AnyObject {
    @MainActor func capture() async throws -> CaptureResult
}

enum ClipboardCaptureError: Error, Equatable {
    case secureInputActive
    case noSelection
}
