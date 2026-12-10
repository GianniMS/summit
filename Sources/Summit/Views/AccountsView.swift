import SummitCore
import SwiftUI

struct AccountsView: View {
    @Environment(AppModel.self) private var model
    @State private var rows: [AccountBalance] = []
    @State private var history: [HistorySeries] = []
    @State private var editing: AccountBalance?
    @State private var adding = false

    var body: some View {
        Page {
            AccountsBody(rows: rows, history: history, scope: model.scope, onEdit: { editing = $0 }, onAdd: { adding = true })
        }
        .task(id: "\(model.revision)-\(model.scope.rawValue)") {
            guard let db = model.db else { return }
            do { rows = try Analytics(db).balances(scope: model.scope.scope); history = try db.accountHistory(scope: model.scope.scope) } catch { model.lastError = error.localizedDescription }
        }
        .sheet(item: $editing) { r in AccountEditor(account: r.account, balance: r.balanceCents) }
        .sheet(isPresented: $adding) {
            AccountEditor(account: Account(name: "", institution: .ing, identifier: "", scope: model.scope.scope ?? .personal),
                          balance: nil)
        }
    }
}

struct AccountsBody: View {
    var rows: [AccountBalance]
    var history: [HistorySeries] = []
    var scope: ScopeFilter
    var onEdit: (AccountBalance) -> Void = { _ in }
    var onAdd: () -> Void = {}

    private var total: Int { rows.reduce(0) { $0 + ($1.account.isLiability ? -abs($1.balanceCents ?? 0) : ($1.balanceCents ?? 0)) } }

    var body: some View {
        PageHeader(title: "Accounts", subtitle: "Your personal accounts. Business accounts are in the Business tab.") {
            Button(action: onAdd) { Label("Add account", systemImage: "plus") }.buttonStyle(PrimaryButtonStyle())
        }
        Card {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text("Total \(scope == .combined ? "" : scope.label.lowercased())").font(.system(size: 13)).foregroundStyle(Palette.muted)
                        InfoButton("Balances", "Enter the balance of each account by hand, whenever you like. Accounts with an interest rate count as savings; Summit uses that to spot idle money. Importing a bank statement under Income & Expenses → Spending log also updates the balance.")
                    }
                    Money(cents: total, size: 38)
                }
                Spacer()
                Flow(spacing: 22, lineSpacing: 12) {
                    ForEach(Institution.allCases.filter { i in rows.contains { $0.account.institution == i } }) { i in
                        RuledStat(label: i.label, value: Fmt.compact(rows.filter { $0.account.institution == i }
                            .map { $0.balanceCents ?? 0 }.reduce(0, +)), tint: InstitutionBadge.tint(i))
                    }
                }
            }
        }
        if rows.isEmpty {
            Card { EmptyHint(symbol: "building.columns", title: "No accounts yet", message: "Add ING, Knab, Revolut and bunq with their current balance.") }
        }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 18)], spacing: 18) {
            ForEach(rows) { r in
                Card {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            InstitutionBadge(institution: r.account.institution)
                            Spacer()
                            if let rate = r.account.interestRate, rate > 0 {
                                Text("Savings").font(.system(size: 11, weight: .medium)).foregroundStyle(Palette.muted)
                                    .padding(.horizontal, 8).padding(.vertical, 3)
                                    .background(Palette.cardRaised, in: Capsule())
                            }
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.account.name).font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.ink)
                            Text(r.asOf.map { "Updated \(Fmt.day($0))" } ?? "No balance yet").font(.system(size: 12)).foregroundStyle(Palette.muted)
                        }
                        HStack(alignment: .firstTextBaseline) {
                            Money(cents: r.account.isLiability ? -abs(r.balanceCents ?? 0) : (r.balanceCents ?? 0), size: 26)
                            Spacer()
                            if let rate = r.account.interestRate, rate > 0 {
                                Chip(symbol: "percent", label: "Interest", value: String(format: "%.2f%%", rate))
                            }
                        }
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { onEdit(r) }
            }
        }
        if !history.isEmpty {
            GrowthCard(title: "Balance over time", info: Info.accountGrowth, series: history,
                       passiveHelp: "Interest per year: each account's interest rate times its balance today. Set the rate by editing an account.")
        }
    }
}

struct InstitutionBadge: View {
    var institution: Institution
    /// Overrides the name, e.g. for a licence group.
    var title: String? = nil

    static func tint(_ i: Institution) -> Tone {
        // Muted takes on each bank's brand colour, readable with white text in both modes.
        switch i {
        case .ing: Tone(0xE2580E, 0xE0662A)
        case .rabobank: Tone(0x23409A, 0x4A68C4)
        case .abnamro: Tone(0x0B7E72, 0x1E9488)
        case .bunq: Tone(0x2E9C6E, 0x3AAE80)
        case .revolut: Tone(0x1E2433, 0x5B6275)
        case .sns: Tone(0x7A3E9D, 0x9A62BC)
        case .asn: Tone(0x2F8A3E, 0x45A456)
        case .regiobank: Tone(0xC2322B, 0xD8524A)
        case .triodos: Tone(0x0D5C6E, 0x2B7F92)
        case .traderepublic: Tone(0x2A2A2A, 0x6A6A6A)
        case .knab: Tone(0x2C4A8C, 0x4A6AB0)
        case .manual: Palette.muted
        }
    }

    var body: some View {
        HStack(spacing: 7) {
            Avatar(letter: institution.label, size: 30)
            Text(title ?? institution.label).font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.ink)
        }
    }
}

struct AccountEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var account: Account
    @State private var balanceText: String
    @State private var confirmDelete = false
    let originalBalance: Int?

    init(account: Account, balance: Int?) {
        _account = State(initialValue: account)
        _balanceText = State(initialValue: balance.map { String(format: "%.2f", Double($0) / 100) } ?? "")
        originalBalance = balance
    }

    var body: some View {
        Form {
            TextField("Name", text: $account.name, prompt: Text("e.g. Knab Spaarrekening")).focusHighlight()
            Picker("Bank", selection: $account.institution) {
                ForEach(Institution.selectable + (Institution.selectable.contains(account.institution) ? [] : [account.institution])) {
                    Text($0.label).tag($0)
                }
            }
            .disabled(account.id != nil)
            TextField("Current balance (€)", text: $balanceText).focusHighlight()
            TextField("Interest rate (%)", value: $account.interestRate, format: .number).focusHighlight()
            Toggle("This is a debt (credit card, loan)", isOn: $account.isLiability)
        }
        .formStyle(.grouped)
        .frame(width: 440)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            if account.id != nil {
                ToolbarItem(placement: .destructiveAction) {
                    Button("Delete", role: .destructive) { confirmDelete = true }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save(); dismiss() }
                    .disabled(account.name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .confirmationDialog("Delete \(account.name)?", isPresented: $confirmDelete) {
            Button("Delete account and its history", role: .destructive) {
                if let id = account.id { model.perform { try $0.deleteAccount(id: id) } }
                dismiss()
            }
        }
    }

    private func save() {
        let cents = Amount.cents(balanceText)
        let a = account
        model.perform { db in
            if a.id == nil {
                try db.addAccount(name: a.name, institution: a.institution, scope: a.scope, isLiability: a.isLiability,
                                  interestRate: a.interestRate, balanceCents: cents)
            } else {
                try db.updateAccount(a)
                if let cents, cents != originalBalance { try db.setManualBalance(accountId: a.id!, cents: cents) }
            }
        }
    }
}
