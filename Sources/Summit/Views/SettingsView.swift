import AppKit
import SummitCore
import SwiftUI
import UserNotifications

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var settings = PlanSettings()
    @State private var facts = Facts.bundled
    @State private var lastRun: ResearchRun?
    @State private var claudePath: String?
    @State private var claudeVersion: String?
    @State private var notificationStatus: UNAuthorizationStatus = .notDetermined
    @State private var mcpMessage: String?
    @State private var confirmReset = false
    @State private var showFacts = false
    @State private var config = ResearchConfig(banks: [], topics: Set(ResearchConfig.Topic.allCases))
    @State private var usedBanks: [Institution] = []

    var body: some View {
        Page {
            PageHeader("Settings", subtitle: "Look and feel, reminders, your business, and the Claude connection.")
            appearance
            HStack(alignment: .top, spacing: 18) {
                reminders
                business
            }
            claude
            data
        }
        .task(id: model.revision) { await load() }
        .confirmationDialog("Reset the knowledge base?", isPresented: $confirmReset) {
            Button("Reset to built-in facts", role: .destructive) {
                model.perform { try KnowledgeStore($0).resetToBuiltIn() }
            }
        } message: {
            Text("Removes everything research has added or changed. The built-in facts (checked 16 Nov 2026) come back.")
        }
    }

    private func load() async {
        guard let db = model.db else { return }
        settings = (try? Planner(db).settings()) ?? PlanSettings()
        facts = (try? KnowledgeStore(db).facts()) ?? .bundled
        lastRun = try? KnowledgeStore(db).lastRun()
        usedBanks = Array(Set(((try? db.accounts()) ?? []).map(\.institution)))
        config = ResearchConfig.load(usedBanks: usedBanks)
        claudePath = ResearchRunner.findClaude()
        notificationStatus = await Reminders.status()
        if let p = claudePath, claudeVersion == nil {
            claudeVersion = await ResearchRunner.run(p, ["--version"]).output
        }
    }

    // MARK: Appearance

    private var appearance: some View {
        @Bindable var model = model
        return Card {
            VStack(alignment: .leading, spacing: 16) {
                CardTitle("Appearance", subtitle: "Light or dark mode")
                Picker("Mode", selection: $model.appearance) {
                    ForEach(Appearance.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(width: 280)
            }
        }
    }

    // MARK: Reminders

    private var reminders: some View {
        @Bindable var model = model
        return Card {
            VStack(alignment: .leading, spacing: 12) {
                InfoTitle("Tax reminders", subtitle: "VAT every quarter, income tax every year",
                          info: "A macOS notification a week before and on the day of every VAT return (30 Apr, 31 Jul, 31 Oct, 31 Jan) and the income tax return (1 May), at 9:00. Marking a return as filed in the Business tab stops its reminders.")
                Toggle("Remind me of tax deadlines", isOn: Binding(
                    get: { model.remindersOn },
                    set: { on in
                        if on {
                            Task {
                                let granted = await Reminders.requestPermission()
                                model.remindersOn = granted
                                notificationStatus = await Reminders.status()
                                if granted { Reminders.sendTest() }
                            }
                        } else { model.remindersOn = false }
                    }))
                if !Reminders.available {
                    Text("Notifications only work in the Summit.app bundle.").font(.system(size: 12)).foregroundStyle(Palette.warning)
                } else if notificationStatus == .denied {
                    HStack {
                        Text("Notifications are off for Summit in System Settings.").font(.system(size: 12)).foregroundStyle(Palette.warning)
                        Button("Open") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
                        }
                        .buttonStyle(.link)
                    }
                } else if model.remindersOn {
                    if let next = TaxDeadlines.next(today: Dates.today(), filed: (try? model.db?.filedReturns()) ?? []) {
                        Label("Next: \(next.title), due \(Fmt.day(next.due))", systemImage: "bell")
                            .font(.system(size: 12)).foregroundStyle(Palette.muted)
                    }
                    Button("Send a test notification") { Reminders.sendTest() }.buttonStyle(QuietButtonStyle())
                }
            }
        }
    }

    // MARK: Business

    private var business: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                InfoTitle("Your business", subtitle: "Changes which rules apply to you",
                          info: "Your legal form matters for the deposit guarantee (an eenmanszaak's business money counts with your own), for income tax deductions and for which Info articles you see.")
                Picker("Legal form", selection: Binding(get: { settings.businessForm }, set: { f in
                    var s = settings; s.businessForm = f; settings = s
                    model.perform { try $0.save(s) }
                })) {
                    ForEach(BusinessForm.allCases) { Text($0.label).tag($0) }
                }
                Stepper(value: Binding(get: { settings.incomeTaxPercent }, set: { v in
                    var s = settings; s.incomeTaxPercent = v; settings = s
                    model.perform { try $0.save(s) }
                }), in: 10...52, step: 1) {
                    Text("Income tax + Zvw reserve: \(Int(settings.incomeTaxPercent))% of profit")
                }
            }
        }
    }

    // MARK: Claude

    private var claude: some View {
        let runner = model.research
        return Card {
            VStack(alignment: .leading, spacing: 14) {
                InfoTitle(title: "Claude", subtitle: "Keep Summit's rules, rates and dates up to date",
                          info: "Summit includes an MCP server. The research button runs Claude Code in the background with that server attached: Claude searches official Dutch sources and bank websites, then writes verified updates to Summit's knowledge base (Info articles, key dates and the numbers the tips use). It uses your Claude Code login.") {
                    statusBadge
                }

                researchSetup

                HStack(spacing: 12) {
                    if runner.state == .running {
                        Button { runner.cancel() } label: { Label("Stop", systemImage: "stop.fill") }.buttonStyle(QuietButtonStyle())
                        ProgressView().controlSize(.small)
                        if let started = runner.startedAt {
                            Text(started, style: .timer).font(.system(size: 12)).monospacedDigit().foregroundStyle(Palette.muted)
                        }
                    } else {
                        Button {
                            guard let db = model.db else { return }
                            runner.start(db: db, config: config) { model.changed() }
                        } label: { Label("Research Dutch rules now", systemImage: "sparkle.magnifyingglass") }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(claudePath == nil || (config.banks.isEmpty && config.topics.isEmpty))
                    }
                    Spacer()
                    if let r = lastRun {
                        Text("Last run \(Fmt.day(String(r.startedAt.prefix(10)))) · \(r.status) · \(r.changes) update\(r.changes == 1 ? "" : "s")")
                            .font(.system(size: 12)).foregroundStyle(Palette.muted)
                    }
                }

                Text("Shared with Claude: today's date, which banks you use, your business form and Summit's current facts. Never your balances, transactions or names. A run takes a few minutes and uses your Claude plan.")
                    .font(.system(size: 11)).foregroundStyle(Palette.faint).fixedSize(horizontal: false, vertical: true)

                if case .failed(let msg) = runner.state {
                    Label(msg, systemImage: "exclamationmark.triangle.fill").font(.system(size: 12)).foregroundStyle(Palette.bad)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !runner.log.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(runner.log.suffix(12)) { l in
                            Label(l.text, systemImage: l.symbol).font(.system(size: 12)).foregroundStyle(Palette.ink).lineLimit(1)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.cardRaised, in: RoundedRectangle(cornerRadius: 12))
                }
                if let summary = runner.state == .running ? nil : (lastRun?.summary).flatMap({ $0.isEmpty ? nil : $0 }) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("What changed").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.ink)
                        Text(summary).font(.system(size: 12)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                }

                Color.clear.frame(height: 2)
                connectSection
                Color.clear.frame(height: 2)
                factsSection
            }
        }
    }

    private var researchSetup: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Research setup").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink)
                Spacer()
                Button("Select my banks") {
                    config.banks = Institution.popular.filter { usedBanks.contains($0) }; config.save()
                }
                .buttonStyle(.link).font(.system(size: 12))
            }
            Text("Banks").font(.system(size: 12)).foregroundStyle(Palette.muted)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 8)], alignment: .leading, spacing: 8) {
                ForEach(Institution.popular) { bank in
                    let on = config.banks.contains(bank)
                    Button {
                        if on { config.banks.removeAll { $0 == bank } } else { config.banks = Institution.popular.filter { config.banks.contains($0) || $0 == bank } }
                        config.save()
                    } label: {
                        HStack(spacing: 8) {
                            InstitutionBadge(institution: bank)
                                .lineLimit(1)
                                .fixedSize()
                            Spacer(minLength: 4)
                            if usedBanks.contains(bank) {
                                Text("yours").font(.system(size: 10, weight: .semibold)).foregroundStyle(Palette.muted)
                                    .fixedSize()
                            }
                            Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(on ? AnyShapeStyle(Palette.ink) : AnyShapeStyle(Palette.faint))
                        }
                        .padding(.horizontal, 10).padding(.vertical, 8)
                        .background(Palette.cardRaised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(on ? AnyShapeStyle(Palette.ink) : AnyShapeStyle(Palette.line), lineWidth: on ? 1.5 : 1))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            Text("Topics").font(.system(size: 12)).foregroundStyle(Palette.muted).padding(.top, 4)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(ResearchConfig.Topic.allCases) { t in
                    Toggle(isOn: Binding(get: { config.topics.contains(t) }, set: { on in
                        if on { config.topics.insert(t) } else { config.topics.remove(t) }
                        config.save()
                    })) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(t.label).font(.system(size: 13)).foregroundStyle(Palette.ink)
                            Text(t.detail).font(.system(size: 11)).foregroundStyle(Palette.muted)
                        }
                    }
                    .toggleStyle(.checkbox)
                }
            }
        }
        .padding(14)
        .background(Palette.canvas.opacity(0.5), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    @ViewBuilder private var statusBadge: some View {
        if let claudePath {
            Label("Claude Code \(claudeVersion?.components(separatedBy: " ").first ?? "")", systemImage: "checkmark.circle.fill")
                .font(.system(size: 11, weight: .medium)).foregroundStyle(Palette.good)
                .help(claudePath)
        } else {
            Label("Claude Code not found", systemImage: "xmark.circle.fill").font(.system(size: 11, weight: .medium)).foregroundStyle(Palette.bad)
        }
    }

    private var connectSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Use Summit in your own Claude chats").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink)
            Text("Add Summit's MCP server to Claude Code, then ask things like “what changed in box 3?” — Claude can read and update the same knowledge base.")
                .font(.system(size: 12)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button("Add to Claude Code") {
                    guard let p = claudePath else { return }
                    Task {
                        let r = await ResearchRunner.run(p, ["mcp", "add", "--scope", "user", "summit", "--", ResearchRunner.serverCommand, "--mcp"])
                        mcpMessage = r.ok ? "Added. Start a new Claude Code session to use it." : r.output
                    }
                }
                .buttonStyle(QuietButtonStyle()).disabled(claudePath == nil)
                Button("Remove") {
                    guard let p = claudePath else { return }
                    Task {
                        let r = await ResearchRunner.run(p, ["mcp", "remove", "--scope", "user", "summit"])
                        mcpMessage = r.ok ? "Removed from Claude Code." : r.output
                    }
                }
                .buttonStyle(QuietButtonStyle()).disabled(claudePath == nil)
                Button("Copy config for Claude Desktop") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(ResearchRunner.mcpConfigJSON, forType: .string)
                    mcpMessage = "Copied. Paste the \"summit\" entry into mcpServers in Claude Desktop's config (Settings → Developer → Edit Config)."
                }
                .buttonStyle(QuietButtonStyle())
            }
            if let mcpMessage {
                Text(mcpMessage).font(.system(size: 12)).foregroundStyle(Palette.muted).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var factsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { withAnimation(.snappy) { showFacts.toggle() } } label: {
                HStack {
                    Text("Facts Summit calculates with (\(facts.all.count))").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink)
                    Spacer()
                    Image(systemName: "chevron.down").rotationEffect(.degrees(showFacts ? 180 : 0)).foregroundStyle(Palette.muted)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if showFacts {
                ForEach(facts.all, id: \.key) { f in
                    HStack {
                        Text(f.label).font(.system(size: 12)).foregroundStyle(Palette.ink)
                        Spacer()
                        Text(f.unit == "%" ? facts.percent(f.key) : Fmt.euroShort(Int((f.value * 100).rounded())))
                            .font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(Palette.ink)
                        Text(Fmt.day(f.checked)).font(.system(size: 11)).foregroundStyle(Palette.muted).frame(width: 90, alignment: .trailing)
                        if let s = f.sourceUrl, let url = URL(string: s) {
                            Link(destination: url) { Image(systemName: "arrow.up.right.square") }.font(.system(size: 11))
                        } else {
                            Image(systemName: "arrow.up.right.square").font(.system(size: 11)).hidden()
                        }
                    }
                }
                Button("Reset to built-in facts…") { confirmReset = true }.buttonStyle(.link).font(.system(size: 12))
            }
        }
    }

    // MARK: Data

    private var data: some View {
        let dbPath = ProcessInfo.processInfo.environment["SUMMIT_DB_PATH"]
            ?? ResearchRunner.supportDir.appendingPathComponent("summit.sqlite").path
        return Card {
            VStack(alignment: .leading, spacing: 10) {
                CardTitle("Your data", subtitle: "Everything stays on this Mac")
                HStack {
                    Text(dbPath).font(.system(size: 12, design: .monospaced)).foregroundStyle(Palette.muted).textSelection(.enabled)
                        .lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: dbPath)]) }
                        .buttonStyle(QuietButtonStyle())
                }
            }
        }
    }
}

