import XCTest
@testable import Parleur

// WHY: Exercising the SwiftUI view directly is fragile (requires a hosting
// controller + environment objects). The busy/idle mapping is the only piece
// with real logic, so we extracted `MenuBarLabel.symbolName(isRunning:)` as a
// static helper and assert on it here.
final class MenuBarLabelTests: XCTestCase {
    func testSymbolNameIsBusyIconWhenRunning() {
        XCTAssertEqual(
            MenuBarLabel.symbolName(isRunning: true),
            "arrow.triangle.2.circlepath"
        )
    }

    func testSymbolNameIsIdleIconWhenNotRunning() {
        XCTAssertEqual(
            MenuBarLabel.symbolName(isRunning: false),
            "character.bubble"
        )
    }

    func testAccessibilityLabelReflectsRunningState() {
        // Pin English so the assertion is host-locale independent.
        let en = Locale(identifier: "en")
        XCTAssertEqual(MenuBarLabel.accessibilityLabel(isRunning: true,  locale: en), "Thinking")
        XCTAssertEqual(MenuBarLabel.accessibilityLabel(isRunning: false, locale: en), "Parleur")
    }

    func testAccessibilityLabelLocalizes() {
        // Spot-check the catalog wiring — if these break, either the
        // .xcstrings entry was renamed or the locale isn't being passed
        // through to `String(localized:locale:)`.
        XCTAssertEqual(
            MenuBarLabel.accessibilityLabel(isRunning: true, locale: Locale(identifier: "zh-Hant")),
            "思考中"
        )
        XCTAssertEqual(
            MenuBarLabel.accessibilityLabel(isRunning: true, locale: Locale(identifier: "ja")),
            "考え中"
        )
        XCTAssertEqual(
            MenuBarLabel.accessibilityLabel(isRunning: true, locale: Locale(identifier: "ko")),
            "생각 중"
        )
    }
}
