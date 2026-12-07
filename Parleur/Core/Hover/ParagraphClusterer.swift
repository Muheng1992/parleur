import Foundation
import CoreGraphics

/// Groups line-level Vision observations into a single paragraph cluster
/// containing the cursor point.
///
/// WHY: `VNRecognizeTextRequest` returns one observation per detected text
/// *line* with no paragraph semantics. Naïvely sorting by Y and concatenating
/// works for single-column layouts but shuffles content in multi-column or
/// captioned images. We cluster by 2D proximity instead: from the seed
/// observation (the one closest to the cursor), BFS to neighbours whose
/// vertical gap is within ~1.5× line height *and* whose horizontal extent
/// overlaps by ≥ 30%.
///
/// Input coordinates: each observation provides its bounding box in Cocoa
/// screen coords (already flipped by the caller). Returns `nil` if the input
/// is empty.
enum ParagraphClusterer {
    struct Line {
        let text: String
        /// Cocoa screen coords.
        let bounds: CGRect
    }

    struct ClusterResult {
        let combinedText: String
        let combinedBounds: CGRect
    }

    /// Cluster parameters.
    ///
    /// We use CENTER-TO-CENTER vertical distance (not edge-to-edge gap)
    /// scaled by the smaller of the two line heights. Why:
    ///
    /// - Edge-gap is unstable: Vision bboxes sometimes include leading,
    ///   sometimes don't; two OCR passes of the same screen can differ
    ///   by several pixels.
    /// - Center-to-center is anchored at baselines and varies consistently:
    ///   * Same-paragraph consecutive lines: ~1.0-1.2 × line height apart
    ///   * Between paragraphs (with ~1 blank line of margin): ~2.0+ × line height
    ///   * Between chat messages (with avatar row): ~2.0+ × line height
    ///
    /// 1.5 is the sweet spot: merges continuous prose (article paragraphs,
    /// wrapped chat messages) while respecting paragraph / message breaks.
    static let centerDistanceMultiplier: CGFloat = 1.5
    static let horizontalOverlapRatio: CGFloat = 0.3

    /// Legacy name retained only for existing tests. No longer used in
    /// `areSameParagraph`.
    static let verticalGapMultiplier: CGFloat = 0.8

    static func cluster(
        lines: [Line],
        cursorPoint: CGPoint
    ) -> ClusterResult? {
        guard !lines.isEmpty else { return nil }

        // Pick seed: line whose bounds contain the cursor, or closest by center distance.
        let seedIndex = seedIndex(for: lines, cursor: cursorPoint)

        // BFS expansion.
        var visited = Set<Int>()
        var queue: [Int] = [seedIndex]
        visited.insert(seedIndex)
        var members: [Line] = []

        while let idx = queue.first {
            queue.removeFirst()
            let line = lines[idx]
            members.append(line)

            for (other, candidate) in lines.enumerated() where !visited.contains(other) {
                if areSameParagraph(line, candidate) {
                    visited.insert(other)
                    queue.append(other)
                }
            }
        }

        // Sort members in reading order: top→bottom (Cocoa: higher Y first),
        // then left→right for same Y.
        members.sort { a, b in
            // Cocoa Y increases upward, so "higher on screen" = larger Y.
            if abs(a.bounds.midY - b.bounds.midY) < (a.bounds.height * 0.5) {
                return a.bounds.minX < b.bounds.minX
            }
            return a.bounds.midY > b.bounds.midY
        }

        let text = members.map(\.text).joined(separator: " ")
        let cleaned = text
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let bounds = members.reduce(members[0].bounds) { $0.union($1.bounds) }

        return ClusterResult(combinedText: cleaned, combinedBounds: bounds)
    }

    // MARK: - Internals

    /// Minimum text length for a line to count as a substantive seed.
    /// Shorter lines are usually OCR noise (avatars misread as "Cb", single
    /// glyphs, orphaned punctuation) and shouldn't anchor a cluster.
    private static let goodSeedMinLength = 4

    private static func seedIndex(for lines: [Line], cursor: CGPoint) -> Int {
        // 1) Substantive line containing cursor — prefer the longest such.
        let containing = lines.enumerated().filter { $1.bounds.contains(cursor) }
        if let best = containing
            .filter({ $1.text.count >= goodSeedMinLength })
            .max(by: { $0.1.text.count < $1.1.text.count }) {
            return best.offset
        }
        // 2) Any line containing cursor (even short).
        if let any = containing.first {
            return any.offset
        }
        // 3) Nearest SUBSTANTIVE line. Vertical distance weighted 2× because
        //    text flows horizontally — a line directly above/below is far
        //    more likely to be the real target than one 50px to the side.
        var bestIdx = -1
        var bestScore: CGFloat = .greatestFiniteMagnitude
        for (i, line) in lines.enumerated() where line.text.count >= goodSeedMinLength {
            let c = CGPoint(x: line.bounds.midX, y: line.bounds.midY)
            let score = hypot(c.x - cursor.x, (c.y - cursor.y) * 2)
            if score < bestScore { bestScore = score; bestIdx = i }
        }
        if bestIdx >= 0 { return bestIdx }
        // 4) Last resort: any line, nearest center.
        bestIdx = 0
        bestScore = .greatestFiniteMagnitude
        for (i, line) in lines.enumerated() {
            let c = CGPoint(x: line.bounds.midX, y: line.bounds.midY)
            let d = hypot(c.x - cursor.x, c.y - cursor.y)
            if d < bestScore { bestScore = d; bestIdx = i }
        }
        return bestIdx
    }

    private static func areSameParagraph(_ a: Line, _ b: Line) -> Bool {
        // Use the SMALLER height as the "line height" yardstick. Bolded
        // headers (e.g. "Josh 下午 4:52") have inflated bbox heights; using
        // max() would make every comparison with a header too permissive.
        let lineHeight = min(a.bounds.height, b.bounds.height)
        guard lineHeight > 0 else { return false }

        // Vertical: center-to-center distance relative to line height.
        // See docs on `centerDistanceMultiplier` for the rationale.
        let centerDistance = abs(a.bounds.midY - b.bounds.midY)
        guard centerDistance <= lineHeight * centerDistanceMultiplier else { return false }

        // Horizontal: require ≥ 30% overlap relative to the shorter box, so
        // side-by-side columns don't get merged even when they share Y.
        let overlapLeft = max(a.bounds.minX, b.bounds.minX)
        let overlapRight = min(a.bounds.maxX, b.bounds.maxX)
        let overlap = max(0, overlapRight - overlapLeft)
        let shorterWidth = min(a.bounds.width, b.bounds.width)
        guard shorterWidth > 0 else { return false }
        return (overlap / shorterWidth) >= horizontalOverlapRatio
    }
}
