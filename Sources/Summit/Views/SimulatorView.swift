import Charts
import SummitCore
import SwiftUI

struct SimulatorData {
    var input: SimInput
    var changes: [ScenarioChange]

    static func load(_ db: AppDatabase, today: String = Dates.today()) throws -> SimulatorData {
        SimulatorData(input: try Planner(db).simInput(today: today), changes: try db.scenarioChanges())
    }
}

struct SimulatorView: View {
    @Environment(AppModel.self) private var model
    @State private var data: SimulatorData?

    var body: some View {
        Page {
            if let data { SimulatorBody(data: data) }
        }
        .task(id: model.revision) {
            guard let db = model.db else { return }
            do { data = try SimulatorData.load(db) } catch { model.lastError = error.localizedDescription }
        }
    }
}

struct SimulatorBody: View {
    var data: SimulatorData
    @State private var editing: ScenarioChange?
    @State private var years = 5

    private var nextMonth: String { Day.add(months: 1, toMonth: Day.month(data.input.today)) }

    var body: some View {
        let result = Simulator.run(data.input, changes: data.changes, months: years * 12)
        let anyOn = data.changes.contains(where: \.isOn)

        PageHeader("Simulator", subtitle: "What if? Try a house, a new job or a car and see what it does to your money.",
                   info: Info.simulator)
            .sheet(item: $editing) { c in ChangeEditor(change: c, items: data.input.items) }

        if data.changes.isEmpty {
            Card {
                VStack(spacing: 18) {
                    EmptyHint(symbol: "wand.and.stars", title: "Start with a what-if",
                              message: "Pick something to try. Your real numbers stay untouched.")
                    HStack(spacing: Space.s) { ForEach(ScenarioKind.allCases) { starter($0) } }
                }
            }
        } else {
            changesCard.fixedSize(horizontal: false, vertical: true)
            if anyOn { SimFigures(result: result, cashCents: data.input.cashCents) }
            HStack(alignment: .top, spacing: Space.gap) {
                VStack(spacing: Space.gap) {
                    BalanceChartCard(result: result, years: $years).fixedSize(horizontal: false, vertical: true)
                    if anyOn { SplitCompareCard(result: result).fixedSize(horizontal: false, vertical: true) }
                }
                if anyOn, result.baseline.goals.contains(where: { $0.remainingCents > 0 }) {
                    GoalImpactCard(result: result, today: data.input.today).fixedSize(horizontal: false, vertical: true)
                        .frame(width: 360)
                }
            }
        }
    }

    private func blank(_ kind: ScenarioKind) -> ScenarioChange {
        var c = ScenarioChange(name: kind.defaultName, kind: kind, startMonth: nextMonth)
        let items = data.input.items
        switch kind {
        case .house:
            c.loanMonths = 360
            c.replacesId = items.first { i in i.kind == .fixed && ["rent", "huur"].contains { i.name.lowercased().contains($0) } }?.id
        case .job:
            c.replacesId = items.filter { $0.kind == .income }.max { $0.monthlyCents < $1.monthlyCents }?.id
        case .car:
            c.loanMonths = 60
        case .custom:
            break
        }
        return c
    }

    private func starter(_ kind: ScenarioKind) -> some View {
        Button { editing = blank(kind) } label: {
            VStack(spacing: 8) {
                Avatar(symbol: kind.symbol, size: 50)
                Text(kind.label).font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.ink)
            }
            .frame(width: 110)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var changesCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                CardTitle(title: "What if", subtitle: "Switch changes on and off to compare") {
                    HStack(spacing: 6) {
                        ForEach(ScenarioKind.allCases) { kind in
                            Button { editing = blank(kind) } label: { Label(kind.label, systemImage: "plus") }
                                .buttonStyle(QuietButtonStyle())
                        }
                    }
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 28), GridItem(.flexible())], spacing: 0) {
                    ForEach(data.changes) { c in ChangeRow(change: c, items: data.input.items) { editing = c } }
                }
            }
        }
    }
}

// MARK: - Changes list

struct ChangeRow: View {
    @Environment(AppModel.self) private var model
    var change: ScenarioChange
    var items: [RecurringItem]
    var onEdit: () -> Void

    private var detail: String {
        var parts = ["From \(Fmt.month(change.startMonth))"]
        let net = change.monthlyNetCents(items: items)
        if net != 0 { parts.append("\(Fmt.euroParts(net, signed: true).whole)/mo") }
        if change.upfrontCents > 0 { parts.append("\(Fmt.euroShort(change.upfrontCents)) upfront") }
        if change.upfrontCents < 0 { parts.append("\(Fmt.euroShort(-change.upfrontCents)) once") }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onEdit) {
                HStack(spacing: 12) {
                    Avatar(symbol: change.kind.symbol)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(change.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.ink).lineLimit(1)
                        Text(detail).font(.system(size: 11)).foregroundStyle(Palette.muted).lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .opacity(change.isOn ? 1 : 0.45)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Edit")
            Toggle("Include \(change.name)", isOn: Binding(get: { change.isOn }, set: { on in
                var c = change; c.isOn = on
                model.perform { try $0.save(c) }
            }))
            .toggleStyle(PillToggleStyle())
            .help(change.isOn ? "Leave out" : "Include")
        }
        .padding(.vertical, 10)
    }
}

// MARK: - Result

/// Three numbers: what's left each month, what goes to savings, and the tightest moment.
struct SimFigures: View {
    var result: SimResult
    var cashCents: Int

    var body: some View {
        let left = result.scenarioLeftCents, leftNow = result.baselineLeftCents
        let save = result.scenario.pot(.savings), saveNow = result.baseline.pot(.savings)
        HStack(spacing: Space.gap) {
            figure("Left each month", left, bad: left < 0, delta: left - leftNow,
                   sub: "now \(Fmt.euroParts(leftNow).whole), after fixed costs and subscriptions")
            figure("Goes to savings", save?.cents ?? 0, bad: false, delta: (save?.cents ?? 0) - (saveNow?.cents ?? 0),
                   sub: "\(Fmt.percent(save?.percent ?? 0)) of income, now \(Fmt.percent(saveNow?.percent ?? 0))")
            if let low = result.lowest {
                figure("Lowest balance", low.scenarioCents, bad: low.scenarioCents < 0, delta: nil,
                       sub: "in \(Fmt.month(low.month))" + (result.upfrontCents > 0 ? ", \(Fmt.euroShort(result.upfrontCents)) paid upfront" : ""))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func figure(_ label: String, _ cents: Int, bad: Bool, delta: Int?, sub: String) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 4) {
                Text(label).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.muted)
                HStack(alignment: .firstTextBaseline) {
                    Money(cents: cents, size: 28, weight: .bold, showCents: false, tint: bad ? Palette.bad : Palette.ink)
                    Spacer()
                    if let delta, delta != 0 {
                        Text(Fmt.euroParts(delta, signed: true).whole)
                            .font(.system(size: 12, weight: .bold)).monospacedDigit()
                            .foregroundStyle(delta > 0 ? Palette.onAccent : Palette.ink)
                            .padding(.horizontal, 9).padding(.vertical, 4)
                            .background(delta > 0 ? AnyShapeStyle(Palette.accent) : AnyShapeStyle(Palette.line), in: Capsule())
                    }
                }
                Text(sub).font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.faint)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: - Balance over time

struct BalanceChartCard: View {
    var result: SimResult
    @Binding var years: Int
    @State private var selected: Date?

    private struct Point: Identifiable {
        var date: Date; var month: SimMonth
        var id: String { month.month }
    }

    private var points: [Point] {
        result.months.compactMap { m in Day.date(m.month + "-01").map { Point(date: $0, month: m) } }
    }

    private func nearest(_ d: Date, in pts: [Point]) -> Point? {
        pts.min { abs($0.date.timeIntervalSince(d)) < abs($1.date.timeIntervalSince(d)) }
    }

    var body: some View {
        let pts = points
        let differs = pts.contains { $0.month.baselineCents != $0.month.scenarioCents }
        Card {
            VStack(alignment: .leading, spacing: 14) {
                InfoTitle(title: "Balance over time", subtitle: "Your accounts, month by month", info: Info.simBalance) {
                    HStack(spacing: 4) { ForEach([1, 5, 10, 30], id: \.self) { yearChip($0) } }
                }
                Flow(spacing: 14) {
                    if differs { LegendDot(label: "With changes", tint: Palette.ink) }
                    HStack(spacing: 5) {
                        Rectangle().fill(Palette.faint).frame(width: 12, height: 1.5)
                        Text(differs ? "As it is now" : "As it is now (switch a change on to compare)")
                            .font(.system(size: 12)).foregroundStyle(Palette.muted)
                    }
                }
                Chart {
                    if pts.contains(where: { $0.month.scenarioCents < 0 }) {
                        RuleMark(y: .value("Euro", 0)).foregroundStyle(Palette.bad).lineStyle(StrokeStyle(lineWidth: 1))
                    }
                    ForEach(pts) { p in
                        LineMark(x: .value("Month", p.date), y: .value("Euro", Double(p.month.baselineCents) / 100),
                                 series: .value("Line", "Now"))
                            .foregroundStyle(Palette.faint)
                            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [3, 4]))
                    }
                    if differs {
                        ForEach(pts) { p in
                            LineMark(x: .value("Month", p.date), y: .value("Euro", Double(p.month.scenarioCents) / 100),
                                     series: .value("Line", "With changes"))
                                .foregroundStyle(Palette.ink)
                                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                        }
                    }
                    if let sel = selected, let p = nearest(sel, in: pts) {
                        RuleMark(x: .value("Month", p.date)).foregroundStyle(Palette.line)
                        PointMark(x: .value("Month", p.date), y: .value("Euro", Double(p.month.scenarioCents) / 100))
                            .symbolSize(70).foregroundStyle(Palette.ink)
                            .annotation(position: .top, spacing: 8,
                                        overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                                BalanceTooltip(m: p.month, differs: differs)
                            }
                    }
                }
                .chartLegend(.hidden)
                .chartXSelection(value: $selected)
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 6)) { v in
                        AxisValueLabel {
                            if let d = v.as(Date.self) {
                                Text(years == 1 ? Fmt.shortMonth(Day.month(Day.string(d))) : String(Day.string(d).prefix(4)))
                                    .foregroundStyle(Palette.muted)
                            }
                        }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { v in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(Palette.line)
                        AxisValueLabel { Text(Fmt.compact(Int((v.as(Double.self) ?? 0) * 100))).foregroundStyle(Palette.muted) }
                    }
                }
                .frame(height: 270)
            }
        }
    }

    private func yearChip(_ y: Int) -> some View {
        let on = years == y
        return Button { withAnimation(.snappy) { years = y } } label: {
            Text("\(y)y").font(.system(size: 11, weight: .semibold))
                .foregroundStyle(on ? AnyShapeStyle(Palette.canvas) : AnyShapeStyle(Palette.ink))
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(on ? AnyShapeStyle(Palette.ink) : AnyShapeStyle(Palette.line), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(y) years")
    }
}

struct BalanceTooltip: View {
    var m: SimMonth
    var differs: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(Fmt.month(m.month)).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.6))
            if differs { row("With changes", m.scenarioCents, bold: true) }
            row("As it is now", m.baselineCents, bold: !differs)
            if differs {
                Divider().overlay(.white.opacity(0.2))
                row("Difference", m.scenarioCents - m.baselineCents, bold: false, signed: true)
            }
        }
        .font(.system(size: 12))
        .monospacedDigit()
        .foregroundStyle(.white)
        .padding(12)
        .frame(width: 210)
        .background(Palette.night, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: .black.opacity(0.25), radius: 12, y: 6)
    }

    private func row(_ label: String, _ cents: Int, bold: Bool, signed: Bool = false) -> some View {
        HStack {
            Text(label).foregroundStyle(.white.opacity(0.75))
            Spacer(minLength: 16)
            Text(Fmt.euroParts(cents, signed: signed).whole).fontWeight(bold ? .semibold : .regular)
        }
    }
}

// MARK: - Split and goals, before and after

struct SplitCompareCard: View {
    var result: SimResult

    var body: some View {
        let now = result.baseline, then = result.scenario
        Card {
            VStack(alignment: .leading, spacing: 14) {
                InfoTitle("Monthly split", subtitle: "Where each euro of income would go", info: Info.split)
                bar("Now", now)
                bar("With changes", then)
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
                    ForEach(then.pots) { pot in
                        let before = now.pot(pot.bucket)
                        GridRow {
                            HStack(spacing: 8) {
                                Circle().fill(Palette.bucket(pot.bucket)).frame(width: 8, height: 8)
                                Text(pot.bucket.label).font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.ink)
                            }
                            Text("\(Fmt.euroShort(before?.cents ?? 0)) · \(Fmt.percent(before?.percent ?? 0))")
                                .foregroundStyle(Palette.muted)
                            Image(systemName: "arrow.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Palette.faint)
                            Text("\(Fmt.euroShort(pot.cents)) · \(Fmt.percent(pot.percent))")
                                .fontWeight(.semibold).foregroundStyle(Palette.ink)
                            StatusPill(status: pot.status).gridColumnAlignment(.trailing)
                        }
                        .font(.system(size: 13)).monospacedDigit()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func bar(_ label: String, _ plan: MonthlyPlan) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label).font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.muted)
                Spacer()
                Text("\(Fmt.euroShort(plan.incomeCents)) income").font(.system(size: 12)).monospacedDigit().foregroundStyle(Palette.muted)
            }
            SplitBar(pots: plan.pots, total: max(plan.incomeCents, plan.pots.map(\.cents).reduce(0, +))).frame(height: 14)
        }
    }
}

struct GoalImpactCard: View {
    var result: SimResult
    var today: String

    private struct Row: Identifiable {
        var id: Int64; var name: String; var symbol: String; var before: GoalProgress; var after: GoalProgress
    }

    private var rows: [Row] {
        result.baseline.goals.compactMap { b in
            guard b.remainingCents > 0, let a = result.scenario.goals.first(where: { $0.id == b.id }) else { return nil }
            return Row(id: b.id, name: b.goal.name, symbol: b.goal.symbol, before: b, after: a)
        }
    }

    private func ready(_ g: GoalProgress) -> String {
        guard g.remainingCents > 0 else { return "Reached" }
        guard let m = g.monthsToGo, m > 0 else { return "No money left for it" }
        return "Ready \(Fmt.month(Day.add(months: m, toMonth: Day.month(today))))"
    }

    var body: some View {
        if !rows.isEmpty {
            Card {
                VStack(alignment: .leading, spacing: 12) {
                    CardTitle("Your goals", subtitle: "From your monthly savings; upfront money isn't taken off")
                    VStack(spacing: 0) {
                        ForEach(rows) { r in
                            let same = r.before.monthsToGo == r.after.monthsToGo
                            let worse = (r.after.monthsToGo ?? .max) > (r.before.monthsToGo ?? .max)
                            HStack(spacing: 12) {
                                Avatar(symbol: r.symbol)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(r.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.ink).lineLimit(1)
                                    Text(same ? "\(ready(r.after)), no change" : "\(ready(r.after)), was \(Fmt.month(readyMonth(r.before)))")
                                        .font(.system(size: 11)).foregroundStyle(!same && worse ? Palette.bad : Palette.muted)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 0)
                                Text(Fmt.euroShort(r.after.allocatedCents) + "/mo")
                                    .font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(Palette.ink)
                            }
                            .padding(.vertical, 10)
                        }
                    }
                }
            }
        }
    }

    private func readyMonth(_ g: GoalProgress) -> String {
        Day.add(months: g.monthsToGo ?? 0, toMonth: Day.month(today))
    }
}

// MARK: - Editor

struct ChangeEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var change: ScenarioChange
    @State private var price: String
    @State private var own: String
    @State private var oneOff: String
    @State private var rate: String
    @State private var term: String
    @State private var monthlyCost: String
    @State private var monthlyIncome: String
    /// Custom changes: money coming in instead of going out.
    @State private var bringsMoney: Bool
    let items: [RecurringItem]

    private static func euros(_ cents: Int) -> String { cents == 0 ? "" : String(abs(cents) / 100) }

    init(change: ScenarioChange, items: [RecurringItem]) {
        _change = State(initialValue: change)
        _price = State(initialValue: Self.euros(change.priceCents))
        _own = State(initialValue: Self.euros(change.ownMoneyCents))
        _oneOff = State(initialValue: Self.euros(change.oneOffCents))
        _rate = State(initialValue: change.ratePercent == 0 ? "" : String(change.ratePercent).replacingOccurrences(of: ".", with: ","))
        // Mortgages are entered in years, other loans in months.
        _term = State(initialValue: change.loanMonths == 0 ? "" : String(change.kind == .house ? change.loanMonths / 12 : change.loanMonths))
        _monthlyCost = State(initialValue: Self.euros(change.monthlyCostCents))
        _monthlyIncome = State(initialValue: Self.euros(change.monthlyIncomeCents))
        _bringsMoney = State(initialValue: change.kind == .custom && (change.monthlyIncomeCents > 0 || change.oneOffCents < 0))
        self.items = items
    }

    private func cents(_ s: String) -> Int { abs(Amount.cents(s) ?? 0) }

    /// The change as the fields stand now.
    private var draft: ScenarioChange {
        var c = change
        c.name = c.name.trimmingCharacters(in: .whitespaces)
        c.priceCents = 0; c.ownMoneyCents = 0; c.oneOffCents = 0; c.ratePercent = 0; c.loanMonths = 0
        c.monthlyCostCents = 0; c.monthlyIncomeCents = 0
        let r = Double(rate.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: "%", with: "")) ?? 0
        switch c.kind {
        case .house, .car:
            c.priceCents = cents(price); c.ownMoneyCents = min(cents(own), c.priceCents)
            c.oneOffCents = c.kind == .house ? cents(oneOff) : 0
            c.monthlyCostCents = cents(monthlyCost)
            c.ratePercent = max(0, r)
            c.loanMonths = max(0, Int(term) ?? 0) * (c.kind == .house ? 12 : 1)
        case .job:
            c.monthlyIncomeCents = cents(monthlyIncome)
        case .custom:
            if bringsMoney { c.monthlyIncomeCents = cents(monthlyCost); c.oneOffCents = -cents(oneOff) }
            else { c.monthlyCostCents = cents(monthlyCost); c.oneOffCents = cents(oneOff) }
        }
        return c
    }

    private var canSave: Bool {
        let c = draft
        guard !c.name.isEmpty else { return false }
        switch c.kind {
        case .house, .car: return c.priceCents > 0
        case .job: return c.monthlyIncomeCents > 0
        case .custom: return c.monthlyCostCents != 0 || c.monthlyIncomeCents != 0 || c.oneOffCents != 0 || c.replacesId != nil
        }
    }

    private var startMonths: [String] {
        let now = Day.month(Dates.today())
        let list = (0...120).map { Day.add(months: $0, toMonth: now) }
        return list.contains(change.startMonth) ? list : [change.startMonth] + list
    }

    private var replaceable: [RecurringItem] {
        switch change.kind {
        case .job: items.filter { $0.kind == .income }
        case .house, .car: items.filter { $0.kind != .income }
        case .custom: items
        }
    }

    var body: some View {
        let c = draft
        Form {
            TextField("Name", text: $change.name, prompt: Text(change.kind == .custom ? "e.g. Daycare, sabbatical, inheritance" : change.kind.defaultName)).focusHighlight()
            Picker("Starts", selection: $change.startMonth) {
                ForEach(startMonths, id: \.self) { Text(Fmt.month($0)).tag($0) }
            }

            switch change.kind {
            case .house, .car:
                SwiftUI.Section {
                    TextField("Price (€)", text: $price).focusHighlight()
                    TextField("Own money (€)", text: $own).focusHighlight()
                    if change.kind == .house { TextField("Buying costs (€)", text: $oneOff).focusHighlight() }
                } header: {
                    Text(change.kind == .house ? "The house" : "The car")
                } footer: {
                    if change.kind == .house {
                        Text("Buying costs are things like transfer tax, the notary, a valuation and mortgage advice. They come out of your own pocket.")
                    }
                }
                SwiftUI.Section {
                    TextField("Interest (% a year)", text: $rate, prompt: Text("e.g. 3,8")).focusHighlight()
                    TextField(change.kind == .house ? "Term (years)" : "Term (months)", text: $term).focusHighlight()
                    if c.loanCents > 0 {
                        LabeledContent("You borrow", value: Fmt.euroShort(c.loanCents))
                        LabeledContent("Monthly payment", value: Fmt.euro(c.loanPaymentCents))
                    }
                } header: {
                    Text(change.kind == .house ? "Mortgage" : "Loan")
                } footer: {
                    if c.priceCents > 0 && c.loanCents == 0 {
                        Text("No loan: the whole price is paid from your own money.")
                    } else if change.kind == .house {
                        Text("Annuity, before tax. Mortgage interest deduction can make the net amount lower; that isn't included.")
                    }
                }
                SwiftUI.Section {
                    TextField("Other monthly costs (€)", text: $monthlyCost).focusHighlight()
                    replacesPicker("Replaces")
                } footer: {
                    Text(change.kind == .house
                         ? "Home insurance, municipal taxes, maintenance. Pick your rent under Replaces so it stops when you move."
                         : "Insurance, road tax, fuel, maintenance. Pick what you'd stop paying, such as a train subscription.")
                }
            case .job:
                SwiftUI.Section {
                    TextField("Net income per month (€)", text: $monthlyIncome).focusHighlight()
                    replacesPicker("Replaces")
                } footer: {
                    Text("Fill in what lands on your account each month. Pick the income it replaces, or None for an extra income.")
                }
            case .custom:
                SwiftUI.Section {
                    Picker("It", selection: $bringsMoney) {
                        Text("Costs money").tag(false)
                        Text("Brings money in").tag(true)
                    }
                    .pickerStyle(.segmented)
                    TextField("Per month (€)", text: $monthlyCost).focusHighlight()
                    TextField("Once (€)", text: $oneOff).focusHighlight()
                    replacesPicker("Replaces")
                } footer: {
                    Text("Use Replaces on its own to see what happens when something stops, such as losing an income.")
                }
            }

            if canSave {
                SwiftUI.Section("Effect") {
                    let net = c.monthlyNetCents(items: items)
                    LabeledContent("Each month", value: Fmt.euroParts(net, signed: true).whole)
                    if c.upfrontCents != 0 {
                        LabeledContent(c.upfrontCents > 0 ? "Paid once" : "Received once", value: Fmt.euroShort(abs(c.upfrontCents)))
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            if let id = change.id {
                ToolbarItem(placement: .destructiveAction) {
                    Button("Delete", role: .destructive) { model.perform { try $0.deleteScenarioChange(id: id) }; dismiss() }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { let c = draft; model.perform { try $0.save(c) }; dismiss() }.disabled(!canSave)
            }
        }
    }

    private func replacesPicker(_ label: String) -> some View {
        Picker(label, selection: $change.replacesId) {
            Text("None").tag(Int64?.none)
            ForEach(replaceable) { i in Text("\(i.name) · \(Fmt.euroShort(i.monthlyCents))/mo").tag(Int64?.some(i.id!)) }
        }
    }
}
