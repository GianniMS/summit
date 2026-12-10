import Foundation
import GRDB

// MARK: - Enums

public enum Scope: String, Codable, CaseIterable, Identifiable, Sendable, DatabaseValueConvertible {
    case personal, business
    public var id: String { rawValue }
    public var label: String { rawValue.capitalized }
}

/// Scope filter used by views: one scope or everything.
public enum ScopeFilter: String, CaseIterable, Identifiable, Sendable {
    case personal, business, combined
    public var id: String { rawValue }
    public var label: String { rawValue.capitalized }
    public var scope: Scope? {
        switch self {
        case .personal: .personal
        case .business: .business
        case .combined: nil
        }
    }
}

public enum Institution: String, Codable, CaseIterable, Identifiable, Sendable, DatabaseValueConvertible {
    case ing, rabobank, abnamro, bunq, revolut, sns, asn, regiobank, triodos, traderepublic
    /// Only kept so old bank-file imports and existing accounts still load; not offered for new accounts.
    case knab
    case manual
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .ing: "ING"
        case .rabobank: "Rabobank"
        case .abnamro: "ABN AMRO"
        case .bunq: "bunq"
        case .revolut: "Revolut"
        case .sns: "SNS"
        case .asn: "ASN Bank"
        case .regiobank: "RegioBank"
        case .triodos: "Triodos"
        case .traderepublic: "Trade Republic"
        case .knab: "Knab"
        case .manual: "Other bank"
        }
    }
    public var defaultScope: Scope { self == .bunq ? .business : .personal }

    /// The 10 most used Dutch banks, offered when adding an account and in the research setup.
    public static let popular: [Institution] = [.ing, .rabobank, .abnamro, .bunq, .revolut, .sns, .asn, .regiobank, .triodos, .traderepublic]
    public static let selectable: [Institution] = popular + [.manual]

    /// Banks that share one banking licence share one deposit-guarantee limit.
    public var licence: String {
        switch self {
        case .sns, .asn, .regiobank: "devolksbank"
        default: rawValue
        }
    }
    public var licenceLabel: String {
        switch self {
        case .sns, .asn, .regiobank: "de Volksbank (SNS, ASN Bank, RegioBank)"
        default: label
        }
    }
}

/// Where a category's money belongs in the monthly split.
public enum Bucket: String, Codable, CaseIterable, Identifiable, Sendable, DatabaseValueConvertible {
    case income       // salary, refunds, interest
    case fixed        // vaste lasten incl. groceries & transport
    case leisure      // eating out, hobbies, travel, chosen subscriptions
    case savings      // money leaving to external savings/pension products
    case investing    // money put into stocks, ETFs, crypto
    case business     // business costs (only meaningful in business scope)
    case transfer     // between own accounts in the same scope — ignored
    case ownerDraw    // between business and personal — income for personal, neutral for business

    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .income: "Income"
        case .fixed: "Fixed costs"
        case .leisure: "Leisure"
        case .savings: "Savings"
        case .investing: "Investments"
        case .business: "Business costs"
        case .transfer: "Own transfer"
        case .ownerDraw: "Owner withdrawal / deposit"
        }
    }
}

public enum CategorySource: String, Codable, Sendable, DatabaseValueConvertible {
    case none, rule, manual, auto
}

// MARK: - Records

public struct Account: Codable, Identifiable, Hashable, Sendable, FetchableRecord, MutablePersistableRecord {
    public static let databaseTableName = "account"
    public var id: Int64?
    public var name: String
    public var institution: Institution
    /// IBAN when known, otherwise a synthetic key like "revolut:current".
    public var identifier: String
    public var scope: Scope
    public var isLiability: Bool
    public var interestRate: Double?

    public init(id: Int64? = nil, name: String, institution: Institution, identifier: String,
                scope: Scope, isLiability: Bool = false, interestRate: Double? = nil) {
        self.id = id; self.name = name; self.institution = institution; self.identifier = identifier
        self.scope = scope; self.isLiability = isLiability; self.interestRate = interestRate
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

public struct BalanceSnapshot: Codable, Hashable, Sendable, FetchableRecord, MutablePersistableRecord {
    public static let databaseTableName = "balance"
    public var id: Int64?
    public var accountId: Int64
    /// ISO day, "yyyy-MM-dd".
    public var date: String
    public var amountCents: Int
    public var isManual: Bool

    public init(id: Int64? = nil, accountId: Int64, date: String, amountCents: Int, isManual: Bool) {
        self.id = id; self.accountId = accountId; self.date = date; self.amountCents = amountCents; self.isManual = isManual
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

public struct SpendCategory: Codable, Identifiable, Hashable, Sendable, FetchableRecord, MutablePersistableRecord {
    public static let databaseTableName = "category"
    public var id: Int64?
    public var name: String
    public var bucket: Bucket

    public init(id: Int64? = nil, name: String, bucket: Bucket) {
        self.id = id; self.name = name; self.bucket = bucket
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

public struct Rule: Codable, Identifiable, Hashable, Sendable, FetchableRecord, MutablePersistableRecord {
    public static let databaseTableName = "rule"
    public var id: Int64?
    /// Lowercased substring matched against "counterparty + description".
    public var pattern: String
    public var categoryId: Int64
    /// Higher wins. User-created rules get 100, seeded rules 0.
    public var priority: Int

    public init(id: Int64? = nil, pattern: String, categoryId: Int64, priority: Int = 0) {
        self.id = id; self.pattern = pattern.lowercased(); self.categoryId = categoryId; self.priority = priority
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

public struct BankTransaction: Codable, Identifiable, Hashable, Sendable, FetchableRecord, MutablePersistableRecord {
    public static let databaseTableName = "txn"
    public var id: Int64?
    public var accountId: Int64
    public var date: String
    public var amountCents: Int
    public var counterpartyName: String
    public var counterpartyIBAN: String?
    public var details: String
    public var categoryId: Int64?
    public var categorySource: CategorySource
    public var importHash: String

    public init(id: Int64? = nil, accountId: Int64, date: String, amountCents: Int, counterpartyName: String,
                counterpartyIBAN: String?, details: String, categoryId: Int64? = nil,
                categorySource: CategorySource = .none, importHash: String) {
        self.id = id; self.accountId = accountId; self.date = date; self.amountCents = amountCents
        self.counterpartyName = counterpartyName; self.counterpartyIBAN = counterpartyIBAN; self.details = details
        self.categoryId = categoryId; self.categorySource = categorySource; self.importHash = importHash
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

public struct SplitTarget: Codable, Hashable, Sendable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "splitTarget"
    public var bucket: Bucket
    public var targetPercent: Double
    /// true = upper limit (fixed, leisure), false = minimum (savings, investing).
    public var isMaximum: Bool
    /// The account this pot's money goes to (e.g. Knab = savings, Revolut = leisure).
    public var linkedAccountId: Int64?
    /// A fixed amount per month (savings, investing). nil = use targetPercent of income.
    public var amountCents: Int?

    public init(bucket: Bucket, targetPercent: Double, isMaximum: Bool, linkedAccountId: Int64? = nil, amountCents: Int? = nil) {
        self.bucket = bucket; self.targetPercent = targetPercent; self.isMaximum = isMaximum
        self.linkedAccountId = linkedAccountId; self.amountCents = amountCents
    }
}
