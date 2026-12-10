import Foundation
import GRDB

/// Realistic sample data for trying the app (`Summit --demo` with SUMMIT_DB_PATH pointing at a spare file).
public enum DemoData {
    public static func seed(_ db: AppDatabase, today: String = Dates.today()) throws {
        let month = Day.month(today)
        func day(_ d: Int, monthsAgo: Int = 0) -> String {
            Day.add(months: -monthsAgo, toMonth: month) + String(format: "-%02d", d)
        }

        let ing = try db.addAccount(name: "ING Betaalrekening", institution: .ing, scope: .personal, balanceCents: 214_050)
        let knab = try db.addAccount(name: "Rabobank Spaarrekening", institution: .rabobank, scope: .personal, interestRate: 1.5,
                                     balanceCents: 780_000)
        let revolut = try db.addAccount(name: "Revolut", institution: .revolut, scope: .personal, balanceCents: 31_020)
        let bunq = try db.addAccount(name: "bunq Zakelijk", institution: .bunq, scope: .business, balanceCents: 1_845_000)
        let btw = try db.addAccount(name: "bunq BTW-reserve", institution: .bunq, scope: .business, balanceCents: 310_000)
        _ = btw
        // Half a year of balances, so the accounts graph has something to show.
        for (account, past) in [(ing, [188_000, 240_500, 201_300, 226_000, 195_400, 231_800]),
                                (knab, [520_000, 566_000, 612_000, 668_000, 705_000, 742_000]),
                                (revolut, [22_000, 41_000, 18_500, 36_000, 27_400, 33_900])] {
            for (i, cents) in past.enumerated() {
                try db.setManualBalance(accountId: account.id!, cents: cents, date: Day.add(days: -30 * (6 - i), to: today))
            }
        }

        let personal: [(String, Int, RecurringKind, Interval, String, Bool)] = [
            ("Owner withdrawal (bunq → ING)", 380_000, .income, .monthly, day(25), false),
            ("Rent", 125_000, .fixed, .monthly, day(1), false),
            ("Vattenfall energy", 13_500, .fixed, .monthly, day(3), false),
            ("Zilveren Kruis health insurance", 14_800, .fixed, .monthly, day(1), false),
            ("Ziggo internet", 5_400, .fixed, .monthly, day(12), false),
            ("Odido phone", 1_800, .fixed, .monthly, day(20), false),
            ("Groceries", 38_000, .fixed, .monthly, day(1), false),
            ("NS Flex", 3_500, .fixed, .monthly, day(8), false),
            ("Municipal taxes", 48_000, .fixed, .yearly, "2027-03-01", false),
            ("Car insurance", 62_000, .fixed, .yearly, "2027-06-15", false),
            ("Netflix", 1_399, .subscription, .monthly, day(9), false),
            ("Disney+", 1_199, .subscription, .monthly, day(19), false),
            ("Spotify", 1_199, .subscription, .monthly, day(14), false),
            ("iCloud+", 299, .subscription, .monthly, day(18), false),
            ("ChatGPT Plus", 2_300, .subscription, .monthly, day(22), true),
            ("Basic-Fit", 2_999, .subscription, .monthly, day(27), false),
        ]
        for (name, cents, kind, interval, anchor, cancel) in personal {
            try db.save(RecurringItem(name: name, amountCents: cents, kind: kind, interval: interval, anchorDate: anchor,
                                      scope: .personal, accountId: kind == .subscription ? revolut.id : ing.id,
                                      cancelCandidate: cancel))
        }
        let business: [(String, Int, RecurringKind, Interval, String)] = [
            ("Adobe Creative Cloud", 7_100, .subscription, .monthly, day(4)),
            ("Accountant", 9_500, .fixed, .monthly, day(15)),
            ("Office desk (coworking)", 27_500, .fixed, .monthly, day(1)),
            ("Professional liability insurance", 54_000, .fixed, .yearly, "2027-01-10"),
        ]
        for (name, cents, kind, interval, anchor) in business {
            try db.save(RecurringItem(name: name, amountCents: cents, kind: kind, interval: interval, anchorDate: anchor,
                                      scope: .business, accountId: bunq.id))
        }

        // Ziggo went up last month.
        if var ziggo = try Planner(db).recurring(scope: .personal).first(where: { $0.name == "Ziggo internet" }) {
            ziggo.previousAmountCents = 5_000
            ziggo.amountChangedAt = Day.add(days: -20, to: today)
            try db.writer.write { db in try ziggo.update(db) }
        }

        // Goals
        try db.save(Goal(name: "Emergency buffer", targetCents: 0, accountId: knab.id, isBuffer: true, priority: 0,
                         symbol: "lifepreserver"))
        try db.save(Goal(name: "Japan trip", targetCents: 350_000, deadline: "2027-09-01", savedCents: 90_000,
                         priority: 1, symbol: "airplane"))
        try db.save(Goal(name: "New MacBook", targetCents: 280_000, savedCents: 40_000, priority: 2, symbol: "laptopcomputer"))

        // Pots → accounts
        var targets = try db.splitTargets()
        for i in targets.indices {
            switch targets[i].bucket {
            case .fixed: targets[i].linkedAccountId = ing.id
            case .leisure: targets[i].linkedAccountId = revolut.id
            case .savings: targets[i].linkedAccountId = knab.id
            default: break
            }
        }
        try db.save(targets)

        // Six months of business figures
        let revenue = [712_000, 648_000, 801_000, 755_000, 690_000, 834_000]
        let costs = [88_000, 96_000, 121_000, 90_000, 84_000, 102_000]
        for i in 0..<6 {
            let m = Day.add(months: -(6 - i), toMonth: month)
            try db.save(BusinessMonth(month: m, revenueCents: revenue[i], vatCollectedCents: revenue[i] * 21 / 100,
                                      costsCents: costs[i], vatPaidCents: costs[i] * 21 / 100, ownerDrawCents: 380_000))
        }

        // Portfolio
        try db.save(Holding(name: "Bitcoin", symbol: "BTC", assetClass: .crypto, quantity: 0.042, costBasisCents: 210_000,
                            priceCents: 8_150_000, platform: "Bitvavo", priceDate: today))
        try db.save(Holding(name: "Ethereum", symbol: "ETH", assetClass: .crypto, quantity: 0.4, costBasisCents: 115_000,
                            priceCents: 265_000, platform: "Bitvavo", priceDate: Day.add(days: -40, to: today)))
        try db.save(Holding(name: "Vanguard FTSE All-World", symbol: "VWRL", assetClass: .etf, quantity: 18, costBasisCents: 198_000,
                            priceCents: 12_480, platform: "DEGIRO", priceDate: today, yieldPercent: 1.8))
        try db.save(Holding(name: "Notion template shop", assetClass: .digital, quantity: 1, costBasisCents: 40_000,
                            priceCents: 150_000, platform: "Gumroad", priceDate: today, yieldPercent: 12))
        // Earlier values: prices move up and down while money is added along the way.
        let past: [String: [(value: Int, paid: Int)]] = [
            "BTC": [(118_000, 120_000), (171_000, 150_000), (149_000, 150_000), (236_000, 210_000), (298_000, 210_000), (322_000, 210_000)],
            "ETH": [(96_000, 115_000), (88_000, 115_000), (121_000, 115_000), (109_000, 115_000), (101_000, 115_000)],
            "VWRL": [(98_000, 100_000), (124_000, 125_000), (151_000, 150_000), (169_000, 175_000), (204_000, 198_000), (219_000, 198_000)],
            "": [(40_000, 40_000), (60_000, 40_000), (90_000, 40_000), (120_000, 40_000), (150_000, 40_000)],
        ]
        for h in try db.holdings() {
            let rows = past[h.symbol] ?? []
            for (i, r) in rows.enumerated() {
                try db.recordHoldingValue(holdingId: h.id!, date: Day.add(days: -30 * (rows.count - i), to: today),
                                          valueCents: r.value, costBasisCents: r.paid)
            }
        }

        let btcId = try db.holdings().first { $0.symbol == "BTC" }?.id
        try db.save(Goal(name: "€15k invested", targetCents: 1_500_000, deadline: "2027-12-31", priority: 3,
                         symbol: "chart.line.uptrend.xyaxis", source: .portfolio))
        if let btcId {
            try db.save(Goal(name: "Own 0,1 BTC", targetCents: 0, priority: 4, symbol: "bitcoinsign.circle",
                             source: .holding(btcId), targetUnits: 0.1))
        }

        // Simulator: two what-ifs to play with
        let items = try Planner(db).recurring(scope: .personal)
        try db.save(ScenarioChange(name: "Buy a house", kind: .house, startMonth: Day.add(months: 6, toMonth: month),
                                   priceCents: 32_000_000, ownMoneyCents: 300_000, oneOffCents: 250_000, ratePercent: 3.8,
                                   loanMonths: 360, monthlyCostCents: 18_000,
                                   replacesId: items.first { $0.name == "Rent" }?.id))
        try db.save(ScenarioChange(name: "More income from the business", kind: .job, startMonth: Day.add(months: 3, toMonth: month),
                                   monthlyIncomeCents: 450_000, replacesId: items.first { $0.kind == .income }?.id))

        // A few hand-logged expenses this month
        let cats = try db.categories()
        func cat(_ n: String) -> Int64? { cats.first { $0.name == n }?.id }
        let logs: [(Int, Int, String, String)] = [
            (2, -4_250, "Dinner at Bar Botanique", "Eating out & drinks"),
            (5, -2_380, "Thuisbezorgd", "Takeaway"),
            (7, -8_999, "Zalando", "Shopping & clothing"),
            (9, -3_600, "Pathé tickets", "Entertainment & hobbies"),
            (11, -6_120, "Drinks with friends", "Eating out & drinks"),
            (13, -1_950, "Birthday gift", "Gifts & other"),
        ]
        let todayDay = Int(today.suffix(2)) ?? 28
        for (d, cents, desc, c) in logs where d <= todayDay {
            try db.logTransaction(accountId: revolut.id!, date: day(d), amountCents: cents, description: desc, categoryId: cat(c))
        }
    }
}
