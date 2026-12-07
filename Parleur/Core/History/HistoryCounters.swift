import Foundation

struct HistoryCounters: Equatable {
    let totalSuccess: Int
    let totalFailures: Int
    let todaySuccess: Int
    let avgDurationMs: Double
    let dailySeries: [Int]
    let lastErrorMessage: String?
    let lastErrorAt: Date?
    /// Hover-mode telemetry sliced out of the same record stream.
    /// `hoverTodayCount` counts today's hover successes (both AX and OCR);
    /// `hoverAvgDurationMs` averages durationMs across all hover successes.
    let hoverTodayCount: Int
    let hoverAvgDurationMs: Double
}
