import AppKit
import SummitCore
import SwiftUI

/// Renders each page offscreen to PNG (light and dark) for checking the design without a window.
@MainActor
enum Snapshot {
    static func renderAll(db: AppDatabase, to dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let model = AppModel(db: db)
        do {
            let overview = try OverviewData.load(db, scope: .personal)
            let recurring = try RecurringData.load(db, scope: .personal)
            let goals = try GoalsData.load(db)
            let business = try BusinessData.load(db)
            let accounts = try Analytics(db).balances(scope: .personal)
            let pages: [(String, AnyView)] = [
                ("overview", AnyView(OverviewBody(data: overview))),
                ("income", AnyView(MoneyBody(data: recurring, tab: .income))),
                ("expenses", AnyView(MoneyBody(data: recurring, tab: .expenses))),
                ("portfolio", AnyView(PortfolioBody(holdings: try db.holdings(), goals: try Planner(db).plan().goals.filter(\.goal.isPortfolioGoal),
                                                    box3: Box3Estimate(balances: try Analytics(db).balances(scope: .personal), holdings: try db.holdings(),
                                                                       facts: try KnowledgeStore(db).facts(), partner: false)))),
                ("goals", AnyView(GoalsBody(data: goals))),
                ("business", AnyView(BusinessBody(data: business))),
                ("info", AnyView(InfoBody(data: try InfoData.load(db)))),
                ("accounts", AnyView(AccountsBody(rows: accounts, scope: .personal))),
            ]
            for (name, view) in pages {
                for scheme in [ColorScheme.light, .dark] {
                    let content = VStack(alignment: .leading, spacing: 18) { view }
                        .padding(28)
                        .frame(width: 1240, alignment: .topLeading)
                        .fixedSize(horizontal: false, vertical: true)
                        .background(Palette.canvas)
                        .environment(model)
                        .environment(\.colorScheme, scheme)
                    let r = ImageRenderer(content: content)
                    r.scale = 1
                    guard let cg = r.cgImage else { continue }
                    let rep = NSBitmapImageRep(cgImage: cg)
                    let url = dir.appendingPathComponent("\(name)-\(scheme == .dark ? "dark" : "light").png")
                    try rep.representation(using: .png, properties: [:])?.write(to: url)
                }
            }
        } catch {
            FileHandle.standardError.write(Data("snapshot failed: \(error)\n".utf8))
        }
    }
}
