import Foundation

/// Box 3 (savings & investments) estimate with the 2026 method: a fixed assumed return per category,
/// taxed only on the part of your wealth above the tax-free amount.
public struct Box3Estimate: Sendable, Equatable {
    public var savingsCents: Int
    public var otherCents: Int          // investments, crypto, digital assets
    public var debtsCents: Int
    public var allowanceCents: Int
    public var debtThresholdCents: Int
    public var savingsReturn: Double    // %, e.g. 1.28
    public var otherReturn: Double
    public var debtReturn: Double
    public var rate: Double             // %, e.g. 36

    /// Debts only count above the threshold.
    public var countedDebtsCents: Int { max(0, debtsCents - debtThresholdCents) }
    /// Rendementsgrondslag: everything you own minus counted debts.
    public var baseCents: Int { max(0, savingsCents + otherCents - countedDebtsCents) }
    /// Grondslag sparen en beleggen: the part above the tax-free amount.
    public var taxableBaseCents: Int { max(0, baseCents - allowanceCents) }
    /// Assumed return on everything (before the tax-free amount).
    public var assumedReturnCents: Double {
        Double(savingsCents) * savingsReturn / 100 + Double(otherCents) * otherReturn / 100 - Double(countedDebtsCents) * debtReturn / 100
    }
    /// Your taxable share of the base (aandeel), rounded down to 2 decimals of a percent like the Belastingdienst does.
    public var share: Double {
        guard baseCents > 0 else { return 0 }
        return (Double(taxableBaseCents) / Double(baseCents) * 10_000).rounded(.down) / 10_000
    }
    /// Taxable benefit: the assumed return (whole euros) × your share, rounded down to whole euros.
    public var benefitCents: Int {
        let returnEuros = (max(0, assumedReturnCents) / 100).rounded(.down)
        return Int((returnEuros * share).rounded(.down)) * 100
    }
    /// 36% of the benefit, in whole euros (rounded down).
    public var taxCents: Int { Int((Double(benefitCents / 100) * rate / 100).rounded(.down)) * 100 }
    /// Room left under the tax-free amount.
    public var roomCents: Int { max(0, allowanceCents - baseCents) }

    /// How much of the tax comes from the investments (their share of the assumed return).
    public var otherShareOfTaxCents: Int {
        guard assumedReturnCents > 0 else { return 0 }
        return Int((Double(taxCents) * (Double(otherCents) * otherReturn / 100) / assumedReturnCents).rounded())
    }

    /// Extra yearly tax when you move €1.000 from savings into investments (0 while under the tax-free amount).
    public var extraTaxPer1000Moved: Int {
        var moved = self
        moved.savingsCents = max(0, savingsCents - 100_000)
        moved.otherCents = otherCents + min(100_000, savingsCents)
        return moved.taxCents - taxCents
    }

    public init(savingsCents: Int, otherCents: Int, debtsCents: Int, facts: Facts, partner: Bool) {
        let mult = partner ? 2 : 1
        self.savingsCents = max(0, savingsCents)
        self.otherCents = max(0, otherCents)
        self.debtsCents = max(0, debtsCents)
        allowanceCents = facts.cents("box3.allowance") * mult
        debtThresholdCents = facts.cents("box3.debtThreshold") * mult
        savingsReturn = facts["box3.savingsReturn"]
        otherReturn = facts["box3.otherReturn"]
        debtReturn = facts["box3.debtReturn"]
        rate = facts["box3.rate"]
    }

    /// From your personal accounts and holdings (business money of an eenmanszaak is box 1, so it's left out).
    public init(balances: [AccountBalance], holdings: [Holding], facts: Facts, partner: Bool) {
        let personal = balances.filter { $0.account.scope == .personal }
        let savings = personal.filter { !$0.account.isLiability }.map { max(0, $0.balanceCents ?? 0) }.reduce(0, +)
        let debts = personal.filter(\.account.isLiability).map { abs($0.balanceCents ?? 0) }.reduce(0, +)
        let other = holdings.filter { $0.scope == .personal }.map(\.valueCents).reduce(0, +)
        self.init(savingsCents: savings, otherCents: other, debtsCents: debts, facts: facts, partner: partner)
    }
}
