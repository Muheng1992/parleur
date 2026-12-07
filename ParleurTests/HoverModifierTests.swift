import XCTest
import AppKit
@testable import Parleur

final class HoverModifierTests: XCTestCase {

    func testDefaultFallsBackToControlOption() {
        // WHY controlOption is the default: a lone Option press happens too
        // often during ordinary editing; requiring a two-key combo prevents
        // accidental triggers. Matches SettingsKeys.defaultHoverModifier.
        XCTAssertEqual(HoverModifier(rawOrDefault: "garbage"), .controlOption)
        XCTAssertEqual(HoverModifier(rawOrDefault: "option"), .option)
        XCTAssertEqual(HoverModifier(rawOrDefault: "shift"), .shift)
    }

    func testDisabledHasNilMask() {
        XCTAssertNil(HoverModifier.disabled.flagMask)
    }

    func testOptionMapsToOptionFlag() {
        XCTAssertEqual(HoverModifier.option.flagMask, .option)
        XCTAssertEqual(HoverModifier.command.flagMask, .command)
        XCTAssertEqual(HoverModifier.control.flagMask, .control)
        XCTAssertEqual(HoverModifier.shift.flagMask, .shift)
    }
}
