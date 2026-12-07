import XCTest
@testable import Parleur

final class ParagraphClustererTests: XCTestCase {

    private func line(_ text: String, x: CGFloat, y: CGFloat, w: CGFloat = 200, h: CGFloat = 20) -> ParagraphClusterer.Line {
        ParagraphClusterer.Line(text: text, bounds: CGRect(x: x, y: y, width: w, height: h))
    }

    func testReturnsNilOnEmpty() {
        XCTAssertNil(ParagraphClusterer.cluster(lines: [], cursorPoint: .zero))
    }

    func testSingleLineCluster() throws {
        let lines = [line("Hello world", x: 100, y: 500)]
        let result = try XCTUnwrap(ParagraphClusterer.cluster(lines: lines, cursorPoint: CGPoint(x: 150, y: 510)))
        XCTAssertEqual(result.combinedText, "Hello world")
        XCTAssertEqual(result.combinedBounds, lines[0].bounds)
    }

    func testAdjacentLinesInSameColumnCluster() throws {
        // Three lines stacked vertically in Cocoa coords (higher Y = higher on screen).
        let l1 = line("First line of paragraph.", x: 100, y: 500)
        let l2 = line("Second line continues it.", x: 100, y: 475)
        let l3 = line("Third line ends it.", x: 100, y: 450)

        let result = try XCTUnwrap(ParagraphClusterer.cluster(
            lines: [l3, l1, l2],  // scrambled input order
            cursorPoint: CGPoint(x: 150, y: 480)
        ))

        // Top-to-bottom in reading order.
        XCTAssertEqual(result.combinedText, "First line of paragraph. Second line continues it. Third line ends it.")
        // Combined bounds covers all three lines.
        XCTAssertEqual(result.combinedBounds.minY, 450, accuracy: 0.1)
        XCTAssertEqual(result.combinedBounds.maxY, 520, accuracy: 0.1)
    }

    func testDistantLinesDoNotCluster() throws {
        // Cursor hits the top paragraph; the bottom "paragraph" is far below
        // and must be excluded.
        let near = line("Near text cursor.", x: 100, y: 500)
        let far = line("Far away text.", x: 100, y: 200)

        let result = try XCTUnwrap(ParagraphClusterer.cluster(
            lines: [near, far],
            cursorPoint: CGPoint(x: 150, y: 510)
        ))
        XCTAssertEqual(result.combinedText, "Near text cursor.")
    }

    func testLinesInDifferentColumnsDoNotMerge() throws {
        // Two adjacent-Y lines but in side-by-side columns.
        let leftCol = line("Left column copy here.", x: 100, y: 500, w: 200)
        let rightCol = line("Right column totally different.", x: 400, y: 500, w: 200)

        // Cursor targets the left column.
        let result = try XCTUnwrap(ParagraphClusterer.cluster(
            lines: [leftCol, rightCol],
            cursorPoint: CGPoint(x: 150, y: 510)
        ))
        XCTAssertEqual(result.combinedText, "Left column copy here.")
    }
}
