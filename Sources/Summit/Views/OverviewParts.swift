import Charts
import SummitCore
import SwiftUI

struct MoneyFlowCard: View {
    var months: [ForecastMonth]
    @State private var selected: String?

    private struct Seg: Identifiable {
        var month: String; var series: String; var cents: Int
        var id: String { month + series }
    }

    private var segments: [Seg] {
        months.flatMap { m in [
            Seg(month: m.month, series: "Fixed costs", cents: m.fixedCents),
            Seg(month: m.month, series: "Subscriptions", cents: m.subscriptionsCents),
            Seg(month: m.month, series: "Leisure & cushion", cents: m.variableCents),
        ] }
    }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                InfoTitle("Money flow", subtitle: "Next 12 months: what goes out, against what comes in", info: Info.moneyFlow)
                legend
                Chart {
                    ForEach(segments) { s in
                        BarMark(x: .value("Month", s.month), y: .value("Euro", Double(s.cents) / 100), width: .ratio(0.62))
                            .foregroundStyle(by: .value("Series", s.series))
                            .cornerRadius(5)
                            .opacity(selected == nil || selected == s.month ? 1 : 0.45)
                    }
                    ForEach(months) { m in
                        LineMark(x: .value("Month", m.month), y: .value("Euro", Double(m.incomeCents) / 100),
                                 series: .value("Line", "Income"))
                            .foregroundStyle(Palette.income)
                            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [3, 4]))
                            .interpolationMethod(.stepCenter)
                    }
                    if let sel = selected, let m = months.first(where: { $0.month == sel }) {
                        PointMark(x: .value("Month", m.month), y: .value("Euro", Double(m.incomeCents) / 100))
                            .symbolSize(70)
                            .foregroundStyle(Palette.income)
                            .annotation(position: .top, spacing: 8,
                                        overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                                FlowTooltip(m: m)
                            }
                    }
                }
                .chartForegroundStyleScale([
                    "Fixed costs": Palette.fixed, "Subscriptions": Palette.leisure, "Leisure & cushion": Palette.cushion,
                ])
                .chartLegend(.hidden)
                .chartXSelection(value: $selected)
                .chartXAxis {
                    AxisMarks { v in
                        AxisValueLabel { Text(Fmt.shortMonth(v.as(String.self) ?? "")).foregroundStyle(Palette.muted) }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { v in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(Palette.line)
                        AxisValueLabel { Text(Fmt.compact(Int((v.as(Double.self) ?? 0) * 100))).foregroundStyle(Palette.muted) }
                    }
                }
                .frame(height: 250)
            }
        }
        .frame(maxHeight: .infinity)
    }

    private var legend: some View {
        Flow(spacing: 14) {
            LegendDot(label: "Fixed", tint: Palette.fixed)
            LegendDot(label: "Subscriptions", tint: Palette.leisure)
            LegendDot(label: "Leisure & cushion", tint: Palette.cushion)
            HStack(spacing: 5) {
                Rectangle().fill(Palette.income).frame(width: 12, height: 1.5)
                Text("Income").font(.system(size: 12)).foregroundStyle(Palette.muted)
            }
        }
    }
}

struct LegendDot: View {
    var label: String
    var tint: Tone
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(tint).frame(width: 8, height: 8)
            Text(label).font(.system(size: 12)).foregroundStyle(Palette.muted)
        }
    }
}

struct FlowTooltip: View {
    var m: ForecastMonth
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(Fmt.month(m.month)).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.6))
            row("Income", m.incomeCents)
            row("Fixed", m.fixedCents)
            row("Subscriptions", m.subscriptionsCents)
            row("Leisure & cushion", m.variableCents)
            Divider().overlay(.white.opacity(0.2))
            HStack {
                Text("Left to save").foregroundStyle(.white.opacity(0.75))
                Spacer(minLength: 16)
                Text(Fmt.euroShort(m.leftCents)).fontWeight(.semibold)
                    .foregroundStyle(m.leftCents >= 0 ? Palette.good.dark : Palette.bad.dark)
            }
        }
        .font(.system(size: 12))
        .monospacedDigit()
        .foregroundStyle(.white)
        .padding(12)
        .frame(width: 210)
        .background(Palette.night, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: .black.opacity(0.25), radius: 12, y: 6)
    }

    private func row(_ label: String, _ cents: Int) -> some View {
        HStack {
            Text(label).foregroundStyle(.white.opacity(0.75))
            Spacer(minLength: 16)
            Text(Fmt.euroShort(cents))
        }
    }
}

struct PotTile: View {
    var pot: Pot
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ProgressTrack(fraction: pot.target.map { pot.percent / $0.targetPercent } ?? 0,
                          tint: Palette.bucket(pot.bucket), height: 6)
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                Text("\(Int(pot.percent.rounded()))").font(.system(size: 24, weight: .heavy)).tracking(-0.6)
                Text("%").font(.system(size: 13)).foregroundStyle(Palette.faint)
                Spacer()
            }
            .monospacedDigit()
            .foregroundStyle(Palette.ink)
            Text(pot.bucket.label).font(.system(size: 12)).foregroundStyle(Palette.muted)
            Text(Fmt.euroShort(pot.cents)).font(.system(size: 13, weight: .bold)).monospacedDigit()
                .foregroundStyle(Palette.ink)
        }
        .padding(12)
        .background(Palette.cardRaised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

// MARK: - Row 3

struct UpcomingCard: View {
    @Environment(AppModel.self) private var model
    var items: [Occurrence]
    var today: String

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                InfoTitle(title: "Coming up", subtitle: "Next 30 days", info: Info.comingUp) {
                    Button("See all") { model.section = .money }.buttonStyle(QuietButtonStyle())
                }
                if items.isEmpty {
                    EmptyHint(symbol: "calendar", title: "Nothing due", message: "Add fixed costs and income to see what's coming.")
                } else {
                    VStack(spacing: 0) {
                        ForEach(items.prefix(7)) { o in
                            HStack(spacing: 10) {
                                Avatar(letter: o.item.name, size: 36, filled: o.item.kind == .income)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(o.item.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.ink).lineLimit(1)
                                    Text(Fmt.day(o.date, relativeTo: today)).font(.system(size: 11)).foregroundStyle(Palette.muted)
                                }
                                Spacer()
                                Text((o.item.kind == .income ? "+" : "−") + Fmt.euro(o.item.amountCents))
                                    .font(.system(size: 14, weight: .bold)).monospacedDigit()
                                    .foregroundStyle(o.item.kind == .income ? Palette.good : Palette.ink)
                            }
                            .padding(.vertical, 6)
                            if o.id != items.prefix(7).last?.id { Color.clear.frame(height: 2) }
                        }
                    }
                    if items.count > 7 {
                        Text("+ \(items.count - 7) more").font(.system(size: 12)).foregroundStyle(Palette.muted)
                    }
                }
            }
        }
    }
}

struct GettingStarted: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        Card(padding: 32) {
            VStack(alignment: .leading, spacing: 18) {
                Text("Let's set up your month").font(.system(size: 22, weight: .semibold)).foregroundStyle(Palette.ink)
                Text("Summit works from what you know: your accounts, what comes in, and what goes out every month. Three steps and the dashboard fills itself.")
                    .font(.system(size: 14)).foregroundStyle(Palette.muted).frame(maxWidth: 560, alignment: .leading)
                step(1, "Add your accounts", "ING, Knab, Revolut and bunq with their current balance.", .accounts)
                step(2, "Add income and expenses", "Owner withdrawal, rent, energy, insurance, subscriptions.", .money)
                step(3, "Set your goals", "A trip, a new laptop, or an emergency buffer.", .goals)
            }
        }
    }

    private func step(_ n: Int, _ title: String, _ detail: String, _ section: Section) -> some View {
        HStack(spacing: 14) {
            Text("\(n)").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 30, height: 30).background(Palette.fixed, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.ink)
                Text(detail).font(.system(size: 12)).foregroundStyle(Palette.muted)
            }
            Spacer()
            Button("Open") { model.section = section }.buttonStyle(QuietButtonStyle())
        }
    }
}
