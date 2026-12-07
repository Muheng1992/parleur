import XCTest
@testable import Parleur

// Pure-logic tests for OnboardingReadiness.
final class SetupTabReadinessTests: XCTestCase {

    func testAccessibilityStep() {
        XCTAssertTrue(
            OnboardingReadiness.stepReady(.accessibility,
                                          accessibilityTrusted: true,
                                          hotkeyBound: false)
        )
        XCTAssertFalse(
            OnboardingReadiness.stepReady(.accessibility,
                                          accessibilityTrusted: false,
                                          hotkeyBound: true)
        )
    }

    func testHotkeyStep() {
        XCTAssertTrue(
            OnboardingReadiness.stepReady(.hotkey,
                                          accessibilityTrusted: false,
                                          hotkeyBound: true)
        )
        XCTAssertFalse(
            OnboardingReadiness.stepReady(.hotkey,
                                          accessibilityTrusted: true,
                                          hotkeyBound: false)
        )
    }

    func testAllReady() {
        XCTAssertTrue(
            OnboardingReadiness.allReady(accessibilityTrusted: true, hotkeyBound: true)
        )
        XCTAssertFalse(
            OnboardingReadiness.allReady(accessibilityTrusted: false, hotkeyBound: true)
        )
        XCTAssertFalse(
            OnboardingReadiness.allReady(accessibilityTrusted: true, hotkeyBound: false)
        )
    }
}
