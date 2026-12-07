import Foundation
import CoreGraphics

// WHY: Redeclare Carbon virtual key constants as private lets so we do not need to
// import Carbon.HIToolbox in a pure keycode synthesis module.
private let kVK_ANSI_A: CGKeyCode = 0x00
private let kVK_ANSI_C: CGKeyCode = 0x08
private let kVK_ANSI_V: CGKeyCode = 0x09
private let kVK_Delete: CGKeyCode = 0x33  // Backspace — deletes the current selection.
private let kVK_LeftArrow: CGKeyCode = 0x7B
private let kVK_RightArrow: CGKeyCode = 0x7C

protocol KeyEventSynthesizing {
    func postCopy() throws
    func postPaste() throws
    func postSelectAll() throws
    func postDelete() throws
    /// Cursor navigation / selection that creates a real DOM / text-range
    /// selection (as opposed to ⌘A, which in Notion triggers block-level
    /// selection mode — where typing does NOT replace the content).
    func postBeginningOfLine() throws     // ⌘←
    func postSelectToEndOfLine() throws   // ⇧⌘→
    /// Synthesize the given string as raw typed input via CGEvent's
    /// `keyboardSetUnicodeString`. Unlike ⌘V, this flows through the OS text
    /// input path — any focused text field's native "typing replaces selection"
    /// behavior handles the replace for us. Used in Notion and other
    /// contenteditable-based apps where ⌘V does not replace the selection
    /// reliably.
    func typeText(_ s: String) throws
}

enum KeyEventSynthesizerError: Error {
    case eventSourceUnavailable
    case eventCreationFailed
}

struct KeyEventSynthesizer: KeyEventSynthesizing {
    func postCopy() throws {
        let (down, up) = try buildEvents(keyCode: kVK_ANSI_C)
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    func postPaste() throws {
        let (down, up) = try buildEvents(keyCode: kVK_ANSI_V)
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    func postSelectAll() throws {
        let (down, up) = try buildEvents(keyCode: kVK_ANSI_A)
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    func postDelete() throws {
        // WHY: no .maskCommand — plain Backspace removes the current selection.
        let (down, up) = try buildEventsNoModifiers(keyCode: kVK_Delete)
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    func postBeginningOfLine() throws {
        let (down, up) = try buildEvents(keyCode: kVK_LeftArrow)
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    func postSelectToEndOfLine() throws {
        let (down, up) = try buildEventsWithFlags(
            keyCode: kVK_RightArrow,
            flags: [.maskCommand, .maskShift]
        )
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    internal func buildEventsWithFlags(keyCode: CGKeyCode, flags: CGEventFlags) throws -> (CGEvent, CGEvent) {
        guard let source = CGEventSource(stateID: .combinedSessionState) else {
            throw KeyEventSynthesizerError.eventSourceUnavailable
        }
        guard
            let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
            let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        else {
            throw KeyEventSynthesizerError.eventCreationFailed
        }
        down.flags = flags
        up.flags = flags
        return (down, up)
    }

    func typeText(_ s: String) throws {
        guard let source = CGEventSource(stateID: .combinedSessionState) else {
            throw KeyEventSynthesizerError.eventSourceUnavailable
        }
        let utf16 = Array(s.utf16)
        guard !utf16.isEmpty else { return }

        // WHY: CGEvent's Unicode payload tops out around 20 UTF-16 units per
        // event on current macOS — exceeding this can silently truncate.
        // Chunk conservatively and post each chunk as a single keyDown/keyUp
        // pair that carries the unicode string.
        let chunkSize = 20
        for start in stride(from: 0, to: utf16.count, by: chunkSize) {
            let end = Swift.min(start + chunkSize, utf16.count)
            let chunk = Array(utf16[start..<end])

            guard
                let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true),
                let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false)
            else {
                throw KeyEventSynthesizerError.eventCreationFailed
            }

            chunk.withUnsafeBufferPointer { buf in
                down.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: buf.baseAddress)
                up.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: buf.baseAddress)
            }
            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)
        }
    }

    internal func buildEventsNoModifiers(keyCode: CGKeyCode) throws -> (CGEvent, CGEvent) {
        guard let source = CGEventSource(stateID: .combinedSessionState) else {
            throw KeyEventSynthesizerError.eventSourceUnavailable
        }
        guard
            let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
            let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        else {
            throw KeyEventSynthesizerError.eventCreationFailed
        }
        return (down, up)
    }

    // WHY: exposed as internal (not private) so tests can verify the event
    // flags/keycodes without actually posting to the HID event tap.
    // AI-INVARIANT: Both returned events MUST carry .maskCommand — Chromium/Electron
    // targets silently drop modifier-less ⌘C/⌘V synthesis.
    internal func buildEvents(keyCode: CGKeyCode) throws -> (CGEvent, CGEvent) {
        guard let source = CGEventSource(stateID: .combinedSessionState) else {
            throw KeyEventSynthesizerError.eventSourceUnavailable
        }
        guard
            let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
            let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        else {
            throw KeyEventSynthesizerError.eventCreationFailed
        }
        down.flags = .maskCommand
        up.flags = .maskCommand
        return (down, up)
    }

    internal func buildCopyEvents() throws -> (CGEvent, CGEvent) {
        try buildEvents(keyCode: kVK_ANSI_C)
    }

    internal func buildPasteEvents() throws -> (CGEvent, CGEvent) {
        try buildEvents(keyCode: kVK_ANSI_V)
    }

    // WHY: expose the hardcoded keycodes for test assertions. Keeps a single
    // source of truth while proving 0x08/0x09 are the bound constants.
    internal static var copyKeyCode: CGKeyCode { kVK_ANSI_C }
    internal static var pasteKeyCode: CGKeyCode { kVK_ANSI_V }
}
