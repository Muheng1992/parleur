import XCTest
@testable import Parleur

final class MainTabTests: XCTestCase {
    func testAllCasesHaveUniqueIdTitleSymbol() {
        let cases = MainTab.allCases
        // 8 = setup + history + dashboard + general + presets + shortcut +
        // api + vocabulary. Update if you add a tab.
        XCTAssertEqual(cases.count, 8)

        for tab in cases {
            XCTAssertFalse(tab.title.isEmpty, "title empty for \(tab)")
            XCTAssertFalse(tab.sfSymbol.isEmpty, "sfSymbol empty for \(tab)")
            XCTAssertFalse(tab.id.isEmpty, "id empty for \(tab)")
        }

        let ids = Set(cases.map { $0.id })
        XCTAssertEqual(ids.count, cases.count, "ids must be unique across all tabs")
    }

    // WHY: @AppStorage("lastMainTab") persists the rawValue. Renaming cases
    // silently invalidates every user's saved selection. This test pins the
    // strings so such a rename becomes a compile-or-test failure.
    func testRawValueStableForAppStorage() {
        XCTAssertEqual(MainTab.setup.rawValue, "setup")
        XCTAssertEqual(MainTab.history.rawValue, "history")
        XCTAssertEqual(MainTab.dashboard.rawValue, "dashboard")
        XCTAssertEqual(MainTab.general.rawValue, "general")
        XCTAssertEqual(MainTab.presets.rawValue, "presets")
        XCTAssertEqual(MainTab.shortcut.rawValue, "shortcut")
        XCTAssertEqual(MainTab.vocabulary.rawValue, "vocabulary")
        XCTAssertEqual(MainTab.api.rawValue, "api")
    }
}
