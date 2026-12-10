import Foundation
import Testing
@testable import SummitCore

@Suite struct AdvisorTests {
    let targets = [
        SplitTarget(bucket: .fixed, targetPercent: 50, isMaximum: true),
        SplitTarget(bucket: .leisure, targetPercent: 25, isMaximum: true),
        SplitTarget(bucket: .savings, targetPercent: 20, isMaximum: false),
        SplitTarget(bucket: .investing, targetPercent: 5, isMaximum: false),
    ]

    func input(income: Int = 380_000, items: [RecurringItem] = [], balances: [AccountBalance] = [],
               holdings: [Holding] = [], today: String = "2026-11-16") -> AdvisorInput {
        let fixed = items.filter { $0.kind == .fixed }.map(\.monthlyCents).reduce(0, +)
        let subs = items.filter { $0.kind == .subscription }.map(\.monthlyCents).reduce(0, +)
        let plan = Planner.makePlan(income: income, fixed: fixed, subscriptions: subs, targets: targets, accounts: [],
                                    goals: [], balances: [:], settings: PlanSettings(), today: today)
        return AdvisorInput(plan: plan, items: items, balances: balances, holdings: holdings, reserves: nil, today: today)
    }

    func sub(_ id: Int64, _ name: String, _ cents: Int, cancel: Bool = false) -> RecurringItem {
        RecurringItem(id: id, name: name, amountCents: cents, kind: .subscription, anchorDate: "2026-01-01", cancelCandidate: cancel)
    }

    func account(_ id: Int64, _ name: String, rate: Double?, cents: Int, liability: Bool = false) -> AccountBalance {
        AccountBalance(account: Account(id: id, name: name, institution: .manual, identifier: "m\(id)", scope: .personal,
                                        isLiability: liability, interestRate: rate),
                       balanceCents: cents, asOf: "2026-11-01")
    }

    @Test func behindGoalsOnOneAccountWarnOnlyForNearestDeadline() {
        let goals = [
            Goal(id: 1, name: "Later", targetCents: 1_500_000, deadline: "2027-12-31", accountId: 7, priority: 3),
            Goal(id: 2, name: "Soonest", targetCents: 700_000, deadline: "2026-12-31", accountId: 7, priority: 1),
            Goal(id: 3, name: "Middle", targetCents: 1_000_000, deadline: "2027-03-31", accountId: 7, priority: 2),
            Goal(id: 4, name: "Elsewhere", targetCents: 500_000, deadline: "2027-12-31", savedCents: 0, priority: 4),
        ]
        let plan = Planner.makePlan(income: 100_000, fixed: 80_000, subscriptions: 0, targets: targets, accounts: [],
                                    goals: goals, balances: [7: 100_000], settings: PlanSettings(), today: "2026-11-16")
        #expect(plan.goals.filter { !$0.isOnTrack }.count == 4)   // all four are behind
        let titles = Advisor.goalTips(AdvisorInput(plan: plan, items: [], balances: [], holdings: [], reserves: nil, today: "2026-11-16"))
            .map(\.title)
        #expect(titles.sorted() == ["Elsewhere is behind", "Soonest is behind"])
    }

    @Test func subscriptionAdviceAndRotation() {
        let tips = Advisor.tips(input(items: [sub(1, "Netflix", 1399), sub(2, "Disney+", 1199), sub(3, "ChatGPT Plus", 2300, cancel: true)]))
        let ids = tips.map(\.id)
        #expect(ids.contains("sub-1-netflix"))
        #expect(ids.contains("sub-2-disney"))
        #expect(!ids.contains { $0.hasPrefix("sub-3") })           // cancel candidates get the cancel tip instead
        let cancel = tips.first { $0.id.hasPrefix("cancel-") }
        #expect(cancel?.yearlyCents == 27600)
        let rotate = tips.first { $0.id.hasPrefix("streaming-") }
        #expect(rotate?.yearlyCents == (1399 + 1199) * 12 / 2)
    }

    @Test func healthInsuranceOnlyAtYearEnd() {
        let h = RecurringItem(id: 9, name: "Zilveren Kruis health insurance", amountCents: 14800, kind: .fixed, anchorDate: "2026-01-01")
        #expect(Advisor.tips(input(items: [h], today: "2026-11-16")).contains { $0.id.hasPrefix("health-switch") })
        #expect(!Advisor.tips(input(items: [h], today: "2026-06-16")).contains { $0.id.hasPrefix("health-switch") })
    }

    @Test func idleCashUsesYourBestRate() {
        // Plan: fixed 100k, leisure 185k (what's left) → keep 285k on current; 500k there → 215k idle → 210k rounded.
        let rent = RecurringItem(id: 1, name: "Rent", amountCents: 100_000, kind: .fixed, anchorDate: "2026-01-01")
        let tips = Advisor.tips(input(items: [rent], balances: [
            account(1, "ING", rate: nil, cents: 500_000), account(2, "Knab", rate: 2, cents: 100_000),
        ]))
        let idle = tips.first { $0.id.hasPrefix("idle-") }
        #expect(idle?.yearlyCents == 4_200)
        #expect(idle?.detail.contains("Knab") == true)
    }

    @Test func warningsComeFirstAndDebtIsFlagged() {
        let tips = Advisor.tips(input(items: [sub(1, "Netflix", 1399)], balances: [
            account(1, "Credit card", rate: nil, cents: -45_000, liability: true),
        ]))
        #expect(tips.first?.level == .warning)
        #expect(tips.contains { $0.id == "debt-1" })
    }

    @Test func priceIncreaseShowsYearlyImpact() {
        var z = RecurringItem(id: 4, name: "Ziggo", amountCents: 5400, kind: .fixed, anchorDate: "2026-01-12")
        z.previousAmountCents = 5000; z.amountChangedAt = "2026-11-01"
        let tip = Advisor.tips(input(items: [z])).first { $0.category == .changes }
        #expect(tip?.yearlyCents == 4800)
        #expect(tip?.level == .warning)
    }

    @Test func cryptoConcentration() {
        let btc = Holding(name: "Bitcoin", symbol: "BTC", assetClass: .crypto, quantity: 0.1, priceCents: 9_000_000,
                          priceDate: "2026-11-10")
        let tips = Advisor.tips(input(balances: [account(1, "ING", rate: nil, cents: 100_000)], holdings: [btc]))
        #expect(tips.contains { $0.id.hasPrefix("crypto-share") })
    }

    @Test func noIncomeAsksForIt() {
        #expect(Advisor.tips(input(income: 0)).first?.id == "no-income")
    }

    @Test func dismissedTipsStayHidden() throws {
        let db = try AppDatabase.inMemory()
        #expect(try Advisor.tips(db).contains { $0.id == "no-income" })
        try db.dismissTip("no-income")
        #expect(try !Advisor.tips(db).contains { $0.id == "no-income" })
        try db.restoreDismissedTips()
        #expect(try Advisor.tips(db).contains { $0.id == "no-income" })
    }
}

@Suite struct PortfolioTests {
    @Test func valuesAndGains() throws {
        let db = try AppDatabase.inMemory()
        try db.save(Holding(name: "Bitcoin", symbol: "BTC", assetClass: .crypto, quantity: 0.05, costBasisCents: 300_000, priceCents: 8_000_000))
        try db.save(Holding(name: "Domain portfolio", assetClass: .digital, quantity: 1, costBasisCents: 50_000, priceCents: 120_000))
        let p = PortfolioSummary(try db.holdings())
        #expect(p.valueCents == 400_000 + 120_000)
        #expect(p.gainCents == 520_000 - 350_000)
        #expect(p.value(of: .crypto) == 400_000)
        #expect(p.holdings.first { $0.symbol == "BTC" }?.gainPercent.map { Int($0) } == 33)
    }
}

@Suite struct StatementImportTests {
    @Test func importIntoHandMadeAccountAdoptsIBAN() throws {
        let db = try AppDatabase.inMemory()
        let mine = try db.addAccount(name: "ING Betaalrekening", institution: .ing, scope: .personal, balanceCents: 1)
        let svc = ImportService(db)
        let first = try svc.importText(fixture("ing"), fileName: "ing.csv", into: mine.id)
        #expect(first.inserted == 4)
        #expect(try db.accounts().count == 1)
        #expect(try db.accounts()[0].identifier == "NL11INGB0001234567")
        // Next time it matches by IBAN without choosing.
        let again = try svc.importText(fixture("ing"), fileName: "ing.csv")
        #expect(again.duplicates == 4 && again.inserted == 0)
        #expect(try db.accounts().count == 1)
    }

    @Test func multiAccountFileCannotTargetOneAccount() throws {
        let db = try AppDatabase.inMemory()
        let mine = try db.addAccount(name: "Revolut", institution: .revolut, scope: .personal)
        let parsed = try BankFileParser.parse(text: fixture("revolut"))
        if parsed.count > 1 {
            #expect(throws: ImportError.multipleAccounts) {
                try ImportService(db).importText(fixture("revolut"), fileName: "r.csv", into: mine.id)
            }
        }
    }
}

@Suite struct BankRuleTests {
    func bal(_ id: Int64, _ inst: Institution, _ scope: Scope, _ cents: Int, rate: Double? = nil) -> AccountBalance {
        AccountBalance(account: Account(id: id, name: "\(inst.label) \(id)", institution: inst, identifier: "m\(id)",
                                        scope: scope, interestRate: rate),
                       balanceCents: cents, asOf: "2026-11-01")
    }

    @Test func eenmanszaakAddsBusinessToPrivate() {
        let b = [bal(1, .bunq, .business, 7_000_000), bal(2, .bunq, .personal, 4_000_000), bal(3, .ing, .personal, 500_000)]
        let e = Protection.exposure(b, form: .eenmanszaak)
        #expect(e.first?.institution == .bunq && e.first?.countedCents == 11_000_000 && e.first?.isOver == true)
        #expect(e.first?.unprotectedCents == 1_000_000)
        let bv = Protection.exposure(b, form: .bv)
        #expect(bv.filter { $0.institution == .bunq }.map(\.countedCents).sorted() == [4_000_000, 7_000_000])
        #expect(!bv.contains { $0.isOver })
    }

    @Test func volksbankBrandsShareOneLimit() {
        let b = [bal(1, .sns, .personal, 6_000_000), bal(2, .asn, .personal, 5_000_000), bal(3, .rabobank, .personal, 1_000_000)]
        let e = Protection.exposure(b, form: .none)
        #expect(e.count == 2)
        #expect(e.first?.label == "de Volksbank (SNS, ASN Bank, RegioBank)")
        #expect(e.first?.countedCents == 11_000_000 && e.first?.isOver == true)
        #expect(Protection.scheme(.traderepublic).contains("German"))
    }

    func input(_ balances: [AccountBalance], today: String = "2026-11-16") -> AdvisorInput {
        let plan = Planner.makePlan(income: 0, fixed: 0, subscriptions: 0, targets: [], accounts: [], goals: [], balances: [:],
                                    settings: PlanSettings(), today: today)
        return AdvisorInput(plan: plan, items: [], balances: balances, holdings: [], reserves: nil, today: today)
    }

    @Test func overLimitWarning() {
        let tips = Advisor.bankRuleTips(input([bal(1, .bunq, .business, 7_000_000), bal(2, .bunq, .personal, 4_000_000)]))
        #expect(tips.contains { $0.id.hasPrefix("dgs-over-bunq") && $0.level == .warning })
    }

    @Test func revolutTierAndMetalBreakEven() {
        let small = Advisor.bankRuleTips(input([bal(1, .revolut, .personal, 1_000_000, rate: 2.5)]))
        #expect(small.first { $0.id.hasPrefix("revolut-tier") }?.title == "Revolut pays less above €2.500")
        let big = Advisor.bankRuleTips(input([bal(1, .revolut, .personal, 3_000_000, rate: 2.5)]))
        let metal = big.first { $0.id.hasPrefix("revolut-tier") }
        #expect(metal?.title == "Revolut Metal would pay for itself")
        #expect(metal?.yearlyCents == 37_500 - 3_125 - 23_988)
    }

    @Test func bunqTimingInNovember() {
        let tips = Advisor.bankRuleTips(input([bal(1, .rabobank, .personal, 800_000, rate: 1.5)], today: "2026-11-16"))
        let t = tips.first { $0.id.hasPrefix("bunq-personal") }
        #expect(t?.detail.contains("early January") == true)
        #expect(t?.yearlyCents == Int(800_000.0 * (3.11 - 1.5) / 100))
        let none = Advisor.bankRuleTips(input([bal(1, .rabobank, .personal, 800_000, rate: 1.5), bal(2, .bunq, .personal, 100)]))
        #expect(!none.contains { $0.id.hasPrefix("bunq-personal") })
    }

    @Test func box3OnlyInDecember() {
        #expect(Advisor.bankRuleTips(input([bal(1, .ing, .personal, 100_000)], today: "2026-12-05")).contains { $0.id.hasPrefix("box3") })
        #expect(!Advisor.bankRuleTips(input([bal(1, .ing, .personal, 100_000)], today: "2026-11-05")).contains { $0.id.hasPrefix("box3") })
    }

    @Test func keyDatesRollOver() {
        let d = KeyDate(id: "x", month: 1, day: 1, title: "", detail: "", topic: .box3)
        #expect(d.next(after: "2026-11-16") == "2027-01-01")
        #expect(Knowledge.upcoming(from: "2026-11-16", days: 60, freelancer: true).contains { $0.item.id == "box3-peildatum" })
    }
}
