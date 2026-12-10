import SummitCore
import SwiftUI

struct TransactionsView: View {
    @Environment(AppModel.self) private var model
    @State private var txs: [BankTransaction] = []
    @State private var categories: [SpendCategory] = []
    @State private var accountNames: [Int64: String] = [:]
    @State private var search = ""
    @State private var onlyUncategorised = false
    @State private var error: String?
    @State private var logging = false
    @State private var selection = Set<BankTransaction.ID>()

    private var visible: [BankTransaction] { onlyUncategorised ? txs.filter { $0.categoryId == nil } : txs }
    private var categoryById: [Int64: SpendCategory] { Dictionary(uniqueKeysWithValues: categories.map { ($0.id!, $0) }) }

    var body: some View {
        Table(visible, selection: $selection) {
            TableColumn("Date") { t in Text(t.date).monospacedDigit() }.width(90)
            TableColumn("Account") { t in Text(accountNames[t.accountId] ?? "").foregroundStyle(.secondary) }.width(110)
            TableColumn("Counterparty") { t in
                VStack(alignment: .leading) {
                    Text(t.counterpartyName).lineLimit(1)
                    if !t.details.isEmpty { Text(t.details).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                }
            }
            TableColumn("Amount") { t in
                Text(Fmt.euro(t.amountCents)).monospacedDigit()
                    .foregroundStyle(t.amountCents >= 0 ? .green : .primary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }.width(110)
            TableColumn("Category") { t in categoryMenu(t) }.width(min: 170, ideal: 200)
        }
        .searchable(text: $search, prompt: "Search counterparty or description")
        .contextMenu(forSelectionType: BankTransaction.ID.self) { ids in
            Button("Delete", role: .destructive) {
                model.perform { db in for id in ids { if let id { try db.deleteTransaction(id: id) } } }
            }
        }
        .sheet(isPresented: $logging) { LogExpenseSheet(categories: categories) }
        .toolbar {
            ToolbarItem {
                Button { logging = true } label: { Label("Log expense", systemImage: "plus") }
            }
            ToolbarItem {
                Toggle(isOn: $onlyUncategorised) { Label("Uncategorised only", systemImage: "questionmark.circle") }
            }
        }
        .navigationTitle("Spending log")
        .navigationSubtitle("\(visible.count) shown")
        .safeAreaInset(edge: .bottom) {
            if let error { Text(error).foregroundStyle(.red).padding(8) }
        }
        .task(id: "\(model.revision)-\(model.scope.rawValue)-\(search)") { load() }
    }

    @ViewBuilder
    private func categoryMenu(_ t: BankTransaction) -> some View {
        let current = t.categoryId.flatMap { categoryById[$0] }
        Menu {
            ForEach(Bucket.allCases) { bucket in
                let inBucket = categories.filter { $0.bucket == bucket }
                if !inBucket.isEmpty {
                    SwiftUI.Section(bucket.label) {
                        ForEach(inBucket) { c in
                            Button(c.name) { set(t, c.id, rule: false) }
                        }
                    }
                }
            }
            Divider()
            if let current {
                Button("Always use “\(current.name)” for \(t.counterpartyName)") { set(t, current.id, rule: true) }
            }
            Button("Clear category") { set(t, nil, rule: false) }
        } label: {
            Text(current?.name ?? "Uncategorised")
                .foregroundStyle(current == nil ? .orange : .primary)
        }
        .menuStyle(.borderlessButton)
        .help(t.categorySource == .manual ? "Set manually" : t.categorySource == .rule ? "Set by a rule" : "")
    }

    private func set(_ t: BankTransaction, _ categoryId: Int64?, rule: Bool) {
        guard let db = model.db else { return }
        do {
            try Categorizer.setCategory(db, transactionId: t.id!, categoryId: categoryId, createRule: rule)
            model.changed()
        } catch { self.error = error.localizedDescription }
    }

    private func load() {
        guard let db = model.db else { return }
        do {
            txs = try db.transactions(scope: model.scope.scope, search: search)
            categories = try db.categories()
            accountNames = Dictionary(uniqueKeysWithValues: try db.accounts().map { ($0.id!, $0.name) })
            error = nil
        } catch { self.error = error.localizedDescription }
    }
}

/// Log a single expense (or income) by hand, e.g. a dinner out, so leisure spending can be compared with the plan.
struct LogExpenseSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let categories: [SpendCategory]
    @State private var accounts: [Account] = []
    @State private var accountId: Int64?
    @State private var date = Date()
    @State private var amount = ""
    @State private var text = ""
    @State private var categoryId: Int64?
    @State private var isIncome = false

    var body: some View {
        Form {
            Picker("", selection: $isIncome) {
                Text("Expense").tag(false)
                Text("Income").tag(true)
            }
            .pickerStyle(.segmented).labelsHidden()
            TextField("What", text: $text, prompt: Text("e.g. Dinner at Bar Botanique")).focusHighlight()
            TextField("Amount (€)", text: $amount, prompt: Text("0.00")).focusHighlight()
            DatePicker("Date", selection: $date, displayedComponents: .date)
            Picker("Category", selection: $categoryId) {
                Text("None").tag(Int64?.none)
                ForEach([Bucket.leisure, .fixed, .income, .savings, .investing], id: \.self) { b in
                    SwiftUI.Section(b.label) {
                        ForEach(categories.filter { $0.bucket == b }) { c in Text(c.name).tag(Int64?.some(c.id!)) }
                    }
                }
            }
            Picker("Account", selection: $accountId) {
                ForEach(accounts) { a in Text(a.name).tag(Int64?.some(a.id!)) }
            }
        }
        .formStyle(.grouped)
        .frame(width: 440)
        .task {
            accounts = (try? model.db?.accounts()) ?? []
            accountId = accountId ?? (accounts.first { $0.institution == .revolut } ?? accounts.first)?.id
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    guard let accountId, let c = Amount.cents(amount) else { return }
                    let cents = isIncome ? abs(c) : -abs(c)
                    let d = Day.string(date), t = text, cat = categoryId
                    model.perform { try $0.logTransaction(accountId: accountId, date: d, amountCents: cents, description: t, categoryId: cat) }
                    dismiss()
                }
                .disabled(accountId == nil || text.isEmpty || (Amount.cents(amount) ?? 0) == 0)
            }
        }
    }
}
