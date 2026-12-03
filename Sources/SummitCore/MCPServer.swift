import Foundation

/// A minimal Model Context Protocol server (JSON-RPC 2.0 over stdio) that lets Claude read and refresh
/// Summit's knowledge base: Info articles, key dates and the facts the tips calculate with.
/// It never exposes balances or transactions — only which banks you use and your business form.
public final class MCPServer {
    let db: AppDatabase
    let store: KnowledgeStore
    var changes = 0

    public init(db: AppDatabase) {
        self.db = db
        self.store = KnowledgeStore(db)
    }

    /// Blocks, reading one JSON-RPC message per line from stdin and writing responses to stdout.
    public func runStdio() {
        while let line = readLine(strippingNewline: true) {
            guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            if let reply = handle(line: line) {
                FileHandle.standardOutput.write(Data((reply + "\n").utf8))
            }
        }
    }

    /// Handles one message; returns the response line, or nil for notifications.
    public func handle(line: String) -> String? {
        guard let data = line.data(using: .utf8),
              let msg = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return Self.encode(["jsonrpc": "2.0", "id": NSNull(), "error": ["code": -32700, "message": "Parse error"]])
        }
        let id = msg["id"]
        let method = msg["method"] as? String ?? ""
        let params = msg["params"] as? [String: Any] ?? [:]
        guard let id else { return nil }   // notification (e.g. notifications/initialized)

        func result(_ r: Any) -> String { Self.encode(["jsonrpc": "2.0", "id": id, "result": r]) }
        func error(_ code: Int, _ message: String) -> String {
            Self.encode(["jsonrpc": "2.0", "id": id, "error": ["code": code, "message": message]])
        }

        switch method {
        case "initialize":
            let version = params["protocolVersion"] as? String ?? "2025-06-18"
            return result([
                "protocolVersion": version,
                "capabilities": ["tools": [String: Any]()],
                "serverInfo": ["name": "summit", "version": "0.3.0"],
                "instructions": "Summit is a personal finance app for someone in the Netherlands. Use get_context first. Only write facts you verified on an official source (government, regulator or the bank itself), and always include source URLs.",
            ])
        case "ping":
            return result([String: Any]())
        case "tools/list":
            return result(["tools": Self.tools])
        case "tools/call":
            let name = params["name"] as? String ?? ""
            let args = params["arguments"] as? [String: Any] ?? [:]
            do {
                let text = try call(name, args)
                return result(["content": [["type": "text", "text": text]]])
            } catch {
                return result(["content": [["type": "text", "text": "Error: \(error.localizedDescription)"]], "isError": true])
            }
        default:
            return error(-32601, "Method not found: \(method)")
        }
    }

    struct ToolError: LocalizedError {
        var message: String
        var errorDescription: String? { message }
    }

    func call(_ name: String, _ a: [String: Any]) throws -> String {
        switch name {
        case "get_context":
            return try Self.json(context())
        case "get_article":
            guard let id = a["id"] as? String, let art = try store.articles().first(where: { $0.id == id }) else {
                throw ToolError(message: "No article with that id. Call get_context for the list.")
            }
            return String(decoding: try JSONEncoder().encode(art), as: UTF8.self)
        case "upsert_article":
            let article = try Self.article(from: a)
            try store.upsert(article)
            changes += 1
            return "Saved article \(article.id)."
        case "set_fact":
            guard let key = a["key"] as? String, let value = (a["value"] as? NSNumber)?.doubleValue else {
                throw ToolError(message: "key (string) and value (number) are required.")
            }
            let old = try store.facts()[key]
            try store.setFact(key, value: value, sourceUrl: a["source_url"] as? String)
            changes += 1
            return old == value ? "Confirmed \(key) = \(value) (unchanged, check date updated)." : "Updated \(key): \(old) → \(value)."
        case "upsert_key_date":
            let date = try Self.keyDate(from: a)
            try store.upsert(date)
            changes += 1
            return "Saved key date \(date.id)."
        case "finish_research":
            let summary = a["summary"] as? String ?? ""
            try store.logSummary(summary, changes: changes)
            return "Thanks — summary saved (\(changes) changes this session)."
        default:
            throw ToolError(message: "Unknown tool \(name).")
        }
    }

    func context() throws -> [String: Any] {
        let settings = try Planner(db).settings()
        let banks = Set(try db.accounts().map(\.institution)).filter { $0 != .manual }.map(\.label).sorted()
        let facts = try store.facts()
        let articles = try store.articles()
        return [
            "today": Dates.today(),
            "country": "Netherlands",
            "banks_used": banks,
            "business_form": settings.businessForm.label,
            "has_portfolio": !(try db.holdings().isEmpty),
            "topics": InfoTopic.allCases.map { ["id": $0.rawValue, "label": $0.label] },
            "facts": facts.all.map { f -> [String: Any] in
                ["key": f.key, "label": f.label, "unit": f.unit, "value": f.value, "checked": f.checked, "source_url": f.sourceUrl ?? ""]
            },
            "articles": articles.map { a -> [String: Any] in
                ["id": a.id, "topic": a.topic.rawValue, "title": a.title, "checked": a.checked, "confidence": a.confidence.rawValue,
                 "audience": a.audience.rawValue]
            },
            "key_dates": try store.keyDates().map { d -> [String: Any] in
                ["id": d.id, "month": d.month, "day": d.day, "year": d.year as Any, "title": d.title, "topic": d.topic.rawValue]
            },
        ]
    }

    // MARK: Parsing tool input

    static func article(from a: [String: Any]) throws -> InfoArticle {
        guard let id = a["id"] as? String, !id.isEmpty,
              let topicRaw = a["topic"] as? String, let topic = InfoTopic(rawValue: topicRaw),
              let title = a["title"] as? String, let summary = a["summary"] as? String else {
            throw ToolError(message: "id, topic (one of \(InfoTopic.allCases.map(\.rawValue).joined(separator: ", "))), title and summary are required.")
        }
        let sources = (a["sources"] as? [[String: Any]] ?? []).compactMap { s -> InfoSource? in
            guard let url = s["url"] as? String, url.hasPrefix("http") else { return nil }
            return InfoSource(s["title"] as? String ?? url, url)
        }
        guard !sources.isEmpty else { throw ToolError(message: "At least one source with an http(s) url is required.") }
        let figures = (a["figures"] as? [[String: Any]] ?? []).compactMap { f -> InfoFigure? in
            guard let l = f["label"] as? String, let v = f["value"] as? String else { return nil }
            return InfoFigure(l, v)
        }
        return InfoArticle(id: id, topic: topic, title: title, summary: summary, figures: figures,
                           points: a["points"] as? [String] ?? [],
                           audience: Audience(rawValue: a["audience"] as? String ?? "") ?? .everyone,
                           sources: sources, checked: Dates.today(),
                           confidence: Confidence(rawValue: a["confidence"] as? String ?? "") ?? .mixed)
    }

    static func keyDate(from a: [String: Any]) throws -> KeyDate {
        guard let id = a["id"] as? String, let month = (a["month"] as? NSNumber)?.intValue, let day = (a["day"] as? NSNumber)?.intValue,
              (1...12).contains(month), (1...31).contains(day),
              let title = a["title"] as? String, let detail = a["detail"] as? String,
              let topic = InfoTopic(rawValue: a["topic"] as? String ?? "") else {
            throw ToolError(message: "id, month (1-12), day (1-31), title, detail and topic are required.")
        }
        return KeyDate(id: id, month: month, day: day, year: (a["year"] as? NSNumber)?.intValue, title: title, detail: detail,
                       topic: topic, audience: Audience(rawValue: a["audience"] as? String ?? "") ?? .everyone)
    }

    // MARK: Tool definitions

    static let tools: [[String: Any]] = {
        let topicEnum = InfoTopic.allCases.map(\.rawValue)
        let str: [String: Any] = ["type": "string"]
        return [
            ["name": "get_context",
             "description": "Start here. Returns today's date, the banks the user has accounts at, their business form, the current facts (numbers Summit calculates with, with check dates and sources), and the list of Info articles and key dates.",
             "inputSchema": ["type": "object", "properties": [String: Any]()]],
            ["name": "get_article",
             "description": "Returns one Info article in full (summary, figures, points, sources).",
             "inputSchema": ["type": "object", "properties": ["id": str], "required": ["id"]]],
            ["name": "upsert_article",
             "description": "Create or replace an Info article. Reuse an existing id to update it. Write in English for a Dutch reader; use Dutch number formatting (€1.250,00, 3,11%). Every article needs at least one source URL; prefer official sources (belastingdienst.nl, rijksoverheid.nl, dnb.nl, afm.nl, acm.nl, kvk.nl, the bank's own site).",
             "inputSchema": ["type": "object", "required": ["id", "topic", "title", "summary", "sources"],
                             "properties": [
                                "id": ["type": "string", "description": "kebab-case, stable"],
                                "topic": ["type": "string", "enum": topicEnum],
                                "title": str, "summary": ["type": "string", "description": "1-2 plain sentences"],
                                "figures": ["type": "array", "items": ["type": "object", "properties": ["label": str, "value": str], "required": ["label", "value"]]],
                                "points": ["type": "array", "items": str],
                                "audience": ["type": "string", "enum": ["everyone", "freelancer"]],
                                "confidence": ["type": "string", "enum": ["official", "mixed", "unverified"],
                                               "description": "official = every figure checked on an official page"],
                                "sources": ["type": "array", "items": ["type": "object", "properties": ["title": str, "url": str], "required": ["url"]]],
                             ]]],
            ["name": "set_fact",
             "description": "Update (or confirm) one of the numbers Summit calculates with. Percentages as numbers (3.11 means 3,11%), euro amounts in euros. Only use keys listed by get_context.",
             "inputSchema": ["type": "object", "required": ["key", "value", "source_url"],
                             "properties": ["key": str, "value": ["type": "number"], "source_url": str]]],
            ["name": "upsert_key_date",
             "description": "Create or replace a key date (yearly unless year is given) shown in the Info tab.",
             "inputSchema": ["type": "object", "required": ["id", "month", "day", "title", "detail", "topic"],
                             "properties": ["id": str, "month": ["type": "integer"], "day": ["type": "integer"], "year": ["type": "integer"],
                                            "title": str, "detail": str, "topic": ["type": "string", "enum": topicEnum],
                                            "audience": ["type": "string", "enum": ["everyone", "freelancer"]]]]],
            ["name": "finish_research",
             "description": "Call once at the end with a short summary (what changed, what you could not verify). Shown to the user in Settings.",
             "inputSchema": ["type": "object", "required": ["summary"], "properties": ["summary": str]]],
        ]
    }()

    // MARK: JSON helpers

    static func encode(_ obj: [String: Any]) -> String {
        guard let d = try? JSONSerialization.data(withJSONObject: obj, options: [.withoutEscapingSlashes]) else { return "{}" }
        return String(decoding: d, as: UTF8.self)
    }

    static func json(_ obj: Any) throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]), as: UTF8.self)
    }
}
