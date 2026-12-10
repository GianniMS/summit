import Charts
import SummitCore
import SwiftUI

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

struct PotTile: View {
    var pot: Pot
    /// Optional extra line, e.g. how the investments are divided.
    var note: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ProgressTrack(fraction: pot.percent / 100,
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
            if let note {
                Text(note).font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(Palette.muted)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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
