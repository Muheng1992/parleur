import SwiftUI
import Charts

/// Dashboard — product-facing usage view. Engineering metrics (avg latency,
/// cache hit rate, last error) are intentionally left out: a production app
/// surfaces value, not its own internals.
struct DashboardTab: View {
    @EnvironmentObject private var history: HistoryStore
    @State private var now: Date = .now

    private var counters: HistoryCounters {
        history.counters(now: now)
    }

    private var totalCount: Int {
        counters.totalSuccess + counters.totalFailures
    }

    var body: some View {
        HTSettingsPage(title: "Dashboard",
                       subtitle: "Your activity and time saved.") {
            VStack(alignment: .leading, spacing: HT.Space.s4) {
                if totalCount == 0 {
                    emptyState
                } else {
                    overviewStrip
                    chartCard
                }
            }
        }
        .onAppear { now = .now }
    }

    // MARK: - Empty state

    private var emptyState: some View {
        VStack(spacing: HT.Space.s4) {
            BrandMark(size: 96, animated: true)
            VStack(spacing: HT.Space.s2) {
                Text("Nothing to chart yet")
                    .htFont(.title2)
                    .foregroundStyle(HT.Colors.fg)
                Text("Use Parleur on any text — your activity will show here.")
                    .htFont(.body)
                    .foregroundStyle(HT.Colors.fg2)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 380)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, HT.Space.s7)
    }

    // MARK: - Overview strip

    private var overviewStrip: some View {
        HTCard(padding: HT.Space.s4, radius: HT.Radius.r4) {
            HStack(spacing: 0) {
                animatedMetricCell(label: "Total",
                                   target: totalCount)
                metricDivider
                animatedMetricCell(label: "Today",
                                   target: counters.todaySuccess,
                                   tone: .info)
                metricDivider
                animatedTimeCell()
            }
        }
    }

    /// Plain integer ticker — counts up from 0.
    private func animatedMetricCell(label: LocalizedStringKey,
                                    target: Int,
                                    tone: Tone = .neutral) -> some View {
        VStack(alignment: .leading, spacing: HT.Space.s2) {
            Text(label)
                .htFont(.caption)
                .foregroundStyle(HT.Colors.fg3)
            HTCountUp(target: target, duration: 0.9)
                .htFont(.title1)
                .foregroundStyle(valueGradient(for: tone))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "Time saved" cell — same ticker but the value passes through the
    /// minute-formatter, plus a subtle product-language sublabel.
    private func animatedTimeCell() -> some View {
        VStack(alignment: .leading, spacing: HT.Space.s2) {
            Text("Time saved")
                .htFont(.caption)
                .foregroundStyle(HT.Colors.fg3)
            HTCountUp(target: totalCount,
                      duration: 1.1,
                      formatter: formatTimeSavedFromMinutes)
                .htFont(.title1)
                .foregroundStyle(valueGradient(for: .accent))
            Text("vs copy-paste to ChatGPT")
                .htFont(.caption2)
                .foregroundStyle(HT.Colors.fg3)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Gradient brush keyed off the metric tone — the headline number
    /// reads as a soft glow rather than a flat slab.
    private func valueGradient(for tone: Tone) -> LinearGradient {
        switch tone {
        case .neutral:
            return LinearGradient(
                colors: [HT.Colors.fg, HT.Colors.fg2],
                startPoint: .top, endPoint: .bottom)
        case .accent:
            return LinearGradient(
                colors: [HT.Colors.fg, HT.Colors.fg.opacity(0.7)],
                startPoint: .top, endPoint: .bottom)
        case .info:
            return LinearGradient(
                colors: [HT.Colors.fg, HT.Colors.fg2],
                startPoint: .top, endPoint: .bottom)
        }
    }

    private var metricDivider: some View {
        Rectangle()
            .fill(HT.Colors.line)
            .frame(width: 1, height: 48)
            .padding(.horizontal, HT.Space.s3)
    }

    private enum Tone { case neutral, accent, info }

    /// 1 minute saved per translation, formatted human-readable.
    /// Conservative estimate vs the copy → switch tabs → paste-into-
    /// ChatGPT → wait → read → switch back round-trip.
    private func formatTimeSavedFromMinutes(_ minutes: Int) -> String {
        if minutes < 1 { return String(localized: "—") }
        if minutes < 60 { return "\(minutes) min" }
        let h = minutes / 60
        let m = minutes % 60
        if m == 0 { return "\(h) h" }
        return "\(h)h \(m)m"
    }

    // MARK: - Chart

    private var chartCard: some View {
        HTSettingsCard(
            title: "Last 14 days",
            description: "Daily activity.",
            icon: "chart.bar.xaxis"
        ) {
            sparkline
                .frame(height: 140)
                .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private var sparkline: some View {
        if #available(macOS 13.0, *) {
            // 單色長條；較舊的日子淡一點，視線會落在右側最近的活動。
            let palette: [Color] = [HT.Colors.fg]
            let seriesCount = counters.dailySeries.count
            Chart {
                ForEach(Array(counters.dailySeries.enumerated()), id: \.offset) { index, count in
                    let baseColor = palette[index % palette.count]
                    let recency = max(0.55, Double(index + 1) / Double(seriesCount))
                    BarMark(
                        x: .value("Day", index),
                        y: .value("Count", count)
                    )
                    .foregroundStyle(LinearGradient(
                        colors: [baseColor.opacity(recency),
                                 baseColor.opacity(recency * 0.45)],
                        startPoint: .top, endPoint: .bottom))
                    .cornerRadius(3)
                }
            }
            .chartYAxis(.hidden)
            .chartXAxis(.hidden)
        } else {
            fallbackSparkline
        }
    }

    private var fallbackSparkline: some View {
        let max = Swift.max(1, counters.dailySeries.max() ?? 1)
        return HStack(alignment: .bottom, spacing: 4) {
            ForEach(Array(counters.dailySeries.enumerated()), id: \.offset) { _, count in
                RoundedRectangle(cornerRadius: 3)
                    .fill(HT.Colors.accent)
                    .frame(maxWidth: .infinity)
                    .frame(height: CGFloat(count) / CGFloat(max) * 140)
            }
        }
    }
}
