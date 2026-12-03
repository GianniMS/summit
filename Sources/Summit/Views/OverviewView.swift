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
    var spentThisMonth: [BucketShare]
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
            spentThisMonth: planData.actual,
            today: today)
    }

    var isEmpty: Bool { balances.isEmpty && plan.incomeCents == 0 && forecast.allSatisfy { $0.outCents == 0 } }
    var expensesCents: Int { plan.fixedCents + plan.subscriptionsCents }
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
            // Two columns that each run straight down, so cards never leave gaps between rows.
            HStack(alignment: .top, spacing: Space.gap) {
                VStack(spacing: Space.gap) {
                    MoneyFlowCard(months: data.forecast).fixedSize(horizontal: false, vertical: true)
                    HeadsUpPanel(tips: data.tips, dismissedCount: data.dismissedCount).fixedSize(horizontal: false, vertical: true)
                }
                VStack(spacing: Space.gap) {
                    HealthySplitCard(data: data).fixedSize(horizontal: false, vertical: true)
                    UpcomingCard(items: data.upcoming, today: data.today).fixedSize(horizontal: false, vertical: true)
                }
                .frame(width: 360)
            }
        }
    }
}

// MARK: - Hero

/// Revolut-style top: one centred balance, round quick actions, then this month in three plain numbers.
struct HeroCard: View {
    @Environment(AppModel.self) private var model
    var data: OverviewData

    private var income: Int { data.plan.incomeCents }
    private var left: Int { income - data.expensesCents }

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
            month.padding(.top, 30)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
    }

    private var month: some View {
        HStack(spacing: Space.gap) {
            figure("Income", data.plan.incomeCents, sub: "per month")
            figure("Fixed & subscriptions", data.expensesCents, sub: "per month")
            Card {
                VStack(alignment: .leading, spacing: 4) {
                    Explained(text: Text("Left each month").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.muted),
                              title: "Left each month", info: Info.incomeVsExpenses)
                    HStack(alignment: .firstTextBaseline) {
                        Money(cents: left, size: 28, weight: .bold, showCents: false, tint: left >= 0 ? Palette.ink : Palette.bad)
                        Spacer()
                        if income > 0 {
                            Text("\(Fmt.percent(Double(left) / Double(income) * 100))")
                                .font(.system(size: 12, weight: .bold)).foregroundStyle(Palette.onAccent)
                                .padding(.horizontal, 9).padding(.vertical, 4)
                                .background(left >= 0 ? Palette.accent : Palette.bad, in: Capsule())
                        }
                    }
                    Text(data.plan.bufferMonthsCovered.map { "Buffer covers \(Fmt.months($0))" } ?? "of your income")
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.faint)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func figure(_ label: String, _ cents: Int, sub: String) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 4) {
                Text(label).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.muted)
                Money(cents: cents, size: 28, weight: .bold, showCents: false)
                Text(sub).font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.faint)
            }
        }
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

// MARK: - Healthy split

struct HealthySplitCard: View {
    var data: OverviewData
    @State private var showTransfers = false
    @State private var editing = false

    private var plan: MonthlyPlan { data.plan }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 0) {
                InfoTitle(title: "Healthy split", info: Info.split) {
                    Button { editing = true } label: { Image(systemName: "slider.horizontal.3") }
                        .buttonStyle(.plain).foregroundStyle(Palette.muted).help("Targets & pots")
                }
                .padding(.bottom, 6)
                let savePct = plan.pot(.savings)?.percent ?? 0
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text("\(Int(savePct.rounded()))").font(.system(size: 64, weight: .black)).tracking(-3)
                        .foregroundStyle(Palette.ink)
                    Text("%").font(.system(size: 28)).foregroundStyle(Palette.faint)
                    Spacer()
                    if let p = plan.pot(.savings) { StatusPill(status: p.status) }
                }
                .monospacedDigit()
                Text("of your income can go to savings").font(.system(size: 13)).foregroundStyle(Palette.muted)
                SplitBar(pots: plan.pots, total: plan.incomeCents).frame(height: 14).padding(.top, 14)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                    ForEach(plan.pots) { PotTile(pot: $0) }
                }
                .padding(.top, 14)
                leisureSoFar.padding(.top, 14)
                Color.clear.frame(height: 2).padding(.vertical, 12)
                Button { withAnimation(.snappy) { showTransfers.toggle() } } label: {
                    HStack {
                        Text("Monthly transfers").font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.ink)
                        Spacer()
                        Image(systemName: "chevron.down").rotationEffect(.degrees(showTransfers ? 180 : 0))
                            .font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.muted)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(Info.transfers)
                if showTransfers {
                    VStack(spacing: 8) {
                        ForEach(plan.pots) { pot in
                            HStack(spacing: 10) {
                                Image(systemName: pot.bucket.symbol).font(.system(size: 12)).foregroundStyle(Palette.bucket(pot.bucket))
                                    .frame(width: 26, height: 26)
                                    .background(Palette.bucket(pot.bucket).opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(pot.bucket.label).font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.ink)
                                    Text(pot.account.map { "→ \($0.name)" } ?? "No account linked").font(.system(size: 11))
                                        .foregroundStyle(Palette.muted)
                                }
                                Spacer()
                                Text(Fmt.euroShort(pot.cents)).font(.system(size: 13, weight: .semibold)).monospacedDigit()
                                    .foregroundStyle(Palette.ink)
                            }
                        }
                        Text(Info.transfers).font(.system(size: 11)).foregroundStyle(Palette.faint)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.top, 10)
                    .transition(.opacity)
                }
            }
        }
        .sheet(isPresented: $editing) { TargetsEditor(data: data.planData) }
    }

    @ViewBuilder private var leisureSoFar: some View {
        let spent = data.spentThisMonth.filter { $0.bucket == .leisure }.map(\.cents).reduce(0, +)
        let budget = plan.freeLeisureCents
        if budget > 0 {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Leisure spent this month").font(.system(size: 12)).foregroundStyle(Palette.muted)
                    Spacer()
                    Text("\(Fmt.euroShort(spent)) of \(Fmt.euroShort(budget))").font(.system(size: 12, weight: .medium)).monospacedDigit()
                        .foregroundStyle(spent > budget ? Palette.bad : Palette.ink)
                }
                ProgressTrack(fraction: Double(spent) / Double(budget), tint: spent > budget ? Palette.bad : Palette.leisure, height: 6,
                              marker: monthFraction(data.today))
            }
            .help("From the spending log. The marker shows how far into the month you are. Subscriptions are already taken off the budget.")
        }
    }
}

func monthFraction(_ today: String) -> Double {
    guard let d = Int(today.suffix(2)), let last = Int(Day.lastDay(ofMonth: Day.month(today)).suffix(2)) else { return 0 }
    return Double(d) / Double(last)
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
                        Button("Restore \(dismissedCount) dismissed") { model.perform { try $0.restoreDismissedTips() } }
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
            if isOpen {
                VStack(alignment: .leading, spacing: 10) {
                    Text(tip.detail).font(.system(size: 12)).foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Dismiss", action: onDismiss).buttonStyle(QuietButtonStyle())
                }
                .padding(.leading, 50)
                .transition(.opacity)
            }
        }
        .padding(.vertical, 10)
    }
}
