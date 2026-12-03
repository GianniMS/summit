import SummitCore
import SwiftUI

struct GoalsData {
    var plan: MonthlyPlan
    var accounts: [Account]
    var holdings: [Holding]

    static func load(_ db: AppDatabase) throws -> GoalsData {
        GoalsData(plan: try Planner(db).plan(), accounts: try db.accounts().filter { $0.scope == .personal },
                  holdings: try db.holdings())
    }
}

struct GoalsView: View {
    @Environment(AppModel.self) private var model
    @State private var data: GoalsData?

    var body: some View {
        Page {
            if let data { GoalsBody(data: data) }
        }
        .task(id: model.revision) {
            guard let db = model.db else { return }
            do { data = try GoalsData.load(db) } catch { model.lastError = error.localizedDescription }
        }
    }
}

struct GoalsBody: View {
    var data: GoalsData
    @State private var editing: Goal?

    var body: some View {
        let savings = data.plan.pot(.savings)?.cents ?? 0
        PageHeader(title: "Goals", subtitle: "Your \(Fmt.euroShort(savings)) of monthly savings, shared over these goals in order.",
                   info: Info.goalPriority) {
            Button { editing = Goal(name: "", targetCents: 0, priority: (data.plan.goals.map(\.goal.priority).max() ?? 0) + 1) } label: {
                Label("New goal", systemImage: "plus")
            }
            .buttonStyle(PrimaryButtonStyle())
        }
        .sheet(item: $editing) { g in GoalEditor(goal: g, accounts: data.accounts, holdings: data.holdings) }

        if data.plan.goals.isEmpty {
            Card {
                EmptyHint(symbol: "flag", title: "No goals yet",
                          message: "Add something to save for: a trip, a new laptop, or an emergency buffer (switch on \"This is my emergency buffer\").")
            }
        }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: 18)], spacing: 18) {
            ForEach(data.plan.goals) { g in
                GoalCard(progress: g, holdings: data.holdings).onTapGesture { editing = g.goal }
            }
        }
    }
}

struct GoalCard: View {
    var progress: GoalProgress
    var holdings: [Holding] = []

    private var holding: Holding? {
        if case .holding(let id) = progress.goal.source { return holdings.first { $0.id == id } }
        return nil
    }

    private var sourceLine: String {
        let g = progress.goal
        let when = g.deadline.map { "by \(Fmt.day($0))" } ?? "no deadline"
        switch g.source {
        case .portfolio: return "Tracks your portfolio · \(when)"
        case .assetClass(let c): return "Tracks \(c.label.lowercased()) · \(when)"
        case .holding: return "Tracks \(holding?.name ?? "a holding") · \(when)"
        default: return g.isBuffer ? "Grows with your fixed costs" : (g.deadline.map { "By \(Fmt.day($0))" } ?? "No deadline")
        }
    }

    var body: some View {
        let g = progress
        Card {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Image(systemName: g.goal.symbol).font(.system(size: 16)).foregroundStyle(tint)
                        .frame(width: 38, height: 38)
                        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(g.goal.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.ink)
                            if g.goal.isBuffer { InfoButton("Emergency buffer", Info.buffer) }
                        }
                        Text(sourceLine).font(.system(size: 12)).foregroundStyle(Palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    if g.remainingCents == 0 {
                        StatusPill(status: .good, label: "Reached")
                    } else if !g.isOnTrack {
                        StatusPill(status: .warning, label: "Behind")
                    }
                }
                HStack(alignment: .firstTextBaseline) {
                    if let units = g.goal.targetUnits, let h = holding {
                        Text(HoldingRow.quantity(h.quantity)).font(.system(size: 30, weight: .medium)).monospacedDigit()
                            .foregroundStyle(Palette.ink)
                        Text("of \(HoldingRow.quantity(units)) \(h.symbol.isEmpty ? "units" : h.symbol) · \(Fmt.euroShort(g.savedCents))")
                            .font(.system(size: 13)).foregroundStyle(Palette.muted)
                    } else {
                        Money(cents: g.savedCents, size: 30, showCents: false)
                        Text("of \(Fmt.euroShort(g.targetCents))").font(.system(size: 13)).foregroundStyle(Palette.muted)
                    }
                    Spacer()
                    Text("\(Int((g.fraction * 100).rounded()))%").font(.system(size: 15, weight: .medium)).monospacedDigit()
                        .foregroundStyle(Palette.ink)
                }
                ProgressTrack(fraction: g.fraction, tint: tint, height: 10)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { gets; needs; ready }
                    HStack(spacing: 8) { gets; ready }
                    HStack(spacing: 8) { gets }
                }
            }
        }
        .contentShape(Rectangle())
    }

    private var tint: Tone {
        switch progress.goal.source {
        case .assetClass(let c): c.tint
        case .holding: holding?.assetClass.tint ?? Palette.fixed
        case .portfolio: Palette.fixed
        default: Palette.savings
        }
    }

    @ViewBuilder private var gets: some View {
        if progress.remainingCents > 0 {
            Chip(symbol: "arrow.down.to.line", label: "Gets",
                 value: progress.allocatedCents > 0 ? Fmt.euroShort(progress.allocatedCents) + "/mo" : "nothing yet",
                 valueTint: progress.allocatedCents > 0 ? Palette.savings : Palette.muted)
        } else {
            Chip(symbol: "checkmark", label: "Reached", value: nil)
        }
    }

    @ViewBuilder private var needs: some View {
        if let need = progress.monthlyNeededCents, need > 0 {
            Chip(symbol: "calendar", label: "Needs", value: Fmt.euroShort(need) + "/mo",
                 valueTint: progress.isOnTrack ? Palette.muted : Palette.warning)
        }
    }

    @ViewBuilder private var ready: some View {
        if let m = progress.monthsToGo, m > 0 {
            Chip(symbol: "flag.checkered", label: "Ready", value: Fmt.day(readyDate(m)), valueTint: Palette.ink)
        }
    }

    private func readyDate(_ months: Int) -> String {
        Day.add(months: months, toMonth: Day.month(Dates.today())) + "-01"
    }
}

struct GoalEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var goal: Goal
    @State private var targetText: String
    @State private var unitsText: String
    @State private var savedText: String
    @State private var hasDeadline: Bool
    @State private var deadline: Date
    @State private var kind: SourceKind
    @State private var accountId: Int64?
    @State private var assetClass: AssetClass
    @State private var holdingId: Int64?
    @State private var inUnits: Bool
    let accounts: [Account]
    let holdings: [Holding]

    enum SourceKind: String, CaseIterable, Identifiable {
        case manual = "By hand", account = "Bank account", portfolio = "Whole portfolio", assetClass = "Asset type", holding = "One holding"
        var id: String { rawValue }
        var isPortfolio: Bool { self == .portfolio || self == .assetClass || self == .holding }
    }

    static let symbols = ["flag", "airplane", "laptopcomputer", "car", "house", "gift", "graduationcap", "heart", "bicycle", "camera",
                          "lifepreserver", "chart.line.uptrend.xyaxis", "bitcoinsign.circle", "building.2"]

    init(goal: Goal, accounts: [Account], holdings: [Holding] = []) {
        _goal = State(initialValue: goal)
        _targetText = State(initialValue: goal.targetCents == 0 ? "" : String(goal.targetCents / 100))
        _unitsText = State(initialValue: goal.targetUnits.map(HoldingRow.quantity) ?? "")
        _savedText = State(initialValue: goal.savedCents == 0 ? "" : String(goal.savedCents / 100))
        _hasDeadline = State(initialValue: goal.deadline != nil)
        _deadline = State(initialValue: goal.deadline.flatMap(Day.date) ?? Calendar.current.date(byAdding: .month, value: 12, to: Date())!)
        _inUnits = State(initialValue: goal.targetUnits != nil)
        var k = SourceKind.manual, acc: Int64? = nil, cls = AssetClass.crypto, hid: Int64? = holdings.first?.id
        switch goal.source {
        case .manual: k = .manual
        case .account(let id): k = .account; acc = id
        case .portfolio: k = .portfolio
        case .assetClass(let c): k = .assetClass; cls = c
        case .holding(let id): k = .holding; hid = id
        }
        _kind = State(initialValue: k); _accountId = State(initialValue: acc ?? accounts.first?.id)
        _assetClass = State(initialValue: cls); _holdingId = State(initialValue: hid)
        self.accounts = accounts
        self.holdings = holdings
    }

    private var holding: Holding? { holdings.first { $0.id == holdingId } }
    private var units: Double? { Double(unitsText.replacingOccurrences(of: ",", with: ".")) }
    private var usesUnits: Bool { kind == .holding && inUnits }

    private var canSave: Bool {
        guard !goal.name.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        if goal.isBuffer { return true }
        if kind == .holding && holding == nil { return false }
        return usesUnits ? (units ?? 0) > 0 : (Amount.cents(targetText) ?? 0) > 0
    }

    var body: some View {
        Form {
            TextField("Name", text: $goal.name, prompt: Text(kind.isPortfolio ? "e.g. €25k invested" : "e.g. Japan trip"))
            Picker("Icon", selection: $goal.symbol) {
                ForEach(Self.symbols, id: \.self) { Image(systemName: $0).tag($0) }
            }

            SwiftUI.Section {
                Picker("Progress from", selection: $kind) {
                    ForEach(SourceKind.allCases.filter { !goal.isBuffer || !$0.isPortfolio }) { Text($0.rawValue).tag($0) }
                }
                switch kind {
                case .manual:
                    TextField("Saved so far (€)", text: $savedText)
                case .account:
                    Picker("Account", selection: $accountId) {
                        ForEach(accounts) { a in Text(a.name).tag(Int64?.some(a.id!)) }
                    }
                    Text("Progress is that account's balance.").font(.caption).foregroundStyle(.secondary)
                case .portfolio:
                    Text("Progress is the total value of everything under Portfolio.").font(.caption).foregroundStyle(.secondary)
                case .assetClass:
                    Picker("Asset type", selection: $assetClass) {
                        ForEach(AssetClass.allCases) { Label($0.label, systemImage: $0.symbol).tag($0) }
                    }
                    Text("Progress is the value of all your \(assetClass.label.lowercased()) holdings.").font(.caption).foregroundStyle(.secondary)
                case .holding:
                    if holdings.isEmpty {
                        Text("Add a holding under Portfolio first.").foregroundStyle(.secondary)
                    } else {
                        Picker("Holding", selection: $holdingId) {
                            ForEach(holdings) { h in Text(h.symbol.isEmpty ? h.name : "\(h.name) (\(h.symbol))").tag(Int64?.some(h.id!)) }
                        }
                        Picker("Target in", selection: $inUnits) {
                            Text("Euros").tag(false)
                            Text(holding?.symbol.isEmpty == false ? holding!.symbol : "Units").tag(true)
                        }
                        .pickerStyle(.segmented)
                    }
                }
            } header: {
                Text("Tracking")
            } footer: {
                if kind.isPortfolio {
                    Text("Portfolio goals get part of your monthly savings like any other goal — that's what you'd invest each month to get there.")
                }
            }

            SwiftUI.Section("Target") {
                if !kind.isPortfolio {
                    Toggle(isOn: $goal.isBuffer) {
                        HStack(spacing: 6) {
                            Text("This is my emergency buffer")
                            InfoButton("Emergency buffer", Info.buffer)
                        }
                    }
                }
                if goal.isBuffer && !kind.isPortfolio {
                    Text("The target is your monthly fixed costs + subscriptions × the buffer months (set under Healthy split → Targets & pots on the Overview).")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    if usesUnits {
                        TextField("Target amount", text: $unitsText, prompt: Text("e.g. 0,1"))
                        if let u = units, let h = holding {
                            Text("Worth \(Fmt.euro(Int((u * Double(h.priceCents)).rounded()))) at today's price.").font(.caption).foregroundStyle(.secondary)
                        }
                    } else {
                        TextField("Target (€)", text: $targetText)
                    }
                    Toggle("Deadline", isOn: $hasDeadline)
                    if hasDeadline { DatePicker("By", selection: $deadline, displayedComponents: .date) }
                    HStack {
                        Stepper("Priority: \(goal.priority)", value: $goal.priority, in: 1...20)
                        InfoButton("Priority", Info.goalPriority)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            if let id = goal.id {
                ToolbarItem(placement: .destructiveAction) {
                    Button("Delete", role: .destructive) { model.perform { try $0.deleteGoal(id: id) }; dismiss() }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save(); dismiss() }.disabled(!canSave)
            }
        }
    }

    private func save() {
        var g = goal
        switch kind {
        case .manual: g.source = .manual
        case .account: g.source = accountId.map(GoalSource.account) ?? .manual
        case .portfolio: g.source = .portfolio
        case .assetClass: g.source = .assetClass(assetClass)
        case .holding: g.source = holdingId.map(GoalSource.holding) ?? .manual
        }
        if kind.isPortfolio { g.isBuffer = false }
        g.targetUnits = usesUnits ? units : nil
        if !g.isBuffer { g.targetCents = usesUnits ? 0 : (Amount.cents(targetText) ?? 0) }
        g.savedCents = kind == .manual ? (Amount.cents(savedText) ?? 0) : 0
        g.deadline = hasDeadline && !g.isBuffer ? Day.string(deadline) : nil
        model.perform { try $0.save(g) }
    }
}
