import SummitCore
import SwiftUI

struct PlanData {
    var plan: MonthlyPlan
    var actual: [BucketShare]
    var targets: [SplitTarget]
    var accounts: [Account]
    var settings: PlanSettings
    var month: String

    static func load(_ db: AppDatabase, today: String = Dates.today()) throws -> PlanData {
        let p = Planner(db)
        let month = Day.month(today)
        return PlanData(plan: try p.plan(), actual: try Analytics(db).split(scope: .personal, month: month).shares,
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

// MARK: - Editing targets

struct TargetsEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var targets: [SplitTarget]
    @State private var settings: PlanSettings
    let accounts: [Account]

    init(data: PlanData) {
        let order: [Bucket] = [.fixed, .leisure, .savings, .cushion]
        _targets = State(initialValue: data.targets.sorted { (order.firstIndex(of: $0.bucket) ?? 9) < (order.firstIndex(of: $1.bucket) ?? 9) })
        _settings = State(initialValue: data.settings)
        accounts = data.accounts
        hasBuffer = data.plan.buffer != nil
    }
    let hasBuffer: Bool

    private var sum: Double { targets.map(\.targetPercent).reduce(0, +) }

    var body: some View {
        Form {
            SwiftUI.Section {
                ForEach($targets, id: \.bucket) { $t in
                    HStack {
                        Circle().fill(Palette.bucket(t.bucket)).frame(width: 9, height: 9)
                        Text(t.bucket.label).frame(width: 120, alignment: .leading)
                        Text(t.isMaximum ? "max" : "min").foregroundStyle(.secondary).frame(width: 30)
                        Slider(value: $t.targetPercent, in: 0...80, step: 1)
                        Text("\(Int(t.targetPercent))%").monospacedDigit().frame(width: 40, alignment: .trailing)
                    }
                    Picker("Goes to", selection: $t.linkedAccountId) {
                        Text("Not set").tag(Int64?.none)
                        ForEach(accounts) { a in Text(a.name).tag(Int64?.some(a.id!)) }
                    }
                    .padding(.leading, 17)
                }
            } header: {
                Text("Targets (share of personal income)")
            } footer: {
                Text(sum == 100 ? "Adds up to 100%." : "Adds up to \(Int(sum))% — aim for 100%.")
                    .foregroundStyle(sum == 100 ? Color.secondary : Color.orange)
            }
            if hasBuffer { SwiftUI.Section("Emergency buffer") {
                Stepper(value: $settings.bufferMonths, in: 1...12, step: 1) {
                    Text("\(Int(settings.bufferMonths)) months of fixed costs + subscriptions")
                }
                Text("Nibud suggests 3 to 6 months.").font(.caption).foregroundStyle(.secondary)
            } }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 600)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    model.perform { db in try db.save(targets); try db.save(settings) }
                    dismiss()
                }
            }
        }
    }
}
