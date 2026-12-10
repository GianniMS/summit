import Charts
import SummitCore
import SwiftUI

struct BusinessData {
    var months: [BusinessMonth]          // newest first
    var settings: PlanSettings
    var balances: [AccountBalance]
    var monthlyCostsCents: Int           // recurring business costs
    var costs: [RecurringItem]
    var accounts: [Account]
    var filed: Set<String>
    var tips: [Tip]
    var today: String

    static func load(_ db: AppDatabase, today: String = Dates.today()) throws -> BusinessData {
        let p = Planner(db)
        let costs = try p.recurring(scope: .business, activeOnly: false).filter { $0.kind != .income }
        return BusinessData(months: try p.businessMonths(), settings: try p.settings(),
                            balances: try Analytics(db).balances(scope: .business),
                            monthlyCostsCents: costs.filter(\.isActive).map(\.monthlyCents).reduce(0, +),
                            costs: costs.sorted { $0.monthlyCents > $1.monthlyCents },
                            accounts: try db.accounts().filter { $0.scope == .business },
                            filed: try db.filedReturns(),
                            tips: try Advisor.tips(db, today: today).filter { $0.category == .business },
                            today: today)
    }

    /// VAT owed for a deadline's quarter, from the months entered.
    func vatDue(_ d: TaxDeadline) -> Int? {
        guard d.kind == .vat, let q = Int(d.period.dropFirst().prefix(1)), let y = Int(d.period.suffix(4)) else { return nil }
        let ms = months.filter { m in m.month.hasPrefix("\(y)") && ((Int(m.month.suffix(2)) ?? 1) - 1) / 3 + 1 == q }
        return ms.isEmpty ? nil : BusinessSummary(ms, incomeTaxPercent: settings.incomeTaxPercent).vatToReserveCents
    }

    var year: String { String(today.prefix(4)) }
    var ytd: BusinessSummary { BusinessSummary(months.filter { $0.month.hasPrefix(year) }, incomeTaxPercent: settings.incomeTaxPercent) }
    var bunqBalance: Int { balances.map { $0.balanceCents ?? 0 }.reduce(0, +) }

    struct Quarter: Identifiable { var q: Int; var summary: BusinessSummary; var due: String; var id: Int { q } }
    var quarters: [Quarter] {
        (1...4).map { q in
            let ms = months.filter { $0.month.hasPrefix(year) && ((Int($0.month.suffix(2)) ?? 1) - 1) / 3 + 1 == q }
            // VAT return is due at the end of the month after the quarter (Q1 → 30 April, Q4 → 31 January).
            let dueMonth = Day.add(months: q * 3, toMonth: "\(year)-01")
            return Quarter(q: q, summary: BusinessSummary(ms, incomeTaxPercent: settings.incomeTaxPercent),
                           due: Day.lastDay(ofMonth: dueMonth))
        }
    }
    var currentQuarter: Int { ((Int(today.dropFirst(5).prefix(2)) ?? 1) - 1) / 3 + 1 }
    /// VAT for quarters not yet filed (current + previous if its deadline hasn't passed).
    var openVatCents: Int {
        quarters.filter { $0.q == currentQuarter || ($0.q == currentQuarter - 1 && $0.due >= today) }
            .map(\.summary.vatToReserveCents).reduce(0, +)
    }
}

/// Loads and shows the business dashboard (used by the Business page and the Overview in Business scope).
struct BusinessPanel: View {
    @Environment(AppModel.self) private var model
    @State private var data: BusinessData?

    var body: some View {
        Group {
            if let data { BusinessBody(data: data) } else { ProgressView().frame(maxWidth: .infinity, minHeight: 200) }
        }
            .task(id: model.revision) {
                guard let db = model.db else { return }
                do { data = try BusinessData.load(db) } catch { model.lastError = error.localizedDescription }
            }
    }
}

struct BusinessView: View {
    var body: some View { Page { BusinessPanel() } }
}

struct BusinessBody: View {
    @Environment(AppModel.self) private var model
    var data: BusinessData
    @State private var editing: BusinessMonth?
    @State private var editingTax = false
    @State private var editingAccount: AccountBalance?
    @State private var addingAccount = false
    @State private var editingCost: RecurringItem?
    @State private var openTip: String?

    var body: some View {
        let ytd = data.ytd
        PageHeader(title: "Business", subtitle: "bunq: what's yours, and what belongs to the Belastingdienst.") {
            HStack(spacing: 8) {
                Button { editingTax = true } label: { Label("Tax \(Int(data.settings.incomeTaxPercent))%", systemImage: "percent") }
                    .buttonStyle(QuietButtonStyle())
                Button { editing = BusinessMonth(month: Day.month(data.today)) } label: { Label("Add month", systemImage: "plus") }
                    .buttonStyle(PrimaryButtonStyle())
            }
        }
        .sheet(item: $editing) { m in BusinessMonthEditor(month: m) }
        .sheet(isPresented: $editingTax) { TaxEditor(settings: data.settings) }
        .sheet(item: $editingAccount) { r in AccountEditor(account: r.account, balance: r.balanceCents) }
        .sheet(isPresented: $addingAccount) {
            AccountEditor(account: Account(name: "", institution: .bunq, identifier: "", scope: .business), balance: nil)
        }
        .sheet(item: $editingCost) { c in RecurringEditor(item: c, accounts: data.accounts) }

        TaxRemindersCard(data: data)

        if !data.tips.isEmpty {
            Card {
                VStack(alignment: .leading, spacing: 0) {
                    CardTitle("Needs attention")
                    ForEach(data.tips) { tip in
                        TipRow(tip: tip, isOpen: openTip == tip.id) {
                            withAnimation(.snappy) { openTip = openTip == tip.id ? nil : tip.id }
                        } onDismiss: { model.perform { try $0.dismissTip(tip.id) } }
                    }
                }
            }
        }

        Grid(horizontalSpacing: 18, verticalSpacing: 18) {
            GridRow {
                Card {
                    VStack(alignment: .leading, spacing: 0) {
                        InfoTitle("Safe to take out", subtitle: "\(data.year) profit after tax reserve, minus what you already took", info: Info.safeToDraw)
                        Color.clear.frame(height: 12)
                        Money(cents: ytd.safeToDrawCents, size: 40, tint: ytd.safeToDrawCents >= 0 ? Palette.ink : Palette.bad)
                        HStack(spacing: 8) {
                            Chip(symbol: "arrow.up.right", label: "Taken out", value: Fmt.euroShort(ytd.ownerDrawCents), valueTint: Palette.ink)
                        }
                        .padding(.top, 12)
                    }
                }
                .frame(maxHeight: .infinity)
                Card {
                    VStack(alignment: .leading, spacing: 0) {
                        CardTitle("Revenue \(data.year)", subtitle: "Excluding VAT")
                        Color.clear.frame(height: 12)
                        Money(cents: ytd.revenueCents, size: 34)
                        Flow(spacing: 18, lineSpacing: 12) {
                            RuledStat(label: "Costs", value: Fmt.compact(ytd.costsCents), tint: Palette.leisure)
                            RuledStat(label: "Profit", value: Fmt.compact(ytd.profitCents), tint: Palette.savings)
                            RuledStat(label: "Recurring", value: Fmt.compact(data.monthlyCostsCents) + "/mo", tint: Palette.fixed)
                        }
                        .padding(.top, 16)
                    }
                }
                .frame(maxHeight: .infinity)
                reserveCard(ytd)
            }
        }

        HStack(alignment: .top, spacing: 18) {
            chart.frame(maxWidth: .infinity)
            vatCard.frame(minWidth: 300, maxWidth: 380)
        }

        HStack(alignment: .top, spacing: 18) {
            accountsCard
            costsCard
        }

        monthsCard
    }

    private var accountsCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                CardTitle(title: "Business accounts", subtitle: "Balance \(Fmt.euroShort(data.bunqBalance))") {
                    Button { addingAccount = true } label: { Label("Add", systemImage: "plus") }.buttonStyle(QuietButtonStyle())
                }
                if data.balances.isEmpty {
                    EmptyHint(symbol: "building.columns", title: "No business accounts", message: "Add your bunq business account and any VAT or tax sub-accounts.")
                }
                ForEach(data.balances) { r in
                    HStack(spacing: 12) {
                        InstitutionBadge(institution: r.account.institution)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(r.account.name).font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.ink)
                            Text(r.asOf.map { "Updated \(Fmt.day($0))" } ?? "No balance yet").font(.system(size: 11)).foregroundStyle(Palette.muted)
                        }
                        Spacer()
                        Text(Fmt.euro(r.balanceCents)).font(.system(size: 14, weight: .semibold)).monospacedDigit().foregroundStyle(Palette.ink)
                    }
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                    .onTapGesture { editingAccount = r }
                }
            }
        }
    }

    private var costsCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                CardTitle(title: "Business costs", subtitle: "\(Fmt.euroShort(data.monthlyCostsCents)) a month, recurring") {
                    Button {
                        editingCost = RecurringItem(name: "", amountCents: 0, kind: .fixed, anchorDate: data.today, scope: .business)
                    } label: { Label("Add", systemImage: "plus") }.buttonStyle(QuietButtonStyle())
                }
                if data.costs.isEmpty {
                    EmptyHint(symbol: "tray", title: "No business costs", message: "Software, accountant, insurance, workspace…")
                }
                VStack(spacing: 0) {
                    ForEach(data.costs) { c in
                        RecurringRow(item: c, today: data.today).contentShape(Rectangle()).onTapGesture { editingCost = c }
                            .contextMenu {
                                Button("Edit…") { editingCost = c }
                                Button("Delete", role: .destructive) { model.perform { try $0.deleteRecurring(id: c.id!) } }
                            }
                        if c.id != data.costs.last?.id { Color.clear.frame(height: 2) }
                    }
                }
            }
        }
    }

    private func reserveCard(_ ytd: BusinessSummary) -> some View {
        let reserve = data.openVatCents + ytd.incomeTaxReserveCents
        let free = data.bunqBalance - reserve
        return Card {
            VStack(alignment: .leading, spacing: 12) {
                InfoTitle("Keep on bunq", subtitle: "Balance \(Fmt.euroShort(data.bunqBalance))", info: Info.keepOnBunq)
                reserveRow("Open VAT (Q\(data.currentQuarter))", data.openVatCents, Palette.investing)
                reserveRow("Income tax \(data.year) (\(Int(data.settings.incomeTaxPercent))% of profit)", ytd.incomeTaxReserveCents, Palette.fixed)
                Color.clear.frame(height: 2)
                HStack {
                    Text(free >= 0 ? "Free above reserves" : "Short on reserves").font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Palette.ink)
                    Spacer()
                    Text(Fmt.euroShort(free)).font(.system(size: 15, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(free >= 0 ? Palette.good : Palette.bad)
                }
                ProgressTrack(fraction: data.bunqBalance > 0 ? Double(reserve) / Double(data.bunqBalance) : 1,
                              tint: free >= 0 ? Palette.fixed : Palette.bad, height: 8)
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func reserveRow(_ label: String, _ cents: Int, _ tint: Tone) -> some View {
        HStack {
            RoundedRectangle(cornerRadius: 3).fill(tint).frame(width: 10, height: 10)
            Text(label).font(.system(size: 12)).foregroundStyle(Palette.muted)
            Spacer()
            Text(Fmt.euroShort(cents)).font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(Palette.ink)
        }
    }

    private var chart: some View {
        let ms = Array(data.months.prefix(12).reversed())
        return Card {
            VStack(alignment: .leading, spacing: 14) {
                CardTitle("Revenue and costs", subtitle: "Per month, excluding VAT")
                Flow(spacing: 14) {
                    LegendDot(label: "Revenue", tint: Palette.fixed)
                    LegendDot(label: "Costs", tint: Palette.leisure)
                }
                if ms.isEmpty {
                    EmptyHint(symbol: "chart.bar", title: "No months yet", message: "Add a month with revenue and costs.")
                } else {
                    Chart {
                        ForEach(ms) { m in
                            BarMark(x: .value("Month", m.month), y: .value("Euro", Double(m.revenueCents) / 100), width: .ratio(0.7))
                                .foregroundStyle(by: .value("Series", "Revenue")).position(by: .value("Series", "Revenue"))
                                .cornerRadius(5)
                            BarMark(x: .value("Month", m.month), y: .value("Euro", Double(m.costsCents) / 100), width: .ratio(0.7))
                                .foregroundStyle(by: .value("Series", "Costs")).position(by: .value("Series", "Costs"))
                                .cornerRadius(5)
                        }
                    }
                    .chartForegroundStyleScale(["Revenue": Palette.fixed, "Costs": Palette.leisure])
                    .chartLegend(.hidden)
                    .chartXAxis {
                        AxisMarks { v in AxisValueLabel { Text(Fmt.shortMonth(v.as(String.self) ?? "")).foregroundStyle(Palette.muted) } }
                    }
                    .chartYAxis {
                        AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { v in
                            AxisGridLine().foregroundStyle(Palette.line)
                            AxisValueLabel { Text(Fmt.compact(Int((v.as(Double.self) ?? 0) * 100))).foregroundStyle(Palette.muted) }
                        }
                    }
                    .frame(height: 230)
                }
            }
        }
    }

    private var vatCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                InfoTitle("VAT returns \(data.year)", subtitle: "Collected minus paid on costs", info: Info.vat)
                ForEach(data.quarters) { q in
                    HStack {
                        Text("Q\(q.q)").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink).frame(width: 28, alignment: .leading)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Due \(Fmt.day(q.due))").font(.system(size: 12)).foregroundStyle(Palette.muted)
                            Text("\(Fmt.compact(q.summary.vatCollectedCents)) in · \(Fmt.compact(q.summary.vatPaidCents)) out")
                                .font(.system(size: 11)).foregroundStyle(Palette.faint)
                        }
                        Spacer()
                        Text(Fmt.euroShort(q.summary.vatToReserveCents)).font(.system(size: 14, weight: .medium)).monospacedDigit()
                            .foregroundStyle(q.q == data.currentQuarter ? Palette.ink : Palette.muted)
                        if q.q < data.currentQuarter && q.due < data.today {
                            Image(systemName: "checkmark.circle").foregroundStyle(Palette.faint).help("Deadline passed")
                        } else if q.q == data.currentQuarter {
                            Image(systemName: "clock").foregroundStyle(Palette.investing).help("Current quarter")
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private var monthsCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                CardTitle("Months", subtitle: "Enter each month's totals from bunq or your invoices. Click a row to edit.")
                HStack {
                    Text("Month").frame(width: 110, alignment: .leading)
                    Spacer()
                    ForEach(["Revenue", "VAT in", "Costs", "VAT out", "Taken out"], id: \.self) {
                        Text($0).frame(width: 100, alignment: .trailing)
                    }
                }
                .font(.system(size: 11, weight: .medium)).foregroundStyle(Palette.muted)
                ForEach(data.months) { m in
                    HStack {
                        Text(Fmt.month(m.month)).frame(width: 110, alignment: .leading).foregroundStyle(Palette.ink)
                        Spacer()
                        let values = [m.revenueCents, m.vatCollectedCents, m.costsCents, m.vatPaidCents, m.ownerDrawCents]
                        ForEach(values.indices, id: \.self) { i in
                            Text(Fmt.euroShort(values[i])).frame(width: 100, alignment: .trailing).foregroundStyle(Palette.ink)
                        }
                    }
                    .font(.system(size: 13)).monospacedDigit()
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                    .onTapGesture { editing = m }
                    .contextMenu {
                        Button("Edit…") { editing = m }
                        Button("Delete", role: .destructive) { model.perform { try $0.deleteBusinessMonth(m.month) } }
                    }
                    Color.clear.frame(height: 2)
                }
            }
        }
    }
}

struct BusinessMonthEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var month: Date
    @State private var revenue: String
    @State private var vatIn: String
    @State private var costs: String
    @State private var vatOut: String
    @State private var draw: String
    private let isNew: Bool

    init(month m: BusinessMonth) {
        func t(_ c: Int) -> String { c == 0 ? "" : String(format: "%.2f", Double(c) / 100) }
        _month = State(initialValue: Day.date(m.month + "-01") ?? Date())
        _revenue = State(initialValue: t(m.revenueCents)); _vatIn = State(initialValue: t(m.vatCollectedCents))
        _costs = State(initialValue: t(m.costsCents)); _vatOut = State(initialValue: t(m.vatPaidCents))
        _draw = State(initialValue: t(m.ownerDrawCents))
        isNew = m.revenueCents == 0 && m.costsCents == 0
    }

    var body: some View {
        Form {
            DatePicker("Month", selection: $month, displayedComponents: .date)
            SwiftUI.Section("Revenue") {
                TextField("Revenue excl. VAT (€)", text: $revenue).focusHighlight()
                HStack {
                    TextField("VAT charged (€)", text: $vatIn).focusHighlight()
                    Button("21%") { vatIn = pct(revenue, 21) }
                    Button("9%") { vatIn = pct(revenue, 9) }
                }
            }
            SwiftUI.Section("Costs") {
                TextField("Costs excl. VAT (€)", text: $costs).focusHighlight()
                HStack {
                    TextField("VAT paid (€)", text: $vatOut).focusHighlight()
                    Button("21%") { vatOut = pct(costs, 21) }
                }
            }
            SwiftUI.Section("You") {
                TextField("Owner withdrawal (€)", text: $draw).focusHighlight()
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    func c(_ s: String) -> Int { Amount.cents(s) ?? 0 }
                    let m = BusinessMonth(month: Day.month(Day.string(month)), revenueCents: c(revenue), vatCollectedCents: c(vatIn),
                                          costsCents: c(costs), vatPaidCents: c(vatOut), ownerDrawCents: c(draw))
                    model.perform { try $0.save(m) }
                    dismiss()
                }
            }
        }
    }

    private func pct(_ base: String, _ p: Int) -> String {
        String(format: "%.2f", Double(Amount.cents(base) ?? 0) * Double(p) / 10000)
    }
}

struct TaxEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var settings: PlanSettings

    var body: some View {
        Form {
            Stepper(value: $settings.incomeTaxPercent, in: 10...52, step: 1) {
                Text("Reserve \(Int(settings.incomeTaxPercent))% of profit for income tax")
            }
            Text("A rough reserve. Zelfstandigenaftrek and MKB-winstvrijstelling lower the real rate; 30–40% is a safe range for most freelancers. Check with your accountant.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
        .frame(width: 440)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { model.perform { try $0.save(settings) }; dismiss() }
            }
        }
    }
}

/// Next VAT and income tax returns, with a countdown and "mark as filed".
struct TaxRemindersCard: View {
    @Environment(AppModel.self) private var model
    var data: BusinessData

    private var items: [TaxDeadline] {
        let all = TaxDeadlines.all(today: data.today, filed: data.filed)
        let overdue = all.filter { !$0.isFiled && $0.due < data.today }
        let nextVat = all.first { !$0.isFiled && $0.kind == .vat && $0.due >= data.today }
        let nextIb = all.first { !$0.isFiled && $0.kind == .incomeTax && $0.due >= data.today }
        return overdue + [nextVat, nextIb].compactMap { $0 }
    }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                InfoTitle(title: "Tax returns", subtitle: "VAT every quarter, income tax every year",
                          info: "VAT returns are due on the last day of the month after each quarter (30 Apr, 31 Jul, 31 Oct, 31 Jan). Income tax is due 1 May. Mark a return as filed once you've submitted it in Mijn Belastingdienst Zakelijk; Summit reminds you a week before and on the day (turn this on in Settings).") {
                    if !model.remindersOn {
                        Button("Turn on reminders") { model.section = .settings }.buttonStyle(.link).font(.system(size: 12))
                    }
                }
                ForEach(items) { d in row(d) }
            }
        }
    }

    private func row(_ d: TaxDeadline) -> some View {
        let days = Day.daysBetween(data.today, d.due)
        let overdue = days < 0
        let soon = days <= 14
        let tint: Tone = overdue ? Palette.bad : (soon ? Palette.warning : Palette.fixed)
        return HStack(spacing: 14) {
            VStack(spacing: 0) {
                Text(overdue ? "LATE" : "\(days)").font(.system(size: overdue ? 12 : 20, weight: .semibold)).monospacedDigit()
                Text(overdue ? "" : (days == 1 ? "day" : "days")).font(.system(size: 9, weight: .semibold))
            }
            .foregroundStyle(tint)
            .frame(width: 54, height: 48)
            .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 2) {
                Text(d.title).font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.ink)
                Text("Due \(Fmt.day(d.due, relativeTo: data.today))" + (data.vatDue(d).map { " · about \(Fmt.euroShort($0)) to pay" } ?? ""))
                    .font(.system(size: 12)).foregroundStyle(overdue ? Palette.bad : Palette.muted)
            }
            Spacer()
            Button {
                model.perform { try $0.setFiled(d.id, true) }
            } label: { Label("Mark as filed", systemImage: "checkmark") }
            .buttonStyle(QuietButtonStyle())
        }
    }
}
