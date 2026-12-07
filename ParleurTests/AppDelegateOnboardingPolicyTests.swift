import XCTest
@testable import Parleur

// AppDelegate owns an NSWindow + touches UserDefaults — not unit-testable
// directly. The first-launch policy is extracted to a pure static
// `shouldShowOnboarding(...)` so we can exercise the truth table without
// UI or system state.
final class AppDelegateOnboardingPolicyTests: XCTestCase {

    func testFirstRunAlwaysShowsEvenWhenPrerequisitesSet() {
        XCTAssertTrue(
            AppDelegate.shouldShowOnboarding(
                hasSeenOnboarding: false,
                accessibilityTrusted: true
            )
        )
    }

    func testRepromptsWhenAccessibilityRevoked() {
        XCTAssertTrue(
            AppDelegate.shouldShowOnboarding(
                hasSeenOnboarding: true,
                accessibilityTrusted: false
            )
        )
    }

    func testStaysHiddenWhenEverythingIsSet() {
        XCTAssertFalse(
            AppDelegate.shouldShowOnboarding(
                hasSeenOnboarding: true,
                accessibilityTrusted: true
            )
        )
    }
}
