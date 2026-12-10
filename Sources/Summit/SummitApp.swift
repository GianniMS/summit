import AppKit
import SummitCore
import SwiftUI

/// `Summit --mcp` runs the MCP server on stdio (for Claude) without opening a window.
@main
enum Entry {
    static func main() {
        if CommandLine.arguments.contains("--mcp") {
            do {
                MCPServer(db: try AppDatabase.openDefault()).runStdio()
            } catch {
                FileHandle.standardError.write(Data("Summit MCP: could not open the database: \(error)\n".utf8))
                exit(1)
            }
            return
        }
        SummitApp.main()
    }
}

struct SummitApp: App {
    @State private var model = AppModel()

    init() {
        // Needed when launched via `swift run` (no app bundle) so the window gets focus and a Dock icon.
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate()
    }

    var body: some Scene {
        WindowGroup("Summit") {
            ContentView()
                .environment(model)
                .frame(minWidth: 1100, minHeight: 720)
                .tint(Palette.ink)
        }
        .defaultSize(width: 1440, height: 920)
        .windowToolbarStyle(.unified(showsTitle: false))
    }
}

enum Section: String, CaseIterable, Identifiable {
    case overview, goals, money, portfolio, accounts, business, simulator, info, settings
    var id: String { rawValue }
    var title: String {
        switch self {
        case .overview: "Overview"
        case .goals: "Goals"
        case .money: "Income & Expenses"
        case .portfolio: "Portfolio"
        case .accounts: "Accounts"
        case .business: "Business"
        case .simulator: "Simulator"
        case .info: "Info"
        case .settings: "Settings"
        }
    }
    var icon: String {
        switch self {
        case .overview: "square.grid.2x2"
        case .goals: "flag"
        case .money: "arrow.left.arrow.right"
        case .portfolio: "chart.line.uptrend.xyaxis"
        case .accounts: "building.columns"
        case .business: "briefcase"
        case .simulator: "wand.and.stars"
        case .info: "book.closed"
        case .settings: "gearshape"
        }
    }
    static let main: [Section] = [.overview, .goals, .money, .portfolio, .accounts]
    static let other: [Section] = [.business, .simulator, .info, .settings]
}

@Observable @MainActor
final class AppModel {
    let db: AppDatabase?
    let openError: String?
    /// Everything outside the Business tab is personal money.
    let scope: ScopeFilter = .personal
    var section: Section? = .overview
    /// Bumped after every write so views reload.
    var revision = 0

    init(db: AppDatabase) {
        self.db = db; openError = nil
    }

    init() {
        do { db = try AppDatabase.openDefault(); openError = nil }
        catch { db = nil; openError = error.localizedDescription }
        let args = CommandLine.arguments
        // `Summit --demo` fills an empty database with sample data (use SUMMIT_DB_PATH for a spare file).
        if let db, args.contains("--demo"), (try? db.accounts().isEmpty) == true {
            try? DemoData.seed(db)
        }
        // `Summit --import a.csv b.csv` imports bank files at launch (kept for later).
        if let db, let i = args.firstIndex(of: "--import") {
            for path in args[(i + 1)...] where !path.hasPrefix("-") {
                _ = try? ImportService(db).importFile(at: URL(fileURLWithPath: path))
            }
        }
        // Keep tax reminders in sync with today's deadlines.
        if UserDefaults.standard.bool(forKey: "remindersOn"), let db {
            Reminders.reschedule(db: db, enabled: true)
        }
        // `Summit --section info` opens on a tab.
        if let i = args.firstIndex(of: "--section"), i + 1 < args.count, let s = Section(rawValue: args[i + 1]) {
            section = s
        }
        // `Summit --snapshot DIR` renders every page to PNGs and quits.
        if let db, let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            let dir = URL(fileURLWithPath: args[i + 1])
            DispatchQueue.main.async { Snapshot.renderAll(db: db, to: dir); exit(0) }
        }
    }

    func changed() {
        revision += 1
        rescheduleReminders()
    }

    // MARK: Preferences

    /// Light by default (the white consumer look); stored under a new key so the old "system" choice doesn't carry over.
    var appearance: Appearance = Appearance(rawValue: UserDefaults.standard.string(forKey: "appearanceMode") ?? "") ?? .light {
        didSet { UserDefaults.standard.set(appearance.rawValue, forKey: "appearanceMode") }
    }

    var remindersOn: Bool = UserDefaults.standard.bool(forKey: "remindersOn") {
        didSet {
            UserDefaults.standard.set(remindersOn, forKey: "remindersOn")
            rescheduleReminders()
        }
    }

    let research = ResearchRunner()

    func rescheduleReminders() {
        guard let db else { return }
        Reminders.reschedule(db: db, enabled: remindersOn)
    }

    /// Runs a write and reports errors in an alert.
    var lastError: String?
    func perform(_ work: (AppDatabase) throws -> Void) {
        guard let db else { return }
        do { try work(db); changed() } catch { lastError = error.localizedDescription }
    }
}

/// Sidebar item: icon + label; the selected one sits on a grey pill in bold black.
struct SidebarRow: View {
    var section: Section
    var selected: Bool
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: section.icon)
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 20, alignment: .center)
                Text(section.title).font(.system(size: 14, weight: selected ? .bold : .semibold)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(selected ? Palette.ink : Palette.muted)
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(selected ? AnyShapeStyle(Palette.card) : (hover ? AnyShapeStyle(Palette.card.opacity(0.6)) : AnyShapeStyle(Color.clear)),
                        in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

struct ContentView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            // Plain stack, not a ScrollView: in the sidebar a ScrollView's hit-testing is shifted by the title bar height.
            VStack(alignment: .leading, spacing: 2) {
                    Wordmark(size: 26)
                        .padding(.leading, 12)
                        .padding(.top, 6)
                        .padding(.bottom, 22)
                    ForEach(Section.main) { s in SidebarRow(section: s, selected: model.section == s) { model.section = s } }
                    Color.clear.frame(height: 18)
                    ForEach(Section.other) { s in SidebarRow(section: s, selected: model.section == s) { model.section = s } }
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Palette.canvas)
            .navigationSplitViewColumnWidth(min: 220, ideal: 236)
        } detail: {
            Group {
                if let err = model.openError {
                    ContentUnavailableView("Database could not be opened", systemImage: "exclamationmark.triangle",
                                           description: Text(err))
                } else {
                    switch model.section ?? .overview {
                    case .overview: OverviewView()
                    case .goals: GoalsView()
                    case .money: MoneyView()
                    case .portfolio: PortfolioView()
                    case .accounts: AccountsView()
                    case .business: BusinessView()
                    case .simulator: SimulatorView()
                    case .info: InfoView()
                    case .settings: SettingsView()
                    }
                }
            }
            .background(Palette.canvas)
            // Note: .toolbarBackgroundVisibility(.hidden) / .windowStyle(.hiddenTitleBar) stop the window
            // from opening on this macOS version, so the standard title bar stays.
        }
        .preferredColorScheme(model.appearance.scheme)
        .alert("Something went wrong", isPresented: Binding(get: { model.lastError != nil },
                                                             set: { if !$0 { model.lastError = nil } })) {
            Button("OK") { model.lastError = nil }
        } message: {
            Text(model.lastError ?? "")
        }
    }
}

// MARK: - Formatting

enum Fmt {
    /// ("€74,503", ".00") — whole euros and the cents, for the big money display.
    static func euroParts(_ cents: Int, signed: Bool = false) -> (whole: String, fraction: String) {
        let sign = cents < 0 ? "−" : (signed && cents > 0 ? "+" : "")
        let a = abs(cents)
        return ("\(sign)€\(grouped(a / 100))", String(format: ",%02d", a % 100))
    }

    /// "€3.2k", "€940" — for axes and tight spots.
    static func compact(_ cents: Int) -> String {
        let e = Double(cents) / 100
        let sign = e < 0 ? "−" : ""
        let a = abs(e)
        if a >= 10_000 { return "\(sign)€\(Int((a / 1000).rounded()))k" }
        if a >= 1_000 { return sign + "€" + String(format: "%.1fk", a / 1000).replacingOccurrences(of: ".", with: ",") }
        return "\(sign)€\(Int(a.rounded()))"
    }

    /// "€1,250" without cents when they are zero.
    static func euroShort(_ cents: Int) -> String {
        cents % 100 == 0 ? euroParts(cents).whole : euro(cents)
    }

    /// "1 Dec", "Today", "Tomorrow".
    static func day(_ iso: String, relativeTo today: String = Dates.today()) -> String {
        if iso == today { return "Today" }
        if iso == Day.add(days: 1, to: today) { return "Tomorrow" }
        guard let d = Day.date(iso) else { return iso }
        let df = DateFormatter(); df.locale = Locale(identifier: "en_GB"); df.timeZone = TimeZone(identifier: "Europe/Amsterdam")
        df.dateFormat = String(iso.prefix(4)) == String(today.prefix(4)) ? "d MMM" : "d MMM yyyy"
        return df.string(from: d)
    }

    static func shortMonth(_ ym: String) -> String {
        let df = DateFormatter(); df.dateFormat = "yyyy-MM"
        guard let d = df.date(from: ym) else { return ym }
        df.dateFormat = "MMM"; df.locale = Locale(identifier: "en_GB")
        return df.string(from: d)
    }

    static func months(_ m: Double) -> String {
        m < 10 ? String(format: "%.1f mo", m) : String(format: "%.0f mo", m)
    }

    static func euro(_ cents: Int?) -> String {
        guard let cents else { return "—" }
        let p = euroParts(cents)
        return p.whole + p.fraction
    }

    /// Dutch-style grouping: 1234567 → "1.234.567".
    static func grouped(_ n: Int) -> String {
        let digits = Array(String(n))
        var out = ""
        for (i, ch) in digits.enumerated() {
            if i > 0 && (digits.count - i) % 3 == 0 { out.append(".") }
            out.append(ch)
        }
        return out
    }

    static func percent(_ value: Double?) -> String {
        guard let value else { return "—" }
        return String(format: "%.0f%%", value)
    }

    static func month(_ ym: String) -> String {
        let df = DateFormatter(); df.dateFormat = "yyyy-MM"
        guard let d = df.date(from: ym) else { return ym }
        df.dateFormat = "MMM yyyy"; df.locale = Locale(identifier: "en_GB")
        return df.string(from: d)
    }
}

enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    var scheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

extension Notification.Name {
    /// Used by ImportView (not in the sidebar for now; bank import comes back later).
    static let importURLs = Notification.Name("summit.importURLs")
}
