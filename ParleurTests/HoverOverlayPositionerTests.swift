import XCTest
import AppKit
@testable import Parleur

final class HoverOverlayPositionerTests: XCTestCase {

    /// Helper to build a fake NSScreen via a private subclass isn't practical —
    /// NSScreen.frame/visibleFrame are read-only and screens come from the
    /// system. Instead we test the pure logic by constructing a stand-in that
    /// we can pass through: NSScreen itself works fine when we use the real
    /// main screen's visibleFrame as the reference bounds. But to get a
    /// deterministic frame regardless of the dev machine, we reach for the
    /// real NSScreen and clip our assertions accordingly.

    private var mainScreen: NSScreen? { NSScreen.main ?? NSScreen.screens.first }

    func testPrefersBelowAnchorWhenRoom() throws {
        let screen = try XCTUnwrap(mainScreen)
        let visible = screen.visibleFrame

        // Anchor in the middle of the screen.
        let anchor = CGRect(
            x: visible.midX,
            y: visible.midY,
            width: 200,
            height: 40
        )
        let size = CGSize(width: 360, height: 80)

        let frame = HoverOverlayPositioner.frame(
            anchor: anchor,
            size: size,
            screens: [screen]
        )

        // Below the anchor in Cocoa coords means smaller Y.
        XCTAssertEqual(frame.origin.y, anchor.origin.y - HoverOverlayPositioner.gap - size.height, accuracy: 0.1)
        XCTAssertEqual(frame.size.width, size.width)
    }

    func testFlipsAboveWhenAnchorNearBottom() throws {
        let screen = try XCTUnwrap(mainScreen)
        let visible = screen.visibleFrame

        // Anchor flush with the bottom of the visible frame.
        let anchor = CGRect(
            x: visible.midX,
            y: visible.minY + 10,
            width: 200,
            height: 20
        )
        let size = CGSize(width: 360, height: 200)

        let frame = HoverOverlayPositioner.frame(
            anchor: anchor,
            size: size,
            screens: [screen]
        )

        // Should flip above: overlay bottom >= anchor top.
        XCTAssertGreaterThanOrEqual(frame.minY, anchor.maxY)
    }

    func testClipsToScreenRightEdge() throws {
        let screen = try XCTUnwrap(mainScreen)
        let visible = screen.visibleFrame

        // Anchor close to the right edge.
        let anchor = CGRect(
            x: visible.maxX - 20,
            y: visible.midY,
            width: 50,
            height: 20
        )
        let size = CGSize(width: 400, height: 80)

        let frame = HoverOverlayPositioner.frame(
            anchor: anchor,
            size: size,
            screens: [screen]
        )

        // Overlay right edge should not exceed visible.maxX.
        XCTAssertLessThanOrEqual(frame.maxX, visible.maxX + 0.1)
    }
}
