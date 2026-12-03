import Foundation

// MARK: - Types

public struct InfoSource: Hashable, Sendable, Codable {
    public var title: String
    public var url: String
    public init(_ title: String, _ url: String) { self.title = title; self.url = url }
}

public enum InfoTopic: String, CaseIterable, Identifiable, Sendable, Codable {
    case protection, banks, box3, investments, freelancer, vat, health, contracts, pension, credit, gifts
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .protection: "Protection of your money"
        case .banks: "Your banks"
        case .box3: "Box 3: savings & investments"
        case .investments: "Investments & crypto tax"
        case .freelancer: "Income tax for freelancers"
        case .vat: "VAT (btw)"
        case .health: "Health insurance"
        case .contracts: "Contracts & subscriptions"
        case .pension: "Pension & disability"
        case .credit: "Credit & debts"
        case .gifts: "Gifts & inheritance"
        }
    }
    public var symbol: String {
        switch self {
        case .protection: "lock.shield"
        case .banks: "building.columns"
        case .box3: "percent"
        case .investments: "bitcoinsign.circle"
        case .freelancer: "person.badge.clock"
        case .vat: "doc.text"
        case .health: "cross.case"
        case .contracts: "signature"
        case .pension: "figure.walk"
        case .credit: "creditcard"
        case .gifts: "gift"
        }
    }
}

public enum Audience: String, Sendable, Codable { case everyone, freelancer }

public enum Confidence: String, Sendable, Codable {
    /// Every figure checked on an official page (government, regulator or the provider itself).
    case official
    /// Mostly official; some figures from reputable secondary sources (marked in the text).
    case mixed
    /// Could not be checked on an official page.
    case unverified
    public var label: String {
        switch self {
        case .official: "Checked on official sources"
        case .mixed: "Partly checked"
        case .unverified: "Not verified on an official page"
        }
    }
}

public struct InfoFigure: Hashable, Sendable, Codable {
    public var label: String
    public var value: String
    public init(_ label: String, _ value: String) { self.label = label; self.value = value }
}

public struct InfoArticle: Identifiable, Sendable, Codable {
    public var id: String
    public var topic: InfoTopic
    public var title: String
    public var summary: String
    public var figures: [InfoFigure]
    public var points: [String]
    public var audience: Audience
    public var sources: [InfoSource]
    /// Day the facts were checked ("yyyy-MM-dd").
    public var checked: String
    public var confidence: Confidence

    public init(id: String, topic: InfoTopic, title: String, summary: String, figures: [InfoFigure] = [], points: [String] = [],
                audience: Audience = .everyone, sources: [InfoSource], checked: String = Knowledge.checked,
                confidence: Confidence = .official) {
        self.id = id; self.topic = topic; self.title = title; self.summary = summary; self.figures = figures
        self.points = points; self.audience = audience; self.sources = sources; self.checked = checked; self.confidence = confidence
    }
}

/// A date that comes back every year (or once).
public struct KeyDate: Identifiable, Sendable, Codable {
    public var id: String
    public var month: Int
    public var day: Int
    /// Set for one-off dates.
    public var year: Int?
    public var title: String
    public var detail: String
    public var topic: InfoTopic
    public var audience: Audience

    public init(id: String, month: Int, day: Int, year: Int? = nil, title: String, detail: String, topic: InfoTopic,
                audience: Audience = .everyone) {
        self.id = id; self.month = month; self.day = day; self.year = year; self.title = title; self.detail = detail
        self.topic = topic; self.audience = audience
    }

    /// Next occurrence on or after `today`.
    public func next(after today: String) -> String? {
        let y = Int(today.prefix(4)) ?? 2026
        for year in (self.year.map { [$0] } ?? [y, y + 1]) {
            let d = String(format: "%04d-%02d-%02d", year, month, day)
            if d >= today { return d }
        }
        return nil
    }
}

// MARK: - Deposit guarantee exposure

/// How much of your money at one bank counts towards its deposit guarantee limit.
public struct GuaranteeExposure: Identifiable, Sendable, Equatable {
    public var institution: Institution
    /// Bank name, or the licence group when several brands share one limit.
    public var label: String
    /// "business" when a BV/VOF's money is covered separately from yours.
    public var holder: String
    public var scheme: String
    public var countedCents: Int
    public var personalCents: Int
    public var businessCents: Int
    public var limitCents: Int = 10_000_000
    public var id: String { institution.rawValue + holder }
    public var isOver: Bool { countedCents > limitCents }
    public var unprotectedCents: Int { max(0, countedCents - limitCents) }
}

public enum Protection {
    public static let limitCents = 10_000_000

    public static func scheme(_ i: Institution) -> String {
        switch i {
        case .ing, .rabobank, .abnamro, .bunq, .sns, .asn, .regiobank, .triodos: "Dutch deposit guarantee (DNB)"
        case .revolut: "Lithuanian deposit insurance"
        case .traderepublic: "German deposit guarantee (EdB)"
        case .knab: "Austrian deposit guarantee (Einlagensicherung AUSTRIA)"
        case .manual: "Depends on the bank"
        }
    }

    /// Groups balances per bank. An eenmanszaak's business money is added to the owner's own money (DNB rule);
    /// a BV's or VOF's business money has its own limit. Debts and negative balances don't count.
    public static func exposure(_ balances: [AccountBalance], form: BusinessForm) -> [GuaranteeExposure] {
        var out: [GuaranteeExposure] = []
        let used = balances.map(\.account.institution).filter { $0 != .manual }
        var seen = Set<String>()
        for bank in Institution.allCases where used.contains(bank) && !seen.contains(bank.licence) {
            seen.insert(bank.licence)
            let group = Set(used.filter { $0.licence == bank.licence })
            let rows = balances.filter { group.contains($0.account.institution) && !$0.account.isLiability }
            let personal = rows.filter { $0.account.scope == .personal }.map { max(0, $0.balanceCents ?? 0) }.reduce(0, +)
            let business = rows.filter { $0.account.scope == .business }.map { max(0, $0.balanceCents ?? 0) }.reduce(0, +)
            let label = group.count > 1 ? bank.licenceLabel : bank.label
            if form.sharesDepositGuaranteeWithOwner || business == 0 {
                out.append(GuaranteeExposure(institution: bank, label: label, holder: "you", scheme: scheme(bank),
                                             countedCents: personal + business, personalCents: personal, businessCents: business))
            } else {
                if personal > 0 {
                    out.append(GuaranteeExposure(institution: bank, label: label, holder: "you", scheme: scheme(bank),
                                                 countedCents: personal, personalCents: personal, businessCents: 0))
                }
                out.append(GuaranteeExposure(institution: bank, label: label, holder: "business", scheme: scheme(bank),
                                             countedCents: business, personalCents: 0, businessCents: business))
            }
        }
        return out.sorted { $0.countedCents > $1.countedCents }
    }
}

// MARK: - Content

public enum Knowledge {
    /// When the facts below were last checked.
    public static let checked = "2026-11-16"

    static let dnbLimit = InfoSource("DNB: up to which amount is my money protected", "https://www.dnb.nl/betrouwbare-financiele-sector/nederlandse-depositogarantie/tot-welk-bedrag-is-mijn-geld-beschermd/")
    static let dnbBusiness = InfoSource("DNB: deposit guarantee for business accounts", "https://www.dnb.nl/en/reliable-financial-sector/dutch-deposit-guarantee/does-the-deposit-guarantee-also-apply-to-my-business-accounts/")
    static let dnbFaq = InfoSource("DNB: FAQ deposit guarantee", "https://www.dnb.nl/en/reliable-financial-sector/dutch-deposit-guarantee/faq-dutch-deposit-guarantee/")
    static let dnbTemp = InfoSource("DNB: extended protection of temporary high balances (2024)", "https://www.dnb.nl/algemeen-nieuws/nieuws-2024/bescherming-van-rekeninghouders-door-de-nederlandse-depositogarantie-wordt-uitgebreid/")
    static let dnbInvestor = InfoSource("DNB: investor compensation scheme", "https://www.dnb.nl/betrouwbare-financiele-sector/beleggerscompensatie/")
    static let revolutDgs = InfoSource("Revolut: deposit insurance information (NL)", "https://www.revolut.com/en-NL/legal/deposit-insurance-information/")
    static let revolutSavings = InfoSource("Revolut: Instant Access Savings pre-contractual information", "https://www.revolut.com/en-NL/legal/pre-contractual-information-instant-access-savings-account/")
    static let revolutPlans = InfoSource("Revolut: pricing plans (NL)", "https://www.revolut.com/en-NL/our-pricing-plans/")
    static let revolutInvest = InfoSource("Revolut: how are my investments protected", "https://help.revolut.com/en-NL/help/wealth/stocks/more-help-with-stocks/investment-protection/how-are-my-investments-with-revolut-protected/")
    static let bunqRate = InfoSource("bunq: which interest rate applies to me", "https://help.bunq.com/articles/what-massinterest-rate-applies-to-me")
    static let bunqSavings = InfoSource("bunq: savings", "https://www.bunq.com/en-nl/savings")
    static let bunqBizSavings = InfoSource("bunq: business savings", "https://www.bunq.com/en-nl/business/savings")
    static let bunqPlans = InfoSource("bunq: business plans", "https://www.bunq.com/en-nl/business/plans")
    static let bunqAutoVat = InfoSource("bunq: how to set up AutoVAT", "https://help.bunq.com/en/articles/how-do-i-set-up-autovat")
    static let ingDgs = InfoSource("ING: depositor information sheet (PDF)", "https://assets.ing.com/m/523f2ea692924cc1/original/20250122-Depositor_information_template_DGS-EN-2025_v1_clean-1.pdf")
    static let ingRates = InfoSource("spaarrente.nl: ING rates (secondary source)", "https://www.spaarrente.nl/spaarbanken/ing")
    static let raisin = InfoSource("Raisin: savings rate news, 2 Nov 2026 (secondary source)", "https://www.raisin.com/nl-nl/nieuws/spaarrente-verhoging-2-november-2026/")

    public static var articles: [InfoArticle] { protection + banks + extra }

    static let protection: [InfoArticle] = [
        InfoArticle(
            id: "dgs-nl", topic: .protection, title: "Deposit guarantee: €100.000 per person, per bank",
            summary: "If a Dutch bank fails, DNB pays back your current and savings accounts at that bank up to €100.000. Different banks each have their own €100.000.",
            figures: [InfoFigure("Limit", "€100.000 per person per bank"), InfoFigure("Joint account", "split per holder, so up to €200.000 for two"),
                      InfoFigure("Payout", "within 7 working days"), InfoFigure("Temporary high balance", "+€500.000 for 6 months")],
            points: [
                "All accounts at one bank count together: current account + savings.",
                "Brands that share one banking licence share one €100.000. ING, ING Bank and ING Bank N.V. are one bank.",
                "Not every bank you use in the Netherlands is covered by DNB: Revolut is covered by Lithuania, Trade Republic by Germany. The amount is the same €100.000.",
                "SNS, ASN Bank and RegioBank are brands of one bank (de Volksbank): together they share one €100.000.",
                "Temporary high balances (house sale, insurance payout, compensation) get an extra €500.000 for 6 months after they arrive. You must claim this yourself. Individuals only.",
                "Not covered: shares, bonds, funds, insurance and crypto.",
            ],
            sources: [dnbLimit, dnbFaq, dnbTemp, ingDgs]),
        InfoArticle(
            id: "dgs-eenmanszaak", topic: .protection, title: "Eenmanszaak: business money counts with your own",
            summary: "For an eenmanszaak, money on the business account is added to your private money at the same bank. Together they are protected up to €100.000.",
            figures: [InfoFigure("Eenmanszaak", "business + private share €100.000 per bank"), InfoFigure("BV, VOF, CV", "own €100.000, separate from you")],
            points: [
                "DNB's example: €90.000 business + €20.000 private at one bank → €100.000 paid out.",
                "So VAT and income-tax reserves on bunq use up part of your own protection at bunq.",
                "Keep the total per bank under €100.000, or spread money over banks with separate licences.",
            ],
            audience: .freelancer, sources: [dnbBusiness]),
        InfoArticle(
            id: "dgs-revolut", topic: .protection, title: "Revolut is covered by Lithuania, not the Netherlands",
            summary: "Revolut Bank UAB's Dutch branch is covered by the Lithuanian deposit insurer, also with an NL IBAN. Up to €100.000 per person for current account and savings together.",
            figures: [InfoFigure("Scheme", "Indėlių ir investicijų draudimas (Lithuania)"), InfoFigure("Limit", "€100.000, current + savings combined"),
                      InfoFigure("Flexible Cash Funds", "not a deposit; investor scheme up to €22.000"), InfoFigure("Crypto", "no protection")],
            points: [
                "Revolut's own example: €90.000 savings + €20.000 current account → €100.000 paid out.",
                "Part of the savings can be held in a trust account at Deutsche Bank, covered by the German scheme.",
                "Flexible Cash Funds are money market funds: 'capital at risk', not covered by any deposit guarantee.",
            ],
            sources: [revolutDgs, revolutSavings, revolutInvest]),
        InfoArticle(
            id: "investor-comp", topic: .protection, title: "Investments: only covered if the broker fails",
            summary: "Shares, ETFs and funds are kept separate from the broker's own money. If the firm fails and your assets are missing, a compensation scheme pays up to a limit. Price drops are never covered.",
            figures: [InfoFigure("Dutch brokers", "€20.000 per investor"), InfoFigure("Revolut (Lithuania)", "€22.000"), InfoFigure("Crypto", "no scheme anywhere")],
            sources: [dnbInvestor, revolutInvest]),
    ]

    static let banks: [InfoArticle] = [
        InfoArticle(
            id: "bank-bunq", topic: .banks, title: "bunq",
            summary: "Highest personal savings rate of your banks right now, paid weekly. Business savings earn much less.",
            figures: [InfoFigure("Personal savings", "3,11% bonus rate (variable)"), InfoFigure("Base rate below threshold", "1,61% first €10k, 1,51% above"),
                      InfoFigure("Business savings", "0,75%"), InfoFigure("Interest paid", "weekly"),
                      InfoFigure("Business plans", "Free €0 · Core €7,99 · Pro €13,99 · Elite €23,99 /month")],
            points: [
                "New customers get the bonus rate on all EUR savings up to €100.000 until the next 1 January or 1 July.",
                "After that, a threshold is set (your highest balance of the past 6 months), reset on 1 January and 1 July. Only money above it earns the bonus rate.",
                "Opening right after 1 January or 1 July gives the longest bonus period.",
                "The savings rate doesn't depend on your plan. AutoVAT (automatic VAT reservation) needs Pro or Elite.",
                "Business savings: 3 withdrawals per month (2 in the first year).",
            ],
            sources: [bunqRate, bunqSavings, bunqBizSavings, bunqPlans, bunqAutoVat]),
        InfoArticle(
            id: "bank-revolut", topic: .banks, title: "Revolut",
            summary: "Instant Access Savings pays 2,50% on the first €2.500 on the free plan, then 1,25%. Interest is paid daily.",
            figures: [InfoFigure("Standard (free) / Plus €3,99", "2,50% up to €2.500, 1,25% above"), InfoFigure("Premium €10,99", "2,50% up to €5.000, 1,50% above"),
                      InfoFigure("Metal €19,99", "2,50% on everything"), InfoFigure("Ultra €65", "2,75% up to €100.000"),
                      InfoFigure("Interest paid", "daily")],
            points: [
                "Upgrading for interest alone: Metal pays for itself from about €21.700 in savings. Plus never does (same rate as Standard). Ultra doesn't either.",
                "Revolut can lower rates with 15 days' notice.",
                "Revolut reports savings data, including interest, to the Dutch tax authorities. Still check your pre-filled return.",
            ],
            sources: [revolutSavings, revolutPlans]),
        InfoArticle(
            id: "bank-ing", topic: .banks, title: "ING",
            summary: "No interest on the current account. The Oranje Spaarrekening pays roughly 1,00–1,25%, among the lowest. ing.nl couldn't be checked automatically: confirm in the app.",
            figures: [InfoFigure("Current account", "0%"), InfoFigure("Oranje Spaarrekening", "1,25% up to €10.000, 1,00% above (unverified)"),
                      InfoFigure("Interest paid", "once a year, 31 December"), InfoFigure("Fixed-term deposit", "1 yr 2,50% · 5 yr 2,70% (unverified)")],
            points: [
                "Package bonus (+0,5% Extra, +1% Max) only applies to the first €10.000 and doesn't cover the package fee on its own.",
                "Keep about one month of costs on the current account; the rest earns more elsewhere.",
            ],
            sources: [ingRates, ingDgs], confidence: .unverified),
        InfoArticle(
            id: "best-rates", topic: .banks, title: "How your banks compare",
            summary: "For instant-access savings: bunq personal 3,11% > Revolut 2,50% (first €2.500) > best Raisin partner banks ~2,45% > ING 1,00–1,25%. Use the research button in Settings to add the other banks you use.",
            points: ["Rates are variable and change often. Each figure here shows the date it was checked."],
            sources: [bunqRate, revolutSavings, raisin, ingRates], confidence: .mixed),
    ]

    /// Filled in from research on Dutch tax and personal finance rules.
    static var extra: [InfoArticle] { DutchRules.articles }

    public static var dates: [KeyDate] {
        [
            KeyDate(id: "box3-peildatum", month: 1, day: 1, title: "Box 3 reference date",
                    detail: "Your savings, investments and debts on this day decide your box 3 tax for the year.", topic: .box3),
            KeyDate(id: "bunq-reset-jan", month: 1, day: 1, title: "bunq bonus threshold resets",
                    detail: "Good moment to open bunq savings or move new money in: the bonus rate applies above your 6-month high.", topic: .banks),
            KeyDate(id: "bunq-reset-jul", month: 7, day: 1, title: "bunq bonus threshold resets",
                    detail: "The bonus threshold is recalculated from your highest balance of the past 6 months.", topic: .banks),
        ] + DutchRules.dates
    }

    /// Key dates in the coming `days` days, soonest first.
    public static func upcoming(from today: String, days: Int = 120, freelancer: Bool,
                                in all: [KeyDate] = Knowledge.dates) -> [(date: String, item: KeyDate)] {
        let end = Day.add(days: days, to: today)
        return all.filter { freelancer || $0.audience == .everyone }
            .compactMap { d in d.next(after: today).flatMap { $0 <= end ? ($0, d) : nil } }
            .sorted { $0.0 < $1.0 }
    }
}
