import SummitCore
import SwiftUI
import UniformTypeIdentifiers

/// Income & Expenses: what comes in, what goes out (fixed costs incl. subscriptions), and the spending log.
struct MoneyView: View {
    @Environment(AppModel.self) private var model
    @State private var data: RecurringData?
    @State private var tab: Tab = .expenses
    @State private var editing: RecurringItem?
    @State private var importing = false

    enum Tab: String, CaseIterable, Identifiable {
        case income = "Income", expenses = "Expenses", log = "Spending log"
        var id: String { rawValue }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                PageHeader(title: "Income & Expenses", subtitle: subtitle) {
                    HStack(spacing: 8) {
                        if tab == .log {
                            Button { importing = true } label: { Label("Import statement", systemImage: "square.and.arrow.down") }
                                .buttonStyle(QuietButtonStyle())
                        } else {
                            Button { editing = newItem(tab == .income ? .income : .fixed) } label: {
                                Label(tab == .income ? "Add income" : "Add expense", systemImage: "plus")
                            }
                            .buttonStyle(PrimaryButtonStyle())
                        }
                    }
                }
                Picker("", selection: $tab) {
                    ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 360)
            }
            .padding(.horizontal, 28).padding(.top, 28).padding(.bottom, 12)

            switch tab {
            case .log:
                TransactionsView()
            case .income, .expenses:
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if let data { MoneyBody(data: data, tab: tab, onEdit: { editing = $0 }, onAdd: { editing = newItem($0) }) }
                    }
                    .padding(.horizontal, 28).padding(.bottom, 28).padding(.top, 6)
                    .frame(maxWidth: 1280, alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .background(Palette.canvas)
        .task(id: "\(model.revision)-\(model.scope.rawValue)") {
            guard let db = model.db else { return }
            do { data = try RecurringData.load(db, scope: model.scope) } catch { model.lastError = error.localizedDescription }
        }
        .sheet(item: $editing) { item in RecurringEditor(item: item, accounts: data?.accounts ?? []) }
        .sheet(isPresented: $importing) { ImportStatementSheet() }
    }

    private var subtitle: String {
        switch tab {
        case .income: "Everything that comes in regularly: owner withdrawal, salary, rent you receive."
        case .expenses: "Fixed costs and subscriptions. Yearly and quarterly bills are spread per month."
        case .log: "What you actually spent. Log by hand or import a bank statement."
        }
    }

    private func newItem(_ k: RecurringKind) -> RecurringItem {
        RecurringItem(name: "", amountCents: 0, kind: k, interval: .monthly, anchorDate: Dates.today(),
                      scope: model.scope.scope ?? .personal)
    }
}

struct MoneyBody: View {
    @Environment(AppModel.self) private var model
    var data: RecurringData
    var tab: MoneyView.Tab
    var onEdit: (RecurringItem) -> Void = { _ in }
    var onAdd: (RecurringKind) -> Void = { _ in }

    var body: some View {
        let income = data.monthly(.income)
        let expenses = data.monthly(.fixed) + data.monthly(.subscription)
        HStack(alignment: .top, spacing: 18) {
            summary("Income", income, data.yearly(.income), Palette.income).frame(width: 250)
            summary("Expenses", expenses, data.yearly(.fixed) + data.yearly(.subscription), Palette.fixed).frame(width: 250)
            leftOver(income: income, fixed: data.monthly(.fixed), subscriptions: data.monthly(.subscription))
        }
        .fixedSize(horizontal: false, vertical: true)
        if tab == .income {
            section(.income, title: "Income", info: "Regular money coming in. For your business income, add the owner withdrawal you pay yourself each month, not the business revenue.")
        } else {
            section(.fixed, title: "Fixed costs", info: "Costs you can't easily skip: rent, energy, insurance, phone, municipal taxes, transport and a groceries budget. They should stay under 50% of income.")
            section(.subscription, title: "Subscriptions", info: Info.subscriptionToggle)
        }
    }

    /// One bar the width of your income: what the fixed costs and subscriptions take, and what stays.
    private func leftOver(income: Int, fixed: Int, subscriptions: Int) -> some View {
        let left = income - fixed - subscriptions
        let parts: [(String, Int, Tone)] = [("Fixed costs", fixed, Palette.fixed), ("Subscriptions", subscriptions, Palette.leisure),
                                            ("Left over", max(0, left), Palette.savings)]
        let total = max(1, parts.map(\.1).reduce(0, +))
        let visible = parts.filter { $0.1 > 0 }
        return Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 3).fill(Palette.savings).frame(width: 10, height: 10)
                        Text("Left over").font(.system(size: 13)).foregroundStyle(Palette.muted)
                    }
                    Spacer()
                    Text(income > 0 ? "\(Fmt.percent(Double(left) / Double(income) * 100)) of income" : "")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(left >= 0 ? Palette.muted : Palette.bad)
                }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Money(cents: left, size: 28, tint: left < 0 ? Palette.bad : Palette.ink)
                    Text("per month · \(Fmt.euroShort(left * 12)) a year").font(.system(size: 12)).foregroundStyle(Palette.muted)
                }
                GeometryReader { geo in
                    HStack(spacing: 3) {
                        ForEach(visible, id: \.0) { p in
                            RoundedRectangle(cornerRadius: 7, style: .continuous).fill(p.2)
                                .frame(width: max(6, (geo.size.width - CGFloat(visible.count - 1) * 3) * CGFloat(p.1) / CGFloat(total)))
                                .help("\(p.0): \(Fmt.euroShort(p.1))")
                        }
                    }
                }
                .frame(height: 14)
                HStack(spacing: 14) {
                    ForEach(parts, id: \.0) { p in LegendDot(label: "\(p.0) \(Fmt.euroShort(p.1))", tint: p.2) }
                }
            }
        }
    }

    private func summary(_ title: String, _ monthly: Int, _ yearly: Int, _ tint: Tone) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 3).fill(tint).frame(width: 10, height: 10)
                    Text(title).font(.system(size: 13)).foregroundStyle(Palette.muted)
                }
                Money(cents: monthly, size: 28, tint: monthly < 0 ? Palette.bad : Palette.ink)
                Text("per month · \(Fmt.euroShort(yearly)) a year").font(.system(size: 12)).foregroundStyle(Palette.muted)
            }
        }
    }

    private func section(_ kind: RecurringKind, title: String, info: String) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                InfoTitle(title: title, subtitle: "\(Fmt.euroShort(data.monthly(kind))) a month · \(Fmt.euroShort(data.yearly(kind))) a year",
                          info: info) {
                    Button { onAdd(kind) } label: { Label("Add", systemImage: "plus") }.buttonStyle(QuietButtonStyle())
                }
                let rows = data.items(kind)
                if rows.isEmpty {
                    EmptyHint(symbol: "tray", title: "Nothing here yet", message: hint(kind))
                } else {
                    VStack(spacing: 0) {
                        ForEach(rows) { item in
                            RecurringRow(item: item, today: data.today)
                                .contentShape(Rectangle())
                                .onTapGesture { onEdit(item) }
                                .contextMenu {
                                    Button("Edit…") { onEdit(item) }
                                    Button(item.isActive ? "Pause" : "Resume") {
                                        var i = item; i.isActive.toggle(); model.perform { try $0.save(i) }
                                    }
                                    if item.kind != .income {
                                        Button(item.cancelCandidate ? "Keep it" : "Mark as cancel candidate") {
                                            var i = item; i.cancelCandidate.toggle(); model.perform { try $0.save(i) }
                                        }
                                    }
                                    Divider()
                                    Button("Delete", role: .destructive) { model.perform { try $0.deleteRecurring(id: item.id!) } }
                                }
                            if item.id != rows.last?.id { Color.clear.frame(height: 2) }
                        }
                    }
                }
            }
        }
    }

    private func hint(_ k: RecurringKind) -> String {
        switch k {
        case .income: "Add your owner withdrawal or salary."
        case .fixed: "Rent, energy, insurance, phone, municipal taxes, groceries budget."
        case .subscription: "Netflix, Spotify, gym, iCloud, software."
        }
    }
}

/// Import a CSV bank statement into one of your accounts, to fill the spending log.
struct ImportStatementSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var accounts: [Account] = []
    @State private var accountId: Int64?
    @State private var picking = false
    @State private var result: String?
    @State private var failure: String?

    var body: some View {
        Form {
            SwiftUI.Section {
                Picker("Into account", selection: $accountId) {
                    Text("Match by IBAN (or create)").tag(Int64?.none)
                    ForEach(accounts) { a in Text("\(a.name) · \(a.institution.label)").tag(Int64?.some(a.id!)) }
                }
                Button("Choose CSV file…") { picking = true }
            } footer: {
                Text("Supports CSV exports from ING, Revolut, Knab and bunq. Transactions are categorised automatically; duplicates are skipped, so importing the same file twice is safe. The account remembers its IBAN for next time.")
                    .foregroundStyle(.secondary)
            }
            if let result {
                Label(result, systemImage: "checkmark.circle.fill").foregroundStyle(Palette.good)
            }
            if let failure {
                Label(failure, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Palette.bad)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .task {
            accounts = (try? model.db?.accounts()) ?? []
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.commaSeparatedText, .plainText, .text],
                      allowsMultipleSelection: true) { r in
            guard case .success(let urls) = r, let db = model.db else { return }
            var lines: [String] = []
            failure = nil
            for url in urls {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                do {
                    let s = try ImportService(db).importFile(at: url, into: accountId)
                    lines.append("\(s.fileName): \(s.inserted) new, \(s.duplicates) already there")
                } catch {
                    failure = "\(url.lastPathComponent): \(error.localizedDescription)"
                }
            }
            if !lines.isEmpty { result = lines.joined(separator: "\n"); model.changed() }
        }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
        }
    }
}
