import Foundation
import GRDB

// MARK: - Records added in phase 2

public enum RecurringKind: String, Codable, CaseIterable, Identifiable, Sendable, DatabaseValueConvertible {
    case income, fixed, subscription
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .income: "Income"
        case .fixed: "Fixed cost"
        case .subscription: "Subscription"
        }
    }
    public var pluralLabel: String {
        switch self {
        case .income: "Income"
        case .fixed: "Fixed costs"
        case .subscription: "Subscriptions"
        }
    }
    /// Subscriptions are chosen spending, so they live in the leisure bucket.
    public var bucket: Bucket {
        switch self {
        case .income: .income
        case .fixed: .fixed
        case .subscription: .leisure
        }
    }
}

public enum Interval: String, Codable, CaseIterable, Identifiable, Sendable, DatabaseValueConvertible {
    case weekly, monthly, quarterly, yearly
    public var id: String { rawValue }
    public var label: String { rawValue.capitalized }
    public var perYear: Int {
        switch self {
        case .weekly: 52
        case .monthly: 12
        case .quarterly: 4
        case .yearly: 1
        }
    }
    /// Months per step, nil for weekly.
    var months: Int? {
        switch self {
        case .weekly: nil
        case .monthly: 1
        case .quarterly: 3
        case .yearly: 12
        }
    }
}

/// Something that repeats: salary, rent, Netflix. Entered by hand.
public struct RecurringItem: Codable, Identifiable, Hashable, Sendable, FetchableRecord, MutablePersistableRecord {
    public static let databaseTableName = "recurring"
    public var id: Int64?
    public var name: String
    /// Always positive; `kind` says whether it comes in or goes out.
    public var amountCents: Int
    public var kind: RecurringKind
    public var interval: Interval
    /// Any date on which it occurs ("yyyy-MM-dd"); other dates follow from the interval.
    public var anchorDate: String
    public var scope: Scope
    public var accountId: Int64?
    public var isActive: Bool
    /// Flagged as "could cancel".
    public var cancelCandidate: Bool
    /// Set when the amount is edited, so the app can show "went up by €3".
    public var previousAmountCents: Int?
    public var amountChangedAt: String?

    public init(id: Int64? = nil, name: String, amountCents: Int, kind: RecurringKind, interval: Interval = .monthly,
                anchorDate: String, scope: Scope = .personal, accountId: Int64? = nil, isActive: Bool = true,
                cancelCandidate: Bool = false, previousAmountCents: Int? = nil, amountChangedAt: String? = nil) {
        self.id = id; self.name = name; self.amountCents = abs(amountCents); self.kind = kind; self.interval = interval
        self.anchorDate = anchorDate; self.scope = scope; self.accountId = accountId; self.isActive = isActive
        self.cancelCandidate = cancelCandidate; self.previousAmountCents = previousAmountCents
        self.amountChangedAt = amountChangedAt
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }

    /// Average amount per month (yearly / 12, weekly × 52 / 12).
    public var monthlyCents: Int {
        switch interval {
        case .weekly: Int((Double(amountCents) * 52 / 12).rounded())
        case .monthly: amountCents
        case .quarterly: Int((Double(amountCents) / 3).rounded())
        case .yearly: Int((Double(amountCents) / 12).rounded())
        }
    }

    public var yearlyCents: Int {
        switch interval {
        case .weekly: amountCents * 52
        case .monthly: amountCents * 12
        case .quarterly: amountCents * 4
        case .yearly: amountCents
        }
    }

    /// Change versus the previous amount, in cents (positive = more expensive / more income).
    public var changeCents: Int? { previousAmountCents.map { amountCents - $0 } }

    /// All dates in [from, through] (inclusive ISO days) on which this item occurs.
    public func occurrences(from: String, through: String) -> [String] {
        guard let a = Day.date(anchorDate), let f = Day.date(from), let t = Day.date(through), f <= t else { return [] }
        let cal = Day.calendar
        var out: [String] = []
        if let step = interval.months {
            let monthsToStart = cal.dateComponents([.month], from: a, to: f).month ?? 0
            var k = Int((Double(monthsToStart) / Double(step)).rounded(.down)) - 1
            while true {
                guard let d = cal.date(byAdding: .month, value: k * step, to: a) else { break }
                if d > t { break }
                if d >= f { out.append(Day.string(d)) }
                k += 1
            }
        } else {
            let days = cal.dateComponents([.day], from: a, to: f).day ?? 0
            var k = Int((Double(days) / 7).rounded(.down)) - 1
            while true {
                guard let d = cal.date(byAdding: .day, value: k * 7, to: a) else { break }
                if d > t { break }
                if d >= f { out.append(Day.string(d)) }
                k += 1
            }
        }
        return out
    }

    public func nextDate(onOrAfter day: String) -> String? {
        guard let d = Day.date(day), let end = Day.calendar.date(byAdding: .day, value: 400, to: d) else { return nil }
        return occurrences(from: day, through: Day.string(end)).first
    }
}

public struct Goal: Codable, Identifiable, Hashable, Sendable, FetchableRecord, MutablePersistableRecord {
    public static let databaseTableName = "goal"
    public var id: Int64?
    public var name: String
    /// Ignored for the emergency buffer, whose target follows from your fixed costs.
    public var targetCents: Int
    public var deadline: String?
    /// When set, progress is that account's latest balance.
    public var accountId: Int64?
    /// Progress when no account is linked.
    public var savedCents: Int
    public var isBuffer: Bool
    /// Lower comes first when savings are shared out.
    public var priority: Int
    public var symbol: String
    /// Portfolio goals: "portfolio", "class:<assetClass>" or "holding:<id>". Nil = bank account or by hand.
    public var tracks: String?
    /// For a single-holding goal measured in units ("own 0,1 BTC") instead of euros.
    public var targetUnits: Double?

    public init(id: Int64? = nil, name: String, targetCents: Int, deadline: String? = nil, accountId: Int64? = nil,
                savedCents: Int = 0, isBuffer: Bool = false, priority: Int = 10, symbol: String = "flag",
                source: GoalSource? = nil, targetUnits: Double? = nil) {
        self.id = id; self.name = name; self.targetCents = targetCents; self.deadline = deadline
        self.accountId = accountId; self.savedCents = savedCents; self.isBuffer = isBuffer
        self.priority = priority; self.symbol = symbol; self.targetUnits = targetUnits
        if let source { self.source = source }
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }

    /// Where the goal's progress comes from.
    public var source: GoalSource {
        get {
            if let t = tracks {
                if t == "portfolio" { return .portfolio }
                if t.hasPrefix("class:"), let c = AssetClass(rawValue: String(t.dropFirst(6))) { return .assetClass(c) }
                if t.hasPrefix("holding:"), let id = Int64(t.dropFirst(8)) { return .holding(id) }
            }
            return accountId.map(GoalSource.account) ?? .manual
        }
        set {
            switch newValue {
            case .manual: tracks = nil; accountId = nil
            case .account(let id): tracks = nil; accountId = id
            case .portfolio: tracks = "portfolio"; accountId = nil
            case .assetClass(let c): tracks = "class:\(c.rawValue)"; accountId = nil
            case .holding(let id): tracks = "holding:\(id)"; accountId = nil
            }
            if case .holding = newValue {} else { targetUnits = nil }
        }
    }

    public var isPortfolioGoal: Bool {
        switch source {
        case .portfolio, .assetClass, .holding: true
        default: false
        }
    }
}

public enum GoalSource: Hashable, Sendable {
    case manual
    case account(Int64)
    case portfolio
    case assetClass(AssetClass)
    case holding(Int64)
}

/// One month of business figures (bunq), entered by hand. Amounts exclude VAT.
public struct BusinessMonth: Codable, Identifiable, Hashable, Sendable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "businessMonth"
    /// "yyyy-MM"
    public var month: String
    public var revenueCents: Int
    public var vatCollectedCents: Int
    public var costsCents: Int
    public var vatPaidCents: Int
    public var ownerDrawCents: Int
    public var id: String { month }

    public init(month: String, revenueCents: Int = 0, vatCollectedCents: Int = 0, costsCents: Int = 0,
                vatPaidCents: Int = 0, ownerDrawCents: Int = 0) {
        self.month = month; self.revenueCents = revenueCents; self.vatCollectedCents = vatCollectedCents
        self.costsCents = costsCents; self.vatPaidCents = vatPaidCents; self.ownerDrawCents = ownerDrawCents
    }
}

/// Small key/value settings.
public struct PlanSettings: Sendable, Equatable {
    /// Emergency buffer size, in months of fixed costs + subscriptions.
    public var bufferMonths: Double = 3
    /// Share of business profit to put aside for income tax.
    public var incomeTaxPercent: Double = 37
    /// Legal form of the business. Matters for e.g. the deposit guarantee (eenmanszaak money counts with private money).
    public var businessForm: BusinessForm = .eenmanszaak
    /// With a fiscal partner, box 3 amounts (tax-free amount, debt threshold) double and assets are counted together.
    public var hasFiscalPartner: Bool = false
    /// Year you were born, for the shares / bonds rule. nil = not filled in.
    public var birthYear: Int? = nil

    /// "Your age in bonds": the share of what you invest that goes to bonds; the rest goes to shares.
    public func bondPercent(today: String = Dates.today()) -> Int? {
        guard let birthYear, let year = Int(today.prefix(4)), birthYear > 1900, birthYear <= year else { return nil }
        return min(100, year - birthYear)
    }

    /// Splits an amount to invest into (bonds, shares) by that rule.
    public func investmentMix(cents: Int, today: String = Dates.today()) -> (bondsCents: Int, sharesCents: Int)? {
        guard let p = bondPercent(today: today) else { return nil }
        let bonds = Int((Double(cents) * Double(p) / 100).rounded())
        return (bonds, cents - bonds)
    }

    public init(bufferMonths: Double = 3, incomeTaxPercent: Double = 37, businessForm: BusinessForm = .eenmanszaak,
                hasFiscalPartner: Bool = false) {
        self.bufferMonths = bufferMonths; self.incomeTaxPercent = incomeTaxPercent; self.businessForm = businessForm
        self.hasFiscalPartner = hasFiscalPartner
    }
}

public enum BusinessForm: Int, CaseIterable, Identifiable, Sendable {
    case none = 0, eenmanszaak = 1, vof = 2, bv = 3
    public var id: Int { rawValue }
    public var label: String {
        switch self {
        case .none: "No business"
        case .eenmanszaak: "Eenmanszaak (sole trader)"
        case .vof: "VOF (partnership)"
        case .bv: "BV (private limited company)"
        }
    }
    /// For the Dutch deposit guarantee, only an eenmanszaak's business money is added to the owner's private money.
    public var sharesDepositGuaranteeWithOwner: Bool { self == .eenmanszaak }
}

// MARK: - Day helpers

public enum Day {
    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
        return c
    }()

    public static func date(_ s: String) -> Date? { Dates.iso.date(from: s) }
    public static func string(_ d: Date) -> String { Dates.iso.string(from: d) }

    public static func add(days: Int, to s: String) -> String {
        guard let d = date(s), let r = calendar.date(byAdding: .day, value: days, to: d) else { return s }
        return string(r)
    }

    public static func add(months: Int, toMonth ym: String) -> String {
        guard let d = date(ym + "-01"), let r = calendar.date(byAdding: .month, value: months, to: d) else { return ym }
        return String(string(r).prefix(7))
    }

    public static func lastDay(ofMonth ym: String) -> String {
        add(days: -1, to: add(months: 1, toMonth: ym) + "-01")
    }

    public static func month(_ s: String) -> String { String(s.prefix(7)) }

    /// Days from `a` to `b` (negative when b is earlier).
    public static func daysBetween(_ a: String, _ b: String) -> Int {
        guard let x = date(a), let y = date(b) else { return 0 }
        return calendar.dateComponents([.day], from: x, to: y).day ?? 0
    }

    /// Whole months from `from` (yyyy-MM-dd) until `to`, at least 1.
    public static func monthsBetween(_ from: String, _ to: String) -> Int {
        guard let f = date(from), let t = date(to) else { return 1 }
        return max(1, (calendar.dateComponents([.month], from: f, to: t).month ?? 0))
    }
}

// MARK: - Plan output

public struct Pot: Identifiable, Sendable, Equatable {
    public var bucket: Bucket
    public var cents: Int
    public var percent: Double
    public var target: SplitTarget?
    public var account: Account?
    public var status: BucketShare.Status
    public var id: String { bucket.rawValue }
}

public struct GoalProgress: Identifiable, Sendable, Equatable {
    public var goal: Goal
    public var targetCents: Int
    public var savedCents: Int
    /// Needed per month to hit the deadline, nil without a deadline.
    public var monthlyNeededCents: Int?
    /// What the plan puts towards it each month.
    public var allocatedCents: Int
    /// Months until full at the allocated pace, nil when not funded.
    public var monthsToGo: Int?
    /// Name of the goal on the same source that is filled first; this one gets nothing until that one is reached.
    public var waitsFor: String? = nil
    public var id: Int64 { goal.id ?? -1 }
    public var fraction: Double { targetCents > 0 ? min(1, Double(savedCents) / Double(targetCents)) : 0 }
    public var remainingCents: Int { max(0, targetCents - savedCents) }
    public var isOnTrack: Bool {
        guard let need = monthlyNeededCents else { return true }
        return allocatedCents >= need || remainingCents == 0
    }
}

public struct MonthlyPlan: Sendable, Equatable {
    public var incomeCents: Int
    public var fixedCents: Int
    public var subscriptionsCents: Int
    public var pots: [Pot]
    public var goals: [GoalProgress]
    /// Savings left after every goal got what it needs.
    public var unallocatedSavingsCents: Int
    public var bufferMonthsCovered: Double?
    public var warnings: [String]

    public func pot(_ b: Bucket) -> Pot? { pots.first { $0.bucket == b } }
    public var buffer: GoalProgress? { goals.first { $0.goal.isBuffer } }
    /// Leisure money left after subscriptions.
    public var freeLeisureCents: Int { max(0, (pot(.leisure)?.cents ?? 0) - subscriptionsCents) }
}

public struct ForecastMonth: Identifiable, Sendable, Equatable {
    public var month: String
    public var incomeCents: Int
    public var fixedCents: Int
    public var subscriptionsCents: Int
    /// Planned variable leisure (from the monthly plan).
    public var variableCents: Int
    public var id: String { month }
    public var outCents: Int { fixedCents + subscriptionsCents + variableCents }
    public var leftCents: Int { incomeCents - outCents }
}

public struct Occurrence: Identifiable, Sendable, Equatable {
    public var item: RecurringItem
    public var date: String
    public var id: String { "\(item.id ?? 0)-\(date)" }
}

public struct BusinessSummary: Sendable, Equatable {
    public var revenueCents = 0
    public var costsCents = 0
    public var vatCollectedCents = 0
    public var vatPaidCents = 0
    public var ownerDrawCents = 0
    public var incomeTaxPercent: Double = 37

    public init(_ months: [BusinessMonth], incomeTaxPercent: Double) {
        self.incomeTaxPercent = incomeTaxPercent
        for m in months {
            revenueCents += m.revenueCents; costsCents += m.costsCents
            vatCollectedCents += m.vatCollectedCents; vatPaidCents += m.vatPaidCents
            ownerDrawCents += m.ownerDrawCents
        }
    }

    public var profitCents: Int { revenueCents - costsCents }
    /// VAT owed to the Belastingdienst (can be negative = refund).
    public var vatToReserveCents: Int { vatCollectedCents - vatPaidCents }
    public var incomeTaxReserveCents: Int { max(0, Int((Double(profitCents) * incomeTaxPercent / 100).rounded())) }
    /// Profit after the tax reserve, minus what you already took out.
    public var safeToDrawCents: Int { profitCents - incomeTaxReserveCents - ownerDrawCents }
}

// MARK: - Planner

public struct Planner: Sendable {
    let db: AppDatabase
    public init(_ db: AppDatabase) { self.db = db }

    public func recurring(scope: Scope?, activeOnly: Bool = true) throws -> [RecurringItem] {
        try db.writer.read { db in
            var r = RecurringItem.order(Column("kind"), Column("name"))
            if let scope { r = r.filter(Column("scope") == scope.rawValue) }
            if activeOnly { r = r.filter(Column("isActive") == true) }
            return try r.fetchAll(db)
        }
    }

    public func settings() throws -> PlanSettings {
        try db.writer.read { db in try Self.loadSettings(db) }
    }

    static func loadSettings(_ db: Database) throws -> PlanSettings {
        var s = PlanSettings()
        let rows = try Row.fetchAll(db, sql: "SELECT key, value FROM setting")
        for r in rows {
            let key: String = r["key"]; let v: Double = r["value"]
            switch key {
            case "bufferMonths": s.bufferMonths = v
            case "incomeTaxPercent": s.incomeTaxPercent = v
            case "businessForm": s.businessForm = BusinessForm(rawValue: Int(v)) ?? .eenmanszaak
            case "fiscalPartner": s.hasFiscalPartner = v != 0
            case "birthYear": s.birthYear = v > 0 ? Int(v) : nil
            default: break
            }
        }
        return s
    }

    /// The monthly split for a typical month in the personal scope, from your recurring items.
    public func plan() throws -> MonthlyPlan {
        let items = try recurring(scope: .personal)
        let income = items.filter { $0.kind == .income }.map(\.monthlyCents).reduce(0, +)
        let fixed = items.filter { $0.kind == .fixed }.map(\.monthlyCents).reduce(0, +)
        let subs = items.filter { $0.kind == .subscription }.map(\.monthlyCents).reduce(0, +)
        let (targets, accounts, goals, settings, balances, holdings) = try db.writer.read { db in
            (try SplitTarget.fetchAll(db), try Account.fetchAll(db),
             try Goal.order(Column("isBuffer").desc, Column("priority"), Column("name")).fetchAll(db),
             try Self.loadSettings(db), try Self.latestBalances(db), try Holding.fetchAll(db))
        }
        return Self.makePlan(income: income, fixed: fixed, subscriptions: subs, targets: targets, accounts: accounts,
                             goals: goals, balances: balances, holdings: holdings, settings: settings, today: Dates.today())
    }

    static func latestBalances(_ db: Database) throws -> [Int64: Int] {
        let rows = try Row.fetchAll(db, sql: """
            SELECT b.accountId, b.amountCents FROM balance b
            WHERE b.id = (SELECT b2.id FROM balance b2 WHERE b2.accountId = b.accountId
                          ORDER BY b2.date DESC, b2.isManual DESC, b2.id DESC LIMIT 1)
            """)
        return Dictionary(uniqueKeysWithValues: rows.map { ($0["accountId"], $0["amountCents"]) })
    }

    /// Pure split logic, unit tested.
    static func makePlan(income: Int, fixed: Int, subscriptions: Int, targets: [SplitTarget], accounts: [Account],
                         goals: [Goal], balances: [Int64: Int], holdings: [Holding] = [], settings: PlanSettings,
                         today: String) -> MonthlyPlan {
        let t = Dictionary(uniqueKeysWithValues: targets.map { ($0.bucket, $0) })
        func pct(_ b: Bucket, _ fallback: Double) -> Double { t[b]?.targetPercent ?? fallback }
        func share(_ p: Double) -> Int { Int((Double(income) * p / 100).rounded()) }
        var warnings: [String] = []

        // Savings and investments are what you set (an amount, or a share of income until you do).
        let savingsGoal = max(0, t[.savings]?.amountCents ?? share(pct(.savings, 20)))
        let investingGoal = max(0, t[.investing]?.amountCents ?? share(pct(.investing, 5)))
        var savings = savingsGoal, investing = investingGoal
        // Leisure is whatever is left.
        var leisure = income - fixed - savings - investing
        if leisure < subscriptions {
            // Not even room for the subscriptions you already pay: take it from investing, then savings.
            var gap = subscriptions - leisure
            let fromInvesting = min(investing, gap); investing -= fromInvesting; gap -= fromInvesting
            let fromSavings = min(savings, gap); savings -= fromSavings; gap -= fromSavings
            leisure = subscriptions - gap
            if gap > 0 { warnings.append("Fixed costs and subscriptions are more than your income.") }
        }
        if income > 0, Double(fixed) / Double(income) * 100 > pct(.fixed, 50) {
            warnings.append("Fixed costs take \(Int((Double(fixed) / Double(income) * 100).rounded()))% of income — above the \(Int(pct(.fixed, 50)))% limit.")
        }
        if leisure > 0, Double(subscriptions) > Double(leisure) * 0.4 {
            warnings.append("Subscriptions use more than 40% of your leisure budget.")
        }

        func percentOf(_ c: Int) -> Double { income > 0 ? Double(c) / Double(income) * 100 : 0 }
        func account(_ b: Bucket) -> Account? {
            guard let id = t[b]?.linkedAccountId else { return nil }
            return accounts.first { $0.id == id }
        }
        func status(_ b: Bucket, _ p: Double) -> BucketShare.Status {
            guard income > 0 else { return .unknown }
            switch b {
            // On target when the full amount you set fits.
            case .savings: return savings >= savingsGoal ? .good : .over
            case .investing: return investing >= investingGoal ? .good : .over
            // Leisure has no target: it's fine as long as something is left after subscriptions.
            case .leisure: return leisure > subscriptions ? .good : (leisure == subscriptions && savings >= savingsGoal && investing >= investingGoal ? .warning : .over)
            default: return BucketShare(bucket: b, cents: 0, percentOfIncome: p, target: t[b]).status
            }
        }
        let pots: [Pot] = [
            Pot(bucket: .fixed, cents: fixed, percent: percentOf(fixed), target: t[.fixed], account: account(.fixed),
                status: status(.fixed, percentOf(fixed))),
            Pot(bucket: .leisure, cents: leisure, percent: percentOf(leisure), target: t[.leisure],
                account: account(.leisure), status: status(.leisure, percentOf(leisure))),
            Pot(bucket: .savings, cents: savings, percent: percentOf(savings), target: t[.savings],
                account: account(.savings), status: status(.savings, percentOf(savings))),
            Pot(bucket: .investing, cents: investing, percent: percentOf(investing), target: t[.investing],
                account: account(.investing), status: status(.investing, percentOf(investing))),
        ]

        // Share savings out: buffer first, then goals by priority.
        var left = savings
        var progress: [GoalProgress] = []
        let monthlyCore = fixed + subscriptions
        var bufferMonths: Double?
        // Goals on the same source (one account, the portfolio, one holding) are filled one at a time, in order.
        var activeOn: [GoalSource: String] = [:]
        // An account's balance is counted once: it fills the first goal on that account, what's over goes to the next.
        var unclaimed = balances
        var goalsLeftOn: [Int64: Int] = [:]
        for g in goals { if case .account(let id) = g.source { goalsLeftOn[id, default: 0] += 1 } }
        for g in goals {
            var saved: Int
            var target = g.isBuffer ? Int((Double(monthlyCore) * settings.bufferMonths).rounded()) : g.targetCents
            switch g.source {
            case .manual: saved = g.savedCents
            case .account(let id): saved = balances[id] ?? g.savedCents
            case .portfolio: saved = holdings.map(\.valueCents).reduce(0, +)
            case .assetClass(let c): saved = holdings.filter { $0.assetClass == c }.map(\.valueCents).reduce(0, +)
            case .holding(let id):
                let h = holdings.first { $0.id == id }
                saved = h?.valueCents ?? 0
                // A target in units is valued at today's price.
                if let units = g.targetUnits, let h { target = Int((units * Double(h.priceCents)).rounded()) }
            }
            if case .account(let id) = g.source, let pool = unclaimed[id] {
                goalsLeftOn[id, default: 1] -= 1
                // The last goal on the account shows everything that's left, also above its target.
                saved = goalsLeftOn[id] == 0 ? pool : min(max(0, pool), target)
                unclaimed[id] = pool - saved
            }
            let remaining = max(0, target - saved)
            let needed: Int? = g.deadline.map { remaining == 0 ? 0 : Int((Double(remaining) / Double(Day.monthsBetween(today, $0))).rounded(.up)) }
            let waitsFor = g.source == .manual || remaining == 0 ? nil : activeOn[g.source]
            if g.source != .manual, remaining > 0, waitsFor == nil { activeOn[g.source] = g.name }
            let wants = waitsFor != nil ? 0 : (g.isBuffer ? remaining : min(remaining, needed ?? remaining))
            let give = min(left, wants)
            left -= give
            let months: Int? = remaining == 0 ? 0 : (give > 0 ? Int((Double(remaining) / Double(give)).rounded(.up)) : nil)
            progress.append(GoalProgress(goal: g, targetCents: target, savedCents: saved, monthlyNeededCents: needed,
                                         allocatedCents: give, monthsToGo: months, waitsFor: waitsFor))
            if g.isBuffer, monthlyCore > 0 { bufferMonths = Double(saved) / Double(monthlyCore) }
        }
        // Goals without a deadline share whatever is left, in order.
        for i in progress.indices where left > 0 && progress[i].goal.deadline == nil && !progress[i].goal.isBuffer && progress[i].waitsFor == nil {
            let extra = min(left, progress[i].remainingCents - progress[i].allocatedCents)
            guard extra > 0 else { continue }
            progress[i].allocatedCents += extra
            left -= extra
            progress[i].monthsToGo = Int((Double(progress[i].remainingCents) / Double(progress[i].allocatedCents)).rounded(.up))
        }
        return MonthlyPlan(incomeCents: income, fixedCents: fixed, subscriptionsCents: subscriptions, pots: pots,
                           goals: progress, unallocatedSavingsCents: left, bufferMonthsCovered: bufferMonths,
                           warnings: warnings)
    }

    /// Month by month: what comes in and what goes out, using real due dates (so yearly bills show up as spikes).
    public func forecast(scope: Scope?, from month: String, months: Int = 12) throws -> [ForecastMonth] {
        let items = try recurring(scope: scope)
        let plan = try plan()
        let variable = scope == .business ? 0 : plan.freeLeisureCents
        return (0..<months).map { i in
            let m = Day.add(months: i, toMonth: month)
            let first = m + "-01", last = Day.lastDay(ofMonth: m)
            func total(_ k: RecurringKind) -> Int {
                items.filter { $0.kind == k }.map { $0.amountCents * $0.occurrences(from: first, through: last).count }
                    .reduce(0, +)
            }
            return ForecastMonth(month: m, incomeCents: total(.income), fixedCents: total(.fixed),
                                 subscriptionsCents: total(.subscription), variableCents: variable)
        }
    }

    public func upcoming(scope: Scope?, from: String, days: Int) throws -> [Occurrence] {
        let through = Day.add(days: days, to: from)
        return try recurring(scope: scope).filter { $0.amountCents > 0 }.flatMap { item in
            item.occurrences(from: from, through: through).map { Occurrence(item: item, date: $0) }
        }
        .sorted { ($0.date, $0.item.name) < ($1.date, $1.item.name) }
    }

    /// Items whose amount changed in the last `days` days.
    public func recentChanges(scope: Scope?, days: Int = 90) throws -> [RecurringItem] {
        let since = Day.add(days: -days, to: Dates.today())
        return try recurring(scope: scope).filter {
            ($0.amountChangedAt ?? "") >= since && $0.changeCents != nil && $0.changeCents != 0
        }
    }

    public func businessMonths() throws -> [BusinessMonth] {
        try db.writer.read { db in try BusinessMonth.order(Column("month").desc).fetchAll(db) }
    }
}

// MARK: - Mutations

public extension AppDatabase {
    func save(_ item: RecurringItem) throws {
        var item = item
        try writer.write { db in
            if let id = item.id, let old = try RecurringItem.fetchOne(db, key: id), old.amountCents != item.amountCents,
               old.amountCents != 0 {  // going from €0 (a planned stream) to a real amount isn't a price change
                item.previousAmountCents = old.amountCents
                item.amountChangedAt = Dates.today()
            }
            try item.save(db)
        }
    }

    func deleteRecurring(id: Int64) throws {
        _ = try writer.write { db in try RecurringItem.deleteOne(db, key: id) }
    }

    /// Only one goal can be the emergency buffer; marking one unmarks the others.
    func save(_ goal: Goal) throws {
        var goal = goal
        try writer.write { db in
            try goal.save(db)
            if goal.isBuffer {
                try db.execute(sql: "UPDATE goal SET isBuffer = 0 WHERE id != ?", arguments: [goal.id])
            }
        }
    }

    func deleteGoal(id: Int64) throws {
        _ = try writer.write { db in try Goal.deleteOne(db, key: id) }
    }

    func save(_ month: BusinessMonth) throws {
        try writer.write { db in try month.save(db) }
    }

    func deleteBusinessMonth(_ month: String) throws {
        _ = try writer.write { db in try BusinessMonth.deleteOne(db, key: month) }
    }

    func save(_ settings: PlanSettings) throws {
        try writer.write { db in
            for (k, v) in [("bufferMonths", settings.bufferMonths), ("incomeTaxPercent", settings.incomeTaxPercent),
                           ("businessForm", Double(settings.businessForm.rawValue)),
                           ("fiscalPartner", settings.hasFiscalPartner ? 1 : 0),
                           ("birthYear", Double(settings.birthYear ?? 0))] {
                try db.execute(sql: "INSERT OR REPLACE INTO setting (key, value) VALUES (?, ?)", arguments: [k, v])
            }
        }
    }

    func splitTargets() throws -> [SplitTarget] {
        try writer.read { db in try SplitTarget.fetchAll(db) }
    }

    func save(_ targets: [SplitTarget]) throws {
        try writer.write { db in for t in targets { try t.save(db) } }
    }

    @discardableResult
    func addAccount(name: String, institution: Institution, scope: Scope, isLiability: Bool = false,
                    interestRate: Double? = nil, balanceCents: Int? = nil) throws -> Account {
        try writer.write { db in
            var a = Account(name: name, institution: institution, identifier: "manual:\(UUID().uuidString)",
                            scope: scope, isLiability: isLiability, interestRate: interestRate)
            try a.insert(db)
            if let balanceCents {
                var b = BalanceSnapshot(accountId: a.id!, date: Dates.today(), amountCents: balanceCents, isManual: true)
                try b.insert(db)
            }
            return a
        }
    }

    func deleteAccount(id: Int64) throws {
        _ = try writer.write { db in try Account.deleteOne(db, key: id) }
    }

    /// A hand-logged expense or income.
    func logTransaction(accountId: Int64, date: String, amountCents: Int, description: String, categoryId: Int64?) throws {
        try writer.write { db in
            var t = BankTransaction(accountId: accountId, date: date, amountCents: amountCents,
                                    counterpartyName: description, counterpartyIBAN: nil, details: "",
                                    categoryId: categoryId, categorySource: categoryId == nil ? .none : .manual,
                                    importHash: "manual:\(UUID().uuidString)")
            try t.insert(db)
        }
    }

    func deleteTransaction(id: Int64) throws {
        _ = try writer.write { db in try BankTransaction.deleteOne(db, key: id) }
    }
}
