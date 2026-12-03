import SummitCore
import SwiftUI

struct PortfolioView: View {
    @Environment(AppModel.self) private var model
    @State private var holdings: [Holding] = []
    @State private var goals: [GoalProgress] = []
    @State private var accounts: [Account] = []
    @State private var editing: Holding?
    @State private var editingGoal: Goal?
    @State private var box3: Box3Estimate?
    @State private var settings = PlanSettings()

    var body: some View {
        Page {
            PortfolioBody(holdings: holdings, goals: goals, box3: box3, partner: settings.hasFiscalPartner,
                          onPartner: { on in var s = settings; s.hasFiscalPartner = on; model.perform { try $0.save(s) } },
                          onEdit: { editing = $0 },
                          onAdd: { editing = Holding(name: "", assetClass: .crypto, quantity: 0, scope: model.scope.scope ?? .personal) },
                          onEditGoal: { editingGoal = $0 },
                          onAddGoal: { editingGoal = Goal(name: "", targetCents: 0, priority: (goals.map(\.goal.priority).max() ?? 0) + 1,
                                                          symbol: "chart.line.uptrend.xyaxis", source: .portfolio) })
        }
        .task(id: "\(model.revision)-\(model.scope.rawValue)") {
            guard let db = model.db else { return }
            do {
                holdings = try db.holdings(scope: model.scope.scope)
                goals = try Planner(db).plan().goals.filter(\.goal.isPortfolioGoal)
                accounts = try db.accounts().filter { $0.scope == .personal }
                settings = try Planner(db).settings()
                box3 = Box3Estimate(balances: try Analytics(db).balances(scope: .personal), holdings: holdings,
                                    facts: try KnowledgeStore(db).facts(), partner: settings.hasFiscalPartner)
            } catch { model.lastError = error.localizedDescription }
        }
        .sheet(item: $editing) { HoldingEditor(holding: $0) }
        .sheet(item: $editingGoal) { GoalEditor(goal: $0, accounts: accounts, holdings: holdings) }
    }
}

extension AssetClass {
    var tint: Tone {
        switch self {
        case .crypto: Palette.cushion
        case .stock: Palette.fixed
        case .etf: Palette.savings
        case .digital: Palette.leisure
        case .other: Palette.muted
        }
    }
    var symbol: String {
        switch self {
        case .crypto: "bitcoinsign.circle"
        case .stock: "chart.line.uptrend.xyaxis"
        case .etf: "square.stack.3d.up"
        case .digital: "globe"
        case .other: "shippingbox"
        }
    }
}

struct PortfolioBody: View {
    var holdings: [Holding]
    var goals: [GoalProgress] = []
    var box3: Box3Estimate?
    var partner = false
    var onPartner: (Bool) -> Void = { _ in }
    var onEdit: (Holding) -> Void = { _ in }
    var onAdd: () -> Void = {}
    var onEditGoal: (Goal) -> Void = { _ in }
    var onAddGoal: () -> Void = {}

    private var summary: PortfolioSummary { PortfolioSummary(holdings) }
    private var classes: [AssetClass] { AssetClass.allCases.filter { c in holdings.contains { $0.assetClass == c } } }

    var body: some View {
        PageHeader(title: "Portfolio", subtitle: "Crypto, digital assets and investments you hold outside your bank accounts.") {
            Button(action: onAdd) { Label("Add holding", systemImage: "plus") }.buttonStyle(PrimaryButtonStyle())
        }
        HStack(alignment: .top, spacing: 18) {
            Card {
                VStack(alignment: .leading, spacing: 0) {
                    InfoTitle("Total value", subtitle: "\(holdings.count) holding\(holdings.count == 1 ? "" : "s")", info: Info.portfolio)
                    Color.clear.frame(height: 12)
                    Money(cents: summary.valueCents, size: 40)
                    Flow {
                        Chip(symbol: summary.gainCents >= 0 ? "arrow.up.right" : "arrow.down.right", label: "Gain",
                             value: "\(Fmt.euroParts(summary.gainCents, signed: true).whole)" + (summary.gainPercent.map { String(format: " (%+.0f%%)", $0) } ?? ""),
                             valueTint: summary.gainCents >= 0 ? Palette.good : Palette.bad)
                        Chip(symbol: "eurosign", label: "Paid", value: Fmt.euroShort(summary.costCents), valueTint: Palette.ink)
                    }
                    .padding(.top, 12)
                }
            }
            .frame(maxHeight: .infinity)
            Card {
                VStack(alignment: .leading, spacing: 14) {
                    CardTitle("Allocation", subtitle: "Share of the portfolio by type")
                    if summary.valueCents > 0 {
                        GeometryReader { geo in
                            HStack(spacing: 3) {
                                ForEach(classes) { c in
                                    RoundedRectangle(cornerRadius: 6).fill(c.tint)
                                        .frame(width: max(4, (geo.size.width - CGFloat(classes.count - 1) * 3) * CGFloat(summary.value(of: c)) / CGFloat(summary.valueCents)))
                                }
                            }
                        }
                        .frame(height: 14)
                        Flow(spacing: 18, lineSpacing: 12) {
                            ForEach(classes) { c in
                                RuledStat(label: "\(c.label) · \(Fmt.percent(Double(summary.value(of: c)) / Double(summary.valueCents) * 100))",
                                          value: Fmt.compact(summary.value(of: c)), tint: c.tint)
                            }
                        }
                    } else {
                        Text("Add a holding to see the split.").font(.system(size: 12)).foregroundStyle(Palette.muted)
                    }
                }
            }
            .frame(maxHeight: .infinity)
        }
        .fixedSize(horizontal: false, vertical: true)

        if let box3 { Box3Card(e: box3, partner: partner, onPartner: onPartner) }

        Card {
            VStack(alignment: .leading, spacing: 12) {
                InfoTitle(title: "Portfolio goals", subtitle: goals.isEmpty ? "Set a target for your portfolio, one asset type or one holding" : nil,
                          info: "A portfolio goal tracks the value of your whole portfolio, one asset type (e.g. crypto) or one holding, in euros or in units (e.g. 0,1 BTC). It gets part of your monthly savings, like any goal: that's what you'd invest each month to get there.") {
                    Button(action: onAddGoal) { Label("New portfolio goal", systemImage: "plus") }.buttonStyle(QuietButtonStyle())
                }
                if !goals.isEmpty {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 14)], spacing: 14) {
                        ForEach(goals) { g in
                            GoalCard(progress: g, holdings: holdings).onTapGesture { onEditGoal(g.goal) }
                        }
                    }
                }
            }
        }

        if holdings.isEmpty {
            Card {
                EmptyHint(symbol: "bitcoinsign.circle", title: "No holdings yet",
                          message: "Add crypto (BTC, ETH…), digital assets like domains or websites, or shares and ETFs.")
            }
        }
        ForEach(classes) { c in
            Card {
                VStack(alignment: .leading, spacing: 8) {
                    InfoTitle(c.label, subtitle: Fmt.euroShort(summary.value(of: c)), info: c.taxNote)
                    HStack {
                        Text("Holding").frame(maxWidth: .infinity, alignment: .leading)
                        Text("Amount").frame(width: 120, alignment: .trailing)
                        Text("Price").frame(width: 110, alignment: .trailing)
                        Text("Value").frame(width: 110, alignment: .trailing)
                        HStack(spacing: 4) { Text("Gain"); InfoButton("Gain", Info.costBasis) }.frame(width: 130, alignment: .trailing)
                    }
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(Palette.muted)
                    ForEach(holdings.filter { $0.assetClass == c }) { h in
                        HoldingRow(holding: h).contentShape(Rectangle()).onTapGesture { onEdit(h) }
                        Color.clear.frame(height: 2)
                    }
                }
            }
        }
    }
}

struct HoldingRow: View {
    var holding: Holding

    var body: some View {
        let h = holding
        HStack {
            HStack(spacing: 10) {
                Image(systemName: h.assetClass.symbol).font(.system(size: 14)).foregroundStyle(h.assetClass.tint)
                    .frame(width: 32, height: 32)
                    .background(h.assetClass.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(h.name).font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.ink)
                        if !h.symbol.isEmpty { Text(h.symbol.uppercased()).font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.muted) }
                    }
                    Text([h.platform, "price \(Fmt.day(h.priceDate))"].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.system(size: 11)).foregroundStyle(Palette.muted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(Self.quantity(h.quantity)).frame(width: 120, alignment: .trailing).foregroundStyle(Palette.ink)
            Text(Fmt.euro(h.priceCents)).frame(width: 110, alignment: .trailing).foregroundStyle(Palette.muted)
            Text(Fmt.euroShort(h.valueCents)).fontWeight(.semibold).frame(width: 110, alignment: .trailing).foregroundStyle(Palette.ink)
            VStack(alignment: .trailing, spacing: 1) {
                Text(Fmt.euroParts(h.gainCents, signed: true).whole)
                if let p = h.gainPercent { Text(String(format: "%+.1f%%", p).replacingOccurrences(of: ".", with: ",")).font(.system(size: 11)) }
            }
            .foregroundStyle(h.gainCents >= 0 ? Palette.good : Palette.bad)
            .frame(width: 130, alignment: .trailing)
        }
        .font(.system(size: 13))
        .monospacedDigit()
        .padding(.vertical, 6)
    }

    static func quantity(_ q: Double) -> String {
        q == q.rounded() ? String(Int(q)) : String(format: "%.8f", q).replacingOccurrences(of: "0+$", with: "", options: .regularExpression)
            .replacingOccurrences(of: ".", with: ",")
    }
}

struct HoldingEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var holding: Holding
    @State private var quantity: String
    @State private var price: String
    @State private var cost: String

    init(holding: Holding) {
        _holding = State(initialValue: holding)
        _quantity = State(initialValue: holding.quantity == 0 ? "" : HoldingRow.quantity(holding.quantity))
        _price = State(initialValue: holding.priceCents == 0 ? "" : String(format: "%.2f", Double(holding.priceCents) / 100))
        _cost = State(initialValue: holding.costBasisCents == 0 ? "" : String(format: "%.2f", Double(holding.costBasisCents) / 100))
    }

    private var qty: Double? { Double(quantity.replacingOccurrences(of: ",", with: ".")) }

    var body: some View {
        Form {
            Picker("Type", selection: $holding.assetClass) {
                ForEach(AssetClass.allCases) { Label($0.label, systemImage: $0.symbol).tag($0) }
            }
            TextField("Name", text: $holding.name, prompt: Text(holding.assetClass == .digital ? "e.g. summit.nl domain" : "e.g. Bitcoin"))
            if holding.assetClass != .digital {
                TextField("Symbol", text: $holding.symbol, prompt: Text("e.g. BTC"))
            }
            TextField("Where it's held", text: $holding.platform, prompt: Text("e.g. Bitvavo, Ledger, DEGIRO"))
            SwiftUI.Section {
                TextField("Amount", text: $quantity, prompt: Text(holding.assetClass == .crypto ? "0,05" : "1"))
                TextField("Current price per unit (€)", text: $price)
                HStack {
                    TextField("Total paid (€)", text: $cost)
                    InfoButton("Total paid", Info.costBasis)
                }
            } footer: {
                if let q = qty, let p = Amount.cents(price) {
                    Text("Value: \(Fmt.euro(Int((q * Double(p)).rounded())))").foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            if let id = holding.id {
                ToolbarItem(placement: .destructiveAction) {
                    Button("Delete", role: .destructive) { model.perform { try $0.deleteHolding(id: id) }; dismiss() }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    var h = holding
                    let newPrice = Amount.cents(price) ?? 0
                    if newPrice != h.priceCents || h.id == nil { h.priceDate = Dates.today() }
                    h.priceCents = newPrice
                    h.quantity = qty ?? 0
                    h.costBasisCents = Amount.cents(cost) ?? 0
                    h.symbol = h.symbol.uppercased().trimmingCharacters(in: .whitespaces)
                    model.perform { try $0.save(h) }
                    dismiss()
                }
                .disabled(holding.name.trimmingCharacters(in: .whitespaces).isEmpty || (qty ?? 0) <= 0)
            }
        }
    }
}

extension AssetClass {
    /// How this kind of asset is taxed for a private person in the Netherlands.
    var taxNote: String {
        switch self {
        case .crypto:
            "Tax: box 3, at the 6% assumed return (2026), valued at your platform's rate on 1 January at 0:00. Selling at a profit isn't taxed separately. Mining (if it earns more than it costs), being paid in crypto, or work-like trading is box 1. Since 2026 platforms report your transactions to the tax authorities (DAC8). No deposit or investor protection."
        case .stock, .etf:
            "Tax: box 3, at the 6% assumed return (2026), valued at last year's closing price. Dutch dividend tax (15%) is withheld and you get it back by crediting it in your tax return. Foreign withholding tax can be credited up to the treaty rate (usually 15%); anything above that, reclaim abroad."
        case .digital:
            "Tax: if you simply own it, box 3 as an 'other asset' at its market value on 1 January. If you earn from it (selling templates, running a site), that's box 1: business profit if you're an entrepreneur (as with your eenmanszaak), otherwise 'result from other work' — without the zelfstandigenaftrek."
        case .other:
            "Tax: most private assets that are investments count in box 3 at the assumed return for investments. Items for personal use (car, furniture) are exempt."
        }
    }
}

/// Estimated box 3 tax on your savings and portfolio.
struct Box3Card: View {
    var e: Box3Estimate
    var partner: Bool
    var onPartner: (Bool) -> Void

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                InfoTitle(title: "Box 3 tax estimate", subtitle: "Based on today's values; the real tax uses what you own on 1 January",
                          info: "Box 3 doesn't tax your real gains. It assumes a fixed return: low on savings, high on investments and crypto. Only the part of your wealth above the tax-free amount is taxed, at 36%. Business money of an eenmanszaak is in box 1 and isn't counted here. If your real return was lower, you can report it instead (see Info → Box 3).") {
                    Toggle("Fiscal partner", isOn: Binding(get: { partner }, set: onPartner))
                        .toggleStyle(.switch).controlSize(.small)
                        .help("With a fiscal partner the tax-free amount and debt threshold double. Enter both your assets for a correct estimate.")
                }
                HStack(alignment: .top, spacing: 28) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(e.taxCents > 0 ? "Estimated tax per year" : "No box 3 tax").font(.system(size: 12)).foregroundStyle(Palette.muted)
                        Money(cents: e.taxCents, size: 34, showCents: e.taxCents > 0, tint: e.taxCents > 0 ? Palette.ink : Palette.good)
                        if e.taxCents > 0 {
                            Text("of which ≈ \(Fmt.euroShort(e.otherShareOfTaxCents)) from your portfolio").font(.system(size: 12)).foregroundStyle(Palette.muted)
                        } else {
                            Text("\(Fmt.euroShort(e.roomCents)) left under the tax-free amount").font(.system(size: 12)).foregroundStyle(Palette.muted)
                        }
                    }
                    .frame(minWidth: 220, alignment: .leading)
                    VStack(spacing: 6) {
                        row("Savings", e.savingsCents, "× \(pct(e.savingsReturn))")
                        row("Investments, crypto & assets", e.otherCents, "× \(pct(e.otherReturn))")
                        if e.countedDebtsCents > 0 { row("Debts above \(Fmt.euroShort(e.debtThresholdCents))", -e.countedDebtsCents, "× \(pct(e.debtReturn))") }
                        Color.clear.frame(height: 2)
                        row("Tax-free amount", -e.allowanceCents, partner ? "with partner" : "per person")
                        row("Taxed part of your wealth", e.taxableBaseCents, e.baseCents > 0 ? "\(Int((Double(e.taxableBaseCents) / Double(e.baseCents) * 100).rounded()))% of it" : "")
                        row("Assumed return on that part", e.benefitCents, "× \(pct(e.rate)) tax")
                    }
                }
                if e.extraTaxPer1000Moved > 0 {
                    Label("Each €1.000 moved from savings into investments adds about \(Fmt.euro(e.extraTaxPer1000Moved)) box 3 tax a year (the assumed return jumps from \(pct(e.savingsReturn)) to \(pct(e.otherReturn))).",
                          systemImage: "arrow.left.arrow.right")
                        .font(.system(size: 12)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
                }
                Text("Calculated like the Belastingdienst (their 2026 example gives the same €4.667). An estimate, not tax advice: 2026 figures; 1 January 2027 values will be taxed with the 2027 figures (provisionally €60.098 tax-free, 6,37% on investments).")
                    .font(.system(size: 11)).foregroundStyle(Palette.faint)
            }
        }
    }

    private func pct(_ v: Double) -> String { String(format: "%.2f%%", v).replacingOccurrences(of: ".", with: ",").replacingOccurrences(of: ",00%", with: "%") }

    private func row(_ label: String, _ cents: Int, _ note: String) -> some View {
        HStack {
            Text(label).font(.system(size: 12)).foregroundStyle(Palette.ink)
            Spacer()
            Text(note).font(.system(size: 11)).foregroundStyle(Palette.muted)
            Text(Fmt.euroShort(cents)).font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(Palette.ink)
                .frame(width: 100, alignment: .trailing)
        }
    }
}
