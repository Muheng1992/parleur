import XCTest
@testable import Parleur

// Golden strings for user-facing error messages. Update deliberately — these
// are what users see in toasts and the hover overlay.
final class TranslationErrorTests: XCTestCase {
    func testNoApiKeyMessage() {
        XCTAssertEqual(
            TranslationError.noApiKey.userMessage,
            "Add your API key in Parleur → API"
        )
    }

    func testInvalidApiKeyMessage() {
        XCTAssertEqual(
            TranslationError.invalidApiKey.userMessage,
            "API key was rejected"
        )
    }

    func testRateLimitedMessage() {
        XCTAssertEqual(
            TranslationError.rateLimited.userMessage,
            "Rate limited — try again shortly"
        )
    }

    func testNetworkMessage() {
        XCTAssertEqual(
            TranslationError.network.userMessage,
            "Network error — check connection"
        )
    }

    func testApiErrorMessageInterpolatesStatus() {
        XCTAssertEqual(
            TranslationError.apiError(status: 500).userMessage,
            "Translation failed (HTTP 500)"
        )
        XCTAssertEqual(
            TranslationError.apiError(status: 503).userMessage,
            "Translation failed (HTTP 503)"
        )
    }

    func testEmptyResponseMessage() {
        XCTAssertEqual(
            TranslationError.emptyResponse.userMessage,
            "Translation failed (empty response)"
        )
    }

    // WHY: guards against an accidental ASCII `-` slipping in when editing the string.
    // Contract §5 uses em dash (U+2014) for rate_limited and network messages.
    func testEmDashesArePreservedNotAsciiHyphen() {
        XCTAssertTrue(TranslationError.rateLimited.userMessage.contains("\u{2014}"))
        XCTAssertTrue(TranslationError.network.userMessage.contains("\u{2014}"))
    }
}
