import XCTest
@testable import Parleur

final class HoverBlockIdentityTests: XCTestCase {

    func testIdentityChangesWhenTextChanges() {
        let a = HoverBlock(
            text: "Hello",
            anchorRect: CGRect(x: 0, y: 0, width: 100, height: 20),
            source: .ax,
            screenIndex: 0
        )
        let b = HoverBlock(
            text: "Goodbye",
            anchorRect: CGRect(x: 0, y: 0, width: 100, height: 20),
            source: .ax,
            screenIndex: 0
        )
        XCTAssertNotEqual(a.identity, b.identity)
    }

    // WHY identity is anchor-independent: OCR cluster rects jitter slightly
    // between captures of the same visual paragraph. If identity included
    // anchor, every mouse wiggle would look like a new block and cancel the
    // in-flight translation. See HoverBlock.identity for full rationale.
    func testIdentityStableWhenAnchorMoves() {
        let a = HoverBlock(
            text: "Hello",
            anchorRect: CGRect(x: 0, y: 0, width: 100, height: 20),
            source: .ax,
            screenIndex: 0
        )
        let b = HoverBlock(
            text: "Hello",
            anchorRect: CGRect(x: 100, y: 0, width: 100, height: 20),
            source: .ax,
            screenIndex: 0
        )
        XCTAssertEqual(a.identity, b.identity)
    }

    func testIdentityStableForSameBlock() {
        let a = HoverBlock(
            text: "Hello",
            anchorRect: CGRect(x: 10, y: 20, width: 100, height: 20),
            source: .ax,
            screenIndex: 0
        )
        let b = HoverBlock(
            text: "Hello",
            anchorRect: CGRect(x: 10, y: 20, width: 100, height: 20),
            source: .ax,
            screenIndex: 0
        )
        XCTAssertEqual(a.identity, b.identity)
    }
}
