import Foundation

/// Minimal RFC-4180-ish CSV reader with delimiter auto-detection (; , or tab).
public enum CSV {
    public static func parse(_ text: String) -> [[String]] {
        var body = text
        if body.hasPrefix("\u{FEFF}") { body.removeFirst() }
        let delimiter = detectDelimiter(body)

        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var chars = Array(body)
        chars.append("\n")
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if inQuotes {
                if c == "\"" {
                    if i + 1 < chars.count, chars[i + 1] == "\"" { field.append("\""); i += 1 }
                    else { inQuotes = false }
                } else {
                    field.append(c)
                }
            } else if c == "\"" {
                inQuotes = true
            } else if c == delimiter {
                row.append(field); field = ""
            } else if c == "\n" || c == "\r\n" || c == "\r" {
                row.append(field); field = ""
                if !(row.count == 1 && row[0].trimmingCharacters(in: .whitespaces).isEmpty) { rows.append(row) }
                row = []
            } else {
                field.append(c)
            }
            i += 1
        }
        return rows
    }

    static func detectDelimiter(_ text: String) -> Character {
        // Look at the first few non-empty lines, ignoring quoted sections.
        let lines = text.split(whereSeparator: \.isNewline).prefix(5)
        var counts: [Character: Int] = [";": 0, ",": 0, "\t": 0]
        for line in lines {
            var inQuotes = false
            for c in line {
                if c == "\"" { inQuotes.toggle() }
                else if !inQuotes, counts[c] != nil { counts[c]! += 1 }
            }
        }
        return counts.max { $0.value < $1.value }?.key ?? ","
    }
}

/// Case-insensitive header lookup with aliases (Dutch + English exports).
struct HeaderMap {
    private var index: [String: Int] = [:]

    init(_ header: [String]) {
        for (i, h) in header.enumerated() {
            index[Self.norm(h)] = index[Self.norm(h)] ?? i
        }
    }

    static func norm(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    func has(_ aliases: String...) -> Bool { aliases.contains { index[Self.norm($0)] != nil } }

    func col(_ aliases: String...) -> Int? {
        for a in aliases { if let i = index[Self.norm(a)] { return i } }
        return nil
    }
}

extension Array where Element == String {
    subscript(safe i: Int?) -> String {
        guard let i, i >= 0, i < count else { return "" }
        return self[i].trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public enum Amount {
    /// Parses "1.234,56", "1,234.56", "-12,34", "12.34", "+5", "€ 3,00" into cents.
    public static func cents(_ raw: String) -> Int? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "€", with: "")
            .replacingOccurrences(of: "EUR", with: "")
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "\u{00A0}", with: "")
        guard !s.isEmpty else { return nil }
        var negative = false
        if s.hasPrefix("-") { negative = true; s.removeFirst() }
        else if s.hasPrefix("+") { s.removeFirst() }
        if s.hasSuffix("-") { negative = true; s.removeLast() }

        // Decide decimal separator: the last '.' or ',' followed by 1–2 digits.
        var integerPart = s
        var fractionPart = ""
        if let lastSep = s.lastIndex(where: { $0 == "." || $0 == "," }) {
            let after = s[s.index(after: lastSep)...]
            if (1...2).contains(after.count), after.allSatisfy(\.isNumber) {
                integerPart = String(s[..<lastSep])
                fractionPart = String(after)
            }
        }
        integerPart.removeAll { $0 == "." || $0 == "," }
        guard !integerPart.isEmpty || !fractionPart.isEmpty,
              integerPart.allSatisfy(\.isNumber), fractionPart.allSatisfy(\.isNumber) else { return nil }
        let whole = Int(integerPart.isEmpty ? "0" : integerPart) ?? 0
        let frac = Int(fractionPart.padding(toLength: 2, withPad: "0", startingAt: 0)) ?? 0
        let value = whole * 100 + frac
        return negative ? -value : value
    }
}

public enum Dates {
    private static let formats = ["yyyyMMdd", "yyyy-MM-dd", "dd-MM-yyyy", "dd/MM/yyyy", "d-M-yyyy", "yyyy/MM/dd", "dd.MM.yyyy"]

    private static let parsers: [DateFormatter] = formats.map { f in
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone(identifier: "Europe/Amsterdam")
        df.dateFormat = f
        df.isLenient = false
        return df
    }

    static let iso: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone(identifier: "Europe/Amsterdam")
        df.dateFormat = "yyyy-MM-dd"
        return df
    }()

    /// Returns an ISO day ("yyyy-MM-dd"). Accepts date-times by ignoring the time part.
    public static func isoDay(_ raw: String) -> String? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let datePart = String(s.split(separator: " ").first ?? "").split(separator: "T").first.map(String.init) ?? ""
        for p in parsers {
            if let d = p.date(from: datePart) { return iso.string(from: d) }
        }
        return nil
    }

    public static func today() -> String { iso.string(from: Date()) }
}

extension String {
    /// Uppercased IBAN without spaces, or nil if empty.
    var normalizedIBAN: String? {
        let s = self.replacingOccurrences(of: " ", with: "").uppercased()
        return s.isEmpty ? nil : s
    }
}
