import SummitCore
import SwiftUI

struct PlanData {
    var plan: MonthlyPlan
    var targets: [SplitTarget]
    var accounts: [Account]
    var settings: PlanSettings
    var month: String

    static func load(_ db: AppDatabase, today: String = Dates.today()) throws -> PlanData {
        let p = Planner(db)
        let month = Day.month(today)
        return PlanData(plan: try p.plan(),
                        targets: try db.splitTargets(), accounts: try db.accounts().filter { $0.scope == .personal },
                        settings: try p.settings(), month: month)
    }
}

/// One horizontal bar split into the four pots, with 2pt gaps.
struct SplitBar: View {
    var pots: [Pot]
    var total: Int

    var body: some View {
        GeometryReader { geo in
            let visible = pots.filter { $0.cents > 0 }
            let gaps = CGFloat(max(0, visible.count - 1)) * 3
            HStack(spacing: 3) {
                ForEach(visible) { p in
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Palette.bucket(p.bucket))
                        .frame(width: total > 0 ? max(6, (geo.size.width - gaps) * CGFloat(p.cents) / CGFloat(total)) : 0)
                        .help("\(p.bucket.label): \(Fmt.euroShort(p.cents))")
                }
            }
        }
    }
}

// MARK: - Editing savings and investments

struct TargetsEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var targets: [SplitTarget]
    @State private var amounts: [Bucket: String]
    @State private var settings: PlanSettings
    @State private var birthYear: String
    let plan: MonthlyPlan
    let hasBuffer: Bool

    private static let editable: [Bucket] = [.savings, .investing]

    init(data: PlanData) {
        _targets = State(initialValue: data.targets)
        // Start from what the plan sets aside today.
        _amounts = State(initialValue: Dictionary(uniqueKeysWithValues: Self.editable.map { b in
            let cents = data.targets.first { $0.bucket == b }?.amountCents ?? data.plan.pot(b)?.cents ?? 0
            return (b, cents % 100 == 0 ? String(cents / 100) : String(format: "%.2f", Double(cents) / 100))
        }))
        _settings = State(initialValue: data.settings)
        _birthYear = State(initialValue: data.settings.birthYear.map(String.init) ?? "")
        plan = data.plan
        hasBuffer = data.plan.buffer != nil
    }

    private func cents(_ b: Bucket) -> Int { max(0, Amount.cents(amounts[b] ?? "") ?? 0) }
    private var edited: PlanSettings {
        var s = settings
        s.birthYear = Int(birthYear.trimmingCharacters(in: .whitespaces))
        return s
    }
    private var leisureLeft: Int { plan.incomeCents - plan.fixedCents - cents(.savings) - cents(.investing) }

    var body: some View {
        Form {
            SwiftUI.Section {
                ForEach(Self.editable, id: \.self) { b in
                    TextField("\(b.label) per month (€)", text: Binding(get: { amounts[b] ?? "" }, set: { amounts[b] = $0 }),
                              prompt: Text("0")).focusHighlight()
                }
            } header: {
                Text("Set aside each month")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Income \(Fmt.euroShort(plan.incomeCents)) − fixed costs \(Fmt.euroShort(plan.fixedCents)) − savings − investments leaves \(Fmt.euroShort(leisureLeft)) for leisure.")
                        .foregroundStyle(leisureLeft < plan.subscriptionsCents ? Color.orange : Color.secondary)
                    if leisureLeft < plan.subscriptionsCents {
                        Text("That doesn't cover your subscriptions (\(Fmt.euroShort(plan.subscriptionsCents))), so investments and then savings will be cut back.")
                            .foregroundStyle(Color.orange)
                    }
                }
            }
            SwiftUI.Section {
                TextField("Year you were born", text: $birthYear, prompt: Text("e.g. 2002")).focusHighlight()
            } header: {
                Text("Shares and bonds")
            } footer: {
                if let p = edited.bondPercent(), let mix = edited.investmentMix(cents: cents(.investing)) {
                    Text("Rule of thumb: your age in bonds. At \(p) that's \(p)% bonds and \(100 - p)% shares, so of \(Fmt.euroShort(cents(.investing))) a month \(Fmt.euroShort(mix.bondsCents)) goes to bonds and \(Fmt.euroShort(mix.sharesCents)) to shares. It shifts 1% towards bonds every year.")
                        .foregroundStyle(.secondary)
                } else {
                    Text("Rule of thumb: your age in bonds, the rest in shares. Fill in your birth year to see how to divide what you invest.")
                        .foregroundStyle(.secondary)
                }
            }
            if hasBuffer { SwiftUI.Section("Emergency buffer") {
                Stepper(value: $settings.bufferMonths, in: 1...12, step: 1) {
                    Text("\(Int(settings.bufferMonths)) months of fixed costs + subscriptions")
                }
                Text("Nibud suggests 3 to 6 months.").font(.caption).foregroundStyle(.secondary)
            } }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    var out = targets
                    for b in Self.editable {
                        if let i = out.firstIndex(where: { $0.bucket == b }) { out[i].amountCents = cents(b) }
                        else { out.append(SplitTarget(bucket: b, targetPercent: 0, isMaximum: false, amountCents: cents(b))) }
                    }
                    let s = edited
                    model.perform { db in try db.save(out); try db.save(s) }
                    dismiss()
                }
            }
        }
    }
}
