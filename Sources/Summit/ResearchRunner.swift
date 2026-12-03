import Foundation
import SummitCore

/// Runs Claude Code headless with Summit's MCP server attached, so Claude can research Dutch rules on the web
/// and write verified updates straight into Summit's knowledge base.
@Observable @MainActor
final class ResearchRunner {
    enum State: Equatable { case idle, running, done, failed(String), cancelled }

    struct LogLine: Identifiable, Equatable {
        let id = UUID()
        var symbol: String
        var text: String
    }

    var state: State = .idle
    var log: [LogLine] = []
    var startedAt: Date?
    var finalText: String?
    private var process: Process?
    private var runId: Int64?
    private var buffer = Data()
    private var updates = 0

    // MARK: Finding Claude Code

    static let claudeOverrideKey = "claudePath"

    /// Where the `claude` CLI lives. GUI apps don't get the shell's PATH, so check the usual places.
    static func findClaude() -> String? {
        if let custom = UserDefaults.standard.string(forKey: claudeOverrideKey), FileManager.default.isExecutableFile(atPath: custom) {
            return custom
        }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = ["\(home)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude", "\(home)/.claude/local/claude",
                          "\(home)/.npm-global/bin/claude"]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Runs `claude <args>` and returns its output (for --version and `mcp add`).
    nonisolated static func run(_ claude: String, _ args: [String]) async -> (ok: Bool, output: String) {
        await withCheckedContinuation { cont in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: claude)
            p.arguments = args
            p.environment = environment()
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = pipe
            p.standardInput = FileHandle.nullDevice
            p.terminationHandler = { proc in
                let out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                cont.resume(returning: (proc.terminationStatus == 0, out.trimmingCharacters(in: .whitespacesAndNewlines)))
            }
            do { try p.run() } catch { cont.resume(returning: (false, error.localizedDescription)) }
        }
    }

    nonisolated static func environment() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        env["PATH"] = ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", env["PATH"] ?? ""].joined(separator: ":")
        return env
    }

    /// The command Claude should run to start Summit's MCP server.
    static var serverCommand: String { Bundle.main.executablePath ?? CommandLine.arguments[0] }

    static var supportDir: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Summit", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static var mcpConfigJSON: String {
        var server: [String: Any] = ["command": serverCommand, "args": ["--mcp"]]
        if let custom = ProcessInfo.processInfo.environment["SUMMIT_DB_PATH"] { server["env"] = ["SUMMIT_DB_PATH": custom] }
        let obj: [String: Any] = ["mcpServers": ["summit": server]]
        let data = (try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .withoutEscapingSlashes, .sortedKeys])) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: Research

    static let allowedTools = ["ToolSearch", "WebSearch", "WebFetch", "mcp__summit__get_context", "mcp__summit__get_article",
                               "mcp__summit__upsert_article", "mcp__summit__set_fact", "mcp__summit__upsert_key_date",
                               "mcp__summit__finish_research"]

    static func prompt(today: String, config: ResearchConfig) -> String {
        """
        You are updating the knowledge base of Summit, a personal-finance Mac app for someone living in the Netherlands. Today is \(today).

        1. Call mcp__summit__get_context to see the user's business form, the current facts (with check dates) and the existing Info articles.
        2. Research what is current today, using official sources first: belastingdienst.nl, rijksoverheid.nl, dnb.nl, afm.nl, acm.nl / consuwijzer, kvk.nl, and each bank's own website for its rates and deposit-guarantee scheme. Only research these areas:
        \(config.promptScope)
        3. For every fact whose value you verified: call mcp__summit__set_fact with the source URL (also when unchanged, so the check date updates). Percentages as numbers (3.11 = 3,11%), euro amounts in euros.
        4. For articles whose content is outdated or incomplete: get_article, then upsert_article with the same id and corrected content. Add new articles (new ids) only for important missing topics. Keep summaries to 1–2 plain sentences, use Dutch number formatting (€1.250,00, 3,11%), mark confidence honestly ("official" only if every figure is on an official page) and always include source URLs. Mark proposals that aren't law yet as proposed.
        5. Add or fix key dates (deadlines, reference dates, rate resets) with upsert_key_date.
        6. Finish with mcp__summit__finish_research: a short summary of what changed and what you couldn't verify.

        Never invent figures. If a page can't be reached, say so in the summary instead of guessing. Don't ask questions; work autonomously and stop after finish_research.
        """
    }

    func start(db: AppDatabase, config: ResearchConfig, onFinish: @escaping @MainActor () -> Void) {
        guard state != .running else { return }
        guard let claude = Self.findClaude() else {
            state = .failed("Claude Code isn't installed (no `claude` command found). Install it from claude.com/claude-code, or set its path below.")
            return
        }
        let configURL = Self.supportDir.appendingPathComponent("research-mcp.json")
        do { try Self.mcpConfigJSON.write(to: configURL, atomically: true, encoding: .utf8) } catch {
            state = .failed("Couldn't write the MCP config: \(error.localizedDescription)")
            return
        }
        runId = try? KnowledgeStore(db).startRun().id
        log = [LogLine(symbol: "sparkles", text: "Starting Claude Code…")]
        finalText = nil
        updates = 0
        startedAt = Date()
        state = .running
        buffer = Data()

        let p = Process()
        p.executableURL = URL(fileURLWithPath: claude)
        p.arguments = ["-p", Self.prompt(today: Dates.today(), config: config),
                       "--mcp-config", configURL.path, "--strict-mcp-config",
                       "--allowedTools", Self.allowedTools.joined(separator: " "),
                       "--output-format", "stream-json", "--verbose", "--no-session-persistence"]
        p.currentDirectoryURL = Self.supportDir
        p.environment = Self.environment()
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        p.standardInput = FileHandle.nullDevice
        out.fileHandleForReading.readabilityHandler = { [weak self] h in
            let chunk = h.availableData
            guard !chunk.isEmpty else { return }
            Task { @MainActor in self?.consume(chunk) }
        }
        p.terminationHandler = { [weak self] proc in
            let errText = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            Task { @MainActor in
                guard let self else { return }
                out.fileHandleForReading.readabilityHandler = nil
                self.finished(status: proc.terminationStatus, reason: proc.terminationReason, stderr: errText, db: db)
                onFinish()
            }
        }
        do {
            try p.run()
            process = p
        } catch {
            state = .failed("Couldn't start Claude Code: \(error.localizedDescription)")
        }
    }

    func cancel() {
        guard state == .running else { return }
        process?.terminate()
        state = .cancelled
    }

    private func consume(_ chunk: Data) {
        buffer.append(chunk)
        while let nl = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<nl]
            buffer.removeSubrange(buffer.startIndex...nl)
            guard let obj = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any] else { continue }
            handle(event: obj)
        }
    }

    private func handle(event: [String: Any]) {
        let type = event["type"] as? String
        if type == "assistant", let message = event["message"] as? [String: Any], let content = message["content"] as? [[String: Any]] {
            for c in content where c["type"] as? String == "tool_use" {
                let name = c["name"] as? String ?? ""
                let input = c["input"] as? [String: Any] ?? [:]
                if let line = Self.describe(tool: name, input: input) { append(line) }
                if ["mcp__summit__set_fact", "mcp__summit__upsert_article", "mcp__summit__upsert_key_date"].contains(name) { updates += 1 }
            }
        } else if type == "result" {
            finalText = event["result"] as? String
            if event["is_error"] as? Bool == true { state = .failed(finalText ?? "Claude reported an error.") }
        }
    }

    static func describe(tool: String, input: [String: Any]) -> LogLine? {
        switch tool {
        case "WebSearch": return LogLine(symbol: "magnifyingglass", text: "Searching “\(input["query"] as? String ?? "")”")
        case "WebFetch":
            let url = (input["url"] as? String).flatMap { URL(string: $0)?.host } ?? "a page"
            return LogLine(symbol: "doc.text", text: "Reading \(url)")
        case "mcp__summit__get_context": return LogLine(symbol: "tray.full", text: "Reading Summit's current knowledge")
        case "mcp__summit__get_article": return LogLine(symbol: "book", text: "Checking article “\(input["id"] as? String ?? "")”")
        case "mcp__summit__set_fact":
            return LogLine(symbol: "number", text: "Fact \(input["key"] as? String ?? "") = \((input["value"] as? NSNumber)?.stringValue ?? "?")")
        case "mcp__summit__upsert_article": return LogLine(symbol: "square.and.pencil", text: "Updated article “\(input["title"] as? String ?? "")”")
        case "mcp__summit__upsert_key_date": return LogLine(symbol: "calendar.badge.plus", text: "Key date “\(input["title"] as? String ?? "")”")
        case "mcp__summit__finish_research": return LogLine(symbol: "checkmark.seal", text: "Writing summary")
        default: return nil
        }
    }

    private func append(_ line: LogLine) {
        log.append(line)
        if log.count > 200 { log.removeFirst(log.count - 200) }
    }

    private func finished(status: Int32, reason: Process.TerminationReason, stderr: String, db: AppDatabase) {
        process = nil
        let store = KnowledgeStore(db)
        if state == .cancelled {
            try? store.finish(runId: runId, status: "cancelled", summary: "", changes: updates)
            return
        }
        if case .failed = state {
            try? store.finish(runId: runId, status: "failed", summary: finalText ?? "", changes: updates)
            return
        }
        if status == 0 {
            state = .done
            append(LogLine(symbol: "checkmark.circle", text: "Done — \(updates) update\(updates == 1 ? "" : "s")"))
            try? store.finish(runId: runId, status: "done", summary: "", changes: updates)
        } else {
            let msg = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            state = .failed(msg.isEmpty ? "Claude Code stopped (exit \(status))." : String(msg.suffix(400)))
            try? store.finish(runId: runId, status: "failed", summary: msg, changes: updates)
        }
    }
}
