import Foundation
import GRDB

// MARK: - What-if changes

public enum ScenarioKind: String, Codable, CaseIterable, Identifiable, Sendable, DatabaseValueConvertible {
    case house, job, car, custom
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .house: "House"
        case .job: "New job"
        case .car: "Car"
        case .custom: "Something else"
        }
    }
    public var defaultName: String {
        switch self {
        case .house: "Buy a house"
        case .job: "New job"
        case .car: "Buy a car"
        case .custom: ""
        }
    }
    public var symbol: String {
        switch self {
        case .house: "house"
        case .job: "briefcase"
        case .car: "car"
        case .custom: "sparkles"
        }
    }
}

/// One "what if" in the simulator: a purchase, a new income, a new monthly cost. Never touches your real numbers.
public struct ScenarioChange: Codable, Identifiable, Hashable, Sendable, FetchableRecord, MutablePersistableRecord {
    public static let databaseTableName = "scenarioChange"
    public var id: Int64?
    public var name: String
    public var kind: ScenarioKind
    /// Switched-off changes stay in the list but are left out of the result.
    public var isOn: Bool
    /// "yyyy-MM"
    public var startMonth: String
    /// Purchase price. What you don't pay yourself is borrowed.
    public var priceCents: Int
    public var ownMoneyCents: Int
    /// Extra one-off costs on top of your own money (buying costs). Negative = money you receive once.
    public var oneOffCents: Int
    /// Yearly interest on the loan, in percent.
    public var ratePercent: Double
    public var loanMonths: Int
    /// Extra cost per month, on top of any loan payment.
    public var monthlyCostCents: Int
    /// Extra net income per month.
    public var monthlyIncomeCents: Int
    /// A recurring item that stops when this starts (rent when you buy, the old salary when you switch jobs).
    public var replacesId: Int64?

    public init(id: Int64? = nil, name: String, kind: ScenarioKind, isOn: Bool = true, startMonth: String,
                priceCents: Int = 0, ownMoneyCents: Int = 0, oneOffCents: Int = 0, ratePercent: Double = 0,
                loanMonths: Int = 0, monthlyCostCents: Int = 0, monthlyIncomeCents: Int = 0, replacesId: Int64? = nil) {
        self.id = id; self.name = name; self.kind = kind; self.isOn = isOn; self.startMonth = startMonth
        self.priceCents = priceCents; self.ownMoneyCents = ownMoneyCents; self.oneOffCents = oneOffCents
        self.ratePercent = ratePercent; self.loanMonths = loanMonths; self.monthlyCostCents = monthlyCostCents
        self.monthlyIncomeCents = monthlyIncomeCents; self.replacesId = replacesId
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }

    public var loanCents: Int { loanMonths > 0 ? max(0, priceCents - ownMoneyCents) : 0 }

    /// Monthly payment on an annuity loan (interest + repayment, the same amount every month).
    public var loanPaymentCents: Int {
        let loan = Double(loanCents)
        guard loan > 0 else { return 0 }
        let r = ratePercent / 100 / 12
        if r <= 0 { return Int((loan / Double(loanMonths)).rounded()) }
        return Int((loan * r / (1 - pow(1 + r, -Double(loanMonths)))).rounded())
    }

    /// Leaves your accounts once, when it starts. Without a loan the whole price is paid at once.
    public var upfrontCents: Int {
        (loanMonths > 0 ? min(ownMoneyCents, priceCents) : priceCents) + oneOffCents
    }

    /// What it does to a normal month while the loan runs (negative = you keep less).
    public func monthlyNetCents(items: [RecurringItem]) -> Int {
        var net = monthlyIncomeCents - monthlyCostCents - loanPaymentCents
        if let old = items.first(where: { $0.id != nil && $0.id == replacesId }) {
            net += old.kind == .income ? -old.monthlyCents : old.monthlyCents
        }
        return net
    }
}

// MARK: - Simulation

/// Everything the simulator reads from your real data.
public struct SimInput: Sendable {
    /// Active personal recurring items.
    public var items: [RecurringItem]
    public var targets: [SplitTarget]
    public var accounts: [Account]
    public var goals: [Goal]
    public var balances: [Int64: Int]
    public var holdings: [Holding]
    public var settings: PlanSettings
    /// Money on your personal accounts today (debts subtracted).
    public var cashCents: Int
    public var today: String

    public init(items: [RecurringItem], targets: [SplitTarget], accounts: [Account] = [], goals: [Goal] = [],
                balances: [Int64: Int] = [:], holdings: [Holding] = [], settings: PlanSettings = PlanSettings(),
                cashCents: Int, today: String) {
        self.items = items; self.targets = targets; self.accounts = accounts; self.goals = goals
        self.balances = balances; self.holdings = holdings; self.settings = settings
        self.cashCents = cashCents; self.today = today
    }
}

public struct SimMonth: Identifiable, Sendable, Equatable {
    public var month: String
    /// Balance at the end of the month if nothing changes.
    public var baselineCents: Int
    public var scenarioCents: Int
    public var id: String { month }
}

public enum SimFinding: Sendable, Equatable {
    /// Fixed costs + subscriptions exceed income by this much a month.
    case overIncome(shortCents: Int)
    case runsOut(month: String)
    case fixedAboveLimit(percent: Double, limit: Double)
    case savingsBelowTarget(percent: Double, target: Double)
    case bufferThin(months: Double, wanted: Double)

    public var isBlocking: Bool {
        switch self {
        case .overIncome, .runsOut: true
        default: false
        }
    }
}

public enum SimVerdict: Sendable { case fits, tight, doesNotFit }

public struct SimResult: Sendable {
    /// Your month as it is now.
    public var baseline: MonthlyPlan
    /// Your month once every switched-on change has started.
    public var scenario: MonthlyPlan
    /// Month-end balances, starting with today's balance.
    public var months: [SimMonth]
    public var upfrontCents: Int
    public var lowest: SimMonth?
    public var findings: [SimFinding]

    public var verdict: SimVerdict {
        findings.contains(where: \.isBlocking) ? .doesNotFit : (findings.isEmpty ? .fits : .tight)
    }
    public var baselineLeftCents: Int { Simulator.left(baseline) }
    public var scenarioLeftCents: Int { Simulator.left(scenario) }
}

public enum Simulator {
    /// Income minus fixed costs and subscriptions.
    static func left(_ p: MonthlyPlan) -> Int { p.incomeCents - p.fixedCents - p.subscriptionsCents }

    /// What a month adds to your balance when you spend the whole leisure budget and invest what the plan sets aside.
    static func net(_ p: MonthlyPlan) -> Int {
        p.incomeCents - p.fixedCents - max(p.pot(.leisure)?.cents ?? 0, p.subscriptionsCents) - (p.pot(.investing)?.cents ?? 0)
    }

    static func monthIndex(_ ym: String) -> Int {
        let p = ym.split(separator: "-")
        return (p.first.flatMap { Int($0) } ?? 0) * 12 + (p.count > 1 ? (Int(p[1]) ?? 1) : 1) - 1
    }

    public static func run(_ i: SimInput, changes all: [ScenarioChange], months horizon: Int = 60) -> SimResult {
        let changes = all.filter(\.isOn)
        let month0 = Day.month(i.today)
        let first = monthIndex(month0) + 1
        func sum(_ k: RecurringKind, without gone: Set<Int64>) -> Int {
            i.items.filter { $0.kind == k && !($0.id.map(gone.contains) ?? false) }.map(\.monthlyCents).reduce(0, +)
        }
        /// A change starting this month or earlier counts from next month.
        func start(_ c: ScenarioChange) -> Int { max(first, monthIndex(c.startMonth)) }
        func plan(at idx: Int) -> MonthlyPlan {
            let active = changes.filter { start($0) <= idx }
            let gone = Set(active.compactMap(\.replacesId))
            let income = sum(.income, without: gone) + active.map(\.monthlyIncomeCents).reduce(0, +)
            let fixed = sum(.fixed, without: gone) + active.map { c in
                c.monthlyCostCents + (idx - start(c) < c.loanMonths ? c.loanPaymentCents : 0)
            }.reduce(0, +)
            return Planner.makePlan(income: max(0, income), fixed: max(0, fixed), subscriptions: sum(.subscription, without: gone),
                                    targets: i.targets, accounts: i.accounts, goals: i.goals, balances: i.balances,
                                    holdings: i.holdings, settings: i.settings, today: i.today)
        }

        let baseline = plan(at: first - 1)
        let scenario = plan(at: changes.map(start).max() ?? first - 1)
        let baseNet = net(baseline)

        var points = [SimMonth(month: month0, baselineCents: i.cashCents, scenarioCents: i.cashCents)]
        var base = i.cashCents, sim = i.cashCents
        for step in 1...max(1, horizon) {
            let idx = first - 1 + step
            base += baseNet
            sim += changes.isEmpty ? baseNet : net(plan(at: idx))
            sim -= changes.filter { start($0) == idx }.map(\.upfrontCents).reduce(0, +)
            points.append(SimMonth(month: Day.add(months: step, toMonth: month0), baselineCents: base, scenarioCents: sim))
        }

        let upfront = changes.map(\.upfrontCents).reduce(0, +)
        var findings: [SimFinding] = []
        if !changes.isEmpty {
            let left = left(scenario)
            if left < 0 { findings.append(.overIncome(shortCents: -left)) }
            if let neg = points.first(where: { $0.scenarioCents < 0 }) { findings.append(.runsOut(month: neg.month)) }
            let t = Dictionary(uniqueKeysWithValues: i.targets.map { ($0.bucket, $0.targetPercent) })
            if scenario.incomeCents > 0 {
                let fixedPct = scenario.pot(.fixed)?.percent ?? 0, limit = t[.fixed] ?? 50
                if fixedPct > limit + 0.5 { findings.append(.fixedAboveLimit(percent: fixedPct, limit: limit)) }
                let savePct = scenario.pot(.savings)?.percent ?? 0, target = t[.savings] ?? 20
                if left >= 0, savePct < target - 0.5 { findings.append(.savingsBelowTarget(percent: savePct, target: target)) }
            }
            let core = scenario.fixedCents + scenario.subscriptionsCents
            if upfront > 0, core > 0, i.cashCents - upfront >= 0 {
                let covered = Double(i.cashCents - upfront) / Double(core)
                if covered < i.settings.bufferMonths { findings.append(.bufferThin(months: covered, wanted: i.settings.bufferMonths)) }
            }
        }
        return SimResult(baseline: baseline, scenario: scenario, months: points, upfrontCents: upfront,
                         lowest: points.dropFirst().min { $0.scenarioCents < $1.scenarioCents }, findings: findings)
    }
}

public extension Planner {
    func simInput(today: String = Dates.today()) throws -> SimInput {
        let items = try recurring(scope: .personal)
        let cash = try Analytics(db).netWorth(scope: .personal)
        return try db.writer.read { db in
            SimInput(items: items, targets: try SplitTarget.fetchAll(db), accounts: try Account.fetchAll(db),
                     goals: try Goal.order(Column("isBuffer").desc, Column("priority"), Column("name")).fetchAll(db),
                     balances: try Self.latestBalances(db), holdings: try Holding.fetchAll(db),
                     settings: try Self.loadSettings(db), cashCents: cash, today: today)
        }
    }
}

public extension AppDatabase {
    func scenarioChanges() throws -> [ScenarioChange] {
        try writer.read { db in try ScenarioChange.order(Column("startMonth"), Column("id")).fetchAll(db) }
    }

    func save(_ change: ScenarioChange) throws {
        var c = change
        try writer.write { db in try c.save(db) }
    }

    func deleteScenarioChange(id: Int64) throws {
        _ = try writer.write { db in try ScenarioChange.deleteOne(db, key: id) }
    }
}
