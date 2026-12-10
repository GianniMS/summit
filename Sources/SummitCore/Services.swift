import CryptoKit
import Foundation
import GRDB

public struct ImportSummary: Sendable, Equatable {
    public var fileName: String
    public var institution: Institution
    public var accounts: [String]
    public var inserted: Int
    public var duplicates: Int
}

// MARK: - Import

public struct ImportService: Sendable {
    let db: AppDatabase
    public init(_ db: AppDatabase) { self.db = db }

    /// - Parameter accountId: put the statement into this (hand-made) account instead of matching by IBAN.
    ///   Only allowed for files with a single account; the account then remembers the IBAN for next time.
    public func importFile(at url: URL, into accountId: Int64? = nil) throws -> ImportSummary {
        let data = try Data(contentsOf: url)
        let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        return try importText(text, fileName: url.lastPathComponent, into: accountId)
    }

    public func importText(_ text: String, fileName: String, into accountId: Int64? = nil) throws -> ImportSummary {
        let parsed = try BankFileParser.parse(text: text)
        if accountId != nil && parsed.count != 1 { throw ImportError.multipleAccounts }
        var inserted = 0, duplicates = 0
        try db.writer.write { db in
            for pa in parsed {
                let account = try accountId.map { try adopt(accountId: $0, for: pa, db) } ?? findOrCreateAccount(pa, db)
                var seen: [String: Int] = [:]
                for t in pa.transactions {
                    // Occurrence index keeps genuinely identical rows in one file, while re-imports stay idempotent.
                    let base = [pa.identifier, t.date, String(t.amountCents), t.counterpartyIBAN ?? "",
                                t.counterpartyName, t.details].joined(separator: "|")
                    let n = seen[base, default: 0]; seen[base] = n + 1
                    var tx = BankTransaction(accountId: account.id!, date: t.date, amountCents: t.amountCents,
                                         counterpartyName: t.counterpartyName, counterpartyIBAN: t.counterpartyIBAN,
                                         details: t.details, importHash: Self.hash("\(base)|\(n)"))
                    if try BankTransaction.filter(Column("importHash") == tx.importHash).fetchCount(db) > 0 {
                        duplicates += 1
                    } else {
                        try tx.insert(db); inserted += 1
                    }
                }
                if let snap = Self.latestBalance(pa.transactions) {
                    // Don't overwrite a manual balance entered for the same day.
                    let existing = try BalanceSnapshot
                        .filter(Column("accountId") == account.id! && Column("date") == snap.date).fetchOne(db)
                    if existing?.isManual != true {
                        var b = BalanceSnapshot(accountId: account.id!, date: snap.date, amountCents: snap.cents, isManual: false)
                        try b.insert(db)
                    }
                }
            }
            try Categorizer.detectTransfers(db)
            try Categorizer.applyRules(db)
        }
        return ImportSummary(fileName: fileName, institution: parsed[0].institution,
                             accounts: parsed.map(\.displayName), inserted: inserted, duplicates: duplicates)
    }

    /// Uses an existing account for this file. A hand-made account ("manual:…") takes over the file's IBAN.
    private func adopt(accountId: Int64, for pa: ParsedAccount, _ db: Database) throws -> Account {
        guard var a = try Account.fetchOne(db, key: accountId) else { throw ImportError.noRows }
        if a.identifier.hasPrefix("manual:"),
           try Account.filter(Column("identifier") == pa.identifier).fetchCount(db) == 0 {
            a.identifier = pa.identifier
            try a.update(db)
        }
        return a
    }

    private func findOrCreateAccount(_ pa: ParsedAccount, _ db: Database) throws -> Account {
        if let a = try Account.filter(Column("identifier") == pa.identifier).fetchOne(db) { return a }
        var a = Account(name: pa.displayName, institution: pa.institution, identifier: pa.identifier,
                        scope: pa.institution.defaultScope)
        try a.insert(db)
        return a
    }

    /// Balance after the newest transaction. Handles files sorted newest-first (ING) or oldest-first (Revolut).
    static func latestBalance(_ txs: [ParsedTransaction]) -> (date: String, cents: Int)? {
        let withBalance = txs.filter { $0.balanceAfterCents != nil }
        guard let first = withBalance.first, let last = withBalance.last else { return nil }
        let newestFirst = first.date > last.date
        let maxDate = withBalance.map(\.date).max()!
        let sameDay = withBalance.filter { $0.date == maxDate }
        let pick = newestFirst ? sameDay.first! : sameDay.last!
        return (maxDate, pick.balanceAfterCents!)
    }

    static func hash(_ s: String) -> String {
        SHA256.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - Categorisation

public enum Categorizer {
    /// Marks payments between own accounts. Same scope → "Own transfer"; personal↔business → "Owner withdrawal / deposit".
    static func detectTransfers(_ db: Database) throws {
        let accounts = try Account.fetchAll(db)
        let scopeByIBAN = Dictionary(accounts.map { ($0.identifier, $0.scope) }, uniquingKeysWith: { a, _ in a })
        let own = try SpendCategory.filter(Column("bucket") == Bucket.transfer.rawValue).fetchOne(db)!
        let draw = try SpendCategory.filter(Column("bucket") == Bucket.ownerDraw.rawValue).fetchOne(db)!
        let scopeById = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id!, $0.scope) })

        let candidates = try BankTransaction
            .filter(Column("counterpartyIBAN") != nil && Column("categorySource") != CategorySource.manual.rawValue)
            .fetchAll(db)
        for var t in candidates {
            guard let iban = t.counterpartyIBAN, let otherScope = scopeByIBAN[iban],
                  let myScope = scopeById[t.accountId] else { continue }
            let cat = otherScope == myScope ? own : draw
            if t.categoryId != cat.id {
                t.categoryId = cat.id; t.categorySource = .auto
                try t.update(db)
            }
        }
    }

    /// Applies rules to every transaction that wasn't categorised manually or as a transfer.
    public static func applyRules(_ db: Database) throws {
        let rules = try Rule.fetchAll(db).sorted {
            ($0.priority, $0.pattern.count) > ($1.priority, $1.pattern.count)
        }
        let txs = try BankTransaction
            .filter([CategorySource.none.rawValue, CategorySource.rule.rawValue].contains(Column("categorySource")))
            .fetchAll(db)
        for var t in txs {
            let haystack = (t.counterpartyName + " " + t.details).lowercased() + " "
            let match = rules.first { haystack.contains($0.pattern) }
            let newCat = match?.categoryId
            let newSource: CategorySource = match == nil ? .none : .rule
            if t.categoryId != newCat || t.categorySource != newSource {
                t.categoryId = newCat; t.categorySource = newSource
                try t.update(db)
            }
        }
    }

    /// Manually set a category; optionally remember it as a rule for this counterparty.
    public static func setCategory(_ db: AppDatabase, transactionId: Int64, categoryId: Int64?, createRule: Bool) throws {
        try db.writer.write { db in
            guard var t = try BankTransaction.fetchOne(db, key: transactionId) else { return }
            t.categoryId = categoryId
            t.categorySource = categoryId == nil ? .none : .manual
            try t.update(db)
            let pattern = t.counterpartyName.lowercased().trimmingCharacters(in: .whitespaces)
            if createRule, let categoryId, pattern.count >= 3 {
                try Rule.filter(Column("pattern") == pattern).deleteAll(db)
                var r = Rule(pattern: pattern, categoryId: categoryId, priority: 100)
                try r.insert(db)
                try applyRules(db)
            }
        }
    }
}

// MARK: - Analytics

public struct MonthTotals: Identifiable, Sendable, Equatable {
    public var month: String   // "yyyy-MM"
    public var incomeCents: Int
    public var spendingCents: Int  // positive number
    public var id: String { month }
    public var netCents: Int { incomeCents - spendingCents }
    public var savingsRate: Double? { incomeCents > 0 ? Double(netCents) / Double(incomeCents) : nil }
}

public struct BucketShare: Identifiable, Sendable, Equatable {
    public var bucket: Bucket?      // nil = uncategorised
    public var cents: Int
    public var percentOfIncome: Double?
    public var target: SplitTarget?
    public var id: String { bucket?.rawValue ?? "uncategorized" }
    public var label: String { bucket?.label ?? "Uncategorised" }

    public enum Status: Sendable { case good, warning, over, unknown }
    public var status: Status {
        guard let pct = percentOfIncome, let target else { return .unknown }
        if target.isMaximum {
            if pct <= target.targetPercent - 5 { return .good }
            return pct <= target.targetPercent ? .warning : .over
        } else {
            if pct >= target.targetPercent { return .good }
            return pct >= target.targetPercent - 5 ? .warning : .over
        }
    }
}

public struct AccountBalance: Identifiable, Sendable, Equatable {
    public var account: Account
    public var balanceCents: Int?
    public var asOf: String?
    public var id: Int64 { account.id! }
}

public struct Analytics: Sendable {
    let db: AppDatabase
    public init(_ db: AppDatabase) { self.db = db }

    private func scopeSQL(_ scope: Scope?) -> (String, [any DatabaseValueConvertible]) {
        guard let scope else { return ("", []) }
        return (" AND a.scope = ?", [scope.rawValue])
    }

    /// Income/spending rules:
    /// - transfer bucket: always ignored
    /// - ownerDraw: counts as income/spending only in Personal scope (owner withdrawals are your salary)
    /// - savings and investing buckets: not spending (it's money you keep)
    private func flowSQL(_ scope: Scope?) -> String {
        let drawIncluded = scope == .personal
        return """
        SELECT substr(t.date, 1, 7) AS month,
          SUM(CASE WHEN t.amountCents > 0 AND (c.bucket IS NULL OR c.bucket NOT IN ('transfer'\(drawIncluded ? "" : ",'ownerDraw'"))) THEN t.amountCents ELSE 0 END) AS income,
          SUM(CASE WHEN t.amountCents < 0 AND (c.bucket IS NULL OR c.bucket NOT IN ('transfer','savings','investing'\(drawIncluded ? "" : ",'ownerDraw'"))) THEN -t.amountCents ELSE 0 END) AS spending
        FROM txn t JOIN account a ON a.id = t.accountId LEFT JOIN category c ON c.id = t.categoryId
        WHERE 1=1
        """
    }

    public func monthlyTotals(scope: Scope?, months: Int = 12) throws -> [MonthTotals] {
        let (filter, args) = scopeSQL(scope)
        let sql = flowSQL(scope) + filter + " GROUP BY month ORDER BY month DESC LIMIT \(months)"
        return try db.writer.read { db in
            try Row.fetchAll(db, sql: sql, arguments: StatementArguments(args)).map {
                MonthTotals(month: $0["month"], incomeCents: $0["income"] ?? 0, spendingCents: $0["spending"] ?? 0)
            }.reversed()
        }
    }

    /// The healthy split for one month: each bucket's spending as % of that month's income.
    public func split(scope: Scope?, month: String) throws -> (income: Int, shares: [BucketShare]) {
        let (filter, args) = scopeSQL(scope)
        let totals = try db.writer.read { db in
            try Row.fetchOne(db, sql: flowSQL(scope) + filter + " AND substr(t.date,1,7) = ? GROUP BY month",
                             arguments: StatementArguments(args + [month]))
        }
        let income: Int = totals?["income"] ?? 0
        let rows = try db.writer.read { db in
            try Row.fetchAll(db, sql: """
                SELECT c.bucket AS bucket, SUM(-t.amountCents) AS spent
                FROM txn t JOIN account a ON a.id = t.accountId LEFT JOIN category c ON c.id = t.categoryId
                WHERE t.amountCents < 0 AND substr(t.date,1,7) = ? \(filter)
                  AND (c.bucket IS NULL OR c.bucket NOT IN ('transfer','ownerDraw','income'))
                GROUP BY c.bucket
                """, arguments: StatementArguments([month] + args))
        }
        let targets = try db.writer.read { db in try SplitTarget.fetchAll(db) }
        let targetFor = Dictionary(uniqueKeysWithValues: targets.map { ($0.bucket, $0) })
        func pct(_ c: Int) -> Double? { income > 0 ? Double(c) / Double(income) * 100 : nil }

        var spentBy: [Bucket?: Int] = [:]
        for r in rows {
            let b: String? = r["bucket"]
            spentBy[b.flatMap(Bucket.init(rawValue:)), default: 0] += r["spent"] ?? 0
        }
        // Savings = income minus all spending (plus explicit external savings already excluded from spending).
        let totalSpent = spentBy.filter { $0.key != .savings && $0.key != .investing }.values.reduce(0, +)
        let invested = spentBy[.investing] ?? 0
        let saved = max(0, income - totalSpent - invested)

        var shares: [BucketShare] = [Bucket.fixed, .leisure].map {
            BucketShare(bucket: $0, cents: spentBy[$0] ?? 0, percentOfIncome: pct(spentBy[$0] ?? 0), target: targetFor[$0])
        }
        shares.append(BucketShare(bucket: .savings, cents: saved, percentOfIncome: pct(saved), target: targetFor[.savings]))
        shares.append(BucketShare(bucket: .investing, cents: invested, percentOfIncome: pct(invested), target: targetFor[.investing]))
        if let biz = spentBy[.business], biz > 0 {
            shares.append(BucketShare(bucket: .business, cents: biz, percentOfIncome: pct(biz), target: nil))
        }
        if let unc = spentBy[nil], unc > 0 {
            shares.append(BucketShare(bucket: nil, cents: unc, percentOfIncome: pct(unc), target: nil))
        }
        return (income, shares)
    }

    public func balances(scope: Scope?) throws -> [AccountBalance] {
        try db.writer.read { db in
            var req = Account.order(Column("institution"), Column("name"))
            if let scope { req = req.filter(Column("scope") == scope.rawValue) }
            return try req.fetchAll(db).map { a in
                let b = try BalanceSnapshot.filter(Column("accountId") == a.id!)
                    .order(Column("date").desc, Column("isManual").desc).fetchOne(db)
                return AccountBalance(account: a, balanceCents: b?.amountCents, asOf: b?.date)
            }
        }
    }

    public func netWorth(scope: Scope?) throws -> Int {
        try balances(scope: scope).reduce(0) { sum, b in
            let v = b.balanceCents ?? 0
            return sum + (b.account.isLiability ? -abs(v) : v)
        }
    }

    public func latestMonth() throws -> String? {
        try db.writer.read { db in try String.fetchOne(db, sql: "SELECT substr(MAX(date),1,7) FROM txn") }
    }
}

// MARK: - Simple mutations used by the UI

public extension AppDatabase {
    func setManualBalance(accountId: Int64, cents: Int, date: String = Dates.today()) throws {
        try writer.write { db in
            var b = BalanceSnapshot(accountId: accountId, date: date, amountCents: cents, isManual: true)
            try b.insert(db)
        }
    }

    func updateAccount(_ account: Account) throws {
        try writer.write { db in
            try account.update(db)
            try Categorizer.detectTransfers(db)
        }
    }

    func categories() throws -> [SpendCategory] {
        try writer.read { db in try SpendCategory.order(Column("bucket"), Column("name")).fetchAll(db) }
    }

    func transactions(scope: Scope?, search: String, limit: Int = 2000) throws -> [BankTransaction] {
        try writer.read { db in
            var sql = "SELECT t.* FROM txn t JOIN account a ON a.id = t.accountId WHERE 1=1"
            var args: [any DatabaseValueConvertible] = []
            if let scope { sql += " AND a.scope = ?"; args.append(scope.rawValue) }
            if !search.isEmpty {
                sql += " AND (t.counterpartyName LIKE ? OR t.details LIKE ?)"
                args += ["%\(search)%", "%\(search)%"]
            }
            sql += " ORDER BY t.date DESC, t.id DESC LIMIT \(limit)"
            return try BankTransaction.fetchAll(db, sql: sql, arguments: StatementArguments(args))
        }
    }

    func accounts() throws -> [Account] {
        try writer.read { db in try Account.fetchAll(db) }
    }
}
