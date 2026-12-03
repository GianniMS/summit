import Foundation

public struct ParsedTransaction: Equatable, Sendable {
    public var date: String
    public var amountCents: Int
    public var counterpartyName: String
    public var counterpartyIBAN: String?
    public var details: String
    public var balanceAfterCents: Int?
}

public struct ParsedAccount: Equatable, Sendable {
    public var institution: Institution
    public var identifier: String
    public var displayName: String
    public var transactions: [ParsedTransaction]
}

public enum ImportError: LocalizedError, Equatable {
    case unrecognizedFormat
    case noRows
    case multipleAccounts

    public var errorDescription: String? {
        switch self {
        case .unrecognizedFormat:
            "This file doesn't look like an ING, Revolut, Knab or bunq CSV export."
        case .noRows:
            "The file contains no transactions."
        case .multipleAccounts:
            "This file holds several accounts. Import it without choosing an account."
        }
    }
}

protocol BankImporter {
    static var institution: Institution { get }
    static func matches(_ header: HeaderMap) -> Bool
    static func parse(rows: ArraySlice<[String]>, header: HeaderMap) -> [ParsedAccount]
}

public enum BankFileParser {
    static let importers: [any BankImporter.Type] = [INGImporter.self, RevolutImporter.self, KnabImporter.self, BunqImporter.self]

    /// Detects the bank by scanning for a recognisable header row (Knab has a preamble line).
    public static func parse(text: String) throws -> [ParsedAccount] {
        let rows = CSV.parse(text)
        for (i, row) in rows.prefix(10).enumerated() {
            let header = HeaderMap(row)
            if let imp = importers.first(where: { $0.matches(header) }) {
                let accounts = imp.parse(rows: rows[(i + 1)...], header: header).filter { !$0.transactions.isEmpty }
                guard !accounts.isEmpty else { throw ImportError.noRows }
                return accounts
            }
        }
        throw ImportError.unrecognizedFormat
    }

    static func group(_ items: [(account: String, tx: ParsedTransaction)], institution: Institution,
                      name: (String) -> String) -> [ParsedAccount] {
        var order: [String] = []
        var byAccount: [String: [ParsedTransaction]] = [:]
        for (acc, tx) in items {
            if byAccount[acc] == nil { order.append(acc) }
            byAccount[acc, default: []].append(tx)
        }
        return order.map { ParsedAccount(institution: institution, identifier: $0, displayName: name($0), transactions: byAccount[$0]!) }
    }
}

func shortIBAN(_ iban: String) -> String {
    iban.count > 4 ? "…" + iban.suffix(4) : iban
}

// MARK: - ING
// "Datum";"Naam / Omschrijving";"Rekening";"Tegenrekening";"Code";"Af Bij";"Bedrag (EUR)";"Mutatiesoort";"Mededelingen";"Saldo na mutatie";"Tag"
// English: "Date";"Name / Description";"Account";"Counterparty";"Code";"Debit/credit";"Amount (EUR)";"Transaction type";"Notifications";"Resulting balance";"Tag"

enum INGImporter: BankImporter {
    static let institution = Institution.ing

    static func matches(_ h: HeaderMap) -> Bool {
        h.has("Af Bij", "Debit/credit") && h.has("Naam / Omschrijving", "Name / Description")
    }

    static func parse(rows: ArraySlice<[String]>, header h: HeaderMap) -> [ParsedAccount] {
        let cDate = h.col("Datum", "Date"), cName = h.col("Naam / Omschrijving", "Name / Description")
        let cAcc = h.col("Rekening", "Account"), cCp = h.col("Tegenrekening", "Counterparty")
        let cSign = h.col("Af Bij", "Debit/credit"), cAmt = h.col("Bedrag (EUR)", "Amount (EUR)")
        let cMsg = h.col("Mededelingen", "Notifications"), cBal = h.col("Saldo na mutatie", "Resulting balance")

        var items: [(String, ParsedTransaction)] = []
        for r in rows {
            guard let date = Dates.isoDay(r[safe: cDate]), let amount = Amount.cents(r[safe: cAmt]) else { continue }
            let sign = r[safe: cSign].lowercased()
            let signed = (sign == "af" || sign == "debit") ? -abs(amount) : abs(amount)
            let account = r[safe: cAcc].normalizedIBAN ?? "ing:unknown"
            items.append((account, ParsedTransaction(
                date: date, amountCents: signed, counterpartyName: r[safe: cName],
                counterpartyIBAN: r[safe: cCp].normalizedIBAN, details: r[safe: cMsg],
                balanceAfterCents: Amount.cents(r[safe: cBal]))))
        }
        return BankFileParser.group(items, institution: .ing) { "ING \(shortIBAN($0))" }
    }
}

// MARK: - Revolut
// Type,Product,Started Date,Completed Date,Description,Amount,Fee,Currency,State,Balance

enum RevolutImporter: BankImporter {
    static let institution = Institution.revolut

    static func matches(_ h: HeaderMap) -> Bool {
        h.has("Started Date") && h.has("Completed Date") && h.has("State")
    }

    static func parse(rows: ArraySlice<[String]>, header h: HeaderMap) -> [ParsedAccount] {
        let cType = h.col("Type"), cProduct = h.col("Product"), cStarted = h.col("Started Date")
        let cCompleted = h.col("Completed Date"), cDesc = h.col("Description"), cAmt = h.col("Amount")
        let cFee = h.col("Fee"), cState = h.col("State"), cBal = h.col("Balance")

        var items: [(String, ParsedTransaction)] = []
        for r in rows {
            guard r[safe: cState].uppercased() == "COMPLETED" else { continue }
            let rawDate = r[safe: cCompleted].isEmpty ? r[safe: cStarted] : r[safe: cCompleted]
            guard let date = Dates.isoDay(rawDate), let amount = Amount.cents(r[safe: cAmt]) else { continue }
            let fee = Amount.cents(r[safe: cFee]) ?? 0
            let product = r[safe: cProduct].isEmpty ? "Current" : r[safe: cProduct]
            let type = r[safe: cType]
            items.append(("revolut:\(product.lowercased())", ParsedTransaction(
                date: date, amountCents: amount - abs(fee), counterpartyName: r[safe: cDesc],
                counterpartyIBAN: nil, details: type,
                balanceAfterCents: Amount.cents(r[safe: cBal]))))
        }
        return BankFileParser.group(items, institution: .revolut) { id in
            "Revolut " + (id.split(separator: ":").last.map { $0.capitalized } ?? "Current")
        }
    }
}

// MARK: - Knab
// Optional preamble "KNAB EXPORT;;;…", then:
// Rekeningnummer;Transactiedatum;Valutacode;CreditDebet;Bedrag;Tegenrekeningnummer;Tegenrekeninghouder;Valutadatum;Betaalwijze;Omschrijving;…

enum KnabImporter: BankImporter {
    static let institution = Institution.knab

    static func matches(_ h: HeaderMap) -> Bool {
        h.has("CreditDebet") && h.has("Transactiedatum")
    }

    static func parse(rows: ArraySlice<[String]>, header h: HeaderMap) -> [ParsedAccount] {
        let cAcc = h.col("Rekeningnummer"), cDate = h.col("Transactiedatum"), cSign = h.col("CreditDebet")
        let cAmt = h.col("Bedrag"), cCpIban = h.col("Tegenrekeningnummer"), cCpName = h.col("Tegenrekeninghouder")
        let cDesc = h.col("Omschrijving"), cMethod = h.col("Betaalwijze")

        var items: [(String, ParsedTransaction)] = []
        for r in rows {
            guard let date = Dates.isoDay(r[safe: cDate]), let amount = Amount.cents(r[safe: cAmt]) else { continue }
            let sign = r[safe: cSign].uppercased()
            let signed = sign.hasPrefix("D") ? -abs(amount) : abs(amount)
            let name = r[safe: cCpName].isEmpty ? r[safe: cMethod] : r[safe: cCpName]
            items.append((r[safe: cAcc].normalizedIBAN ?? "knab:unknown", ParsedTransaction(
                date: date, amountCents: signed, counterpartyName: name,
                counterpartyIBAN: r[safe: cCpIban].normalizedIBAN, details: r[safe: cDesc], balanceAfterCents: nil)))
        }
        return BankFileParser.group(items, institution: .knab) { "Knab \(shortIBAN($0))" }
    }
}

// MARK: - bunq
// "Date";"Interest Date";"Amount";"Account";"Counterparty";"Name";"Description"

enum BunqImporter: BankImporter {
    static let institution = Institution.bunq

    static func matches(_ h: HeaderMap) -> Bool {
        h.has("Interest Date") && h.has("Counterparty") && h.has("Amount")
    }

    static func parse(rows: ArraySlice<[String]>, header h: HeaderMap) -> [ParsedAccount] {
        let cDate = h.col("Date"), cAmt = h.col("Amount"), cAcc = h.col("Account")
        let cCp = h.col("Counterparty"), cName = h.col("Name"), cDesc = h.col("Description")

        var items: [(String, ParsedTransaction)] = []
        for r in rows {
            guard let date = Dates.isoDay(r[safe: cDate]), let amount = Amount.cents(r[safe: cAmt]) else { continue }
            items.append((r[safe: cAcc].normalizedIBAN ?? "bunq:unknown", ParsedTransaction(
                date: date, amountCents: amount, counterpartyName: r[safe: cName],
                counterpartyIBAN: r[safe: cCp].normalizedIBAN, details: r[safe: cDesc], balanceAfterCents: nil)))
        }
        return BankFileParser.group(items, institution: .bunq) { "bunq \(shortIBAN($0))" }
    }
}
