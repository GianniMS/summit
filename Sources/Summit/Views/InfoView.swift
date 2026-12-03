import SummitCore
import SwiftUI

struct InfoData {
    var exposure: [GuaranteeExposure]
    var settings: PlanSettings
    var articles: [InfoArticle]
    var dates: [KeyDate]
    var lastRun: ResearchRun?
    var today: String

    static func load(_ db: AppDatabase, today: String = Dates.today()) throws -> InfoData {
        let settings = try Planner(db).settings()
        let store = KnowledgeStore(db)
        // Bank articles only for the banks you use or selected for research.
        let used = Set(try db.accounts().map(\.institution))
        let selected = Set(ResearchConfig.load(usedBanks: Array(used)).banks).union(used)
        let articles = try store.articles().filter { a in
            guard a.id.hasPrefix("bank-"), let bank = Institution(rawValue: String(a.id.dropFirst(5))) else { return true }
            return selected.contains(bank)
        }
        let limit = try store.facts().cents("dgs.limit")
        return InfoData(exposure: Protection.exposure(try Analytics(db).balances(scope: nil), form: settings.businessForm)
                            .map { var e = $0; e.limitCents = limit; return e },
                        settings: settings, articles: articles, dates: try store.keyDates(),
                        lastRun: try store.lastRun(), today: today)
    }

    /// Newest check date across articles.
    var newestCheck: String { articles.map(\.checked).max() ?? Knowledge.checked }

    var isFreelancer: Bool { settings.businessForm != .none }
}

struct InfoView: View {
    @Environment(AppModel.self) private var model
    @State private var data: InfoData?

    var body: some View {
        Page {
            if let data { InfoBody(data: data) }
        }
        .task(id: model.revision) {
            guard let db = model.db else { return }
            do { data = try InfoData.load(db) } catch { model.lastError = error.localizedDescription }
        }
    }
}

struct InfoBody: View {
    @Environment(AppModel.self) private var model
    var data: InfoData
    @State private var topic: InfoTopic?
    @State private var open: Set<String> = []
    @State private var search = ""

    private var articles: [InfoArticle] {
        data.articles
            .filter { data.isFreelancer || $0.audience == .everyone }
            .filter { topic == nil || $0.topic == topic }
            .filter { a in
                search.isEmpty || [a.title, a.summary, a.points.joined(separator: " "), a.figures.map { $0.label + $0.value }.joined()]
                    .joined(separator: " ").localizedCaseInsensitiveContains(search)
            }
    }
    private var topics: [InfoTopic] { InfoTopic.allCases.filter { t in data.articles.contains { $0.topic == t } } }

    var body: some View {
        PageHeader(title: "Info", subtitle: "Dutch rules and facts about your banks that matter for your money. Newest check: \(Fmt.day(data.newestCheck)).") {
            Button { model.section = .settings } label: {
                Label(data.lastRun.map { "Researched \(Fmt.day(String($0.startedAt.prefix(10))))" } ?? "Refresh with Claude", systemImage: "sparkle.magnifyingglass")
            }
            .buttonStyle(QuietButtonStyle())
            .help("Research runs from Settings → Claude")
        }

        HStack(alignment: .top, spacing: 18) {
            ProtectionCard(exposure: data.exposure, form: data.settings.businessForm)
            KeyDatesCard(today: data.today, freelancer: data.isFreelancer, dates: data.dates).frame(width: 380)
        }

        Card(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Palette.faint)
                    TextField("Search, e.g. eigen risico, KOR, €100.000", text: $search).textFieldStyle(.plain)
                }
                Flow(spacing: 6) {
                    chip(nil, "All")
                    ForEach(topics) { t in chip(t, t.label) }
                }
            }
        }

        if articles.isEmpty {
            Card { EmptyHint(symbol: "text.magnifyingglass", title: "Nothing found", message: "Try another word or topic.") }
        }
        ForEach(topics.filter { t in articles.contains { $0.topic == t } }) { t in
            VStack(alignment: .leading, spacing: 10) {
                Label(t.label, systemImage: t.symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.muted)
                    .padding(.top, 6)
                ForEach(articles.filter { $0.topic == t }) { a in
                    ArticleCard(article: a, isOpen: open.contains(a.id)) {
                        withAnimation(.snappy) { if open.contains(a.id) { open.remove(a.id) } else { open.insert(a.id) } }
                    }
                }
            }
        }
        Text("Summit summarises public information and is not tax or legal advice. Rates change often; each article shows when it was checked and links to its sources.")
            .font(.system(size: 11)).foregroundStyle(Palette.faint).padding(.top, 8)
    }

    private func chip(_ t: InfoTopic?, _ label: String) -> some View {
        let on = topic == t
        return Button { withAnimation(.snappy) { topic = t } } label: {
            HStack(spacing: 5) {
                if let t { Image(systemName: t.symbol).font(.system(size: 10)) }
                Text(label)
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(on ? AnyShapeStyle(Palette.canvas) : AnyShapeStyle(Palette.ink))
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(on ? AnyShapeStyle(Palette.ink) : AnyShapeStyle(Palette.line), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Each bank's balance against its €100.000 deposit guarantee.
struct ProtectionCard: View {
    var exposure: [GuaranteeExposure]
    var form: BusinessForm

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                InfoTitle("Your money vs. the €100.000 guarantee",
                          subtitle: form.sharesDepositGuaranteeWithOwner ? "Eenmanszaak: business and private money count together per bank" : "Per person, per bank",
                          info: "Each bank (banking licence) protects up to €100.000 of your deposits. Investments and crypto aren't deposits and don't count here. For an eenmanszaak, business money is added to your private money at the same bank.")
                if exposure.isEmpty {
                    EmptyHint(symbol: "building.columns", title: "No balances yet", message: "Add your accounts to see how protected your money is.")
                }
                ForEach(exposure) { e in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .firstTextBaseline) {
                            InstitutionBadge(institution: e.institution, title: e.label)
                            if e.holder == "business" { Text("business").font(.system(size: 11)).foregroundStyle(Palette.muted) }
                            Spacer()
                            Text("\(Fmt.euroShort(e.countedCents)) of \(Fmt.euroShort(e.limitCents))").font(.system(size: 12, weight: .medium)).monospacedDigit()
                                .foregroundStyle(e.isOver ? Palette.bad : Palette.ink)
                        }
                        ProgressTrack(fraction: Double(e.countedCents) / Double(e.limitCents),
                                      tint: e.isOver ? Palette.bad : (e.countedCents >= e.limitCents * 85 / 100 ? Palette.warning : Palette.savings),
                                      height: 8)
                        HStack {
                            Text(e.scheme).font(.system(size: 11)).foregroundStyle(Palette.muted)
                            Spacer()
                            if e.businessCents > 0 && e.personalCents > 0 {
                                Text("private \(Fmt.compact(e.personalCents)) + business \(Fmt.compact(e.businessCents))")
                                    .font(.system(size: 11)).foregroundStyle(Palette.muted)
                            }
                            if e.isOver {
                                Text("\(Fmt.euroShort(e.unprotectedCents)) not covered").font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(Palette.bad)
                            }
                        }
                    }
                }
            }
        }
    }
}

struct KeyDatesCard: View {
    var today: String
    var freelancer: Bool
    var dates: [KeyDate] = Knowledge.dates

    var body: some View {
        let items = Knowledge.upcoming(from: today, days: 150, freelancer: freelancer, in: dates)
        Card {
            VStack(alignment: .leading, spacing: 12) {
                InfoTitle("Key dates", subtitle: "Next 5 months", info: "Deadlines and moments that matter: tax returns, VAT, box 3's reference date, health insurance switching, bank rate resets.")
                if items.isEmpty { EmptyHint(symbol: "calendar", title: "Nothing coming up", message: "") }
                ForEach(items.prefix(8), id: \.item.id) { d in
                    HStack(alignment: .top, spacing: 12) {
                        VStack(spacing: 0) {
                            Text(Fmt.shortMonth(String(d.date.prefix(7))).uppercased()).font(.system(size: 9, weight: .bold))
                                .foregroundStyle(Palette.leisure)
                            Text(String(Int(d.date.suffix(2)) ?? 0)).font(.system(size: 17, weight: .semibold)).foregroundStyle(Palette.ink)
                        }
                        .frame(width: 40, height: 42)
                        .background(Palette.cardRaised, in: RoundedRectangle(cornerRadius: 10))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(d.item.title).font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.ink)
                            Text(d.item.detail).font(.system(size: 11)).foregroundStyle(Palette.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
    }
}

struct ArticleCard: View {
    var article: InfoArticle
    var isOpen: Bool
    var onToggle: () -> Void

    private var badgeTint: Tone {
        switch article.confidence {
        case .official: Palette.good
        case .mixed: Palette.warning
        case .unverified: Palette.bad
        }
    }

    var body: some View {
        let a = article
        Card(padding: 18) {
            VStack(alignment: .leading, spacing: 12) {
                Button(action: onToggle) {
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                Text(a.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.ink)
                                if a.audience == .freelancer {
                                    Text("Freelancer").font(.system(size: 10, weight: .semibold)).foregroundStyle(Palette.fixed)
                                        .padding(.horizontal, 6).padding(.vertical, 2).background(Palette.fixed.opacity(0.12), in: Capsule())
                                }
                            }
                            Text(a.summary).font(.system(size: 12)).foregroundStyle(Palette.muted)
                                .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                        }
                        Spacer()
                        Image(systemName: "chevron.down").rotationEffect(.degrees(isOpen ? 180 : 0))
                            .font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.faint).padding(.top, 3)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if isOpen {
                    if !a.figures.isEmpty {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 10)], alignment: .leading, spacing: 10) {
                            ForEach(a.figures, id: \.self) { f in
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(f.label).font(.system(size: 11)).foregroundStyle(Palette.muted)
                                    Text(f.value).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(10)
                                .background(Palette.cardRaised, in: RoundedRectangle(cornerRadius: 12))
                            }
                        }
                    }
                    if !a.points.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(a.points, id: \.self) { p in
                                HStack(alignment: .top, spacing: 8) {
                                    Circle().fill(Palette.faint).frame(width: 4, height: 4).padding(.top, 6)
                                    Text(p).font(.system(size: 12)).foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Label(a.confidence.label, systemImage: a.confidence == .official ? "checkmark.seal" : "exclamationmark.circle")
                                .font(.system(size: 11, weight: .medium)).foregroundStyle(badgeTint)
                            Text("· checked \(Fmt.day(a.checked))").font(.system(size: 11)).foregroundStyle(Palette.muted)
                        }
                        ForEach(a.sources, id: \.self) { s in
                            if let url = URL(string: s.url) {
                                Link(destination: url) {
                                    Label(s.title, systemImage: "arrow.up.right.square").font(.system(size: 11))
                                }
                            }
                        }
                    }
                    .transition(.opacity)
                }
            }
        }
    }
}
