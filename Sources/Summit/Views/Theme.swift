import SummitCore
import SwiftUI

// MARK: - Palette
//
// "Summit": white consumer-app look, near-black ink, neon green (#66FF00) as the signature fill.
// Neon green is only ever a fill with black on top — never text on white.

/// A colour with separate light and dark values, resolved from the SwiftUI environment.
struct Tone: ShapeStyle {
    let light: Color
    let dark: Color

    init(_ light: UInt32, _ dark: UInt32) {
        self.light = Color(hex: light); self.dark = Color(hex: dark)
    }

    init(_ both: Color) { light = both; dark = both }

    func resolve(in env: EnvironmentValues) -> Color.Resolved {
        (env.colorScheme == .dark ? dark : light).resolve(in: env)
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: opacity)
    }
}

/// The colour set: black, greys and one green. Buckets differ in lightness (black / grey / green / light grey), so they read without hue.
struct ThemeSpec {
    var id: ThemeID
    var canvas, card, cardRaised, line, ink, muted, faint: Tone
    var fixed, leisure, savings, cushion, income: Tone
}

enum ThemeID: String, CaseIterable, Identifiable {
    case summit
    var id: String { rawValue }
    var name: String { "Summit" }
    var spec: ThemeSpec {
        ThemeSpec(id: self, canvas: Tone(0xFFFFFF, 0x0A0A0B), card: Tone(0xF4F4F2, 0x161618), cardRaised: Tone(0xFFFFFF, 0x222225),
                  line: Tone(0xE6E6E2, 0x2A2A2E), ink: Tone(0x0A0A0B, 0xF6F6F3), muted: Tone(0x6B6C70, 0x9A9BA0), faint: Tone(0xAEAFB3, 0x5C5D62),
                  fixed: Tone(0x0A0A0B, 0xF6F6F3), leisure: Tone(0x8E8F94, 0x8E8F94), savings: Tone(0x4FE000, 0x66FF00),
                  cushion: Tone(0xD2D2CE, 0x45454A), income: Tone(0x0A0A0B, 0xF6F6F3))
    }
}

enum ThemeStore {
    /// The active theme. Set from AppModel; views re-render because the root view is keyed on the theme.
    static var current: ThemeSpec = ThemeID.summit.spec
}

enum Palette {
    static var canvas: Tone { ThemeStore.current.canvas }
    static var card: Tone { ThemeStore.current.card }
    static var cardRaised: Tone { ThemeStore.current.cardRaised }
    static var line: Tone { ThemeStore.current.line }
    static var ink: Tone { ThemeStore.current.ink }
    static var muted: Tone { ThemeStore.current.muted }
    static var faint: Tone { ThemeStore.current.faint }

    static var fixed: Tone { ThemeStore.current.fixed }
    static var leisure: Tone { ThemeStore.current.leisure }
    static var savings: Tone { ThemeStore.current.savings }
    static var cushion: Tone { ThemeStore.current.cushion }
    static var income: Tone { ThemeStore.current.income }

    static let good = Tone(0x1C9E00, 0x66FF00)
    static let warning = Tone(0x0A0A0B, 0xF6F6F3)
    static let bad = Tone(0xE5322B, 0xFF5A52)

    /// Brand neon green. Use as a fill only, with `onAccent` on top.
    static let accent = Tone(0x66FF00, 0x66FF00)
    static let onAccent = Tone(0x0A0A0B, 0x0A0A0B)

    /// Dark tooltip / hero surfaces (same in both modes).
    static let night = Tone(0x0A0A0B, 0x222225)

    static func bucket(_ b: Bucket?) -> Tone {
        switch b {
        case .fixed: fixed
        case .leisure: leisure
        case .savings: savings
        case .cushion: cushion
        case .income: income
        default: Tone(0x9AA0AC, 0x6B7080)
        }
    }

    static func status(_ s: BucketShare.Status) -> Tone {
        switch s {
        case .good: good
        case .warning: warning
        case .over: bad
        case .unknown: faint
        }
    }

    static func kind(_ k: RecurringKind) -> Tone {
        switch k {
        case .income: income
        case .fixed: fixed
        case .subscription: leisure
        }
    }
}

extension BucketShare.Status {
    var label: String {
        switch self {
        case .good: "On target"
        case .warning: "Close to limit"
        case .over: "Off target"
        case .unknown: "No data"
        }
    }
    var symbol: String {
        switch self {
        case .good: "checkmark.circle.fill"
        case .warning: "exclamationmark.circle.fill"
        case .over: "xmark.circle.fill"
        case .unknown: "circle.dashed"
        }
    }
}

extension Bucket {
    var symbol: String {
        switch self {
        case .fixed: "house"
        case .leisure: "sparkles"
        case .savings: "leaf"
        case .cushion: "shield"
        case .income: "arrow.down.left"
        default: "circle"
        }
    }
    var blurb: String {
        switch self {
        case .fixed: "Rent, energy, insurance, groceries"
        case .leisure: "Going out, hobbies, subscriptions"
        case .savings: "Toward your goals"
        case .cushion: "Unplanned costs and gifts"
        default: ""
        }
    }
}

// MARK: - Building blocks

/// Spacing scale used everywhere, so pages line up.
enum Space {
    static let xs: CGFloat = 6
    static let s: CGFloat = 10
    static let m: CGFloat = 16
    static let l: CGFloat = 20
    /// Between cards and sections.
    static let gap: CGFloat = 18
    /// Page edge.
    static let page: CGFloat = 28
}

struct Card<Content: View>: View {
    var padding: CGFloat = 22
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            // Fill the row: cards next to each other always end up the same height.
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }
}

struct CardTitle<Trailing: View>: View {
    var title: String
    var subtitle: String?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 17, weight: .bold)).tracking(-0.3).foregroundStyle(Palette.ink)
                if let subtitle { Text(subtitle).font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.muted) }
            }
            Spacer(minLength: 8)
            trailing
        }
    }
}

extension CardTitle where Trailing == EmptyView {
    init(_ title: String, subtitle: String? = nil) {
        self.init(title: title, subtitle: subtitle) { EmptyView() }
    }
}

/// Page heading in the style of the reference: big title, quiet subtitle.
/// Page heading: title (+ optional ⓘ right after it), subtitle below, actions on the right — always the same layout.
struct PageHeader<Trailing: View>: View {
    var title: String
    var subtitle: String
    var info: String? = nil
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .center, spacing: Space.m) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if let info {
                        Explained(text: Text(title).font(.system(size: 38, weight: .heavy)).tracking(-1.4).foregroundStyle(Palette.ink),
                                  title: title, info: info)
                    } else {
                        Text(title).font(.system(size: 38, weight: .heavy)).tracking(-1.4).foregroundStyle(Palette.ink)
                    }
                }
                Text(subtitle).font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.muted).lineLimit(2)
            }
            Spacer(minLength: Space.m)
            HStack(spacing: 8) { trailing }
        }
        .padding(.bottom, 2)
    }
}

extension PageHeader where Trailing == EmptyView {
    init(_ title: String, subtitle: String, info: String? = nil) {
        self.init(title: title, subtitle: subtitle, info: info) { EmptyView() }
    }
}

/// "€74,503.00" with the euros big and the cents faded.
struct Money: View {
    var cents: Int
    var size: CGFloat = 40
    var weight: Font.Weight = .bold
    var showCents = true
    var centsTint: Tone = Palette.faint
    var tint: Tone = Palette.ink
    var signed = false

    var body: some View {
        let parts = Fmt.euroParts(cents, signed: signed)
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(parts.whole).foregroundStyle(tint)
            if showCents { Text(parts.fraction).foregroundStyle(centsTint) }
        }
        .font(.system(size: size, weight: weight))
        .tracking(-size * 0.045)
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.5)
    }
}

/// Small rounded pill: icon, label, optional coloured value.
struct Chip: View {
    var symbol: String?
    var label: String
    var value: String?
    var valueTint: Tone = Palette.good

    var body: some View {
        HStack(spacing: 6) {
            Text(label).foregroundStyle(Palette.muted)
            if let value { Text(value).foregroundStyle(valueTint).fontWeight(.semibold) }
        }
        .font(.system(size: 12, weight: .medium))
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Palette.cardRaised, in: Capsule())
    }
}

/// Status pill that never relies on colour alone.
struct StatusPill: View {
    var status: BucketShare.Status
    var label: String?
    var body: some View {
        Text(label ?? status.label)
            .lineLimit(1)
            .fixedSize()
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(status == .over ? Palette.bad : (status == .good ? Palette.onAccent : Palette.ink))
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(status == .good ? AnyShapeStyle(Palette.accent) : AnyShapeStyle(Palette.line), in: Capsule())
    }
}

/// Thin labelled stat with a coloured rule on the left (like "Salary / Business / Investment").
struct RuledStat: View {
    var label: String
    var value: String
    var tint: Tone

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(label).font(.system(size: 12)).foregroundStyle(Palette.muted)
                Text(value).font(.system(size: 18, weight: .bold)).tracking(-0.4).monospacedDigit().foregroundStyle(Palette.ink)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Rounded progress track.
struct ProgressTrack: View {
    var fraction: Double
    var tint: Tone
    var height: CGFloat = 8
    /// Optional target marker (0...1).
    var marker: Double?

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.line)
                Capsule().fill(tint).frame(width: max(height, geo.size.width * min(1, max(0, fraction))))
                    .opacity(fraction <= 0 ? 0 : 1)
                if let marker {
                    RoundedRectangle(cornerRadius: 1).fill(Palette.ink.opacity(0.7))
                        .frame(width: 2, height: height + 6)
                        .offset(x: geo.size.width * min(1, marker) - 1)
                }
            }
        }
        .frame(height: height)
    }
}

/// Diagonal hatch, used for "planned / not yet happened".
struct Hatch: Shape {
    var spacing: CGFloat = 7
    func path(in rect: CGRect) -> Path {
        var p = Path()
        var x = -rect.height
        while x < rect.width {
            p.move(to: CGPoint(x: x, y: rect.height))
            p.addLine(to: CGPoint(x: x + rect.height, y: 0))
            x += spacing
        }
        return p
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(Palette.canvas)
            .padding(.horizontal, 16).padding(.vertical, 9)
            .background(Palette.ink, in: Capsule())
            .opacity(configuration.isPressed ? 0.8 : 1)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
    }
}

/// Neon green pill with black text — for the one key action on a screen.
struct AccentButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(Palette.onAccent)
            .padding(.horizontal, 16).padding(.vertical, 9)
            .background(Palette.accent, in: Capsule())
            .opacity(configuration.isPressed ? 0.85 : 1)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
    }
}

struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(Palette.line, in: Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// Standard scrolling page with the canvas background.
struct Page<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.gap) { content }
                .padding(Space.page)
                .frame(maxWidth: 1280, alignment: .leading)
                .frame(maxWidth: .infinity)
        }
        .background(Palette.canvas)
    }
}

struct EmptyHint: View {
    var symbol: String
    var title: String
    var message: String
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 26)).foregroundStyle(Palette.faint)
            Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.ink)
            Text(message).font(.system(size: 12)).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }
}

/// Lays children out left to right and wraps to a new line when they don't fit.
struct Flow: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + lineSpacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: proposal.width.map { min($0, width) } ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews) {
            var x = bounds.minX
            for i in row.indices {
                let size = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: y + (row.height - size.height)), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, _ subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for i in subviews.indices {
            let size = subviews[i].sizeThatFits(.unspecified)
            if !rows[rows.count - 1].indices.isEmpty && rows[rows.count - 1].width + spacing + size.width > width {
                rows.append(Row())
            }
            var r = rows[rows.count - 1]
            r.width += (r.indices.isEmpty ? 0 : spacing) + size.width
            r.height = max(r.height, size.height)
            r.indices.append(i)
            rows[rows.count - 1] = r
        }
        return rows
    }
}

/// Explanations no longer get their own ⓘ icon (too busy). Kept so call sites compile; shows nothing.
struct InfoButton: View {
    init(_ title: String, _ text: String, tint: Tone = Palette.faint) {}
    var body: some View { EmptyView() }
}

/// Text that shows an explanation when clicked (and as a tooltip), with no extra icon.
struct Explained: View {
    var text: Text
    var title: String
    var info: String
    @State private var shown = false

    var body: some View {
        text
            .onTapGesture { shown.toggle() }
            .help(info)
            .popover(isPresented: $shown, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(.system(size: 13, weight: .semibold))
                    Text(info).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .padding(14)
                .frame(width: 300, alignment: .leading)
            }
    }
}

/// Card title; clicking it explains the card.
struct InfoTitle<Trailing: View>: View {
    var title: String
    var subtitle: String?
    var info: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 3) {
                Explained(text: Text(title).font(.system(size: 17, weight: .bold)).tracking(-0.3).foregroundStyle(Palette.ink),
                          title: title, info: info)
                if let subtitle { Text(subtitle).font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.muted) }
            }
            Spacer(minLength: 8)
            trailing
        }
    }
}

extension InfoTitle where Trailing == EmptyView {
    init(_ title: String, subtitle: String? = nil, info: String) {
        self.init(title: title, subtitle: subtitle, info: info) { EmptyView() }
    }
}

/// Explanations used by the info buttons, kept in one place.
enum Info {
    static let balance = "The latest balance of each bank account in this scope. Update balances under Accounts. Net worth adds your portfolio and subtracts debts."
    static let incomeVsExpenses = "Your recurring income compared with your recurring expenses (fixed costs + subscriptions), as a monthly average. Yearly bills count as 1/12 per month. What's left is split over leisure, savings and a cushion."
    static let split = "Every euro of personal income gets a job. Fixed costs should stay under 50%, leisure under 25%, at least 20% goes to savings and about 5% is a cushion for the unexpected. Based on the 50/30/20 rule, adjusted to Nibud guidance. Anything above the leisure limit is saved automatically."
    static let transfers = "Move these amounts when your income arrives. Link each pot to an account (for example Knab for savings, Revolut for leisure) with Targets & pots."
    static let headsUp = "Tips based on your own numbers: price changes, cheaper ways to pay for subscriptions, idle money, split warnings and more. Expand a tip for details or dismiss it if it doesn't apply. Prices of other providers aren't checked online yet."
    static let comingUp = "Income and expenses due in the next 30 days, from the dates you entered."
    static let moneyFlow = "Each bar is one month's planned spending: fixed costs and subscriptions on their real due dates, plus the leisure and cushion budget. The dotted line is income. The gap between bar and line is what you keep."
    static let buffer = "An emergency buffer covers a few months of fixed costs and subscriptions (Nibud advises 3 to 6). Savings go here first; goals only get money once the buffer is full."
    static let goalPriority = "When there isn't enough savings for every goal, lower priority numbers get money first. Goals with a deadline get what they need per month; goals without one share what's left."
    static let portfolio = "Things you own outside bank accounts. Prices are entered by hand for now. Value is quantity × current price; gain compares that with what you paid in total (cost basis)."
    static let costBasis = "The total amount you paid for this holding, including fees. Used to calculate gain or loss."
    static let spendingLog = "Actual spending, logged by hand or imported from a bank statement (CSV from ING, Revolut, Knab or bunq). Leisure and cushion spending is compared with this month's pots on the overview."
    static let safeToDraw = "This year's profit minus the income tax reserve, minus what you've already transferred to yourself. Taking out more risks a tax bill you can't pay."
    static let keepOnBunq = "VAT you've charged but not yet paid (current quarter, plus last quarter until its deadline) and the income tax reserve should stay on the business account."
    static let vat = "VAT you charged on invoices minus VAT you paid on business costs. The return is due at the end of the month after each quarter."
    static let subscriptionToggle = "Subscriptions are expenses you choose (streaming, gym, software). They count towards your leisure budget instead of fixed costs."
}


/// Revolut-style round avatar: grey circle with a black glyph or letter. The one list-row icon style.
struct Avatar: View {
    var symbol: String? = nil
    var letter: String? = nil
    var size: CGFloat = 38
    var filled = false

    var body: some View {
        ZStack {
            Circle().fill(filled ? AnyShapeStyle(Palette.accent) : AnyShapeStyle(Palette.line))
            if let symbol {
                Image(systemName: symbol).font(.system(size: size * 0.36, weight: .semibold))
            } else if let letter {
                Text(letter.prefix(1).uppercased()).font(.system(size: size * 0.4, weight: .bold))
            }
        }
        .foregroundStyle(filled ? Palette.onAccent : Palette.ink)
        .frame(width: size, height: size)
    }
}
