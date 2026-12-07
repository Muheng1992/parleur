import XCTest
@testable import Parleur

@MainActor
final class AccessibilityCheckerTests: XCTestCase {
    func testPublishedIsTrustedReflectsInjectedProbe() {
        var flag = false
        let checker = AccessibilityChecker(probe: { flag })
        XCTAssertFalse(checker.isTrusted)

        flag = true
        checker.refresh()
        XCTAssertTrue(checker.isTrusted)

        flag = false
        checker.refresh()
        XCTAssertFalse(checker.isTrusted)
    }
}
