import Foundation
import GRDB

public enum AssetClass: String, Codable, CaseIterable, Identifiable, Sendable, DatabaseValueConvertible {
    case crypto, stock, etf, digital, other
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .crypto: "Crypto"
        case .stock: "Stock"
        case .etf: "ETF / fund"
        case .digital: "Digital asset"
        case .other: "Other"
        }
    }
}

/// Something you own outside a bank account: crypto, shares, a domain, a website… Prices are entered by hand.
public struct Holding: Codable, Identifiable, Hashable, Sendable, FetchableRecord, MutablePersistableRecord {
    public static let databaseTableName = "holding"
    public var id: Int64?
    public var name: String
    /// Ticker such as BTC or VWRL; empty for digital assets.
    public var symbol: String
    public var assetClass: AssetClass
    public var quantity: Double
    /// What you paid in total, in cents.
    public var costBasisCents: Int
    /// Current price per unit, in cents.
    public var priceCents: Int
    /// Where it's held: Bitvavo, Ledger, DEGIRO…
    public var platform: String
    /// Day the price was last updated.
    public var priceDate: String
    public var scope: Scope
    /// Yearly income it pays out as % of its value: dividend, staking, rent, sales. 0 = none.
    public var yieldPercent: Double

    public init(id: Int64? = nil, name: String, symbol: String = "", assetClass: AssetClass, quantity: Double = 1,
                costBasisCents: Int = 0, priceCents: Int = 0, platform: String = "", priceDate: String = Dates.today(),
                scope: Scope = .personal, yieldPercent: Double = 0) {
        self.yieldPercent = yieldPercent
        self.id = id; self.name = name; self.symbol = symbol; self.assetClass = assetClass; self.quantity = quantity
        self.costBasisCents = costBasisCents; self.priceCents = priceCents; self.platform = platform
        self.priceDate = priceDate; self.scope = scope
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }

    public var valueCents: Int { Int((quantity * Double(priceCents)).rounded()) }
    public var gainCents: Int { valueCents - costBasisCents }
    public var passiveYearlyCents: Int { History.yearly(cents: valueCents, percent: yieldPercent) }
    public var gainPercent: Double? { costBasisCents > 0 ? Double(gainCents) / Double(costBasisCents) * 100 : nil }
}

public struct PortfolioSummary: Sendable, Equatable {
    public var holdings: [Holding]
    public init(_ holdings: [Holding]) { self.holdings = holdings }

    public var valueCents: Int { holdings.map(\.valueCents).reduce(0, +) }
    public var costCents: Int { holdings.map(\.costBasisCents).reduce(0, +) }
    public var gainCents: Int { valueCents - costCents }
    public var gainPercent: Double? { costCents > 0 ? Double(gainCents) / Double(costCents) * 100 : nil }

    public func value(of c: AssetClass) -> Int { holdings.filter { $0.assetClass == c }.map(\.valueCents).reduce(0, +) }
}

public extension AppDatabase {
    func holdings(scope: Scope? = nil) throws -> [Holding] {
        try writer.read { db in
            var r = Holding.order(Column("assetClass"), Column("name"))
            if let scope { r = r.filter(Column("scope") == scope.rawValue) }
            return try r.fetchAll(db)
        }
    }

    /// Saves the holding and stores today's value, so the portfolio graph grows a point with every update.
    func save(_ holding: Holding, on date: String = Dates.today()) throws {
        var h = holding
        try writer.write { db in
            try h.save(db)
            try Self.recordHoldingValue(db, holdingId: h.id!, date: date, valueCents: h.valueCents, costBasisCents: h.costBasisCents)
        }
    }

    func deleteHolding(id: Int64) throws {
        _ = try writer.write { db in try Holding.deleteOne(db, key: id) }
    }

    func dismissedTips() throws -> Set<String> {
        try writer.read { db in Set(try String.fetchAll(db, sql: "SELECT id FROM dismissedTip")) }
    }

    func dismissTip(_ id: String) throws {
        try writer.write { db in
            try db.execute(sql: "INSERT OR REPLACE INTO dismissedTip (id, dismissedAt) VALUES (?, ?)", arguments: [id, Dates.today()])
        }
    }

    func restoreDismissedTips() throws {
        try writer.write { db in try db.execute(sql: "DELETE FROM dismissedTip") }
    }
}
