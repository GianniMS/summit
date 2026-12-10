import Charts
import SummitCore
import SwiftUI

struct OverviewData {
    var scope: ScopeFilter
    var cashCents: Int
    var portfolioCents: Int
    var balances: [AccountBalance]
    var plan: MonthlyPlan
    var planData: PlanData
    var forecast: [ForecastMonth]
    var upcoming: [Occurrence]
    var tips: [Tip]
    var dismissedCount: Int
    var passive: PassiveIncome
    var today: String

    static func load(_ db: AppDatabase, scope: ScopeFilter, today: String = Dates.today()) throws -> OverviewData {
        let a = Analytics(db), p = Planner(db)
        let month = Day.month(today)
        let planData = try PlanData.load(db, today: today)
        return OverviewData(
            scope: scope,
            cashCents: try a.netWorth(scope: scope.scope),
            portfolioCents: PortfolioSummary(try db.holdings(scope: scope.scope)).valueCents,
            balances: try a.balances(scope: scope.scope),
            plan: planData.plan,
            planData: planData,
            forecast: try p.forecast(scope: scope.scope, from: month),
            upcoming: try p.upcoming(scope: scope.scope, from: today, days: 30),
            // Business tips live in the Business tab.
            tips: try Advisor.tips(db, today: today).filter { $0.category != .business },
            dismissedCount: try db.dismissedTips().count,
            passive: try db.passiveIncome(scope: scope.scope),
            today: today)
    }

    var isEmpty: Bool { balances.isEmpty && plan.incomeCents == 0 && forecast.allSatisfy { $0.outCents == 0 } }
}

struct OverviewView: View {
    @Environment(AppModel.self) private var model
    @State private var data: OverviewData?

    var body: some View {
        Page {
            if let data {
                OverviewBody(data: data)
            }
        }
        .task(id: "\(model.revision)-\(model.scope.rawValue)") {
            guard let db = model.db else { return }
            do { data = try OverviewData.load(db, scope: model.scope) } catch { model.lastError = error.localizedDescription }
        }
    }
}

struct OverviewBody: View {
    var data: OverviewData

    var body: some View {
        if data.isEmpty {
            PageHeader("Overview", subtitle: "Where your money stands, where it should go, and what to look at.")
            GettingStarted()
        } else {
            HeroCard(data: data)
            HealthySplitCard(data: data).fixedSize(horizontal: false, vertical: true)
            // Two columns that each run straight down, so cards never leave gaps between rows.
            HStack(alignment: .top, spacing: Space.gap) {
                VStack(spacing: Space.gap) {
                    HeadsUpPanel(tips: data.tips, dismissedCount: data.dismissedCount).fixedSize(horizontal: false, vertical: true)
                }
                VStack(spacing: Space.gap) {
                    PassiveIncomeCard(passive: data.passive).fixedSize(horizontal: false, vertical: true)
                    UpcomingCard(items: data.upcoming, today: data.today).fixedSize(horizontal: false, vertical: true)
                }
                .frame(width: 360)
            }
        }
    }
}

// MARK: - Hero

/// Revolut-style top: one centred balance and round quick actions.
struct HeroCard: View {
    @Environment(AppModel.self) private var model
    var data: OverviewData

    var body: some View {
        VStack(spacing: 0) {
            Explained(text: Text("Personal · EUR").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.muted),
                      title: "Total balance", info: Info.balance)
            Money(cents: data.cashCents, size: 76, weight: .bold, tint: Palette.ink)
                .padding(.top, 6)
            if data.portfolioCents != 0 {
                Text("Net worth \(Fmt.euroShort(data.cashCents + data.portfolioCents))")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.muted)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Palette.card, in: Capsule())
                    .padding(.top, 10)
            }
            HStack(spacing: 28) {
                action("Goals", "flag", .goals)
                action("Spending", "arrow.left.arrow.right", .money)
                action("Accounts", "building.columns", .accounts)
                action("Portfolio", "chart.line.uptrend.xyaxis", .portfolio)
            }
            .padding(.top, 26)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
    }

    private func action(_ title: String, _ symbol: String, _ section: Section) -> some View {
        Button { model.section = section } label: {
            VStack(spacing: 8) {
                Avatar(symbol: symbol, size: 50)
                Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.ink)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Monthly split

struct HealthySplitCard: View {
    var data: OverviewData
    @State private var editing = false

    private var plan: MonthlyPlan { data.plan }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                InfoTitle(title: "Monthly split", subtitle: "\(Fmt.euroShort(plan.incomeCents)) income a month", info: Info.split) {
                    Button { editing = true } label: { Image(systemName: "slider.horizontal.3") }
                        .buttonStyle(.plain).foregroundStyle(Palette.muted).help("Savings & investments")
                }
                HStack(alignment: .center, spacing: 28) {
                    VStack(alignment: .leading, spacing: 0) {
                        let savePct = (plan.pot(.savings)?.percent ?? 0) + (plan.pot(.investing)?.percent ?? 0)
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text("\(Int(savePct.rounded()))").font(.system(size: 64, weight: .black)).tracking(-3)
                                .foregroundStyle(Palette.ink)
                            Text("%").font(.system(size: 28)).foregroundStyle(Palette.faint)
                        }
                        .monospacedDigit()
                        Text("of your income can go to savings and investments").font(.system(size: 13)).foregroundStyle(Palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                        if let p = plan.pot(.savings) { StatusPill(status: p.status).padding(.top, 10) }
                    }
                    .frame(width: 230, alignment: .leading)
                    VStack(spacing: 12) {
                        SplitBar(pots: plan.pots, total: plan.incomeCents).frame(height: 14)
                        HStack(spacing: 10) {
                            ForEach([Bucket.savings, .investing, .fixed, .leisure].compactMap { plan.pot($0) }) { pot in
                                PotTile(pot: pot, note: pot.bucket == .investing ? mixNote(pot.cents) : nil)
                            }
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $editing) { TargetsEditor(data: data.planData) }
    }

    /// "€144 shares · €46 bonds", once your birth year is known.
    private func mixNote(_ cents: Int) -> String? {
        data.planData.settings.investmentMix(cents: cents, today: data.today).map {
            // Whole euros that still add up to the amount.
            let bonds = Int((Double($0.bondsCents) / 100).rounded()) * 100
            return "\(Fmt.euroShort(cents - bonds)) shares · \(Fmt.euroShort(bonds)) bonds"
        }
    }
}

/// What your money earns by itself in a year: interest on accounts plus the yield of your holdings.
struct PassiveIncomeCard: View {
    @Environment(AppModel.self) private var model
    var passive: PassiveIncome

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                InfoTitle("Yearly passive income", subtitle: "Estimate, at today's balances", info: Info.passive)
                Money(cents: passive.totalCents, size: 34, showCents: false)
                Text("about \(Fmt.euroShort(passive.totalCents / 12 / 100 * 100)) a month").font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Palette.faint)
                HStack(spacing: 8) {
                    Button { model.section = .accounts } label: {
                        Chip(symbol: nil, label: "Interest", value: Fmt.euroShort(passive.interestCents / 100 * 100), valueTint: Palette.ink)
                    }
                    Button { model.section = .portfolio } label: {
                        Chip(symbol: nil, label: "Portfolio", value: Fmt.euroShort(passive.portfolioCents / 100 * 100), valueTint: Palette.ink)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - Heads up

struct HeadsUpPanel: View {
    @Environment(AppModel.self) private var model
    var tips: [Tip]
    var dismissedCount: Int
    @State private var showAll = false
    @State private var open: String?
    @State private var filter: Tip.Category?

    private let collapsedCount = 4
    private var filtered: [Tip] { filter.map { f in tips.filter { $0.category == f } } ?? tips }
    private var visible: [Tip] { showAll || filter != nil ? filtered : Array(filtered.prefix(collapsedCount)) }
    private var categories: [Tip.Category] { Tip.Category.allCases.filter { c in tips.contains { $0.category == c } } }
    private var totalSaving: Int { tips.filter { $0.category != .changes }.compactMap(\.yearlyCents).reduce(0, +) }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                InfoTitle(title: "Heads up", subtitle: subtitle, info: Info.headsUp) {
                    if dismissedCount > 0 {
                        Button("Show \(dismissedCount) read") { model.perform { try $0.restoreDismissedTips() } }
                            .buttonStyle(.link).font(.system(size: 12))
                    }
                }
                if categories.count > 1 {
                    Flow(spacing: 6) {
                        filterChip(nil, "All \(tips.count)")
                        ForEach(categories, id: \.self) { c in filterChip(c, "\(c.label) \(tips.filter { $0.category == c }.count)") }
                    }
                }
                if tips.isEmpty {
                    EmptyHint(symbol: "checkmark.seal", title: "All calm", message: "No tips or warnings right now.")
                }
                VStack(spacing: 0) {
                    ForEach(visible) { tip in
                        TipRow(tip: tip, isOpen: open == tip.id) {
                            withAnimation(.snappy) { open = open == tip.id ? nil : tip.id }
                        } onDismiss: {
                            model.perform { try $0.dismissTip(tip.id) }
                        }
                        if tip.id != visible.last?.id { Color.clear.frame(height: 2) }
                    }
                }
                if filter == nil && filtered.count > collapsedCount {
                    Button { withAnimation(.snappy) { showAll.toggle() } } label: {
                        HStack(spacing: 6) {
                            Text(showAll ? "Show less" : "Show all \(filtered.count) tips")
                            Image(systemName: "chevron.down").rotationEffect(.degrees(showAll ? 180 : 0))
                        }
                    }
                    .buttonStyle(QuietButtonStyle())
                }
            }
        }
    }

    private var subtitle: String {
        totalSaving > 0 ? "Up to \(Fmt.euroShort(totalSaving)) a year to gain" : "Tips and warnings based on your numbers"
    }

    private func filterChip(_ c: Tip.Category?, _ label: String) -> some View {
        let on = filter == c
        return Button { withAnimation(.snappy) { filter = c } } label: {
            Text(label).font(.system(size: 11, weight: .medium))
                .foregroundStyle(on ? AnyShapeStyle(Palette.canvas) : AnyShapeStyle(Palette.ink))
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(on ? AnyShapeStyle(Palette.ink) : AnyShapeStyle(Palette.line), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct TipRow: View {
    var tip: Tip
    var isOpen: Bool
    var onToggle: () -> Void
    var onDismiss: () -> Void
    @State private var hoverRead = false

    private var tint: Tone {
        switch tip.level {
        case .warning: Palette.warning
        case .saving: Palette.savings
        case .idea: Palette.fixed
        }
    }

    private var symbol: String {
        switch tip.category {
        case .changes: "arrow.up.arrow.down"
        case .subscriptions: "arrow.triangle.2.circlepath"
        case .expenses: "house"
        case .bank: "building.columns"
        case .split: "chart.pie"
        case .goals: "flag"
        case .business: "briefcase"
        case .portfolio: "bitcoinsign"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Button(action: onToggle) {
                    HStack(spacing: 12) {
                        Avatar(symbol: symbol)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tip.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.ink)
                            Text(tip.category.label + (tip.level == .warning ? " · needs attention" : ""))
                                .font(.system(size: 11)).foregroundStyle(Palette.muted)
                        }
                        Spacer()
                        if let y = tip.yearlyCents, y > 0 {
                            Text("\(tip.category == .changes ? "+" : "")\(Fmt.euroShort(y))/yr")
                                .font(.system(size: 12, weight: .semibold)).monospacedDigit()
                                .foregroundStyle(tip.category == .changes ? Palette.bad : Palette.good)
                        }
                        Image(systemName: "chevron.down").rotationEffect(.degrees(isOpen ? 180 : 0))
                            .font(.system(size: 10, weight: .semibold)).foregroundStyle(Palette.faint)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Button(action: onDismiss) {
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .bold))
                        .foregroundStyle(hoverRead ? Palette.onAccent : Palette.muted)
                        .frame(width: 28, height: 28)
                        .background(hoverRead ? AnyShapeStyle(Palette.accent) : AnyShapeStyle(Palette.line), in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .onHover { hoverRead = $0 }
                .help("Mark as read")
                .accessibilityLabel("Mark as read")
            }
            if isOpen {
                VStack(alignment: .leading, spacing: 10) {
                    Text(tip.detail).font(.system(size: 12)).foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Mark as read", action: onDismiss).buttonStyle(QuietButtonStyle())
                }
                .padding(.leading, 50)
                .transition(.opacity)
            }
        }
        .padding(.vertical, 10)
    }
}
