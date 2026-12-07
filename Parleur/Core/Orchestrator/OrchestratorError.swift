import Foundation

enum OrchestratorError: Error {
    case noAccessibility
    case secureInputActive
    case noSelection
    case emptyString
    case translationFailed(TranslationError)
    case cancelled
    case unknown(Error)

    var userMessage: String {
        switch self {
        case .noAccessibility:
            return "Accessibility permission required. Enable in System Settings → Privacy & Security → Accessibility."
        case .secureInputActive:
            return "Secure input is active — can't translate here"
        case .noSelection:
            return "Select text first, then press the shortcut"
        case .emptyString:
            return "Selection was empty"
        case .translationFailed(let e):
            return e.userMessage
        case .cancelled:
            return ""
        case .unknown:
            return "Unexpected error"
        }
    }
}
