import Foundation
import GRDB

/// Owns the SQLite database and its schema.
public final class AppDatabase: Sendable {
    public let writer: any DatabaseWriter

    public init(_ writer: any DatabaseWriter) throws {
        self.writer = writer
        try Self.migrator.migrate(writer)
    }

    /// ~/Library/Application Support/Summit/summit.sqlite
    /// Set SUMMIT_DB_PATH to use a different file (e.g. a demo database).
    public static func openDefault() throws -> AppDatabase {
        if let custom = ProcessInfo.processInfo.environment["SUMMIT_DB_PATH"], !custom.isEmpty {
            return try AppDatabase(DatabasePool(path: custom))
        }
        let fm = FileManager.default
        let dir = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("Summit", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let pool = try DatabasePool(path: dir.appendingPathComponent("summit.sqlite").path)
        return try AppDatabase(pool)
    }

    public static func inMemory() throws -> AppDatabase {
        try AppDatabase(DatabaseQueue())
    }

    static var migrator: DatabaseMigrator {
        var m = DatabaseMigrator()

        m.registerMigration("v1") { db in
            try db.create(table: "account") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("name", .text).notNull()
                t.column("institution", .text).notNull()
                t.column("identifier", .text).notNull().unique()
                t.column("scope", .text).notNull()
                t.column("isLiability", .boolean).notNull().defaults(to: false)
                t.column("interestRate", .double)
            }
            try db.create(table: "balance") { t in
                t.autoIncrementedPrimaryKey("id")
                t.belongsTo("account", onDelete: .cascade).notNull()
                t.column("date", .text).notNull()
                t.column("amountCents", .integer).notNull()
                t.column("isManual", .boolean).notNull().defaults(to: false)
                t.uniqueKey(["accountId", "date"], onConflict: .replace)
            }
            try db.create(table: "category") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("name", .text).notNull().unique()
                t.column("bucket", .text).notNull()
            }
            try db.create(table: "rule") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("pattern", .text).notNull()
                t.belongsTo("category", onDelete: .cascade).notNull()
                t.column("priority", .integer).notNull().defaults(to: 0)
            }
            try db.create(table: "txn") { t in
                t.autoIncrementedPrimaryKey("id")
                t.belongsTo("account", onDelete: .cascade).notNull()
                t.column("date", .text).notNull().indexed()
                t.column("amountCents", .integer).notNull()
                t.column("counterpartyName", .text).notNull()
                t.column("counterpartyIBAN", .text)
                t.column("details", .text).notNull()
                t.belongsTo("category", onDelete: .setNull)
                t.column("categorySource", .text).notNull().defaults(to: "none")
                t.column("importHash", .text).notNull().unique()
            }
            try db.create(table: "splitTarget") { t in
                t.primaryKey("bucket", .text)
                t.column("targetPercent", .double).notNull()
                t.column("isMaximum", .boolean).notNull()
            }
            try Seed.insertDefaults(db)
        }

        m.registerMigration("v2-planning") { db in
            try db.alter(table: "splitTarget") { t in
                t.add(column: "linkedAccountId", .integer).references("account", onDelete: .setNull)
            }
            try db.create(table: "recurring") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("name", .text).notNull()
                t.column("amountCents", .integer).notNull()
                t.column("kind", .text).notNull()
                t.column("interval", .text).notNull()
                t.column("anchorDate", .text).notNull()
                t.column("scope", .text).notNull()
                t.belongsTo("account", onDelete: .setNull)
                t.column("isActive", .boolean).notNull().defaults(to: true)
                t.column("cancelCandidate", .boolean).notNull().defaults(to: false)
                t.column("previousAmountCents", .integer)
                t.column("amountChangedAt", .text)
            }
            try db.create(table: "goal") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("name", .text).notNull()
                t.column("targetCents", .integer).notNull()
                t.column("deadline", .text)
                t.belongsTo("account", onDelete: .setNull)
                t.column("savedCents", .integer).notNull().defaults(to: 0)
                t.column("isBuffer", .boolean).notNull().defaults(to: false)
                t.column("priority", .integer).notNull().defaults(to: 10)
                t.column("symbol", .text).notNull().defaults(to: "flag")
            }
            try db.create(table: "businessMonth") { t in
                t.primaryKey("month", .text)
                t.column("revenueCents", .integer).notNull().defaults(to: 0)
                t.column("vatCollectedCents", .integer).notNull().defaults(to: 0)
                t.column("costsCents", .integer).notNull().defaults(to: 0)
                t.column("vatPaidCents", .integer).notNull().defaults(to: 0)
                t.column("ownerDrawCents", .integer).notNull().defaults(to: 0)
            }
            try db.create(table: "setting") { t in
                t.primaryKey("key", .text)
                t.column("value", .double).notNull()
            }
            try db.execute(sql: """
                INSERT INTO goal (name, targetCents, isBuffer, priority, symbol)
                VALUES ('Emergency buffer', 0, 1, 0, 'lifepreserver')
                """)
        }
        m.registerMigration("v3-portfolio-tips") { db in
            try db.create(table: "holding") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("name", .text).notNull()
                t.column("symbol", .text).notNull().defaults(to: "")
                t.column("assetClass", .text).notNull()
                t.column("quantity", .double).notNull()
                t.column("costBasisCents", .integer).notNull().defaults(to: 0)
                t.column("priceCents", .integer).notNull().defaults(to: 0)
                t.column("platform", .text).notNull().defaults(to: "")
                t.column("priceDate", .text).notNull()
                t.column("scope", .text).notNull().defaults(to: "personal")
            }
            try db.create(table: "dismissedTip") { t in
                t.primaryKey("id", .text)
                t.column("dismissedAt", .text).notNull()
            }
        }
        m.registerMigration("v4-no-default-buffer") { db in
            // The emergency buffer is no longer a built-in goal; you can still mark any goal as your buffer.
            try db.execute(sql: "DELETE FROM goal WHERE isBuffer = 1")
        }
        m.registerMigration("v5-portfolio-goals") { db in
            try db.alter(table: "goal") { t in
                t.add(column: "tracks", .text)
                t.add(column: "targetUnits", .double)
            }
        }
        m.registerMigration("v6-knowledge-reminders") { db in
            try db.create(table: "knowledgeArticle") { t in
                t.primaryKey("id", .text)
                t.column("json", .text).notNull()
                t.column("checked", .text).notNull()
            }
            try db.create(table: "keyDate") { t in
                t.primaryKey("id", .text)
                t.column("json", .text).notNull()
            }
            try db.create(table: "knowledgeFact") { t in
                t.primaryKey("key", .text)
                t.column("value", .double).notNull()
                t.column("checked", .text).notNull()
                t.column("sourceUrl", .text)
            }
            try db.create(table: "researchRun") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("startedAt", .text).notNull()
                t.column("finishedAt", .text)
                t.column("status", .text).notNull()
                t.column("summary", .text).notNull().defaults(to: "")
                t.column("changes", .integer).notNull().defaults(to: 0)
            }
            try db.create(table: "filedReturn") { t in
                t.primaryKey("id", .text)
                t.column("filedAt", .text).notNull()
            }
        }
        m.registerMigration("v7-simulator") { db in
            try db.create(table: "scenarioChange") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("name", .text).notNull()
                t.column("kind", .text).notNull()
                t.column("isOn", .boolean).notNull().defaults(to: true)
                t.column("startMonth", .text).notNull()
                t.column("priceCents", .integer).notNull().defaults(to: 0)
                t.column("ownMoneyCents", .integer).notNull().defaults(to: 0)
                t.column("oneOffCents", .integer).notNull().defaults(to: 0)
                t.column("ratePercent", .double).notNull().defaults(to: 0)
                t.column("loanMonths", .integer).notNull().defaults(to: 0)
                t.column("monthlyCostCents", .integer).notNull().defaults(to: 0)
                t.column("monthlyIncomeCents", .integer).notNull().defaults(to: 0)
                t.column("replacesId", .integer)
            }
        }
        m.registerMigration("v8-investing-pot") { db in
            // The cushion pot became the investments pot; its categories move to the pots they were spent from.
            try db.execute(sql: "UPDATE OR REPLACE splitTarget SET bucket = 'investing', isMaximum = 0, linkedAccountId = NULL WHERE bucket = 'cushion'")
            try db.execute(sql: "UPDATE category SET bucket = 'fixed' WHERE bucket = 'cushion' AND name = 'Bank fees'")
            try db.execute(sql: "UPDATE category SET bucket = 'leisure' WHERE bucket = 'cushion'")
            if try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM category WHERE bucket = 'investing'") == 0 {
                try db.execute(sql: "INSERT OR IGNORE INTO category (name, bucket) VALUES ('Investing', 'investing')")
                if let id = try Int64.fetchOne(db, sql: "SELECT id FROM category WHERE name = 'Investing' AND bucket = 'investing'") {
                    for p in Seed.investingPatterns {
                        try db.execute(sql: "INSERT INTO rule (pattern, categoryId, priority) VALUES (?, ?, 0)", arguments: [p, id])
                    }
                }
            }
        }
        m.registerMigration("v9-split-amounts") { db in
            // Savings and investments are set as an amount per month; empty = the old share of income.
            try db.alter(table: "splitTarget") { t in t.add(column: "amountCents", .integer) }
        }
        m.registerMigration("v10-history-passive") { db in
            try db.alter(table: "holding") { t in t.add(column: "yieldPercent", .double).notNull().defaults(to: 0) }
            try db.create(table: "holdingValue") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("holdingId", .integer).notNull().references("holding", onDelete: .cascade)
                t.column("date", .text).notNull()
                t.column("valueCents", .integer).notNull()
                t.column("costBasisCents", .integer).notNull().defaults(to: 0)
                t.uniqueKey(["holdingId", "date"], onConflict: .replace)
            }
            // Start every holding's history at the day its price was last set.
            try db.execute(sql: """
                INSERT INTO holdingValue (holdingId, date, valueCents, costBasisCents)
                SELECT id, priceDate, CAST(ROUND(quantity * priceCents) AS INTEGER), costBasisCents FROM holding
                """)
        }
        return m
    }
}

// MARK: - Default categories, rules and split

enum Seed {
    static let categories: [(String, Bucket, [String])] = [
        // Income
        ("Salary", .income, ["salaris", "salary", "loon "]),
        ("Other income", .income, []),
        ("Refunds", .income, ["terugbetaling", "refund", "restitutie"]),
        ("Interest", .income, ["rente", "interest"]),
        // Fixed costs (vaste lasten)
        ("Housing", .fixed, ["huur", "hypotheek"]),
        ("Energy & water", .fixed, ["vattenfall", "eneco", "essent", "greenchoice", "budget energie", "vandebron",
                                     "oxxio", "engie", "waternet", "vitens", "evides", "brabant water", "pwn ", "dunea"]),
        ("Insurance", .fixed, ["zilveren kruis", "cz groep", "vgz", "menzis", "ohra", "centraal beheer", "univé",
                                "unive ", "interpolis", "fbto", "nationale-nederlanden", "a.s.r", "anwb verzeker", "allianz"]),
        ("Phone & internet", .fixed, ["ziggo", "kpn", "odido", "t-mobile", "vodafone", "simyo", "youfone", "lebara", "delta fiber"]),
        ("Municipal taxes", .fixed, ["gemeente", "waterschap", "bghu", "gbt ", "belastingsamenwerking", "svhw"]),
        ("Taxes", .fixed, ["belastingdienst"]),
        ("Groceries", .fixed, ["albert heijn", "ah to go", "jumbo", "lidl", "aldi", "plus ", "dirk ", "picnic",
                                "vomar", "hoogvliet", "spar ", "coop ", "ekoplaza", "crisp"]),
        ("Transport", .fixed, ["ns groep", "ns reizigers", "ov-chipkaart", "translink", "gvb", "ret ", "htm ",
                                "shell", "esso", "tango", "tinq", "bp ", "uber bv", "bolt", "swapfiets", "anwb"]),
        ("Health", .fixed, ["apotheek", "tandarts", "huisarts", "fysio"]),
        // Leisure
        ("Eating out & drinks", .leisure, ["restaurant", "cafe", "café", "bar ", "starbucks", "mcdonald", "burger king", "kfc"]),
        ("Takeaway", .leisure, ["thuisbezorgd", "uber eats", "deliveroo", "takeaway.com", "just eat"]),
        ("Entertainment & hobbies", .leisure, ["pathe", "pathé", "vue ", "ticketmaster", "eventim", "steam", "playstation", "nintendo"]),
        ("Shopping & clothing", .leisure, ["bol.com", "coolblue", "zalando", "amazon", "h&m", "zara", "primark",
                                            "action ", "hema", "mediamarkt", "ikea", "decathlon"]),
        ("Travel", .leisure, ["airbnb", "booking.com", "klm", "transavia", "ryanair", "easyjet", "vueling", "flixbus"]),
        ("Subscriptions", .leisure, ["netflix", "spotify", "disney", "videoland", "hbo", "apple.com/bill", "youtube",
                                      "openai", "chatgpt", "adobe", "icloud", "patreon"]),
        ("Sports & gym", .leisure, ["basic-fit", "basic fit", "sportcity", "trainmore", "fitness"]),
        ("Gifts & other", .leisure, []),
        ("Bank fees", .fixed, ["kosten oranjepakket", "kosten betaalrekening", "bank fee", "monthly plan fee"]),
        ("Cash withdrawal", .leisure, ["geldautomaat", "atm", "cash withdrawal"]),
        // Savings
        ("Savings & investing (external)", .savings, []),
        ("Pension", .savings, ["pensioen", "lijfrente"]),
        // Investments
        ("Investing", .investing, Seed.investingPatterns),
        // Business
        ("Business revenue", .income, []),
        ("Business expenses", .business, []),
        // Transfers
        ("Own transfer", .transfer, ["topup", "top-up by", "revolut bank", "revolut ltd"]),
        ("Owner withdrawal / deposit", .ownerDraw, []),
    ]

    static let investingPatterns = ["degiro", "trade republic", "meesman", "brand new day", "bitvavo"]

    static let split: [SplitTarget] = [
        SplitTarget(bucket: .fixed, targetPercent: 50, isMaximum: true),
        SplitTarget(bucket: .leisure, targetPercent: 25, isMaximum: true),
        SplitTarget(bucket: .savings, targetPercent: 20, isMaximum: false),
        SplitTarget(bucket: .investing, targetPercent: 5, isMaximum: false),
    ]

    static func insertDefaults(_ db: Database) throws {
        for (name, bucket, patterns) in categories {
            var c = SpendCategory(name: name, bucket: bucket)
            try c.insert(db)
            for p in patterns {
                var r = Rule(pattern: p, categoryId: c.id!, priority: 0)
                try r.insert(db)
            }
        }
        // Raw SQL: this runs in the v1 schema, before later columns exist.
        for s in split {
            try db.execute(sql: "INSERT INTO splitTarget (bucket, targetPercent, isMaximum) VALUES (?, ?, ?)",
                           arguments: [s.bucket.rawValue, s.targetPercent, s.isMaximum])
        }
    }
}
