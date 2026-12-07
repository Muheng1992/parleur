import Foundation
import os

/// Centralised logger for the hover pipeline. All entries share the
/// `com.muheng.parleur` subsystem so they're filterable with:
///
///     log stream --predicate 'subsystem == "com.muheng.parleur"'
enum HoverLog {
    static let session = Logger(subsystem: "com.muheng.parleur", category: "session")
    static let resolver = Logger(subsystem: "com.muheng.parleur", category: "resolver")
    static let ax = Logger(subsystem: "com.muheng.parleur", category: "ax")
    static let ocr = Logger(subsystem: "com.muheng.parleur", category: "ocr")
    static let translate = Logger(subsystem: "com.muheng.parleur", category: "translate")
    /// Write-mode AX context probe: what the orchestrator pulled from the
    /// focused field / window before calling the provider. Watch this to see
    /// whether the LLM actually got context for a given translate.
    static let context = Logger(subsystem: "com.muheng.parleur", category: "context")
}
