import XCTest
import CoreGraphics
@testable import Parleur

// WHY: Structural guard — the design contract requires .maskCommand on BOTH
// keyDown and keyUp for every synthesized ⌘C / ⌘V. Chromium/Electron targets
// silently drop the shortcut when the flag is missing on either side. These
// tests inspect the built CGEvents before they hit the HID event tap, so we
// catch regressions without actually emitting keystrokes during CI.
final class KeyEventSynthesizerTests: XCTestCase {
    func testCopyKeyCodeIsExactlyHex08() {
        XCTAssertEqual(KeyEventSynthesizer.copyKeyCode, 0x08,
                       "⌘C must bind to Carbon kVK_ANSI_C (0x08) exactly")
    }

    func testPasteKeyCodeIsExactlyHex09() {
        XCTAssertEqual(KeyEventSynthesizer.pasteKeyCode, 0x09,
                       "⌘V must bind to Carbon kVK_ANSI_V (0x09) exactly")
    }

    func testBuildCopyEventsCarryCommandFlagOnBothEdges() throws {
        let synth = KeyEventSynthesizer()
        let (down, up) = try synth.buildCopyEvents()

        XCTAssertTrue(down.flags.contains(.maskCommand),
                      "Copy keyDown must carry .maskCommand")
        XCTAssertTrue(up.flags.contains(.maskCommand),
                      "Copy keyUp must carry .maskCommand — Electron apps drop the shortcut otherwise")
    }

    func testBuildPasteEventsCarryCommandFlagOnBothEdges() throws {
        let synth = KeyEventSynthesizer()
        let (down, up) = try synth.buildPasteEvents()

        XCTAssertTrue(down.flags.contains(.maskCommand),
                      "Paste keyDown must carry .maskCommand")
        XCTAssertTrue(up.flags.contains(.maskCommand),
                      "Paste keyUp must carry .maskCommand — Electron apps drop the shortcut otherwise")
    }

    func testBuildCopyEventsEncodeCorrectKeyCodeAndDirection() throws {
        let synth = KeyEventSynthesizer()
        let (down, up) = try synth.buildCopyEvents()

        XCTAssertEqual(down.getIntegerValueField(.keyboardEventKeycode),
                       Int64(KeyEventSynthesizer.copyKeyCode))
        XCTAssertEqual(up.getIntegerValueField(.keyboardEventKeycode),
                       Int64(KeyEventSynthesizer.copyKeyCode))
        XCTAssertEqual(down.type, .keyDown)
        XCTAssertEqual(up.type, .keyUp)
    }

    func testBuildPasteEventsEncodeCorrectKeyCodeAndDirection() throws {
        let synth = KeyEventSynthesizer()
        let (down, up) = try synth.buildPasteEvents()

        XCTAssertEqual(down.getIntegerValueField(.keyboardEventKeycode),
                       Int64(KeyEventSynthesizer.pasteKeyCode))
        XCTAssertEqual(up.getIntegerValueField(.keyboardEventKeycode),
                       Int64(KeyEventSynthesizer.pasteKeyCode))
        XCTAssertEqual(down.type, .keyDown)
        XCTAssertEqual(up.type, .keyUp)
    }
}
