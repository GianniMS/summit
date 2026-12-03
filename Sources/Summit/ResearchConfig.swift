import Foundation
import SummitCore

/// What the research button researches. Stored per Mac.
struct ResearchConfig: Equatable {
    enum Topic: String, CaseIterable, Identifiable {
        case personal, investments, freelancer
        var id: String { rawValue }
        var label: String {
            switch self {
            case .personal: "Personal finance rules"
            case .investments: "Investments & crypto tax"
            case .freelancer: "Freelancer & business rules"
            }
        }
        var detail: String {
            switch self {
            case .personal: "Box 3, deposit guarantee, health insurance, contracts, credit, gifts"
            case .investments: "Valuation, crypto, dividend tax, side income, losses"
            case .freelancer: "Income tax & deductions, Zvw, VAT/KOR, Wet DBA, pension"
            }
        }
    }

    var banks: [Institution]
    var topics: Set<Topic>

    private static let banksKey = "researchBanks", topicsKey = "researchTopics"

    /// Saved setup, or: the banks you have accounts at, all topics.
    static func load(usedBanks: [Institution]) -> ResearchConfig {
        let d = UserDefaults.standard
        let banks = d.stringArray(forKey: banksKey).map { $0.compactMap(Institution.init(rawValue:)) }
            ?? Institution.popular.filter { usedBanks.contains($0) }
        let topics = d.stringArray(forKey: topicsKey).map { Set($0.compactMap(Topic.init(rawValue:))) } ?? Set(Topic.allCases)
        return ResearchConfig(banks: banks, topics: topics)
    }

    func save() {
        UserDefaults.standard.set(banks.map(\.rawValue), forKey: Self.banksKey)
        UserDefaults.standard.set(topics.map(\.rawValue), forKey: Self.topicsKey)
    }

    /// The task part of the research prompt.
    var promptScope: String {
        var lines: [String] = []
        if banks.isEmpty {
            lines.append("- Banks: none selected — skip bank-specific research.")
        } else {
            lines.append("- Banks to research (ignore banks not listed): \(banks.map(\.label).joined(separator: ", ")). For each: instant-access savings rates and tiers, plans/fees that affect interest, which deposit guarantee scheme covers it (country), and licence/brand changes (e.g. SNS, ASN Bank and RegioBank share one licence). Write one Info article per bank with id \"bank-<id>\" using these ids: \(banks.map { "\($0.label)=\($0.rawValue)" }.joined(separator: ", ")), and set the fact \"<id>.savings.rate\" (bunq: bunq.personal.bonusRate) when you verified it.")
        }
        if topics.contains(.personal) {
            lines.append("- Personal finance rules: box 3 (figures, calculation, reference date, tegenbewijs, next year's figures, status of the new actual-return system), deposit guarantee and investor compensation, health insurance, consumer contracts, credit/BKR, gifts.")
        }
        if topics.contains(.investments) {
            lines.append("- Investments & crypto tax (topic \"investments\"): valuation on 1 January (shares/ETFs, crypto, digital assets), crypto (box 3 vs box 1, staking/mining, DAC8 reporting, MiCA protection), Dutch dividend tax and crediting foreign withholding tax, side income from digital products, losses.")
        }
        if topics.contains(.freelancer) {
            lines.append("- Freelancer & business rules (eenmanszaak): income tax brackets and entrepreneur deductions, Zvw, VAT/KOR and deadlines, Wet DBA, disability insurance (BAZ), lijfrente.")
        }
        lines.append("- Anything newly relevant for the selected areas this year (new laws in force, announced changes for next year).")
        return lines.joined(separator: "\n")
    }
}
