import Charts
import SummitCore
import SwiftUI

/// Value over time for the total or one account / holding, with the yearly passive income it generates.
struct GrowthCard: View {
    var title: String
    var info: String
    /// The total first, then each individual series.
    var series: [HistorySeries]
    /// Explains what the passive estimate is made of.
    var passiveHelp: String
    var today: String = Dates.today()
    @State private var selectedID = HistorySeries.totalID
    @State private var hover: Date?

    private struct Dot: Identifiable {
        var date: Date; var cents: Int
        var id: Date { date }
    }

    private var selected: HistorySeries? { series.first { $0.id == selectedID } ?? series.first }

    /// Recorded days, plus today at the last known value so the line always runs to now.
    private func dots(_ points: [HistoryPoint]) -> [Dot] {
        var out = points.compactMap { p in Day.date(p.date).map { Dot(date: $0, cents: p.cents) } }
        if let last = points.last, last.date < today, let d = Day.date(today) { out.append(Dot(date: d, cents: last.cents)) }
        return out
    }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                InfoTitle(title: title, subtitle: subtitle, info: info) {
                    Picker("", selection: $selectedID) {
                        ForEach(series) { s in Text(s.name).tag(s.id) }
                    }
                    .labelsHidden().fixedSize()
                }
                if let s = selected {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Money(cents: s.currentCents, size: 30, showCents: false)
                        Spacer(minLength: 8)
                        Flow(spacing: 8) {
                            if let paid = s.paid.last?.cents, paid > 0 {
                                // Money was added along the way, so compare with what was paid in, not with the first value.
                                Chip(symbol: nil, label: "Gain",
                                     value: Fmt.euroParts(s.currentCents - paid, signed: true).whole
                                        + String(format: " (%+.0f%%)", Double(s.currentCents - paid) / Double(paid) * 100),
                                     valueTint: s.currentCents >= paid ? Palette.good : Palette.bad)
                            } else if s.points.count > 1 {
                                Chip(symbol: nil, label: "Since \(Fmt.day(s.points[0].date))",
                                     value: Fmt.euroParts(s.changeCents, signed: true).whole
                                        + (s.changePercent.map { String(format: " (%+.0f%%)", $0) } ?? ""),
                                     valueTint: s.changeCents >= 0 ? Palette.good : Palette.bad)
                            }
                            Chip(symbol: nil, label: "Passive estimate", value: "\(Fmt.euroShort(s.passiveYearlyCents / 100 * 100))/yr",
                                 valueTint: s.passiveYearlyCents > 0 ? Palette.good : Palette.muted)
                                .help(passiveHelp)
                        }
                    }
                    chart(s)
                    if s.points.count < 2 {
                        Text("One value so far. Every time you update it, a point is added and the line starts to show how it grows.")
                            .font(.system(size: 12)).foregroundStyle(Palette.muted)
                    }
                }
            }
        }
    }

    private var subtitle: String? {
        guard let s = selected, !s.paid.isEmpty else { return nil }
        return "Green is what it's worth, the dotted line is what you paid in"
    }

    private func chart(_ s: HistorySeries) -> some View {
        let value = dots(s.points), paid = dots(s.paid)
        let all = (value + paid).map(\.cents)
        let low = Double(all.min() ?? 0) / 100, high = Double(all.max() ?? 0) / 100
        let pad = max((high - low) * 0.15, max(abs(high), 1) * 0.02)
        let nearest = hover.flatMap { h in value.min { abs($0.date.timeIntervalSince(h)) < abs($1.date.timeIntervalSince(h)) } }
        return Chart {
            ForEach(value) { d in
                AreaMark(x: .value("Day", d.date), yStart: .value("Base", low - pad), yEnd: .value("Value", Double(d.cents) / 100))
                    .foregroundStyle(Palette.savings.opacity(0.14))
                LineMark(x: .value("Day", d.date), y: .value("Value", Double(d.cents) / 100), series: .value("Line", "Value"))
                    .foregroundStyle(Palette.savings)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            }
            ForEach(paid) { d in
                LineMark(x: .value("Day", d.date), y: .value("Value", Double(d.cents) / 100), series: .value("Line", "Paid"))
                    .foregroundStyle(Palette.muted)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [3, 4]))
                    .interpolationMethod(.stepEnd)
            }
            if let n = nearest {
                RuleMark(x: .value("Day", n.date)).foregroundStyle(Palette.line)
                PointMark(x: .value("Day", n.date), y: .value("Value", Double(n.cents) / 100))
                    .symbolSize(60).foregroundStyle(Palette.ink)
                    .annotation(position: .top, spacing: 6, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Fmt.day(Day.string(n.date))).font(.system(size: 11)).foregroundStyle(.white.opacity(0.65))
                            Text(Fmt.euroShort(n.cents)).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                        }
                        .monospacedDigit()
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .background(Palette.night, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
            }
        }
        .chartYScale(domain: (low - pad)...(high + pad))
        .chartXSelection(value: $hover)
        .chartLegend(.hidden)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 6)) { _ in
                AxisValueLabel(format: Date.FormatStyle(locale: Locale(identifier: "en_GB")).day().month(.abbreviated)).foregroundStyle(Palette.muted)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { v in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(Palette.line)
                AxisValueLabel { Text(Fmt.compact(Int((v.as(Double.self) ?? 0) * 100))).foregroundStyle(Palette.muted) }
            }
        }
        .frame(height: 220)
    }
}
