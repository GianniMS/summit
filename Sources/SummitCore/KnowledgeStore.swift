import Foundation
import GRDB

// MARK: - Facts: the numbers Summit's tips calculate with

/// A number that research can refresh, e.g. bunq's savings rate or the box 3 tax-free amount.
public struct FactSpec: Sendable {
    public var key: String
    public var label: String
    public var unit: String   // "%", "EUR"
    public var defaultValue: Double
}

public struct FactValue: Sendable, Equatable, Codable {
    public var key: String
    public var label: String
    public var unit: String
    public var value: Double
    public var checked: String
    public var sourceUrl: String?
}

public struct Facts: Sendable, Equatable {
    public static let specs: [FactSpec] = [
        FactSpec(key: "dgs.limit", label: "Deposit guarantee per person per bank", unit: "EUR", defaultValue: 100_000),
        FactSpec(key: "bunq.personal.bonusRate", label: "bunq personal savings bonus rate", unit: "%", defaultValue: 3.11),
        FactSpec(key: "bunq.business.savingsRate", label: "bunq business savings rate", unit: "%", defaultValue: 0.75),
        FactSpec(key: "revolut.standard.tierLimit", label: "Revolut Standard: balance earning the high rate", unit: "EUR", defaultValue: 2_500),
        FactSpec(key: "revolut.standard.rateBelow", label: "Revolut Standard rate up to the tier limit", unit: "%", defaultValue: 2.50),
        FactSpec(key: "revolut.standard.rateAbove", label: "Revolut Standard rate above the tier limit", unit: "%", defaultValue: 1.25),
        FactSpec(key: "revolut.metal.rate", label: "Revolut Metal savings rate", unit: "%", defaultValue: 2.50),
        FactSpec(key: "revolut.metal.monthlyPrice", label: "Revolut Metal price per month", unit: "EUR", defaultValue: 19.99),
        FactSpec(key: "ing.savings.rate", label: "ING Oranje Spaarrekening rate (first tier)", unit: "%", defaultValue: 1.25),
        // Savings rates for the other popular banks: 0 until research fills them in.
        FactSpec(key: "rabobank.savings.rate", label: "Rabobank instant-access savings rate", unit: "%", defaultValue: 0),
        FactSpec(key: "abnamro.savings.rate", label: "ABN AMRO instant-access savings rate", unit: "%", defaultValue: 0),
        FactSpec(key: "sns.savings.rate", label: "SNS instant-access savings rate", unit: "%", defaultValue: 0),
        FactSpec(key: "asn.savings.rate", label: "ASN Bank instant-access savings rate", unit: "%", defaultValue: 0),
        FactSpec(key: "regiobank.savings.rate", label: "RegioBank instant-access savings rate", unit: "%", defaultValue: 0),
        FactSpec(key: "triodos.savings.rate", label: "Triodos instant-access savings rate", unit: "%", defaultValue: 0),
        FactSpec(key: "traderepublic.savings.rate", label: "Trade Republic interest on cash", unit: "%", defaultValue: 0),
        FactSpec(key: "box3.allowance", label: "Box 3 tax-free amount per person", unit: "EUR", defaultValue: 59_357),
        FactSpec(key: "box3.savingsReturn", label: "Box 3 assumed return on savings", unit: "%", defaultValue: 1.28),
        FactSpec(key: "box3.otherReturn", label: "Box 3 assumed return on investments & crypto", unit: "%", defaultValue: 6.00),
        FactSpec(key: "box3.rate", label: "Box 3 tax rate", unit: "%", defaultValue: 36),
        FactSpec(key: "box3.debtReturn", label: "Box 3 assumed return on debts", unit: "%", defaultValue: 2.70),
        FactSpec(key: "box3.debtThreshold", label: "Box 3 debt threshold per person", unit: "EUR", defaultValue: 3_800),
        FactSpec(key: "box3.greenExemption", label: "Box 3 exemption for green investments per person", unit: "EUR", defaultValue: 26_715),
        FactSpec(key: "dividend.taxRate", label: "Dutch dividend tax withheld", unit: "%", defaultValue: 15),
        FactSpec(key: "zvw.rate", label: "Zvw contribution for self-employed", unit: "%", defaultValue: 4.85),
        FactSpec(key: "zelfstandigenaftrek", label: "Zelfstandigenaftrek", unit: "EUR", defaultValue: 1_200),
        FactSpec(key: "mkbWinstvrijstelling", label: "MKB-winstvrijstelling", unit: "%", defaultValue: 12.7),
        FactSpec(key: "kor.threshold", label: "KOR turnover limit", unit: "EUR", defaultValue: 20_000),
        FactSpec(key: "eigenRisico", label: "Health insurance eigen risico", unit: "EUR", defaultValue: 385),
        FactSpec(key: "credit.maxRate", label: "Maximum consumer credit charge", unit: "%", defaultValue: 12),
    ]

    public var values: [String: FactValue]

    public init(values: [String: FactValue] = [:]) {
        var v: [String: FactValue] = [:]
        for s in Self.specs {
            v[s.key] = FactValue(key: s.key, label: s.label, unit: s.unit, value: s.defaultValue, checked: Knowledge.checked, sourceUrl: nil)
        }
        for (k, val) in values { v[k] = val }
        self.values = v
    }

    public static let bundled = Facts()

    public subscript(_ key: String) -> Double { values[key]?.value ?? Self.specs.first { $0.key == key }?.defaultValue ?? 0 }
    public func cents(_ key: String) -> Int { Int((self[key] * 100).rounded()) }
    public var all: [FactValue] { Self.specs.compactMap { values[$0.key] } }

    /// Dutch-formatted percentage, e.g. "3,11%".
    public func percent(_ key: String) -> String {
        String(format: "%.2f", self[key]).replacingOccurrences(of: ".", with: ",") + "%"
    }
}

// MARK: - Research log

public struct ResearchRun: Codable, Sendable, Equatable, FetchableRecord, MutablePersistableRecord, Identifiable {
    public static let databaseTableName = "researchRun"
    public var id: Int64?
    public var startedAt: String
    public var finishedAt: String?
    public var status: String       // running, done, failed
    public var summary: String
    public var changes: Int

    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

// MARK: - Store

/// Built-in knowledge merged with whatever research has written to the database.
public struct KnowledgeStore: Sendable {
    let db: AppDatabase
    public init(_ db: AppDatabase) { self.db = db }

    private static let encoder: JSONEncoder = { let e = JSONEncoder(); e.outputFormatting = [.sortedKeys]; return e }()
    private static let decoder = JSONDecoder()

    public func articles() throws -> [InfoArticle] {
        let stored = try db.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT json FROM knowledgeArticle ORDER BY rowid").compactMap { row -> InfoArticle? in
                let json: String = row["json"]
                return try? Self.decoder.decode(InfoArticle.self, from: Data(json.utf8))
            }
        }
        let byId = Dictionary(stored.map { ($0.id, $0) }, uniquingKeysWith: { _, b in b })
        let bundled = Knowledge.articles.map { byId[$0.id] ?? $0 }
        let bundledIds = Set(Knowledge.articles.map(\.id))
        return bundled + stored.filter { !bundledIds.contains($0.id) }
    }

    public func keyDates() throws -> [KeyDate] {
        let stored = try db.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT json FROM keyDate ORDER BY rowid").compactMap { row -> KeyDate? in
                let json: String = row["json"]
                return try? Self.decoder.decode(KeyDate.self, from: Data(json.utf8))
            }
        }
        let byId = Dictionary(stored.map { ($0.id, $0) }, uniquingKeysWith: { _, b in b })
        let ids = Set(Knowledge.dates.map(\.id))
        return Knowledge.dates.map { byId[$0.id] ?? $0 } + stored.filter { !ids.contains($0.id) }
    }

    public func facts() throws -> Facts {
        let rows = try db.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT key, value, checked, sourceUrl FROM knowledgeFact")
        }
        var values: [String: FactValue] = [:]
        for r in rows {
            let key: String = r["key"]
            guard let spec = Facts.specs.first(where: { $0.key == key }) else { continue }
            values[key] = FactValue(key: key, label: spec.label, unit: spec.unit, value: r["value"], checked: r["checked"], sourceUrl: r["sourceUrl"])
        }
        return Facts(values: values)
    }

    public func upsert(_ article: InfoArticle) throws {
        let json = String(decoding: try Self.encoder.encode(article), as: UTF8.self)
        try db.writer.write { db in
            try db.execute(sql: "INSERT OR REPLACE INTO knowledgeArticle (id, json, checked) VALUES (?, ?, ?)",
                           arguments: [article.id, json, article.checked])
        }
    }

    public func upsert(_ date: KeyDate) throws {
        let json = String(decoding: try Self.encoder.encode(date), as: UTF8.self)
        try db.writer.write { db in
            try db.execute(sql: "INSERT OR REPLACE INTO keyDate (id, json) VALUES (?, ?)", arguments: [date.id, json])
        }
    }

    public enum FactError: LocalizedError {
        case unknownKey(String)
        public var errorDescription: String? {
            switch self { case .unknownKey(let k): "Unknown fact key \(k). Use one of: \(Facts.specs.map(\.key).joined(separator: ", "))" }
        }
    }

    public func setFact(_ key: String, value: Double, sourceUrl: String?, checked: String = Dates.today()) throws {
        guard Facts.specs.contains(where: { $0.key == key }) else { throw FactError.unknownKey(key) }
        try db.writer.write { db in
            try db.execute(sql: "INSERT OR REPLACE INTO knowledgeFact (key, value, checked, sourceUrl) VALUES (?, ?, ?, ?)",
                           arguments: [key, value, checked, sourceUrl])
        }
    }

    /// Removes everything research added, back to the built-in facts.
    public func resetToBuiltIn() throws {
        try db.writer.write { db in
            try db.execute(sql: "DELETE FROM knowledgeArticle; DELETE FROM keyDate; DELETE FROM knowledgeFact;")
        }
    }

    public func startRun() throws -> ResearchRun {
        var run = ResearchRun(startedAt: Self.now(), status: "running", summary: "", changes: 0)
        try db.writer.write { db in try run.insert(db) }
        return run
    }

    public func finish(runId: Int64?, status: String, summary: String, changes: Int) throws {
        try db.writer.write { db in
            if let runId, var run = try ResearchRun.fetchOne(db, key: runId) {
                run.finishedAt = Self.now(); run.status = status
                if !summary.isEmpty { run.summary = summary }
                run.changes = max(run.changes, changes)
                try run.update(db)
            }
        }
    }

    /// Called by Claude through MCP at the end of a research run (updates the newest running run).
    public func logSummary(_ summary: String, changes: Int) throws {
        try db.writer.write { db in
            if var run = try ResearchRun.order(Column("id").desc).fetchOne(db) {
                run.summary = summary; run.changes = changes
                try run.update(db)
            } else {
                var run = ResearchRun(startedAt: Self.now(), finishedAt: Self.now(), status: "done", summary: summary, changes: changes)
                try run.insert(db)
            }
        }
    }

    public func lastRun() throws -> ResearchRun? {
        try db.writer.read { db in try ResearchRun.order(Column("id").desc).fetchOne(db) }
    }

    static func now() -> String {
        let f = ISO8601DateFormatter(); f.timeZone = TimeZone(identifier: "Europe/Amsterdam")
        return f.string(from: Date())
    }
}

// MARK: - Tax deadlines (VAT every quarter, income tax every year)

public struct TaxDeadline: Identifiable, Sendable, Equatable {
    public enum Kind: String, Sendable { case vat, incomeTax }
    /// e.g. "vat-2026-Q4", "ib-2026"
    public var id: String
    public var kind: Kind
    public var title: String
    public var period: String
    public var due: String
    public var isFiled: Bool
}

public enum TaxDeadlines {
    /// VAT returns from `fromYear` Q1 and income tax returns, as far as `monthsAhead` after today.
    public static func all(today: String, filed: Set<String>, monthsAhead: Int = 13) -> [TaxDeadline] {
        let year = Int(today.prefix(4)) ?? 2026
        let horizon = Day.add(days: monthsAhead * 31, to: today)
        var out: [TaxDeadline] = []
        for y in (year - 1)...(year + 1) {
            for q in 1...4 {
                let due = Day.lastDay(ofMonth: Day.add(months: q * 3, toMonth: "\(y)-01"))
                let id = "vat-\(y)-Q\(q)"
                out.append(TaxDeadline(id: id, kind: .vat, title: "VAT return Q\(q) \(y)", period: "Q\(q) \(y)", due: due,
                                       isFiled: filed.contains(id)))
            }
            let id = "ib-\(y)"
            out.append(TaxDeadline(id: id, kind: .incomeTax, title: "Income tax return \(y)", period: "\(y)", due: "\(y + 1)-05-01",
                                   isFiled: filed.contains(id)))
        }
        // Keep this year's deadlines that are still open (or overdue) and everything up to the horizon.
        let windowStart = Day.add(days: -75, to: today)
        return out.filter { $0.due >= windowStart && $0.due <= horizon && ($0.due >= today || !$0.isFiled) }
            .sorted { $0.due < $1.due }
    }

    /// The first deadline that isn't filed yet.
    public static func next(today: String, filed: Set<String>, kind: TaxDeadline.Kind? = nil) -> TaxDeadline? {
        all(today: today, filed: filed).first { !$0.isFiled && (kind == nil || $0.kind == kind) }
    }
}

public extension AppDatabase {
    func filedReturns() throws -> Set<String> {
        try writer.read { db in Set(try String.fetchAll(db, sql: "SELECT id FROM filedReturn")) }
    }

    func setFiled(_ id: String, _ filed: Bool) throws {
        try writer.write { db in
            if filed {
                try db.execute(sql: "INSERT OR REPLACE INTO filedReturn (id, filedAt) VALUES (?, ?)", arguments: [id, Dates.today()])
            } else {
                try db.execute(sql: "DELETE FROM filedReturn WHERE id = ?", arguments: [id])
            }
        }
    }
}
