import Foundation

/// Server-Sent Events helpers shared by streaming providers. SSE delivers
/// "data: <json>\n" lines (and optional "event: <name>\n"); blank lines
/// separate events. We iterate `URLSession.AsyncBytes.lines`, which already
/// splits on \n, and just need to recognise the data prefix.
enum SSE {
    /// Returns the payload portion of a `data:` line, or nil for any other
    /// line (event headers, blank lines, comments). Strips the optional
    /// single space after the colon, per RFC.
    static func dataPayload(from line: String) -> String? {
        guard line.hasPrefix("data:") else { return nil }
        var rest = Substring(line.dropFirst(5))
        if rest.first == " " { rest = rest.dropFirst() }
        return String(rest)
    }
}
