import Foundation
import GRDB

/// A value on a day ("yyyy-MM-dd").
public struct HistoryPoint: Sendable, Equatable, Hashable {
    public var date: String
    public var cents: Int
    public init(date: String, cents: Int) { self.date = date; self.cents = cents }
}

/// The value of one account or holding (or all of them together) over time.
public struct HistorySeries: Identifiable, Sendable, Equatable {
    public static let totalID = "total"
    public var id: String
    public var name: String
    /// Value on each day it was recorded, oldest first.
    public var points: [HistoryPoint]
    /// What you put in (holdings only), so price swings can be told apart from money you added.
    public var paid: [HistoryPoint]
    /// Estimated passive income per year at today's value: interest, dividends, staking.
    public var passiveYearlyCents: Int

    public init(id: String, name: String, points: [HistoryPoint], paid: [HistoryPoint] = [], passiveYearlyCents: Int = 0) {
        self.id = id; self.name = name; self.points = points; self.paid = paid; self.passiveYearlyCents = passiveYearlyCents
    }

    public var currentCents: Int { points.last?.cents ?? 0 }
    public var changeCents: Int { currentCents - (points.first?.cents ?? 0) }
    public var changePercent: Double? {
        guard let first = points.first?.cents, first > 0, points.count > 1 else { return nil }
        return Double(changeCents) / Double(first) * 100
    }
}

public enum History {
    /// Adds series together. Between two recorded days a series keeps its last known value; before its first day it counts as 0.
    public static func total(_ lists: [[HistoryPoint]]) -> [HistoryPoint] {
        let dates = Set(lists.flatMap { $0.map(\.date) }).sorted()
        return dates.map { d in
            HistoryPoint(date: d, cents: lists.map { list in list.last { $0.date <= d }?.cents ?? 0 }.reduce(0, +))
        }
    }

    public static func yearly(cents: Int, percent: Double?) -> Int {
        guard let percent, percent > 0, cents > 0 else { return 0 }
        return Int((Double(cents) * percent / 100).rounded())
    }

    /// The combined series first, then each one on its own.
    static func withTotal(_ series: [HistorySeries], name: String) -> [HistorySeries] {
        guard !series.isEmpty else { return [] }
        let total = HistorySeries(id: HistorySeries.totalID, name: name, points: total(series.map(\.points)),
                                  paid: series.contains { !$0.paid.isEmpty } ? total(series.map(\.paid)) : [],
                                  passiveYearlyCents: series.map(\.passiveYearlyCents).reduce(0, +))
        return [total] + series
    }
}

/// Estimated passive income per year: interest on accounts plus the yield you entered on holdings.
public struct PassiveIncome: Sendable, Equatable {
    public var interestCents: Int
    public var portfolioCents: Int
    public var totalCents: Int { interestCents + portfolioCents }
    public init(interestCents: Int, portfolioCents: Int) { self.interestCents = interestCents; self.portfolioCents = portfolioCents }

    public init(balances: [AccountBalance], holdings: [Holding]) {
        interestCents = balances.filter { !$0.account.isLiability }
            .map { History.yearly(cents: $0.balanceCents ?? 0, percent: $0.account.interestRate) }.reduce(0, +)
        portfolioCents = holdings.map(\.passiveYearlyCents).reduce(0, +)
    }
}

public extension AppDatabase {
    /// Balance of every account over time (debts count negative), with the total first.
    func accountHistory(scope: Scope?) throws -> [HistorySeries] {
        try writer.read { db in
            var req = Account.order(Column("institution"), Column("name"))
            if let scope { req = req.filter(Column("scope") == scope.rawValue) }
            let series = try req.fetchAll(db).compactMap { a -> HistorySeries? in
                let rows = try BalanceSnapshot.filter(Column("accountId") == a.id!).order(Column("date"), Column("id")).fetchAll(db)
                guard !rows.isEmpty else { return nil }
                var byDay: [String: Int] = [:]
                for r in rows { byDay[r.date] = a.isLiability ? -abs(r.amountCents) : r.amountCents }
                let points = byDay.keys.sorted().map { HistoryPoint(date: $0, cents: byDay[$0]!) }
                return HistorySeries(id: "account-\(a.id!)", name: a.name, points: points,
                                     passiveYearlyCents: a.isLiability ? 0 : History.yearly(cents: points.last?.cents ?? 0, percent: a.interestRate))
            }
            return History.withTotal(series, name: "All accounts")
        }
    }

    /// Value of every holding over time, with the whole portfolio first. A point is stored each time a holding is saved.
    func holdingHistory(scope: Scope?) throws -> [HistorySeries] {
        try writer.read { db in
            var req = Holding.order(Column("assetClass"), Column("name"))
            if let scope { req = req.filter(Column("scope") == scope.rawValue) }
            let series = try req.fetchAll(db).map { h -> HistorySeries in
                let rows = try Row.fetchAll(db, sql: "SELECT date, valueCents, costBasisCents FROM holdingValue WHERE holdingId = ? ORDER BY date",
                                            arguments: [h.id!])
                return HistorySeries(id: "holding-\(h.id!)", name: h.name,
                                     points: rows.map { HistoryPoint(date: $0["date"], cents: $0["valueCents"]) },
                                     paid: rows.map { HistoryPoint(date: $0["date"], cents: $0["costBasisCents"]) },
                                     passiveYearlyCents: h.passiveYearlyCents)
            }
            return History.withTotal(series, name: "Whole portfolio")
        }
    }

    /// Stores what a holding was worth on a day (one point per day; a later save on the same day replaces it).
    func recordHoldingValue(holdingId: Int64, date: String, valueCents: Int, costBasisCents: Int) throws {
        try writer.write { db in try Self.recordHoldingValue(db, holdingId: holdingId, date: date, valueCents: valueCents, costBasisCents: costBasisCents) }
    }

    internal static func recordHoldingValue(_ db: Database, holdingId: Int64, date: String, valueCents: Int, costBasisCents: Int) throws {
        try db.execute(sql: "INSERT OR REPLACE INTO holdingValue (holdingId, date, valueCents, costBasisCents) VALUES (?, ?, ?, ?)",
                       arguments: [holdingId, date, valueCents, costBasisCents])
    }

    func passiveIncome(scope: Scope?) throws -> PassiveIncome {
        PassiveIncome(balances: try Analytics(self).balances(scope: scope), holdings: try holdings(scope: scope))
    }
}
