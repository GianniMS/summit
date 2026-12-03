import Foundation
import GRDB
import Testing
@testable import SummitCore

func fixture(_ name: String) throws -> String {
    let url = Bundle.module.url(forResource: name, withExtension: "csv", subdirectory: "Fixtures")!
    return try String(contentsOf: url, encoding: .utf8)
}

@Suite struct ParsingTests {
    @Test(arguments: [
        ("1.234,56", 123456), ("1,234.56", 123456), ("-12,34", -1234), ("12.34", 1234),
        ("+5", 500), ("€ 3,00", 300), ("0,5", 50), ("1.000", 100000), ("-3.000,00", -300000), ("abc", nil),
    ] as [(String, Int?)])
    func amounts(raw: String, expected: Int?) {
        #expect(Amount.cents(raw) == expected)
    }

    @Test func dates() {
        #expect(Dates.isoDay("20261112") == "2026-11-12")
        #expect(Dates.isoDay("03-11-2026") == "2026-11-03")
        #expect(Dates.isoDay("2026-11-06 08:00:00") == "2026-11-06")
        #expect(Dates.isoDay("nope") == nil)
    }

    @Test func csvQuotesAndDelimiters() {
        let rows = CSV.parse("\u{FEFF}\"a\";\"b;c\";\"say \"\"hi\"\"\"\r\n1;2;3\r\n")
        #expect(rows == [["a", "b;c", "say \"hi\""], ["1", "2", "3"]])
    }
}

@Suite struct ImporterTests {
    @Test func ing() throws {
        let accs = try BankFileParser.parse(text: fixture("ing"))
        #expect(accs.count == 1)
        #expect(accs[0].institution == .ing)
        #expect(accs[0].identifier == "NL11INGB0001234567")
        #expect(accs[0].transactions.map(\.amountCents) == [-4567, 300000, -105000, -1399])
    }

    @Test func revolutSkipsPendingAndSubtractsFees() throws {
        let accs = try BankFileParser.parse(text: fixture("revolut"))
        #expect(accs[0].identifier == "revolut:current")
        #expect(accs[0].transactions.map(\.amountCents) == [20000, -2850, -6450])
    }

    @Test func knabWithPreamble() throws {
        let accs = try BankFileParser.parse(text: fixture("knab"))
        #expect(accs[0].institution == .knab)
        #expect(accs[0].transactions.map(\.amountCents) == [50000, 125])
    }

    @Test func bunq() throws {
        let accs = try BankFileParser.parse(text: fixture("bunq"))
        #expect(accs[0].institution == .bunq)
        #expect(accs[0].transactions.map(\.amountCents) == [484000, -300000, -2900])
    }

    @Test func unknownFormat() {
        #expect(throws: ImportError.unrecognizedFormat) { try BankFileParser.parse(text: "foo,bar\n1,2\n") }
    }
}

@Suite struct ImportServiceTests {
    func loaded() throws -> AppDatabase {
        let db = try AppDatabase.inMemory()
        let svc = ImportService(db)
        for f in ["ing", "revolut", "knab", "bunq"] { _ = try svc.importText(fixture(f), fileName: "\(f).csv") }
        return db
    }

    @Test func reimportIsIdempotent() throws {
        let db = try AppDatabase.inMemory()
        let svc = ImportService(db)
        let first = try svc.importText(fixture("ing"), fileName: "ing.csv")
        let second = try svc.importText(fixture("ing"), fileName: "ing.csv")
        #expect(first.inserted == 4 && first.duplicates == 0)
        #expect(second.inserted == 0 && second.duplicates == 4)
    }

    @Test func accountsScopesAndBalances() throws {
        let db = try loaded()
        let accounts = try db.accounts()
        #expect(accounts.count == 4)
        #expect(accounts.first { $0.institution == .bunq }?.scope == .business)
        let a = Analytics(db)
        let ing = try a.balances(scope: .personal).first { $0.account.institution == .ing }
        #expect(ing?.balanceCents == 215433)   // newest row in a newest-first file
        let rev = try a.balances(scope: .personal).first { $0.account.institution == .revolut }
        #expect(rev?.balanceCents == 10700)    // last row in an oldest-first file
    }

    @Test func rulesAndTransfers() throws {
        let db = try loaded()
        let cats = Dictionary(uniqueKeysWithValues: try db.categories().map { ($0.id!, $0) })
        let txs = try db.transactions(scope: nil, search: "")
        func cat(_ name: String) -> SpendCategory? {
            txs.first { $0.counterpartyName.contains(name) }.flatMap { $0.categoryId }.flatMap { cats[$0] }
        }
        #expect(cat("Albert Heijn")?.name == "Groceries")
        #expect(cat("Netflix")?.name == "Subscriptions")
        #expect(cat("Thuisbezorgd")?.name == "Takeaway")
        #expect(cat("Mijn Bedrijf")?.bucket == .ownerDraw)          // bunq business → ING personal
        #expect(cat("J. Jansen")?.bucket != nil)                       // both the Knab deposit and the bunq draw
        let knabDeposit = txs.first { $0.counterpartyIBAN == "NL11INGB0001234567" && $0.amountCents == 50000 }
        #expect(knabDeposit.flatMap { $0.categoryId }.flatMap { cats[$0] }?.bucket == .transfer)  // ING → Knab, both personal
    }

    @Test func manualCategoryCreatesRule() throws {
        let db = try loaded()
        let cats = try db.categories()
        let biz = cats.first { $0.name == "Business expenses" }!
        let tx = try db.transactions(scope: .business, search: "Moneybird").first!
        try Categorizer.setCategory(db, transactionId: tx.id!, categoryId: biz.id, createRule: true)
        let rules = try db.writer.read { try Rule.filter(Column("pattern") == "moneybird").fetchAll($0) }
        #expect(rules.count == 1 && rules[0].priority == 100)
    }

    @Test func personalSplitCountsOwnerDrawAsIncome() throws {
        let db = try loaded()
        let a = Analytics(db)
        let (income, shares) = try a.split(scope: .personal, month: "2026-11")
        // Owner draw 3000 + Knab interest 1.25. The ING → Knab deposit and the Revolut top-up are own transfers.
        #expect(income == 300000 + 125)
        let fixed = shares.first { $0.bucket == .fixed }!
        #expect(fixed.cents == 4567 + 105000)  // groceries + rent ("Huur")
        #expect(shares.contains { $0.bucket == .savings })
    }

    @Test func businessScopeExcludesOwnerDraw() throws {
        let db = try loaded()
        let months = try Analytics(db).monthlyTotals(scope: .business)
        #expect(months.count == 1)
        #expect(months[0].incomeCents == 484000)
        #expect(months[0].spendingCents == 2900)
    }
}
