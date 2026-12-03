import Foundation

/// Dutch tax and personal-finance rules, researched on 16 Nov 2026 from official sources.
/// 2027 items come from the Belastingplan 2027 (15 Sep 2026) and still need parliament's approval.
enum DutchRules {
    static var articles: [InfoArticle] { freelancer + vat + personal + investments }
    static var dates: [KeyDate] { freelancerDates + personalDates + investmentDates }

    // MARK: Sources
    static let bdTarieven = InfoSource("Belastingdienst: rates and tax credits 2026", "https://www.belastingdienst.nl/wps/wcm/connect/nl/voorlopige-aanslag/content/voorlopige-aanslag-tarieven-en-heffingskortingen")
    static let kvk2027 = InfoSource("KVK: plans for your eenmanszaak (Belastingplan 2027)", "https://www.kvk.nl/wetten-en-regels/plannen-voor-je-eenmanszaak-vof-maatschap-of-cv/")
    static let rijksBP2027 = InfoSource("Rijksoverheid: Belastingplan 2027", "https://www.rijksoverheid.nl/actueel/nieuws/2026/09/15/belastingplan-2027-voorstellen-voor-beter-werkend-belastingstelsel-en-gezonde-overheidsfinancien")
    static let bdAftrek = InfoSource("Belastingdienst: ondernemersaftrek 2026", "https://www.belastingdienst.nl/wps/wcm/connect/fisin/fisin2026/ondernemersaftrek_en_investeringsaftrek")
    static let bdUren = InfoSource("Belastingdienst: urencriterium", "https://www.belastingdienst.nl/wps/wcm/connect/bldcontentnl/belastingdienst/zakelijk/winst/inkomstenbelasting/inkomstenbelasting_voor_ondernemers/voorwaarden_urencriterium")
    static let kvkTarieven = InfoSource("KVK: tax rates 2026", "https://www.kvk.nl/geldzaken/belastingtarieven-2026/")
    static let forSource = InfoSource("Ondernemersplein: oudedagsreserve", "https://ondernemersplein.overheid.nl/subsidies-en-regelingen/oudedagsreserve/")
    static let zvwStcrt = InfoSource("Staatscourant: Zvw contribution 2026", "https://zoek.officielebekendmakingen.nl/stcrt-2025-38055.pdf")
    static let btwLogies = InfoSource("Belastingdienst: VAT on overnight stays 2026", "https://www.belastingdienst.nl/wps/wcm/connect/bldcontentnl/berichten/nieuws/btw-logies")
    static let btwAangifte = InfoSource("Ondernemersplein: filing your VAT return", "https://ondernemersplein.overheid.nl/geldzaken-en-belastingen/omzetbelasting-btw/btw-aangifte-doen/")
    static let korVoorwaarden = InfoSource("Belastingdienst: KOR conditions", "https://www.belastingdienst.nl/wps/wcm/connect/nl/btw/content/kor-voorwaarden")
    static let korAanmelden = InfoSource("Belastingdienst: registering for the KOR", "https://www.belastingdienst.nl/wps/wcm/connect/nl/btw/content/aanmelden-kor")
    static let factuureisen = InfoSource("Belastingdienst: invoice requirements", "https://www.belastingdienst.nl/wps/wcm/connect/bldcontentnl/belastingdienst/zakelijk/btw/administratie_bijhouden/facturen_maken/factuureisen/factuureisen")
    static let suppletie = InfoSource("Belastingdienst: correcting a VAT return", "https://www.belastingdienst.nl/wps/wcm/connect/bldcontentnl/belastingdienst/zakelijk/btw/btw_aangifte_doen_en_betalen/aangifte_corrigeren/aangifte_corrigeren")
    static let uitstel = InfoSource("Belastingdienst: extension for your tax return", "https://www.belastingdienst.nl/wps/wcm/connect/nl/belastingaangifte/content/ik-moet-aangifte-doen-maar-ik-wil-graag-uitstel-kan-dat")
    static let voorlopig = InfoSource("Belastingdienst: provisional assessment deadlines", "https://www.belastingdienst.nl/wps/wcm/connect/nl/voorlopige-aanslag/content/tot-wanneer-voorlopige-aanslag-aanvragen-wijzigen")
    static let belastingrente = InfoSource("Belastingdienst: tax interest rates", "https://www.belastingdienst.nl/wps/wcm/connect/bldcontentnl/standaard_functies/prive/contact/rechten_en_plichten_bij_de_belastingdienst/belastingrente/overzicht_percentages_belastingrente")
    static let bewaren = InfoSource("Belastingdienst: how long to keep records", "https://www.belastingdienst.nl/wps/wcm/connect/bldcontentnl/belastingdienst/zakelijk/ondernemen/administratie/hoelang-moet-u-gegevens-bewaren")
    static let kvkRekening = InfoSource("KVK: business account handy, not required", "https://www.kvk.nl/geldzaken/zakelijke-rekening-handig-niet-verplicht/")
    static let dbaHandhaving = InfoSource("Belastingdienst: enforcement of employment relationships", "https://www.belastingdienst.nl/wps/wcm/connect/nl/arbeidsrelaties/content/handhaving")
    static let baz = InfoSource("KVK: mandatory disability insurance explained", "https://www.kvk.nl/wetten-en-regels/de-verplichte-aov-voor-ondernemers-uitgelegd/")
    static let jaarruimte = InfoSource("Belastingdienst: lijfrente / income provisions 2026", "https://www.belastingdienst.nl/wps/wcm/connect/fisin/fisin2026/uitgaven_voor_inkomensvoorzieningen")
    static let etikettering = InfoSource("Belastingdienst: business or private assets", "https://www.belastingdienst.nl/wps/wcm/connect/bldcontentnl/belastingdienst/zakelijk/winst/inkomstenbelasting/inkomstenbelasting_voor_ondernemers/vermogensetikettering-bedrijfsmiddel")
    static let winstRekening = InfoSource("Belastingdienst: profit & loss account", "https://www.belastingdienst.nl/wps/wcm/connect/fisin/fisin2025/winst_en_verliesrekening_en_balans")

    // MARK: Freelancer income tax

    static let freelancer: [InfoArticle] = [
        InfoArticle(
            id: "ib-brackets", topic: .freelancer, title: "Income tax (box 1) 2026",
            summary: "Your profit plus any salary is taxed in box 1 at three rates. Two tax credits lower the bill for most people.",
            figures: [InfoFigure("Up to €38.883", "35,75%"), InfoFigure("€38.883 – €78.426", "37,56%"), InfoFigure("Above €78.426", "49,50%"),
                      InfoFigure("Algemene heffingskorting", "max €3.115, gone at €78.426"),
                      InfoFigure("Arbeidskorting", "max €5.685 (at €45.592), gone at €132.920")],
            points: [
                "Rates shown are for people below AOW age.",
                "2027 (proposed, not yet law): brackets 1 and 2 slightly lower, top-rate threshold frozen at €78.426, arbeidskorting +€173. KVK and Rijksoverheid give slightly different rates — treat as unconfirmed.",
            ],
            sources: [bdTarieven, kvk2027, rijksBP2027]),
        InfoArticle(
            id: "ondernemersaftrek", topic: .freelancer, title: "Deductions for entrepreneurs",
            summary: "If you work at least 1.225 hours a year on your business, you get the zelfstandigenaftrek; starters get extra. Then 12,7% of the remaining profit is tax-free (MKB-winstvrijstelling).",
            figures: [InfoFigure("Zelfstandigenaftrek 2026", "€1.200 (→ €900 in 2027, proposed)"), InfoFigure("Startersaftrek 2026", "€2.123 (→ €10 in 2027, gone in 2028, proposed)"),
                      InfoFigure("MKB-winstvrijstelling", "12,7% of profit"), InfoFigure("Urencriterium", "≥ 1.225 hours/year"),
                      InfoFigure("Deductions save at most", "37,56% (2nd bracket rate)")],
            points: [
                "Urencriterium: at least 1.225 hours, and more time on the business than on other work such as a job. Not reduced if you start mid-year.",
                "Keep an hours log: it's your proof for the urencriterium.",
                "Startersaftrek: if you weren't an entrepreneur in 1+ of the previous 5 years and used the zelfstandigenaftrek at most twice in those years.",
                "The FOR (oudedagsreserve) can't be added to since 2023; existing reserves stay.",
            ],
            audience: .freelancer, sources: [bdAftrek, bdUren, kvkTarieven, kvk2027, forSource]),
        InfoArticle(
            id: "zvw", topic: .freelancer, title: "Zvw contribution (health insurance tax)",
            summary: "On top of income tax, self-employed people pay an income-related contribution for health insurance, charged with your income tax assessment.",
            figures: [InfoFigure("Rate 2026", "4,85% (was 5,26% in 2025)"), InfoFigure("Up to income", "€79.409"), InfoFigure("Maximum", "≈ €3.851 a year")],
            points: ["Include it when you reserve for tax: Summit's income-tax reserve percentage should cover income tax + Zvw."],
            audience: .freelancer, sources: [kvkTarieven, zvwStcrt]),
        InfoArticle(
            id: "ib-filing", topic: .freelancer, title: "Filing and paying income tax",
            summary: "File by 1 May. Ask for a provisional assessment (voorlopige aanslag) to pay monthly instead of one big bill, and to avoid tax interest.",
            figures: [InfoFigure("Deadline", "1 May (extension to ~1 Sep if requested before 1 May)"), InfoFigure("Late filing fine", "€469, up to €6.709"),
                      InfoFigure("Tax interest 2026", "5% (was 6,5%)"), InfoFigure("Interest runs from", "1 July after the tax year")],
            points: [
                "Request or change a voorlopige aanslag in Mijn Belastingdienst, up to 1 May of the next year (not after filing).",
                "Filing before 1 May — and the return being accepted as filed — avoids tax interest.",
            ],
            audience: .freelancer, sources: [uitstel, voorlopig, belastingrente]),
        InfoArticle(
            id: "administratie", topic: .freelancer, title: "Record-keeping",
            summary: "Keep your business records for 7 years (10 for real estate), including bank statements and your hours log.",
            figures: [InfoFigure("Retention", "7 years (real estate 10)"), InfoFigure("Business account", "not required, but advised")],
            points: [
                "Keep: general ledger, sales and purchase invoices, bank statements, debtors/creditors and hours records.",
                "The 7 years start once the records are no longer current.",
                "Cash on the business account is a business asset; interest on it is box 1 profit, not box 3.",
                "Assets used >90% for the business must be business assets, <10% must be private.",
            ],
            audience: .freelancer, sources: [bewaren, kvkRekening, etikettering, winstRekening]),
        InfoArticle(
            id: "wet-dba", topic: .freelancer, title: "Wet DBA: are you really self-employed?",
            summary: "Since 2025 the Belastingdienst enforces the rules on false self-employment again, with a soft landing in 2026. Most risk lies with your client, but you can lose your entrepreneur deductions on that work.",
            figures: [InfoFigure("2025", "enforcement back, no fines"), InfoFigure("2026", "fines only for intent or gross negligence"),
                      InfoFigure("2027", "full enforcement (trade press, unverified)")],
            points: [
                "Signs of real self-employment: several clients, your own tools and risk, no fixed hours set by the client, not doing the same work as employees.",
                "Back-assessments normally don't go further back than 1 January 2025.",
            ],
            audience: .freelancer, sources: [dbaHandhaving], confidence: .mixed),
        InfoArticle(
            id: "baz", topic: .pension, title: "Mandatory disability insurance (BAZ) is coming",
            summary: "A bill for compulsory basic disability insurance for the self-employed is in parliament. It's not law yet; the minister expects it no earlier than 2030.",
            figures: [InfoFigure("Premium", "≈ €177/month (2026 level), deductible"), InfoFigure("Benefit", "70% of profit, max minimum wage, after 2 years"),
                      InfoFigure("Opt-out", "with an equivalent private AOV")],
            audience: .freelancer, sources: [baz]),
        InfoArticle(
            id: "lijfrente", topic: .pension, title: "Building a pension: jaarruimte and lijfrente",
            summary: "Without an employer pension, you can deduct lijfrente premiums up to your jaarruimte. A lijfrente account isn't counted in box 3.",
            figures: [InfoFigure("Jaarruimte 2026", "30% of (income − €19.172), max €35.589"), InfoFigure("Income counted up to", "€137.800"),
                      InfoFigure("Reserveringsruimte 2026", "max €42.753 (unused room 2016–2025)")],
            points: [
                "Jaarruimte is based on last year's (2025) income.",
                "Deductible premiums save tax at your box 1 rate; the payout later is taxed in box 1.",
                "2027 (proposed): for incomes above €137.800 the pension tax benefit is reduced for 6 years; unclear whether this applies to lijfrente.",
            ],
            sources: [jaarruimte, rijksBP2027]),
    ]

    // MARK: VAT

    static let vat: [InfoArticle] = [
        InfoArticle(
            id: "btw-basics", topic: .vat, title: "VAT rates and quarterly returns",
            summary: "Most services are 21%. You file and pay VAT every quarter, by the last day of the month after the quarter.",
            figures: [InfoFigure("Rates", "21% and 9%"), InfoFigure("Q1 / Q2 / Q3 / Q4 due", "30 Apr / 31 Jul / 31 Oct / 31 Jan"),
                      InfoFigure("Corrections > €1.000", "suppletie within 8 weeks"), InfoFigure("Corrections ≤ €1.000", "on your next return")],
            points: [
                "Since 1 January 2026, overnight stays moved from 9% to 21% (campsites stay 9%).",
                "Proposed for 2028: flowers/plants and balloon flights from 9% to 21%.",
                "Corrections can go back up to 5 years.",
            ],
            audience: .freelancer, sources: [btwAangifte, btwLogies, suppletie, rijksBP2027]),
        InfoArticle(
            id: "kor", topic: .vat, title: "KOR: no VAT for small businesses",
            summary: "With turnover up to €20.000 a year you can opt into the small-business scheme: you charge no VAT and file no returns, but also can't reclaim VAT on costs.",
            figures: [InfoFigure("Turnover limit", "€20.000 (this year and last)"), InfoFigure("Register", "≥ 4 weeks before the start date"),
                      InfoFigure("Minimum stay", "3 years")],
            points: [
                "Cross €20.000 during the year? Leave immediately and charge VAT from the invoice that crosses the limit.",
                "Usually only worth it if your clients are consumers and you have few costs with VAT.",
            ],
            audience: .freelancer, sources: [korVoorwaarden, korAanmelden]),
        InfoArticle(
            id: "factuur", topic: .vat, title: "What an invoice must show",
            summary: "Dutch invoices have fixed requirements; missing items can cost your client their VAT deduction.",
            points: [
                "Your and your client's full name and address.",
                "Your VAT number (btw-id) and KVK number.",
                "A unique, sequential invoice number; invoice date and date of supply.",
                "Description of what you supplied; amount excl. VAT per rate, the rate and the VAT amount.",
                "Simplified invoices are allowed up to €100.",
            ],
            audience: .freelancer, sources: [factuureisen]),
    ]

    static let freelancerDates: [KeyDate] = [
        KeyDate(id: "btw-q4", month: 1, day: 31, title: "VAT return Q4", detail: "File and pay VAT for October–December.", topic: .vat, audience: .freelancer),
        KeyDate(id: "btw-q1", month: 4, day: 30, title: "VAT return Q1", detail: "File and pay VAT for January–March.", topic: .vat, audience: .freelancer),
        KeyDate(id: "btw-q2", month: 7, day: 31, title: "VAT return Q2", detail: "File and pay VAT for April–June.", topic: .vat, audience: .freelancer),
        KeyDate(id: "btw-q3", month: 10, day: 31, title: "VAT return Q3", detail: "File and pay VAT for July–September.", topic: .vat, audience: .freelancer),
        KeyDate(id: "ib-deadline", month: 5, day: 1, title: "Income tax return deadline",
                detail: "File last year's return, or ask for an extension before today. Also the last day to request a voorlopige aanslag.", topic: .freelancer),
        KeyDate(id: "ib-opens", month: 3, day: 1, title: "Income tax return opens", detail: "You can file last year's return from today. Filing before 1 May avoids tax interest.", topic: .freelancer),
        KeyDate(id: "hours-check", month: 12, day: 1, title: "Check your hours log",
                detail: "Are you on track for 1.225 hours this year? You need them for the zelfstandigenaftrek.", topic: .freelancer, audience: .freelancer),
    ]

    // MARK: Personal

    static let box3Calc = InfoSource("Belastingdienst: box 3 calculation 2026", "https://www.belastingdienst.nl/wps/wcm/connect/nl/box-3/content/berekening-box-3-inkomen-2026")
    static let box3Tegenbewijs = InfoSource("Belastingdienst: actual return examples (tegenbewijs)", "https://www.belastingdienst.nl/wps/wcm/connect/nl/box-3/content/rekenvoorbeelden-berekening-werkelijk-rendement")
    static let box3New = InfoSource("Tweede Kamer: Wet werkelijk rendement box 3", "https://www.tweedekamer.nl/kamerstukken/wetsvoorstellen/detail?cfg=wetsvoorsteldetails&qry=wetsvoorstel%3A37053")
    static let box3Rijks = InfoSource("Rijksoverheid: plans for actual-return box 3", "https://www.rijksoverheid.nl/themas/werk/inkomstenbelasting/plannen-werkelijk-rendement-box-3")
    static let eigenRisico = InfoSource("Rijksoverheid: eigen risico", "https://www.rijksoverheid.nl/documenten/vraag-en-antwoord/zorgverzekering/eigen-risico-zorgverzekering")
    static let overstappen = InfoSource("Rijksoverheid: switching health insurer", "https://www.rijksoverheid.nl/onderwerpen/zorgverzekering/vraag-en-antwoord/overstappen-zorgverzekeraar")
    static let zorgtoeslag = InfoSource("Belastingdienst: zorgtoeslag income limits", "https://www.belastingdienst.nl/wps/wcm/connect/nl/zorgtoeslag/content/maximaal-inkomen-voor-zorgtoeslag")
    static let zorgtoeslag2027 = InfoSource("Belastingdienst: lower asset limits from 2027", "https://www.belastingdienst.nl/wps/wcm/connect/bldcontentnl/berichten/nieuws/toeslagen/lagere-vermogensgrenzen-zorgtoeslag-kindgebonden-budget-vanaf-1-januari-2027")
    static let abonnementen = InfoSource("Rijksoverheid: tacit renewal of subscriptions", "https://www.rijksoverheid.nl/onderwerpen/bescherming-van-consumenten/vraag-en-antwoord/mogen-abonnementen-stilzwijgend-verlengd-worden")
    static let acmOpzeggen = InfoSource("ACM ConsuWijzer: cancelling a subscription", "https://consument.acm.nl/aankoop-dienst-annuleren/abonnement-opzeggen")
    static let acmTelecom = InfoSource("ACM ConsuWijzer: when to cancel telecom", "https://consument.acm.nl/telefoon-internet-en-televisie/abonnementen/wanneer-abonnement-opzeggen")
    static let acmTelecomPrice = InfoSource("ACM ConsuWijzer: provider changes prices", "https://consument.acm.nl/telefoon-internet-en-televisie/abonnementen/aanbieder-verandert-prijzen-of-algemene-voorwaarden")
    static let acmEnergy = InfoSource("ACM ConsuWijzer: energy cancellation fee", "https://consument.acm.nl/elektriciteit-en-gas/overstappen-vergelijken-en-verhuizen/energiecontract-opzeggen-alles-over-opzegvergoeding-en-opzegtermijn")
    static let wtp = InfoSource("Rijksoverheid: transition to the new pension system", "https://www.rijksoverheid.nl/actueel/nieuws/2025/12/02/voldoende-tijd-voor-overgang-naar-nieuw-pensioenstelsel")
    static let aow = InfoSource("Rijksoverheid: AOW age 2032", "https://www.rijksoverheid.nl/actueel/nieuws/2026/11/13/aow-leeftijd-stijgt-niet-in-2032")
    static let krediet = InfoSource("Rijksoverheid: maximum credit charge", "https://www.rijksoverheid.nl/onderwerpen/bescherming-van-consumenten/vraag-en-antwoord/wat-is-kredietvergoeding-en-wat-is-het-maximale-kredietvergoedingspercentage")
    static let bnpl = InfoSource("Rijksoverheid: new rules for buy now pay later", "https://www.rijksoverheid.nl/actueel/nieuws/2025/10/31/nieuwe-regels-voor-buy-now-pay-later")
    static let bkr = InfoSource("BKR: registration FAQ", "https://www.bkr.nl/veelgestelde-vragen/registratie-bij-stichting-bkr/")
    static let nibudBuffer = InfoSource("Nibud: building a financial buffer", "https://www.nibud.nl/onderwerpen/sparen/een-financiele-buffer-opbouwen/")
    static let nibudWonen = InfoSource("Nibud: affordable renting", "https://www.nibud.nl/onderwerpen/wonen/betaalbaar-huren/")
    static let schenken = InfoSource("Belastingdienst: tax-free gifts", "https://www.belastingdienst.nl/wps/wcm/connect/nl/schenken/content/tot-welk-bedrag-belastingvrij-schenken")

    static let personal: [InfoArticle] = [
        InfoArticle(
            id: "box3-2026", topic: .box3, title: "Box 3 in 2026: tax on assumed returns",
            summary: "What you own on 1 January above the tax-free amount is taxed as if it earned a fixed return: low for savings, high for investments and crypto.",
            figures: [InfoFigure("Tax-free", "€59.357 per person (€118.714 partners)"), InfoFigure("Savings", "1,28% assumed (provisional)"),
                      InfoFigure("Investments & crypto", "6,00% assumed"), InfoFigure("Debts", "2,70% (above €3.800)"),
                      InfoFigure("Tax rate", "36%"), InfoFigure("Reference date", "1 January")],
            points: [
                "Example: €80.000 in savings → (€80.000 − €59.357) × 1,28% × 36% ≈ €95 tax (simplified).",
                "Moving savings into investments before 1 January raises the assumed return from 1,28% to 6%.",
                "Green investments are exempt up to €26.715 per person.",
                "Business money of an eenmanszaak is in box 1, not box 3. A lijfrente account isn't in box 3 either.",
                "2027 under current law (provisional, from the 2027 tax tables): tax-free €60.098 (€120.196 partners), investments 6,37%. A September plan to halve the tax-free amount was dropped in November 2026.",
            ],
            sources: [box3Calc]),
        InfoArticle(
            id: "box3-tegenbewijs", topic: .box3, title: "Lower actual return? Prove it",
            summary: "If your real return (interest, dividends, value change) was lower than the assumed return, you can report it with 'Opgaaf werkelijk rendement' and pay tax on the actual return instead.",
            figures: [InfoFigure("Actual return on investments", "dividends + value 31 Dec − value 1 Jan − purchases + sales"),
                      InfoFigure("2025 and later", "report it in the income tax return itself"),
                      InfoFigure("2020–2024", "'Opgaaf werkelijk rendement' in Mijn Belastingdienst")],
            points: [
                "Unrealised gains count: a rising portfolio usually makes the actual return higher than the assumed one, so this only helps in bad years.",
                "No tax-free amount applies to the actual return, and costs like transaction fees aren't deductible.",
                "Losses on one part of your assets offset gains on another; a negative total becomes €0. There's no loss carry-forward in the current system.",
                "The Belastingdienst always uses whichever result is better for you.",
                "A new box 3 based on actual returns: the Tweede Kamer passed it (12 Feb 2026) and an amendment taxing gains on sale of all financial instruments (12 Nov 2026). Planned start 1 January 2029; the Eerste Kamer still has to vote. It would allow loss carry-forward.",
            ],
            sources: [box3Tegenbewijs, box3New, box3Rijks, inBox3When, eersteKamerVote], confidence: .mixed),
        InfoArticle(
            id: "zorg", topic: .health, title: "Health insurance: deductible and switching",
            summary: "Everyone pays the first €385 of most care themselves. You can switch insurer once a year: sign up with a new one by 31 December.",
            figures: [InfoFigure("Eigen risico 2026", "€385"), InfoFigure("Eigen risico 2027", "€385"),
                      InfoFigure("Switch", "sign with new insurer by 31 Dec (they cancel the old one)"), InfoFigure("Late sign-up", "until 1 Feb, retroactive to 1 Jan")],
            points: [
                "Insurers publish next year's premiums before 12 November.",
                "Insurers must accept everyone for the basic policy.",
                "Check whether you use your supplementary cover; a voluntary higher eigen risico lowers the premium if you rarely need care.",
            ],
            sources: [eigenRisico, overstappen]),
        InfoArticle(
            id: "zorgtoeslag", topic: .health, title: "Zorgtoeslag (healthcare allowance)",
            summary: "A monthly allowance towards your premium if your income and assets are low enough.",
            figures: [InfoFigure("Income limit 2026", "€40.857 single, €51.142 with partner"),
                      InfoFigure("Asset limit 1 Jan 2026", "€146.011 single, €184.633 with partner"),
                      InfoFigure("Asset limit 2027", "€119.122 single, €158.748 with partner")],
            points: ["As a freelancer your income varies: update your expected income in Mijn toeslagen to avoid paying back later."],
            sources: [zorgtoeslag, zorgtoeslag2027]),
        InfoArticle(
            id: "abonnementen", topic: .contracts, title: "Subscriptions: cancel monthly after the first term",
            summary: "After the first fixed term, a subscription may only continue indefinitely, and you can cancel any time with at most one month's notice.",
            points: [
                "Trial subscriptions may not renew automatically into a paid one.",
                "Signed up online? You must be able to cancel online, and cancelling can't be harder than signing up.",
                "Since June 2026, webshops and apps must have a withdrawal button for the 14-day cooling-off period.",
            ],
            sources: [abonnementen, acmOpzeggen]),
        InfoArticle(
            id: "telecom-energy", topic: .contracts, title: "Phone, internet and energy contracts",
            summary: "Telecom contracts last at most 2 years, then you can leave with a month's notice. A price increase usually lets you cancel for free. Energy cancellation fees are capped by the supplier's actual loss.",
            figures: [InfoFigure("Telecom max term", "2 years"), InfoFigure("Notice after term", "max 1 month"),
                      InfoFigure("Variable/dynamic energy", "no cancellation fee")],
            points: [
                "Telecom: a price or terms change to your disadvantage usually lets you cancel free; an index stated in the contract or a VAT change doesn't.",
                "Fixed energy contract: a fee only if term and fee are in the contract, and at most your remaining use × (your tariff − the supplier's current tariff). If prices rose, the fee is €0.",
                "The Energiewet (since 1 Jan 2026) replaced ACM's earlier rules; check the current legal basis if a fee seems high.",
            ],
            sources: [acmTelecom, acmTelecomPrice, acmEnergy], confidence: .mixed),
        InfoArticle(
            id: "credit", topic: .credit, title: "Credit, BNPL and BKR",
            summary: "Consumer credit can cost at most 12% a year in 2026. From 20 November 2026, buy-now-pay-later providers need a licence and must check whether you can afford it.",
            figures: [InfoFigure("Max credit charge 2026", "12% a year (was 14%)"), InfoFigure("New EU credit rules (CCD2)", "from 20 Nov 2026"),
                      InfoFigure("BKR registration", "loans > €250, longer than 1 month"), InfoFigure("BKR history kept", "5 years after repayment")],
            points: [
                "Arrears are coded A after a warning; code 3 when ≥ €250 is written off. A negative code can block a mortgage.",
                "From 20 Nov 2026, BNPL (e.g. pay in 30 days / in 3 parts) includes a credit check and can show up at BKR.",
            ],
            sources: [krediet, bnpl, bkr]),
        InfoArticle(
            id: "nibud", topic: .credit, title: "Nibud guidance: buffer and housing",
            summary: "Nibud calculates a personal buffer instead of a fixed amount and advises saving 10% of net income until it's there. Housing at about 30% of income is usually seen as acceptable.",
            figures: [InfoFigure("Save towards buffer", "10% of net income"), InfoFigure("Replacing all furnishings", "≈ €10.500 single"),
                      InfoFigure("Housing costs", "≈ 30% of income (incl. energy, local taxes)")],
            sources: [nibudBuffer, nibudWonen]),
        InfoArticle(
            id: "pension-system", topic: .pension, title: "New pension system and AOW age",
            summary: "All pension funds move to the new system (Wtp) by 1 January 2028 at the latest. Your AOW age follows life expectancy and is set 5 years ahead.",
            figures: [InfoFigure("Wtp deadline", "1 Jan 2028"), InfoFigure("AOW age 2031–2032", "67 years and 3 months")],
            points: ["For people born in the 1990s the AOW age isn't fixed yet and will likely be above 67."],
            sources: [wtp, aow]),
        InfoArticle(
            id: "schenken", topic: .gifts, title: "Tax-free gifts 2026",
            summary: "Parents can give children €6.908 a year tax-free; anyone else €2.769. Once, children aged 18–40 can receive a larger tax-free gift.",
            figures: [InfoFigure("Parent → child, yearly", "€6.908"), InfoFigure("Others, yearly", "€2.769"),
                      InfoFigure("One-off, child 18–40", "€33.129 (or €69.009 for an expensive study)")],
            points: ["The one-off exemption replaces that year's normal exemption."],
            sources: [schenken]),
    ]

    // MARK: Investments & crypto

    static let inBox3When = InfoSource("Belastingdienst: when to report your actual return", "https://www.belastingdienst.nl/wps/wcm/connect/nl/box-3/content/wanneer-werkelijk-rendement-doorgeven")
    static let eersteKamerVote = InfoSource("Eerste Kamer: vote overview 12 Nov 2026", "https://www.eerstekamer.nl/behandeling/20261112/stemmingsoverzicht_tweede_kamer_5")
    static let bdCrypto = InfoSource("Belastingdienst: tax return and crypto", "https://www.belastingdienst.nl/wps/wcm/connect/nl/werk-en-inkomen/content/aangifte-doen-en-belasting-betalen-met-cryptos")
    static let bdCryptoBox1 = InfoSource("Belastingdienst: cryptocurrency", "https://www.belastingdienst.nl/wps/wcm/connect/nl/werk-en-inkomen/content/cryptovaluta")
    static let bdDac8 = InfoSource("Belastingdienst: more insight into crypto transactions (DAC8)", "https://over-ons.belastingdienst.nl/meer-zicht-op-cryptotransacties/")
    static let kgInaccessible = InfoSource("Kennisgroep: inaccessible crypto and box 3", "https://kennisgroepen.belastingdienst.nl/publicaties/kg20220265-niet-toegankelijke-cryptovaluta-en-box-3/")
    static let afmCrypto = InfoSource("AFM: crypto outside AFM supervision", "https://www.afm.nl/nl-nl/consumenten/themas/crypto/buiten-toezicht-afm")
    static let bdValuation = InfoSource("Belastingdienst: box 3 assets and debts 2026", "https://www.belastingdienst.nl/wps/wcm/connect/fisin/fisin2026/bezittingen_en_schulden_box_3_")
    static let bdShares = InfoSource("Belastingdienst: shares, bonds and similar", "https://www.belastingdienst.nl/wps/wcm/connect/bldcontentnl/belastingdienst/prive/vermogen_en_aanmerkelijk_belang/vermogen/wat_zijn_uw_bezittingen_en_schulden/uw_bezittingen/aandelen_obligaties_winstbewijzen_en_dergelijke")
    static let bdCredit = InfoSource("Belastingdienst: tax to be credited 2026", "https://www.belastingdienst.nl/wps/wcm/connect/fisin/fisin2026/te_verrekenen_belasting")
    static let bdDividend = InfoSource("Belastingdienst: if you receive dividend", "https://www.belastingdienst.nl/wps/wcm/connect/bldcontentnl/belastingdienst/zakelijk/winst/dividendbelasting/als_u_dividend_ontvangt/als_u_dividend_ontvangt")
    static let bdSideIncome = InfoSource("Belastingdienst: which side income to declare", "https://www.belastingdienst.nl/wps/wcm/connect/nl/werk-en-inkomen/content/welke-bijverdiensten-moet-ik-aangeven")
    static let bdOndernemer = InfoSource("Belastingdienst: when are you an entrepreneur", "https://www.belastingdienst.nl/wps/wcm/connect/bldcontentnl/belastingdienst/zakelijk/winst/inkomstenbelasting/wanneer_bent_u_ondernemer_voor_de_inkomstenbelasting/wanneer_bent_u_ondernemer_voor_de_inkomstenbelasting")
    static let bdInternet = InfoSource("Belastingdienst: tax on internet sales", "https://www.belastingdienst.nl/wps/wcm/connect/nl/werk-en-inkomen/content/inkomstenbelasting-betalen-over-internetverkopen")
    static let sleutel2027 = InfoSource("Rijksfinanciën: tax key table 2027 (PDF)", "https://www.rijksfinancien.nl/sites/default/files/bestanden/belastingplan-2027/pakket-belastingplan-2027/Fiscale-sleuteltabel-2027-incl-correctie-tarieven-energiebelasting-zelfstandigenaftrek.pdf")

    static let investments: [InfoArticle] = [
        InfoArticle(
            id: "box3-calculation", topic: .box3, title: "How the box 3 tax is calculated",
            summary: "Take the assumed return on everything you own, multiply it by the share of your wealth that's above the tax-free amount, and pay 36% of that. Summit's Portfolio tab does this for you.",
            figures: [InfoFigure("1. Assumed return", "savings × 1,28% + investments × 6% − (debts − €3.800) × 2,70%"),
                      InfoFigure("2. Base", "assets − counted debts"), InfoFigure("3. Taxed part", "base − €59.357"),
                      InfoFigure("4. Share", "taxed part ÷ base"), InfoFigure("5. Benefit", "assumed return × share"),
                      InfoFigure("6. Tax", "36% of the benefit")],
            points: [
                "Belastingdienst example: €150.000 savings + €75.000 investments + €200.000 second home − €100.000 debt → €4.667 tax (single person). With a fiscal partner, the same assets give €1.842.",
                "Partners can split the taxed part between them in any ratio.",
                "The final savings and debt percentages for 2026 are set in early 2027.",
            ],
            sources: [box3Calc]),
        InfoArticle(
            id: "valuation", topic: .investments, title: "What your investments are worth for box 3",
            summary: "Box 3 uses the value on 1 January. Listed shares and ETFs: last year's closing price. Crypto: the rate on your platform at 0:00 on 1 January. Other assets: what a buyer would pay.",
            figures: [InfoFigure("Shares, ETFs, bonds", "closing value of the previous year"), InfoFigure("Crypto", "your platform's rate on 1 Jan, 0:00"),
                      InfoFigure("Unlisted / other assets", "market value (waarde in het economisch verkeer)")],
            points: [
                "Crypto you can no longer access still counts, at what the most interested buyer would pay — which can be nil.",
                "Coins from a fork count at their rate on 1 January.",
                "Domains, websites and NFTs held as an investment are 'other assets' at market value. No specific official guidance exists (unverified).",
            ],
            sources: [bdValuation, bdShares, bdCrypto, kgInaccessible], confidence: .mixed),
        InfoArticle(
            id: "crypto-tax", topic: .investments, title: "Crypto: box 3, unless it's work",
            summary: "For most people crypto is a box 3 investment: taxed at the 6% assumed return on its value on 1 January, with no tax on gains when you sell. It becomes box 1 income when it looks like work.",
            figures: [InfoFigure("Box 3", "6% assumed return (2026), value on 1 Jan"), InfoFigure("Mining", "box 1 if proceeds exceed costs"),
                      InfoFigure("Paid in crypto", "box 1, valued in euros when received"), InfoFigure("Protection", "none (no deposit or investor scheme)")],
            points: [
                "Private trading is treated like currency speculation: normally not box 1. Extra, work-like activity can make it 'result from other work' or business profit.",
                "Staking rewards and airdrops: no official guidance; usually they simply add to your box 3 assets for a private person (unverified).",
                "From 1 January 2026, crypto platforms collect data on your transactions and balances for the tax authorities (DAC8). The first report, over 2026, is due by 31 January 2027.",
                "The AFM supervises crypto providers under MiCA since 30 Dec 2024, but that's no guarantee for your money. NFTs and DeFi are largely outside supervision.",
            ],
            sources: [bdCrypto, bdCryptoBox1, bdDac8, afmCrypto]),
        InfoArticle(
            id: "dividend-tax", topic: .investments, title: "Dividend tax: get the withheld tax back",
            summary: "Dutch companies withhold 15% dividend tax. You get it back by crediting it in your income tax return. Foreign tax withheld can be credited up to the treaty rate.",
            figures: [InfoFigure("Dutch dividend tax", "15%, credited in your tax return"), InfoFigure("Foreign withholding", "credited up to the treaty rate (usually 15%)"),
                      InfoFigure("Above the treaty rate", "reclaim from the source country")],
            points: [
                "Your broker's annual statement shows the dividend tax withheld; enter it in the return.",
                "US dividends: 15% with a W-8BEN form at your broker (unverified on an official Dutch page).",
                "Irish-domiciled ETFs lose some US withholding inside the fund that you can't credit; US-domiciled ETFs often can't be bought by EU investors (PRIIPs). Both unverified.",
            ],
            sources: [bdCredit, bdDividend], confidence: .mixed),
        InfoArticle(
            id: "digital-income", topic: .investments, title: "Selling digital products or running a site on the side",
            summary: "If you earn from a website, apps or digital products without being a registered entrepreneur, that's usually box 1 'result from other work' — profit calculated like a business, but without the zelfstandigenaftrek.",
            figures: [InfoFigure("Side income online", "box 1, result from other work"), InfoFigure("Real business", "box 1, business profit (with deductions)"),
                      InfoFigure("Just owning it", "box 3 at market value (unverified)")],
            points: [
                "You're an entrepreneur if you're independent, expect a profit, take risk, and have several clients over a longer time.",
                "Occasional private sales (selling your own old stuff) aren't taxed; selling with a profit aim is.",
                "As an eenmanszaak, digital products you sell through your business are simply business profit.",
            ],
            sources: [bdSideIncome, bdOndernemer, bdInternet], confidence: .mixed),
        InfoArticle(
            id: "box3-2027", topic: .investments, title: "What changes for investors",
            summary: "2027 uses the current system with slightly higher figures. A new system that taxes real gains — including unrealised value growth each year — is planned for 1 January 2029.",
            figures: [InfoFigure("2027 tax-free (provisional)", "€60.098 (€120.196 partners)"), InfoFigure("2027 investments return (provisional)", "6,37%"),
                      InfoFigure("New system", "planned 1 Jan 2029"), InfoFigure("Losses in new system", "can be carried forward")],
            points: [
                "The new system taxes yearly value growth; after the November 2026 amendment, gains on sale are taxed for all financial instruments and real estate, with interest and dividends taxed yearly.",
                "Whether crypto falls under the gains-on-sale part is not confirmed yet (unverified).",
                "Status: passed by the Tweede Kamer; the Eerste Kamer still has to vote.",
            ],
            sources: [sleutel2027, box3New, eersteKamerVote], confidence: .mixed),
    ]

    static let investmentDates: [KeyDate] = [
        KeyDate(id: "dac8-first-report", month: 1, day: 31, year: 2027, title: "Crypto platforms report 2026 to the tax authorities",
                detail: "First DAC8 report: your 2026 crypto transactions and balances. Make sure your tax return matches.", topic: .investments),
    ]

    static let personalDates: [KeyDate] = [
        KeyDate(id: "zorg-switch", month: 12, day: 31, title: "Last day to switch health insurer",
                detail: "Sign with a new insurer today at the latest; they cancel your old policy.", topic: .health),
        KeyDate(id: "zorg-late", month: 2, day: 1, title: "Health insurance: last day to take out a policy",
                detail: "A new policy taken out by today still applies from 1 January.", topic: .health),
        KeyDate(id: "zorg-premiums", month: 11, day: 12, title: "Health premiums for next year published",
                detail: "Compare premiums and decide whether to switch before 31 December.", topic: .health),
        KeyDate(id: "bnpl-ccd2", month: 11, day: 20, year: 2026, title: "New credit rules (CCD2) start",
                detail: "Buy-now-pay-later needs a licence and a credit check from today.", topic: .credit),
    ]
}
