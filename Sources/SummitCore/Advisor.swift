import Foundation

/// A recommendation shown under "Heads up" on the overview.
public struct Tip: Identifiable, Sendable, Equatable {
    public enum Category: String, Sendable, CaseIterable {
        case changes, subscriptions, expenses, bank, split, goals, business, portfolio
        public var label: String {
            switch self {
            case .changes: "Price change"
            case .subscriptions: "Subscription"
            case .expenses: "Fixed cost"
            case .bank: "Bank"
            case .split: "Split"
            case .goals: "Goal"
            case .business: "Business"
            case .portfolio: "Portfolio"
            }
        }
    }
    public enum Level: Int, Sendable, Comparable {
        case warning = 0, saving = 1, idea = 2
        public static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue }
    }

    /// Stable, so a dismissed tip stays dismissed (until the underlying facts change).
    public var id: String
    public var category: Category
    public var level: Level
    public var title: String
    public var detail: String
    /// Rough yearly effect in cents, when it can be computed from your own numbers.
    public var yearlyCents: Int?

    public init(id: String, category: Category, level: Level, title: String, detail: String, yearlyCents: Int? = nil) {
        self.id = id; self.category = category; self.level = level; self.title = title; self.detail = detail
        self.yearlyCents = yearlyCents
    }
}

/// VAT and income tax that should stay on the business account.
public struct BusinessReserves: Sendable, Equatable {
    public var openVatCents: Int
    public var incomeTaxCents: Int
    public var totalCents: Int { openVatCents + incomeTaxCents }
    public var currentQuarter: Int

    public init(months: [BusinessMonth], settings: PlanSettings, today: String) {
        let year = String(today.prefix(4))
        currentQuarter = ((Int(today.dropFirst(5).prefix(2)) ?? 1) - 1) / 3 + 1
        func quarter(_ m: String) -> Int { ((Int(m.suffix(2)) ?? 1) - 1) / 3 + 1 }
        func due(_ q: Int) -> String { Day.lastDay(ofMonth: Day.add(months: q * 3, toMonth: "\(year)-01")) }
        let q = currentQuarter
        let open = months.filter { m in
            m.month.hasPrefix(year) && (quarter(m.month) == q || (quarter(m.month) == q - 1 && due(q - 1) >= today))
        }
        openVatCents = BusinessSummary(open, incomeTaxPercent: settings.incomeTaxPercent).vatToReserveCents
        incomeTaxCents = BusinessSummary(months.filter { $0.month.hasPrefix(year) },
                                         incomeTaxPercent: settings.incomeTaxPercent).incomeTaxReserveCents
    }
}

public struct AdvisorInput: Sendable {
    public var plan: MonthlyPlan
    public var items: [RecurringItem]
    public var balances: [AccountBalance]
    public var holdings: [Holding]
    public var reserves: BusinessReserves?
    public var today: String
    public var businessForm: BusinessForm
    public var facts: Facts

    public init(plan: MonthlyPlan, items: [RecurringItem], balances: [AccountBalance], holdings: [Holding],
                reserves: BusinessReserves?, today: String, businessForm: BusinessForm = .eenmanszaak, facts: Facts = .bundled) {
        self.plan = plan; self.items = items; self.balances = balances; self.holdings = holdings
        self.reserves = reserves; self.today = today; self.businessForm = businessForm; self.facts = facts
    }
}

public enum Advisor {
    public static func tips(_ db: AppDatabase, today: String = Dates.today()) throws -> [Tip] {
        let p = Planner(db)
        let months = try p.businessMonths()
        let settings = try p.settings()
        let input = AdvisorInput(
            plan: try p.plan(), items: try p.recurring(scope: nil), balances: try Analytics(db).balances(scope: nil),
            holdings: try db.holdings(),
            reserves: months.isEmpty ? nil : BusinessReserves(months: months, settings: settings, today: today),
            today: today, businessForm: settings.businessForm, facts: try KnowledgeStore(db).facts())
        let dismissed = try db.dismissedTips()
        return tips(input).filter { !dismissed.contains($0.id) }
    }

    // MARK: Rules

    /// All rules, sorted: warnings first, then the biggest savings.
    public static func tips(_ i: AdvisorInput) -> [Tip] {
        var out: [Tip] = []
        out += priceChanges(i)
        out += subscriptionTips(i)
        out += expenseTips(i)
        out += bankTips(i)
        out += bankRuleTips(i)
        out += splitTips(i)
        out += goalTips(i)
        out += businessTips(i)
        out += portfolioTips(i)
        return out.enumerated().sorted { a, b in
            (a.element.level, -(a.element.yearlyCents ?? 0), a.offset) < (b.element.level, -(b.element.yearlyCents ?? 0), b.offset)
        }.map(\.element)
    }

    static func priceChanges(_ i: AdvisorInput) -> [Tip] {
        let since = Day.add(days: -90, to: i.today)
        return i.items.compactMap { item in
            guard let d = item.changeCents, d != 0, (item.amountChangedAt ?? "") >= since else { return nil }
            let per = item.interval == .monthly ? "month" : item.interval.label.lowercased()
            let yearly = d * item.interval.perYear
            if item.kind == .income {
                return Tip(id: "change-\(item.id ?? 0)-\(item.amountChangedAt ?? "")", category: .changes, level: d > 0 ? .idea : .warning,
                           title: "\(item.name) \(d > 0 ? "went up" : "went down")",
                           detail: "Now \(euro(item.amountCents)) per \(per) (\(d > 0 ? "+" : "−")\(euro(abs(d)))). Your split has been updated.",
                           yearlyCents: nil)
            }
            return Tip(id: "change-\(item.id ?? 0)-\(item.amountChangedAt ?? "")", category: .changes, level: d > 0 ? .warning : .idea,
                       title: "\(item.name) \(d > 0 ? "got more expensive" : "got cheaper")",
                       detail: d > 0
                           ? "Up \(euro(d)) to \(euro(item.amountCents)) per \(per). Worth a call: providers often have a retention offer, or compare and switch."
                           : "Down \(euro(-d)) to \(euro(item.amountCents)) per \(per).",
                       yearlyCents: d > 0 ? abs(yearly) : nil)
        }
    }

    /// Known services and what usually makes them cheaper. No prices: those change too often to hard-code.
    static let subscriptionAdvice: [(keys: [String], title: String, detail: String)] = [
        (["netflix"], "Netflix: cheaper plan or extra member",
         "Netflix has a cheaper plan with ads. Sharing with someone outside your home? An extra-member slot costs less than two separate accounts."),
        (["spotify"], "Spotify: split a Duo or Family plan",
         "Two people on Spotify Duo, or up to six on Family, pay less each than separate Individual plans."),
        (["disney"], "Disney+: pay yearly",
         "Disney+ offers yearly billing, which works out cheaper than paying every month."),
        (["basic-fit", "basic fit"], "Basic-Fit: commit for a year",
         "Flexible Basic-Fit memberships cost more per four weeks than a yearly contract. If you go regularly, the yearly option is cheaper."),
        (["icloud"], "iCloud+: check Apple One",
         "Apple One bundles iCloud+ with Music, TV+ and Arcade. Only worth it if you'd pay for at least two of those anyway."),
        (["chatgpt", "openai"], "ChatGPT: check you still need Plus",
         "If you used it lightly last month, the free tier may be enough. You can downgrade and upgrade again any time."),
        (["adobe"], "Adobe: switch plan type",
         "Adobe's yearly plan (billed monthly) is cheaper than month-to-month. Only need Photoshop and Lightroom? The Photography plan costs a fraction of the full suite."),
        (["youtube"], "YouTube Premium: share with Family",
         "YouTube Premium Family covers up to five people in your household for less than two individual plans."),
        (["amazon", "prime"], "Prime: check how often you order",
         "If you mostly use Prime for delivery, add up last year's orders: free-delivery thresholds may cover you without it."),
    ]
    static let streamingKeys = ["netflix", "disney", "videoland", "hbo", "max", "viaplay", "skyshowtime", "prime video",
                                "apple tv", "paramount", "npo plus", "ziggo movies"]

    static func subscriptionTips(_ i: AdvisorInput) -> [Tip] {
        let subs = i.items.filter { $0.kind == .subscription && $0.isActive }
        var out: [Tip] = []
        let cancel = subs.filter(\.cancelCandidate)
        if !cancel.isEmpty {
            let total = cancel.map(\.yearlyCents).reduce(0, +)
            out.append(Tip(id: "cancel-" + cancel.compactMap { $0.id.map(String.init) }.joined(separator: ","),
                           category: .subscriptions, level: .saving, title: "Cancel what you marked",
                           detail: "\(list(cancel.map(\.name))): you marked \(cancel.count == 1 ? "it" : "them") as cancel candidates. Cancelling saves \(euro(total)) a year.",
                           yearlyCents: total))
        }
        for s in subs where !s.cancelCandidate {
            let name = s.name.lowercased()
            if let advice = subscriptionAdvice.first(where: { $0.keys.contains { name.contains($0) } }) {
                out.append(Tip(id: "sub-\(s.id ?? 0)-\(advice.keys[0])", category: .subscriptions, level: .idea,
                               title: advice.title, detail: advice.detail + " You pay \(euro(s.yearlyCents)) a year now."))
            }
        }
        let streaming = subs.filter { s in streamingKeys.contains { s.name.lowercased().contains($0) } }
        if streaming.count >= 2 {
            let total = streaming.map(\.yearlyCents).reduce(0, +)
            out.append(Tip(id: "streaming-\(streaming.count)", category: .subscriptions, level: .saving,
                           title: "Rotate your streaming services",
                           detail: "You pay for \(list(streaming.map(\.name))). Keeping one at a time and switching every few months roughly halves the \(euro(total)) a year.",
                           yearlyCents: total / 2))
        }
        let monthlyBilled = subs.filter { $0.interval == .monthly && $0.amountCents >= 1000 && !$0.cancelCandidate }
        if monthlyBilled.count >= 2 {
            out.append(Tip(id: "annual-billing", category: .subscriptions, level: .idea, title: "Ask about yearly billing",
                           detail: "\(list(monthlyBilled.map(\.name))) bill monthly. Many services give one or two months free when you pay a year up front."))
        }
        return out
    }

    static func expenseTips(_ i: AdvisorInput) -> [Tip] {
        let fixed = i.items.filter { $0.kind == .fixed && $0.isActive && $0.scope == .personal }
        var out: [Tip] = []
        func find(_ keys: [String]) -> RecurringItem? {
            fixed.first { f in keys.contains { f.name.lowercased().contains($0) } }
        }
        let month = Int(i.today.dropFirst(5).prefix(2)) ?? 1
        if month >= 11, let h = find(["zilveren kruis", "cz ", "vgz", "menzis", "zorg", "health", "ohra", "fbto", "dsw", "univé", "unive", "interpolis", "a.s.r"]) {
            out.append(Tip(id: "health-switch-\(i.today.prefix(4))", category: .expenses, level: .saving,
                           title: "Health insurance: switch window is open",
                           detail: "You can change health insurer until 31 December for next year. Compare the basic premium, check whether you really use your aanvullende cover, and consider a higher eigen risico if you rarely see a doctor. You pay \(euro(h.yearlyCents)) a year for \(h.name)."))
        }
        if let e = find(["vattenfall", "eneco", "essent", "energ", "greenchoice", "vandebron", "engie", "oxxio", "budget energie", "gas"]) {
            out.append(Tip(id: "energy-\(e.id ?? 0)", category: .expenses, level: .idea, title: "Energy: compare before your term ends",
                           detail: "Switching energy supplier is free and the new supplier arranges it. Compare fixed and variable contracts about a month before your current term ends. \(e.name) costs \(euro(e.yearlyCents)) a year."))
        }
        if let n = find(["ziggo", "kpn", "odido", "delta", "internet", "glasvezel"]), !n.name.lowercased().contains("phone") {
            out.append(Tip(id: "internet-\(n.id ?? 0)", category: .expenses, level: .idea, title: "Internet: ask for a retention offer",
                           detail: "New-customer deals are usually cheaper than what existing customers pay. When your contract can end, call \(n.name) for a better offer or switch."))
        }
        if let m = find(["phone", "mobiel", "simyo", "youfone", "lebara", "vodafone", "telefoon", "sim"]), m.amountCents > 1500 {
            out.append(Tip(id: "phone-\(m.id ?? 0)", category: .expenses, level: .idea, title: "Phone: check sim-only budget brands",
                           detail: "Budget brands use the same KPN, Odido and Vodafone networks and are often much cheaper for the same data."))
        }
        if let c = find(["car insurance", "autoverzekering", "auto"]) {
            out.append(Tip(id: "car-\(c.id ?? 0)", category: .expenses, level: .idea, title: "Car insurance: compare every year",
                           detail: "Comparing yearly often finds a lower premium. On an older car, all-risk may no longer be worth it. \(c.name) costs \(euro(c.yearlyCents)) a year."))
        }
        return out
    }

    static func bankTips(_ i: AdvisorInput) -> [Tip] {
        var out: [Tip] = []
        let personal = i.balances.filter { $0.account.scope == .personal && !$0.account.isLiability }
        let savings = personal.filter { ($0.account.interestRate ?? 0) > 0 }
        let current = personal.filter { ($0.account.interestRate ?? 0) == 0 }
        // A month of spending (fixed costs + leisure, which includes subscriptions) stays on the current account.
        let monthlyOut = i.plan.fixedCents + (i.plan.pot(.leisure)?.cents ?? 0)
        let onCurrent = current.map { $0.balanceCents ?? 0 }.reduce(0, +)
        let idle = onCurrent - max(monthlyOut, 50_000)
        if let best = savings.max(by: { ($0.account.interestRate ?? 0) < ($1.account.interestRate ?? 0) }), idle >= 50_000 {
            let rate = best.account.interestRate ?? 0
            let rounded = idle / 10_000 * 10_000
            out.append(Tip(id: "idle-\(rounded)", category: .bank, level: .saving, title: "Idle money on your current account",
                           detail: "You have \(euro(onCurrent)) on accounts without interest, about \(euro(rounded)) more than a month of spending. Moving that to \(best.account.name) at \(String(format: "%.2f", rate))% earns about \(euro(Int(Double(rounded) * rate / 100))) a year.",
                           yearlyCents: Int(Double(rounded) * rate / 100)))
        }
        if savings.isEmpty && !personal.isEmpty {
            out.append(Tip(id: "no-savings-rate", category: .bank, level: .idea, title: "Set your savings interest rate",
                           detail: "None of your accounts has an interest rate filled in. Add it under Accounts so Summit can tell which money earns interest and spot idle cash."))
        }
        for s in savings where (s.account.interestRate ?? 0) < 1.5 && (s.balanceCents ?? 0) >= 100_000 {
            out.append(Tip(id: "low-rate-\(s.account.id ?? 0)-\(s.account.interestRate ?? 0)", category: .bank, level: .idea,
                           title: "\(s.account.name) pays \(String(format: "%.2f", s.account.interestRate ?? 0))%",
                           detail: "Savings rates move often. Compare what other Dutch banks pay on instant-access savings (covered by the €100.000 deposit guarantee). Every extra 1% on \(euro(s.balanceCents ?? 0)) is \(euro((s.balanceCents ?? 0) / 100)) a year.",
                           yearlyCents: nil))
        }
        if let b = i.plan.buffer, b.targetCents > 0, b.savedCents > b.targetCents * 13 / 10 {
            let extra = b.savedCents - b.targetCents
            out.append(Tip(id: "buffer-surplus-\(extra / 50_000)", category: .bank, level: .idea, title: "More than enough in your buffer",
                           detail: "Your buffer holds \(euro(extra)) above its target. Put the extra toward a goal, or consider investing money you won't need for five years or more."))
        }
        for d in i.balances where d.account.isLiability && abs(d.balanceCents ?? 0) > 0 {
            out.append(Tip(id: "debt-\(d.account.id ?? 0)", category: .bank, level: .warning, title: "Pay off \(d.account.name)",
                           detail: "\(euro(abs(d.balanceCents ?? 0))) outstanding. Debt interest is almost always higher than what savings earn, so paying it off first is the best return you can get."))
        }
        return out
    }

    /// Rules from the researched facts (see KnowledgeStore). Values can be refreshed by research.
    static func bankRuleTips(_ i: AdvisorInput) -> [Tip] {
        var out: [Tip] = []
        let f = i.facts
        func checked(_ key: String) -> String { "Checked \(f.values[key]?.checked ?? Knowledge.checked)." }
        let limit = f.cents("dgs.limit")
        // 1. Deposit guarantee per bank
        for var e in Protection.exposure(i.balances, form: i.businessForm) {
            e.limitCents = limit
            let who = e.holder == "business" ? "Your business's money" : (e.businessCents > 0 ? "Your private and business money together" : "Your money")
            if e.isOver {
                out.append(Tip(id: "dgs-over-\(e.id)-\(e.countedCents / 1_000_000)", category: .bank, level: .warning,
                               title: "\(euro(e.unprotectedCents)) at \(e.institution.label) isn't protected",
                               detail: "\(who) at \(e.institution.label) is \(euro(e.countedCents)). The \(e.scheme) covers \(euro(limit)) per person per bank\(e.businessCents > 0 && i.businessForm.sharesDepositGuaranteeWithOwner ? ", and for an eenmanszaak business and private money count together" : ""). Move the excess to a bank with a separate licence."))
            } else if e.countedCents >= limit * 85 / 100 {
                out.append(Tip(id: "dgs-near-\(e.id)", category: .bank, level: .idea,
                               title: "Close to the \(euro(limit)) limit at \(e.institution.label)",
                               detail: "\(who) at \(e.institution.label) is \(euro(e.countedCents)). Above \(euro(limit)) per person per bank, money isn't covered by the deposit guarantee."))
            }
        }
        // 2. Revolut tier on the free plan
        let personal = i.balances.filter { $0.account.scope == .personal && !$0.account.isLiability }
        let revolutSavings = personal.filter { $0.account.institution == .revolut && ($0.account.interestRate ?? 0) > 0 }
            .map { $0.balanceCents ?? 0 }.reduce(0, +)
        let tier = f.cents("revolut.standard.tierLimit")
        let low = f["revolut.standard.rateAbove"] / 100, high = f["revolut.standard.rateBelow"] / 100
        let metalRate = f["revolut.metal.rate"] / 100, metalYear = Int((f["revolut.metal.monthlyPrice"] * 1200).rounded())
        let bonus = f["bunq.personal.bonusRate"]
        if revolutSavings > tier {
            let above = revolutSavings - tier
            let standardInterest = Double(tier) * high + Double(above) * low
            let metalGain = Int(Double(revolutSavings) * metalRate - standardInterest) - metalYear
            let metal = metalGain > 0
            out.append(Tip(id: "revolut-tier-\(revolutSavings / 100_000)", category: .bank, level: metal ? .saving : .idea,
                           title: metal ? "Revolut Metal would pay for itself" : "Revolut pays less above \(euro(tier))",
                           detail: metal
                               ? "With \(euro(revolutSavings)) in Revolut savings, Metal (\(f.percent("revolut.metal.rate")) on everything, \(euro(metalYear / 12))/month) earns more extra interest than it costs. On Standard you get \(f.percent("revolut.standard.rateBelow")) on \(euro(tier)) and \(f.percent("revolut.standard.rateAbove")) above. \(checked("revolut.metal.rate"))"
                               : "On the free and Plus plans, Revolut savings earn \(f.percent("revolut.standard.rateBelow")) on the first \(euro(tier)) and \(f.percent("revolut.standard.rateAbove")) above. \(euro(above)) of yours earns the low rate; bunq personal savings currently pays \(f.percent("bunq.personal.bonusRate")). \(checked("revolut.standard.rateAbove"))",
                           yearlyCents: metal ? metalGain : Int(Double(above) * (bonus / 100 - low))))
        }
        // 3. bunq personal savings and its bonus timing
        let hasBunqPersonal = personal.contains { $0.account.institution == .bunq }
        let otherSavings = personal.filter { $0.account.institution != .bunq && ($0.account.interestRate ?? 0) > 0 && ($0.account.interestRate ?? 0) < bonus }
        let otherTotal = otherSavings.map { $0.balanceCents ?? 0 }.reduce(0, +)
        let movable = min(limit, otherTotal)
        if !hasBunqPersonal && movable >= 100_000 {
            let avgRate = otherSavings.map { ($0.account.interestRate ?? 0) * Double($0.balanceCents ?? 0) }.reduce(0, +) / Double(max(1, otherTotal))
            let gain = Int(Double(movable) * (bonus - avgRate) / 100)
            let month = Int(i.today.dropFirst(5).prefix(2)) ?? 1
            let timing = (month == 11 || month == 12) ? " Wait until early January to open it: new customers get the bonus on everything only until the next 1 January or 1 July."
                : (month == 5 || month == 6) ? " Wait until early July to open it: new customers get the bonus on everything only until the next 1 January or 1 July." : ""
            out.append(Tip(id: "bunq-personal-\(i.today.prefix(7))", category: .bank, level: .saving,
                           title: "bunq personal savings pays \(f.percent("bunq.personal.bonusRate"))",
                           detail: "\(euro(movable)) of your savings earns \(String(format: "%.2f", avgRate).replacingOccurrences(of: ".", with: ","))% on average. At bunq's bonus rate that's about \(euro(gain)) more a year.\(timing) Remember: as an eenmanszaak, personal and business money at bunq share one \(euro(limit)) guarantee. \(checked("bunq.personal.bonusRate"))",
                           yearlyCents: gain))
        }
        // 4. Your account's rate differs from what the bank currently pays
        for b in personal {
            let inst = b.account.institution
            let key = inst == .bunq ? "bunq.personal.bonusRate" : "\(inst.rawValue).savings.rate"
            guard let set = b.account.interestRate, set > 0, f.values[key] != nil else { continue }
            let current = f[key]
            guard current > 0 else { continue }   // not researched yet
            if abs(set - current) >= 0.05 && b.account.institution != .bunq {
                out.append(Tip(id: "rate-update-\(b.account.id ?? 0)-\(current)", category: .bank, level: .idea,
                               title: "Update \(b.account.name)'s interest rate",
                               detail: "You set \(String(format: "%.2f", set).replacingOccurrences(of: ".", with: ","))% for \(b.account.name), but \(b.account.institution.label) currently pays \(f.percent(key)). Update it under Accounts so the tips use the right rate. \(checked(key))"))
            }
        }
        // 5. Box 3 around the reference date
        let month = Int(i.today.dropFirst(5).prefix(2)) ?? 1
        if month == 12 {
            let wealth = personal.map { $0.balanceCents ?? 0 }.reduce(0, +) + i.holdings.filter { $0.scope == .personal }.map(\.valueCents).reduce(0, +)
            let allowance = f.cents("box3.allowance")
            out.append(Tip(id: "box3-\(i.today.prefix(4))", category: .bank, level: wealth > allowance ? .warning : .idea,
                           title: "Box 3: reference date is 1 January",
                           detail: wealth > allowance
                               ? "Your savings and investments (\(euro(wealth))) are above the \(euro(allowance)) tax-free amount. Box 3 tax is based on what you own on 1 January. Investments are taxed at a higher assumed return (\(f.percent("box3.otherReturn"))) than savings (\(f.percent("box3.savingsReturn"))). Not tax advice."
                               : "Your savings and investments (\(euro(wealth))) are under the \(euro(allowance)) tax-free amount, so no box 3 tax. Business money of an eenmanszaak counts in box 1, not box 3."))
        }
        return out
    }

    static func splitTips(_ i: AdvisorInput) -> [Tip] {
        var out: [Tip] = []
        let p = i.plan
        guard p.incomeCents > 0 else {
            return [Tip(id: "no-income", category: .split, level: .warning, title: "Add your income",
                        detail: "The healthy split and transfer advice need your monthly income. Add it under Income & Expenses.")]
        }
        if let fixed = p.pot(.fixed), fixed.status == .over {
            let biggest = i.items.filter { $0.kind == .fixed && $0.isActive && $0.scope == .personal }
                .sorted { $0.monthlyCents > $1.monthlyCents }.prefix(3)
            out.append(Tip(id: "fixed-over-\(Int(fixed.percent))", category: .split, level: .warning,
                           title: "Fixed costs are \(Int(fixed.percent.rounded()))% of income",
                           detail: "The healthy limit is \(Int(fixed.target?.targetPercent ?? 50))%. Biggest items: \(list(biggest.map { "\($0.name) \(euro($0.monthlyCents))" })). Lowering one of these does the most."))
        }
        if p.incomeCents > 0, Double(p.subscriptionsCents) / Double(max(1, p.pot(.leisure)?.cents ?? 1)) > 0.4 {
            out.append(Tip(id: "subs-heavy", category: .split, level: .warning, title: "Subscriptions eat your leisure budget",
                           detail: "\(euro(p.subscriptionsCents)) of your \(euro(p.pot(.leisure)?.cents ?? 0)) leisure money goes to subscriptions before you've done anything."))
        }
        if let s = p.pot(.savings), s.status == .over {
            out.append(Tip(id: "savings-low-\(Int(s.percent))", category: .split, level: .warning,
                           title: "Saving \(Int(s.percent.rounded()))% instead of \(Int(s.target?.targetPercent ?? 20))%",
                           detail: "Fixed costs and subscriptions leave too little to save the target amount. Look at the biggest fixed costs first."))
        }
        return out
    }

    static func goalTips(_ i: AdvisorInput) -> [Tip] {
        let behind = i.plan.goals.filter { !$0.isOnTrack && $0.monthlyNeededCents != nil }
        // Several goals saving into one account: only warn about the one with the nearest deadline,
        // the later ones on that account are mostly the same story.
        let firstPerAccount = Dictionary(grouping: behind.filter { $0.goal.accountId != nil }) { $0.goal.accountId! }
            .compactMapValues { $0.min { ($0.goal.deadline ?? "9999") < ($1.goal.deadline ?? "9999") }?.id }
        return behind.compactMap { g in
            if let acc = g.goal.accountId, firstPerAccount[acc] != g.id { return nil }
            guard let need = g.monthlyNeededCents else { return nil }
            return Tip(id: "goal-\(g.id)-\(need)", category: .goals, level: .warning, title: "\(g.goal.name) is behind",
                       detail: "It needs \(euro(need)) a month to make the deadline but gets \(euro(g.allocatedCents)). Move the deadline, lower the target, or give it a higher priority.")
        }
    }

    static func businessTips(_ i: AdvisorInput) -> [Tip] {
        guard let r = i.reserves else { return [] }
        let bunq = i.balances.filter { $0.account.scope == .business }.map { $0.balanceCents ?? 0 }.reduce(0, +)
        if bunq < r.totalCents {
            return [Tip(id: "reserves-short-\(r.totalCents / 10_000)", category: .business, level: .warning,
                        title: "Business account is short on tax money",
                        detail: "You should keep \(euro(r.totalCents)) for VAT and income tax, but bunq holds \(euro(bunq)). Hold off on owner withdrawals until it's back above that.")]
        }
        return []
    }

    static func portfolioTips(_ i: AdvisorInput) -> [Tip] {
        var out: [Tip] = []
        let cash = i.balances.filter { $0.account.scope == .personal }.map { ($0.account.isLiability ? -1 : 1) * abs($0.balanceCents ?? 0) }
            .reduce(0, +)
        let crypto = i.holdings.filter { $0.assetClass == .crypto }.map(\.valueCents).reduce(0, +)
        let total = cash + i.holdings.map(\.valueCents).reduce(0, +)
        if total > 0, crypto * 100 / total >= 25 {
            out.append(Tip(id: "crypto-share-\(crypto * 10 / total)", category: .portfolio, level: .warning,
                           title: "Crypto is \(crypto * 100 / total)% of everything you own",
                           detail: "Crypto can halve in a few months. Many people keep it to a small slice (often 5–10%) so a crash doesn't touch the buffer or near-term goals."))
        }
        let stale = i.holdings.filter { $0.assetClass != .digital && $0.priceDate < Day.add(days: -30, to: i.today) }
        if !stale.isEmpty {
            out.append(Tip(id: "stale-prices-\(i.today.prefix(7))", category: .portfolio, level: .idea, title: "Update your portfolio prices",
                           detail: "\(list(stale.map(\.name))) \(stale.count == 1 ? "hasn't" : "haven't") had a price update for over a month, so your net worth may be off."))
        }
        return out
    }

    // MARK: Helpers

    static func euro(_ cents: Int) -> String {
        let a = abs(cents)
        var whole = String(a / 100)
        var i = whole.count - 3
        while i > 0 { whole.insert(".", at: whole.index(whole.startIndex, offsetBy: i)); i -= 3 }
        let c = a % 100
        return (cents < 0 ? "−" : "") + "€" + whole + (c == 0 ? "" : String(format: ",%02d", c))
    }

    static func list(_ names: [String]) -> String {
        switch names.count {
        case 0: ""
        case 1: names[0]
        default: names.dropLast().joined(separator: ", ") + " and " + names.last!
        }
    }
}
