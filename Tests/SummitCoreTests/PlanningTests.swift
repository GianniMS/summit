import Foundation
import Testing
@testable import SummitCore

@Suite struct RecurringTests {
    @Test func monthlyEquivalents() {
        func item(_ c: Int, _ i: Interval) -> RecurringItem {
            RecurringItem(name: "x", amountCents: c, kind: .fixed, interval: i, anchorDate: "2026-01-15")
        }
        #expect(item(1200, .monthly).monthlyCents == 1200)
        #expect(item(12000, .yearly).monthlyCents == 1000)
        #expect(item(3000, .quarterly).monthlyCents == 1000)
        #expect(item(1200, .weekly).monthlyCents == 5200)
        #expect(item(-500, .monthly).amountCents == 500)
    }

    @Test func occurrencesWorkBeforeAndAfterTheAnchor() {
        let rent = RecurringItem(name: "Rent", amountCents: 1, kind: .fixed, interval: .monthly, anchorDate: "2026-06-01")
        #expect(rent.occurrences(from: "2026-03-01", through: "2026-05-31") == ["2026-03-01", "2026-04-01", "2026-05-01"])
        let insurance = RecurringItem(name: "Car", amountCents: 1, kind: .fixed, interval: .yearly, anchorDate: "2025-02-10")
        #expect(insurance.occurrences(from: "2026-01-01", through: "2026-12-31") == ["2026-02-10"])
        let gym = RecurringItem(name: "Gym", amountCents: 1, kind: .subscription, interval: .weekly, anchorDate: "2026-11-02")
        #expect(gym.occurrences(from: "2026-11-01", through: "2026-11-20") == ["2026-11-02", "2026-11-09", "2026-11-16"])
        #expect(rent.nextDate(onOrAfter: "2026-11-16") == "2026-12-01")
    }

    @Test func editingAmountRecordsTheChange() throws {
        let db = try AppDatabase.inMemory()
        var item = RecurringItem(name: "Ziggo", amountCents: 5000, kind: .fixed, anchorDate: "2026-01-05")
        try db.save(item)
        item = try Planner(db).recurring(scope: nil)[0]
        item.amountCents = 5400
        try db.save(item)
        let changed = try Planner(db).recentChanges(scope: nil)
        #expect(changed.map(\.changeCents) == [400])
    }
}

@Suite struct PlanTests {
    let targets = [
        SplitTarget(bucket: .fixed, targetPercent: 50, isMaximum: true),
        SplitTarget(bucket: .leisure, targetPercent: 25, isMaximum: true),
        SplitTarget(bucket: .savings, targetPercent: 20, isMaximum: false),
        SplitTarget(bucket: .investing, targetPercent: 5, isMaximum: false),
    ]

    func plan(income: Int, fixed: Int, subs: Int, goals: [Goal] = [], balances: [Int64: Int] = [:]) -> MonthlyPlan {
        Planner.makePlan(income: income, fixed: fixed, subscriptions: subs, targets: targets, accounts: [],
                         goals: goals, balances: balances, settings: PlanSettings(), today: "2026-11-16")
    }

    @Test func leisureIsWhatIsLeft() {
        let p = plan(income: 320000, fixed: 120000, subs: 5000)
        #expect(p.pot(.fixed)?.cents == 120000)
        #expect(p.pot(.savings)?.cents == 64000)    // 20% until an amount is set
        #expect(p.pot(.investing)?.cents == 16000)  // 5% until an amount is set
        #expect(p.pot(.leisure)?.cents == 120000)
        #expect(p.freeLeisureCents == 115000)
        #expect(p.pots.map(\.cents).reduce(0, +) == 320000)
        #expect(p.warnings.isEmpty)
    }

    @Test func savingsAndInvestmentsAreSetAmounts() {
        let set = [
            SplitTarget(bucket: .fixed, targetPercent: 50, isMaximum: true),
            SplitTarget(bucket: .savings, targetPercent: 20, isMaximum: false, amountCents: 50000),
            SplitTarget(bucket: .investing, targetPercent: 5, isMaximum: false, amountCents: 30000),
        ]
        func make(fixed: Int, subs: Int) -> MonthlyPlan {
            Planner.makePlan(income: 320000, fixed: fixed, subscriptions: subs, targets: set, accounts: [], goals: [],
                             balances: [:], settings: PlanSettings(), today: "2026-11-16")
        }
        let p = make(fixed: 120000, subs: 5000)
        #expect(p.pot(.savings)?.cents == 50000 && p.pot(.savings)?.status == .good)
        #expect(p.pot(.investing)?.cents == 30000 && p.pot(.investing)?.status == .good)
        #expect(p.pot(.leisure)?.cents == 120000)
        // Fixed costs too high for the amounts you set: investments give way first, then savings.
        let tight = make(fixed: 250000, subs: 30000)
        #expect(tight.pot(.investing)?.cents == 0 && tight.pot(.investing)?.status == .over)
        #expect(tight.pot(.savings)?.cents == 40000 && tight.pot(.savings)?.status == .over)
        #expect(tight.pot(.leisure)?.cents == 30000)
    }

    @Test func highFixedCostsSqueezeLeisureAndWarn() {
        let p = plan(income: 200000, fixed: 130000, subs: 20000)
        #expect(p.pot(.fixed)?.status == .over)
        // leisure = 200k − 130k − 40k − 10k = 20k, which just covers subscriptions
        #expect(p.pot(.leisure)?.cents == 20000)
        #expect(p.pots.map(\.cents).reduce(0, +) == 200000)
        #expect(p.warnings.contains { $0.contains("Fixed costs take 65%") })
    }

    @Test func subscriptionsAreFundedFromInvestingThenSavings() {
        let p = plan(income: 200000, fixed: 140000, subs: 30000)
        // leisure would be 10k; needs 30k → investing 10k → 0, savings 40k → 30k
        #expect(p.pot(.investing)?.cents == 0)
        #expect(p.pot(.savings)?.cents == 30000)
        #expect(p.pot(.leisure)?.cents == 30000)
    }

    @Test func bufferFirstThenGoals() {
        let goals = [
            Goal(id: 1, name: "Buffer", targetCents: 0, accountId: 7, isBuffer: true, priority: 0),
            Goal(id: 2, name: "Holiday", targetCents: 120000, deadline: "2027-05-16", savedCents: 0, priority: 1),
        ]
        // Buffer target: 3 × (100k + 5k) = 315k; has 300k → gap 15k.
        let p = plan(income: 300000, fixed: 100000, subs: 5000, goals: goals, balances: [7: 300000])
        let savings = p.pot(.savings)!.cents
        #expect(p.buffer?.targetCents == 315000)
        #expect(p.buffer?.allocatedCents == 15000)
        #expect(p.goals[1].monthlyNeededCents == 20000) // 120k over 6 months
        #expect(p.goals[1].allocatedCents == 20000)
        #expect(p.unallocatedSavingsCents == savings - 35000)
        #expect(p.bufferMonthsCovered.map { ($0 * 100).rounded() / 100 } == 2.86)
    }

    @Test func emptyBufferTakesAllSavings() {
        let goals = [Goal(id: 1, name: "Buffer", targetCents: 0, isBuffer: true, priority: 0),
                     Goal(id: 2, name: "Car", targetCents: 500000, priority: 1)]
        let p = plan(income: 300000, fixed: 150000, subs: 0, goals: goals)
        #expect(p.buffer?.allocatedCents == p.pot(.savings)?.cents)
        #expect(p.goals[1].allocatedCents == 0)
        #expect(p.goals[1].monthsToGo == nil)
    }
}

@Suite struct ForecastAndBusinessTests {
    @Test func yearlyBillsShowInTheirMonth() throws {
        let db = try AppDatabase.inMemory()
        try db.save(RecurringItem(name: "Salary", amountCents: 300000, kind: .income, anchorDate: "2026-01-25"))
        try db.save(RecurringItem(name: "Rent", amountCents: 120000, kind: .fixed, anchorDate: "2026-01-01"))
        try db.save(RecurringItem(name: "Insurance", amountCents: 60000, kind: .fixed, interval: .yearly, anchorDate: "2026-03-10"))
        let f = try Planner(db).forecast(scope: .personal, from: "2026-12", months: 4)
        #expect(f.map(\.month) == ["2026-12", "2027-01", "2027-02", "2027-03"])
        #expect(f.map(\.fixedCents) == [120000, 120000, 120000, 180000])
        #expect(f.allSatisfy { $0.incomeCents == 300000 })
        let up = try Planner(db).upcoming(scope: nil, from: "2027-02-20", days: 20)
        #expect(up.map(\.item.name) == ["Salary", "Rent", "Insurance"])
    }

    @Test func businessReservations() {
        let s = BusinessSummary([
            BusinessMonth(month: "2026-10", revenueCents: 500000, vatCollectedCents: 105000, costsCents: 100000, vatPaidCents: 21000, ownerDrawCents: 150000),
        ], incomeTaxPercent: 37)
        #expect(s.profitCents == 400000)
        #expect(s.vatToReserveCents == 84000)
        #expect(s.incomeTaxReserveCents == 148000)
        #expect(s.safeToDrawCents == 102000)
    }

    @Test func settingsRoundTrip() throws {
        let db = try AppDatabase.inMemory()
        #expect(try Planner(db).settings() == PlanSettings())
        try db.save(PlanSettings(bufferMonths: 6, incomeTaxPercent: 30))
        #expect(try Planner(db).settings() == PlanSettings(bufferMonths: 6, incomeTaxPercent: 30))
        #expect(try Planner(db).plan().buffer == nil) // no built-in buffer goal any more
    }
}

@Suite struct PlannedIncomeTests {
    @Test func zeroIncomeIsPlannedNotCounted() throws {
        let db = try AppDatabase.inMemory()
        try db.save(RecurringItem(name: "Salary", amountCents: 300_000, kind: .income, anchorDate: "2026-01-25"))
        try db.save(RecurringItem(name: "Rental income", amountCents: 0, kind: .income, anchorDate: "2026-11-20"))
        let p = Planner(db)
        #expect(try p.plan().incomeCents == 300_000)
        #expect(try p.upcoming(scope: nil, from: "2026-11-16", days: 30).map(\.item.name) == ["Salary"])
        // Filling in the amount later isn't reported as a price change.
        var rental = try p.recurring(scope: nil).first { $0.name == "Rental income" }!
        rental.amountCents = 80_000
        try db.save(rental)
        #expect(try p.recentChanges(scope: nil).isEmpty)
        #expect(try p.plan().incomeCents == 380_000)
    }
}

@Suite struct BufferGoalTests {
    @Test func onlyOneGoalIsTheBuffer() throws {
        let db = try AppDatabase.inMemory()
        try db.save(Goal(name: "Buffer A", targetCents: 0, isBuffer: true))
        try db.save(Goal(name: "Buffer B", targetCents: 0, isBuffer: true))
        let goals = try db.writer.read { try Goal.fetchAll($0) }
        #expect(goals.filter(\.isBuffer).map(\.name) == ["Buffer B"])
    }
}

@Suite struct PortfolioGoalTests {
    @Test func goalsTrackPortfolioClassAndHolding() throws {
        let db = try AppDatabase.inMemory()
        try db.save(RecurringItem(name: "Salary", amountCents: 400_000, kind: .income, anchorDate: "2026-01-25"))
        try db.save(Holding(name: "Bitcoin", symbol: "BTC", assetClass: .crypto, quantity: 0.05, priceCents: 8_000_000))
        try db.save(Holding(name: "VWRL", symbol: "VWRL", assetClass: .etf, quantity: 10, priceCents: 12_000))
        let btcId = try db.holdings().first { $0.symbol == "BTC" }!.id!
        try db.save(Goal(name: "€25k invested", targetCents: 2_500_000, priority: 1, source: .portfolio))
        try db.save(Goal(name: "€5k crypto", targetCents: 500_000, priority: 2, source: .assetClass(.crypto)))
        try db.save(Goal(name: "0,1 BTC", targetCents: 0, priority: 3, source: .holding(btcId), targetUnits: 0.1))
        let goals = try Planner(db).plan().goals
        func g(_ n: String) -> GoalProgress { goals.first { $0.goal.name == n }! }
        #expect(g("€25k invested").savedCents == 400_000 + 120_000)
        #expect(g("€5k crypto").savedCents == 400_000)
        #expect(g("0,1 BTC").targetCents == 800_000)
        #expect(g("0,1 BTC").fraction == 0.5)
        #expect(g("0,1 BTC").goal.isPortfolioGoal)
    }

    @Test func sourceRoundTripsThroughTheDatabase() throws {
        let db = try AppDatabase.inMemory()
        try db.save(Goal(name: "x", targetCents: 1, source: .assetClass(.etf)))
        let back = try db.writer.read { try Goal.fetchOne($0) }!
        #expect(back.source == .assetClass(.etf))
        var changed = back
        changed.source = .manual
        #expect(changed.tracks == nil && changed.accountId == nil)
    }
}

@Suite struct Box3Tests {
    @Test func underTheTaxFreeAmount() {
        let e = Box3Estimate(savingsCents: 2_000_000, otherCents: 1_000_000, debtsCents: 0, facts: .bundled, partner: false)
        #expect(e.taxCents == 0)
        #expect(e.roomCents == 5_935_700 - 3_000_000)
        #expect(e.extraTaxPer1000Moved == 0)
    }

    @Test func proportionalMethod() {
        // €50k savings + €50k investments = €100k base; taxable €40.643; share 40,643%.
        let e = Box3Estimate(savingsCents: 5_000_000, otherCents: 5_000_000, debtsCents: 0, facts: .bundled, partner: false)
        #expect(e.baseCents == 10_000_000)
        #expect(e.taxableBaseCents == 4_064_300)
        // Assumed return: 640 + 3.000 = €3.640 → × 40,64% = €1.479 → × 36% = €532
        #expect(e.share == 0.4064)
        #expect(e.benefitCents == 147_900)
        #expect(e.taxCents == 53_200)
        #expect(e.extraTaxPer1000Moved > 0)
    }

    /// The Belastingdienst's own worked example for 2026 (single person).
    @Test func belastingdienstExample() {
        let e = Box3Estimate(savingsCents: 15_000_000, otherCents: 27_500_000, debtsCents: 10_000_000, facts: .bundled, partner: false)
        #expect(e.baseCents == 32_880_000)          // rendementsgrondslag €328.800
        #expect(e.taxableBaseCents == 26_944_300)   // grondslag €269.443
        #expect(e.share == 0.8194)                  // 81,94%
        #expect(e.benefitCents == 1_296_400)        // voordeel €12.964
        #expect(e.taxCents == 466_700)              // tax €4.667
    }

    @Test func debtsAboveThresholdAndPartner() {
        let e = Box3Estimate(savingsCents: 8_000_000, otherCents: 0, debtsCents: 1_380_000, facts: .bundled, partner: false)
        #expect(e.countedDebtsCents == 1_000_000)
        #expect(e.baseCents == 7_000_000)
        let p = Box3Estimate(savingsCents: 8_000_000, otherCents: 0, debtsCents: 0, facts: .bundled, partner: true)
        #expect(p.allowanceCents == 11_871_400 && p.taxCents == 0)
    }
}

@Suite struct SimulatorTests {
    let targets = [
        SplitTarget(bucket: .fixed, targetPercent: 50, isMaximum: true),
        SplitTarget(bucket: .leisure, targetPercent: 25, isMaximum: true),
        SplitTarget(bucket: .savings, targetPercent: 20, isMaximum: false),
        SplitTarget(bucket: .investing, targetPercent: 5, isMaximum: false),
    ]

    /// €4.000 income, €1.200 rent, €600 other fixed costs, €10.000 on the bank.
    var input: SimInput {
        SimInput(items: [
            RecurringItem(id: 1, name: "Salary", amountCents: 400_000, kind: .income, anchorDate: "2026-01-25"),
            RecurringItem(id: 2, name: "Rent", amountCents: 120_000, kind: .fixed, anchorDate: "2026-01-01"),
            RecurringItem(id: 3, name: "Other", amountCents: 60_000, kind: .fixed, anchorDate: "2026-01-01"),
        ], targets: targets, cashCents: 1_000_000, today: "2026-12-06")
    }

    @Test func annuityPayment() {
        let c = ScenarioChange(name: "House", kind: .house, startMonth: "2027-01", priceCents: 30_000_000,
                               ownMoneyCents: 0, ratePercent: 4, loanMonths: 360)
        // €300.000 at 4% over 30 years is €1.432,25 a month.
        #expect(c.loanPaymentCents == 143_225)
        var free = c; free.ratePercent = 0
        #expect(free.loanPaymentCents == 83_333)
        var cash = c; cash.loanMonths = 0
        #expect(cash.loanCents == 0 && cash.upfrontCents == 30_000_000)
    }

    @Test func nothingSwitchedOnMatchesToday() {
        let off = ScenarioChange(name: "Car", kind: .car, isOn: false, startMonth: "2027-01", priceCents: 2_000_000)
        let r = Simulator.run(input, changes: [off], months: 12)
        #expect(r.scenario == r.baseline && r.findings.isEmpty && r.verdict == .fits)
        // Leisure is what's left and is spent, €200 is invested: the €800 savings stays on the bank each month.
        #expect(r.months.count == 13 && r.months[0].baselineCents == 1_000_000)
        #expect(r.months[12].baselineCents == 1_000_000 + 12 * 80_000)
        #expect(r.months.allSatisfy { $0.baselineCents == $0.scenarioCents })
    }

    @Test func newJobReplacesTheOldSalary() {
        let job = ScenarioChange(name: "Job", kind: .job, startMonth: "2027-03", monthlyIncomeCents: 500_000, replacesId: 1)
        #expect(job.monthlyNetCents(items: input.items) == 100_000)
        let r = Simulator.run(input, changes: [job], months: 12)
        #expect(r.scenario.incomeCents == 500_000 && r.scenarioLeftCents - r.baselineLeftCents == 100_000)
        // Same as today until March.
        #expect(r.months[2].scenarioCents == r.months[2].baselineCents)
        #expect(r.months[3].scenarioCents > r.months[3].baselineCents)
        #expect(r.verdict == .fits)
    }

    @Test func houseTakesOwnMoneyOnceAndSwapsRentForMortgage() {
        let house = ScenarioChange(name: "House", kind: .house, startMonth: "2027-01", priceCents: 30_000_000,
                                   ownMoneyCents: 500_000, oneOffCents: 300_000, ratePercent: 4, loanMonths: 360,
                                   monthlyCostCents: 10_000, replacesId: 2)
        #expect(house.upfrontCents == 800_000)
        let r = Simulator.run(input, changes: [house], months: 12)
        #expect(r.scenario.fixedCents == 60_000 + 10_000 + house.loanPaymentCents)
        // January: the upfront money leaves and the first new month is added.
        #expect(r.months[1].scenarioCents == 1_000_000 - 800_000 + Simulator.net(r.scenario))
        #expect(r.findings.contains { if case .bufferThin = $0 { true } else { false } })
        #expect(r.verdict == .tight)
    }

    @Test func tooExpensiveDoesNotFit() {
        let car = ScenarioChange(name: "Car", kind: .car, startMonth: "2027-01", priceCents: 9_000_000, ownMoneyCents: 2_000_000,
                                 ratePercent: 8, loanMonths: 24, monthlyCostCents: 30_000)
        let r = Simulator.run(input, changes: [car], months: 60)
        #expect(r.verdict == .doesNotFit)
        #expect(r.findings.contains { if case .runsOut = $0 { true } else { false } })
        // After two years the loan is paid off and the balance climbs again.
        #expect(r.months[60].scenarioCents > r.months[30].scenarioCents)
    }

    @Test func changesAreStored() throws {
        let db = try AppDatabase.inMemory()
        try db.save(ScenarioChange(name: "Car", kind: .car, startMonth: "2027-01", priceCents: 2_000_000, loanMonths: 60))
        var c = try db.scenarioChanges()[0]
        c.isOn = false
        try db.save(c)
        #expect(try db.scenarioChanges().map(\.isOn) == [false])
        _ = try Planner(db).simInput()
        try db.deleteScenarioChange(id: c.id!)
        #expect(try db.scenarioChanges().isEmpty)
    }
}

@Suite struct HistoryTests {
    @Test func totalCarriesTheLastKnownValueForward() {
        let a = [HistoryPoint(date: "2026-01-01", cents: 100), HistoryPoint(date: "2026-03-01", cents: 300)]
        let b = [HistoryPoint(date: "2026-02-01", cents: 50)]
        #expect(History.total([a, b]).map(\.cents) == [100, 150, 350])
    }

    @Test func savingAHoldingAddsAPointAndAccountsKeepTheirBalances() throws {
        let db = try AppDatabase.inMemory()
        var h = Holding(name: "VWRL", symbol: "VWRL", assetClass: .etf, quantity: 10, costBasisCents: 100_000, priceCents: 10_000, yieldPercent: 2)
        try db.save(h, on: "2026-10-01")
        h = try db.holdings()[0]
        h.priceCents = 9_000   // the price dropped
        try db.save(h, on: "2026-11-01")
        h.quantity = 20; h.costBasisCents = 190_000; h.priceCents = 11_000   // bought more, price recovered
        try db.save(h, on: "2026-12-01")
        let p = try db.holdingHistory(scope: nil)
        #expect(p.map(\.id) == ["total", "holding-\(h.id!)"])
        #expect(p[0].points.map(\.cents) == [100_000, 90_000, 220_000])
        #expect(p[0].paid.map(\.cents) == [100_000, 100_000, 190_000])
        #expect(p[0].passiveYearlyCents == 4_400)

        let savings = try db.addAccount(name: "Savings", institution: .knab, scope: .personal, interestRate: 2, balanceCents: nil)
        let card = try db.addAccount(name: "Card", institution: .ing, scope: .personal, isLiability: true, balanceCents: nil)
        try db.setManualBalance(accountId: savings.id!, cents: 500_000, date: "2026-10-01")
        try db.setManualBalance(accountId: savings.id!, cents: 600_000, date: "2026-12-01")
        try db.setManualBalance(accountId: card.id!, cents: 50_000, date: "2026-11-01")
        let a = try db.accountHistory(scope: .personal)
        #expect(a[0].points.map(\.cents) == [500_000, 450_000, 550_000])
        #expect(a[0].passiveYearlyCents == 12_000)
        #expect(try db.passiveIncome(scope: .personal) == PassiveIncome(interestCents: 12_000, portfolioCents: 4_400))
    }

    @Test func goalsOnTheSameSourceAreFilledOneAtATime() {
        let goals = [
            Goal(id: 1, name: "Trip", targetCents: 300_000, accountId: 7, priority: 1),
            Goal(id: 2, name: "Bike", targetCents: 200_000, accountId: 7, priority: 2),
            Goal(id: 3, name: "Laptop", targetCents: 200_000, priority: 3),
        ]
        func plan(_ balance: Int) -> MonthlyPlan {
            Planner.makePlan(income: 300_000, fixed: 100_000, subscriptions: 0, targets: [], accounts: [], goals: goals,
                             balances: [7: balance], settings: PlanSettings(), today: "2026-11-16")
        }
        let p = plan(100_000)
        #expect(p.goals[0].allocatedCents == 60_000 && p.goals[0].waitsFor == nil)
        #expect(p.goals[1].allocatedCents == 0 && p.goals[1].waitsFor == "Trip")
        #expect(p.goals[2].waitsFor == nil)
        // Once the first is reached, the next one on that account becomes the active one.
        let next = plan(350_000)
        #expect(next.goals[0].remainingCents == 0 && next.goals[1].waitsFor == nil && next.goals[1].allocatedCents == 60_000)
        // The balance is counted once: 300k fills the trip, the other 50k is the bike's.
        #expect(next.goals.map(\.savedCents) == [300_000, 50_000, 0])
    }
}

@Suite struct InvestmentMixTests {
    @Test func yourAgeInBonds() throws {
        var s = PlanSettings()
        #expect(s.bondPercent(today: "2026-12-11") == nil)
        s.birthYear = 2002
        #expect(s.bondPercent(today: "2026-12-11") == 24)
        let mix = s.investmentMix(cents: 10_000, today: "2026-12-11")
        #expect(mix?.bondsCents == 2_400 && mix?.sharesCents == 7_600)
        #expect(s.bondPercent(today: "2027-01-01") == 25)
        let db = try AppDatabase.inMemory()
        try db.save(s)
        #expect(try Planner(db).settings().birthYear == 2002)
    }
}
