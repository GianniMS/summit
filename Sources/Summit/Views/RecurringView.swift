import SummitCore
import SwiftUI

struct RecurringData {
    var items: [RecurringItem]
    var accounts: [Account]
    var today: String

    static func load(_ db: AppDatabase, scope: ScopeFilter, today: String = Dates.today()) throws -> RecurringData {
        RecurringData(items: try Planner(db).recurring(scope: scope.scope, activeOnly: false),
                      accounts: try db.accounts(), today: today)
    }

    func items(_ k: RecurringKind) -> [RecurringItem] {
        items.filter { $0.kind == k }.sorted { ($0.isActive ? 0 : 1, -$0.monthlyCents) < ($1.isActive ? 0 : 1, -$1.monthlyCents) }
    }
    func monthly(_ k: RecurringKind) -> Int { items.filter { $0.kind == k && $0.isActive }.map(\.monthlyCents).reduce(0, +) }
    func yearly(_ k: RecurringKind) -> Int { items.filter { $0.kind == k && $0.isActive }.map(\.yearlyCents).reduce(0, +) }
}

struct RecurringRow: View {
    var item: RecurringItem
    var today: String

    var body: some View {
        HStack(spacing: 12) {
            Avatar(letter: item.name, size: 36, filled: item.kind == .income)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.name).font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.ink)
                    if item.cancelCandidate { tag("Cancel?", Palette.leisure) }
                    if !item.isActive { tag("Paused", Palette.muted) }
                    if item.amountCents == 0 { tag("Planned", Palette.fixed) }
                    if let d = item.changeCents, d != 0 {
                        tag("\(d > 0 ? "▲" : "▼") \(Fmt.euro(abs(d)))", d > 0 && item.kind != .income ? Palette.bad : Palette.good)
                    }
                }
                Text("\(item.interval.label) · next \(item.nextDate(onOrAfter: today).map { Fmt.day($0, relativeTo: today) } ?? "—")")
                    .font(.system(size: 11)).foregroundStyle(Palette.muted)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(Fmt.euro(item.amountCents)).font(.system(size: 14, weight: .medium)).monospacedDigit()
                    .foregroundStyle(Palette.ink)
                if item.interval != .monthly {
                    Text("\(Fmt.euro(item.monthlyCents))/mo").font(.system(size: 11)).monospacedDigit().foregroundStyle(Palette.muted)
                }
            }
        }
        .padding(.vertical, 9)
        .opacity(item.isActive ? 1 : 0.5)
    }

    private func tag(_ s: String, _ tint: Tone) -> some View {
        Text(s).font(.system(size: 10, weight: .semibold)).foregroundStyle(tint)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(tint.opacity(0.12), in: Capsule())
    }
}

struct RecurringEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var item: RecurringItem
    @State private var amountText: String
    @State private var date: Date
    let accounts: [Account]

    init(item: RecurringItem, accounts: [Account]) {
        _item = State(initialValue: item)
        _amountText = State(initialValue: item.amountCents == 0 ? "" : String(format: "%.2f", Double(item.amountCents) / 100))
        _date = State(initialValue: Day.date(item.anchorDate) ?? Date())
        self.accounts = accounts
    }

    /// Income may be €0, so a future income stream can be set up before it starts paying.
    private var canSave: Bool {
        guard !item.name.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        let text = amountText.trimmingCharacters(in: .whitespaces)
        if item.kind == .income { return text.isEmpty || Amount.cents(text) != nil }
        return (Amount.cents(text) ?? 0) != 0
    }

    var body: some View {
        Form {
            TextField("Name", text: $item.name, prompt: Text("e.g. Rent, Netflix")).focusHighlight()
            Picker("Type", selection: Binding(
                get: { item.kind == .income },
                set: { item.kind = $0 ? .income : .fixed })) {
                Text("Income").tag(true)
                Text("Expense").tag(false)
            }
            .pickerStyle(.segmented)
            if item.kind != .income {
                Toggle(isOn: Binding(get: { item.kind == .subscription }, set: { item.kind = $0 ? .subscription : .fixed })) {
                    HStack(spacing: 6) {
                        Text("This is a subscription")
                        InfoButton("Subscriptions", Info.subscriptionToggle)
                    }
                }
            }
            TextField("Amount (€)", text: $amountText, prompt: Text("0.00")).focusHighlight()
            if item.kind == .income {
                Text("Leave at €0 for a future income stream. It shows as Planned and doesn't count until you fill in an amount.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Picker("Repeats", selection: $item.interval) {
                ForEach(Interval.allCases) { Text($0.label).tag($0) }
            }
            DatePicker("A date it's paid", selection: $date, displayedComponents: .date)
            Picker("Account", selection: $item.accountId) {
                Text("Not set").tag(Int64?.none)
                ForEach(accounts.filter { $0.scope == item.scope }) { a in Text(a.name).tag(Int64?.some(a.id!)) }
            }
            Toggle("Active", isOn: $item.isActive)
            if item.kind != .income { Toggle("Cancel candidate", isOn: $item.cancelCandidate) }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            if let id = item.id {
                ToolbarItem(placement: .destructiveAction) {
                    Button("Delete", role: .destructive) { model.perform { try $0.deleteRecurring(id: id) }; dismiss() }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    var i = item
                    i.amountCents = abs(Amount.cents(amountText) ?? 0)
                    i.anchorDate = Day.string(date)
                    i.name = i.name.trimmingCharacters(in: .whitespaces)
                    model.perform { try $0.save(i) }
                    dismiss()
                }
                .disabled(!canSave)
            }
        }
    }
}
