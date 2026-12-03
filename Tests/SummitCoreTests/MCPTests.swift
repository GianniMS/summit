import Foundation
import Testing
@testable import SummitCore

@Suite struct MCPTests {
    func call(_ s: MCPServer, _ id: Int, _ method: String, _ params: [String: Any] = [:]) throws -> [String: Any] {
        let line = MCPServer.encode(["jsonrpc": "2.0", "id": id, "method": method, "params": params])
        let reply = try #require(s.handle(line: line))
        return try #require(try JSONSerialization.jsonObject(with: Data(reply.utf8)) as? [String: Any])
    }

    func text(_ r: [String: Any]) -> String {
        (((r["result"] as? [String: Any])?["content"] as? [[String: Any]])?.first?["text"] as? String) ?? ""
    }

    @Test func handshakeAndToolList() throws {
        let s = MCPServer(db: try AppDatabase.inMemory())
        let init_ = try call(s, 1, "initialize", ["protocolVersion": "2025-06-18"])
        #expect((init_["result"] as? [String: Any])?["protocolVersion"] as? String == "2025-06-18")
        #expect(s.handle(line: #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#) == nil)
        let tools = try call(s, 2, "tools/list")
        let names = ((tools["result"] as? [String: Any])?["tools"] as? [[String: Any]])?.compactMap { $0["name"] as? String }
        #expect(names == ["get_context", "get_article", "upsert_article", "set_fact", "upsert_key_date", "finish_research"])
        #expect((try call(s, 3, "nope"))["error"] != nil)
    }

    @Test func researchWritesFactsArticlesAndDates() throws {
        let db = try AppDatabase.inMemory()
        _ = try db.addAccount(name: "bunq", institution: .bunq, scope: .business)
        let s = MCPServer(db: db)
        let ctx = text(try call(s, 1, "tools/call", ["name": "get_context", "arguments": [String: Any]()]))
        #expect(ctx.contains("\"banks_used\""))
        #expect(ctx.contains("bunq"))
        // Only these fields leave the app: no balances, transactions or amounts.
        let keys = Set((try JSONSerialization.jsonObject(with: Data(ctx.utf8)) as? [String: Any])?.keys.map { $0 } ?? [])
        #expect(keys == ["today", "country", "banks_used", "business_form", "has_portfolio", "topics", "facts", "articles", "key_dates"])

        let r1 = text(try call(s, 2, "tools/call", ["name": "set_fact", "arguments": ["key": "bunq.personal.bonusRate", "value": 3.21, "source_url": "https://bunq.com"]]))
        #expect(r1.contains("3.11 → 3.21"))
        #expect(try KnowledgeStore(db).facts()["bunq.personal.bonusRate"] == 3.21)

        let bad = try call(s, 3, "tools/call", ["name": "set_fact", "arguments": ["key": "made.up", "value": 1, "source_url": "x"]])
        #expect((bad["result"] as? [String: Any])?["isError"] as? Bool == true)

        _ = try call(s, 4, "tools/call", ["name": "upsert_article", "arguments": [
            "id": "bank-bunq", "topic": "banks", "title": "bunq (updated)", "summary": "New rate.",
            "sources": [["title": "bunq", "url": "https://www.bunq.com/en-nl/savings"]]]])
        let arts = try KnowledgeStore(db).articles()
        #expect(arts.first { $0.id == "bank-bunq" }?.title == "bunq (updated)")
        #expect(arts.count == Knowledge.articles.count)   // replaced, not added

        let noSource = try call(s, 5, "tools/call", ["name": "upsert_article", "arguments": ["id": "x", "topic": "banks", "title": "x", "summary": "x"]])
        #expect((noSource["result"] as? [String: Any])?["isError"] as? Bool == true)

        _ = try call(s, 6, "tools/call", ["name": "upsert_key_date", "arguments": [
            "id": "crypto-dac8", "month": 1, "day": 1, "title": "DAC8", "detail": "Crypto data shared", "topic": "box3"]])
        #expect(try KnowledgeStore(db).keyDates().contains { $0.id == "crypto-dac8" })

        _ = try KnowledgeStore(db).startRun()
        _ = try call(s, 7, "tools/call", ["name": "finish_research", "arguments": ["summary": "Updated bunq."]])
        #expect(try KnowledgeStore(db).lastRun()?.summary == "Updated bunq.")
        #expect(try KnowledgeStore(db).lastRun()?.changes == 3)

        try KnowledgeStore(db).resetToBuiltIn()
        #expect(try KnowledgeStore(db).facts()["bunq.personal.bonusRate"] == 3.11)
    }
}

@Suite struct TaxDeadlineTests {
    @Test func quarterlyVatAndYearlyIncomeTax() {
        let all = TaxDeadlines.all(today: "2026-11-18", filed: ["vat-2026-Q3"])
        #expect(all.first { $0.id == "vat-2026-Q4" }?.due == "2027-01-31")
        #expect(all.first { $0.id == "ib-2026" }?.due == "2027-05-01")
        #expect(all.first { $0.id == "vat-2026-Q3" } == nil)          // filed and past
        #expect(TaxDeadlines.next(today: "2026-11-18", filed: ["vat-2026-Q3"])?.id == "vat-2026-Q4")
        // An unfiled past quarter stays visible as overdue.
        let overdue = TaxDeadlines.all(today: "2026-11-18", filed: [])
        #expect(overdue.first?.id == "vat-2026-Q3")
    }
}
