import Foundation

/// Access-only data-manipulation syntax rewritten into SQLite equivalents:
/// `DELETE * FROM t`, `DELETE t.* FROM t INNER JOIN …`, `UPDATE t INNER JOIN u ON … SET …`, `SELECT … INTO new FROM …`.
public enum AccessDML {
    static func rx(_ p: String, _ s: String) -> NSTextCheckingResult? {
        try? NSRegularExpression(pattern: p, options: [.caseInsensitive, .dotMatchesLineSeparators]).firstMatch(in: s, range: NSRange(s.startIndex..., in: s))
    }
    static func group(_ m: NSTextCheckingResult, _ i: Int, _ s: String) -> String? { Range(m.range(at: i), in: s).map { String(s[$0]) } }
    static func bare(_ n: String) -> String { n.trimmingCharacters(in: CharacterSet(charactersIn: "[] ")) }

    public static func rewrite(_ sql0: String) -> String {
        let sql = sql0.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ";")))
        // SELECT … INTO new FROM …
        if let m = rx("^(SELECT\\s+(?:DISTINCT\\s+|DISTINCTROW\\s+|TOP\\s+\\d+\\s+)?.+?)\\s+INTO\\s+(\\[[^\\]]+\\]|\\w+)\\s+(FROM\\b.*)$", sql), let a = group(m, 1, sql), let t = group(m, 2, sql), let b = group(m, 3, sql) {
            return "CREATE TABLE \(quoteIdent(bare(t))) AS \(a) \(b)"
        }
        // DELETE [t.]* FROM …
        if let m = rx("^DELETE\\s+(?:(\\[[^\\]]+\\]|\\w+)\\s*\\.\\s*)?\\*\\s+FROM\\s+(.+)$", sql), let rest = group(m, 2, sql) {
            if rx("\\bJOIN\\b", rest) != nil {
                let first = rx("^(\\[[^\\]]+\\]|\\w+)", rest).flatMap { group($0, 1, rest) } ?? ""
                let target = bare(group(m, 1, sql) ?? first)
                return "DELETE FROM \(quoteIdent(bare(first))) WHERE rowid IN (SELECT \(quoteIdent(target)).rowid FROM \(rest))"
            }
            return "DELETE FROM \(rest)"
        }
        // UPDATE t INNER JOIN u ON … SET … [WHERE …]
        if let m = rx("^UPDATE\\s+(\\[[^\\]]+\\]|\\w+)\\s+((?:(?:INNER|LEFT|RIGHT)\\s+)?JOIN\\b.+?)\\s+SET\\s+(.+)$", sql), let t = group(m, 1, sql), let joins = group(m, 2, sql), var tail = group(m, 3, sql) {
            var whereClause = ""
            if let w = rx("\\s+WHERE\\s+(.+)$", tail), let r = Range(w.range, in: tail), let wc = group(w, 1, tail) { whereClause = wc; tail = String(tail[..<r.lowerBound]) }
            // joined tables and their ON conditions
            var tables: [String] = [], conds: [String] = []
            let parts = joins.components(separatedBy: "\u{0}")
            _ = parts
            let re = try? NSRegularExpression(pattern: "(?:(?:INNER|LEFT|RIGHT)\\s+)?JOIN\\s+(\\[[^\\]]+\\]|\\w+(?:\\s+(?:AS\\s+)?\\w+)?)\\s+ON\\s+(.+?)(?=\\s+(?:(?:INNER|LEFT|RIGHT)\\s+)?JOIN\\b|$)", options: [.caseInsensitive, .dotMatchesLineSeparators])
            for jm in re?.matches(in: joins, range: NSRange(joins.startIndex..., in: joins)) ?? [] { if let tb = group(jm, 1, joins), let c = group(jm, 2, joins) { tables.append(tb); conds.append("(\(c))") } }
            guard !tables.isEmpty else { return sql }
            let tn = NSRegularExpression.escapedPattern(for: bare(t))
            let assigns = splitTop(tail).map { a -> String in
                a.replacingOccurrences(of: "^\\s*(?:\\[?\(tn)\\]?\\s*\\.\\s*)", with: "", options: [.regularExpression, .caseInsensitive])
            }
            let w = (conds + (whereClause.isEmpty ? [] : ["(\(whereClause))"])).joined(separator: " AND ")
            return "UPDATE \(t) SET \(assigns.joined(separator: ", ")) FROM \(tables.joined(separator: ", ")) WHERE \(w)"
        }
        return sql0
    }
    /// Splits on top-level commas (outside quotes / parentheses).
    static func splitTop(_ s: String) -> [String] {
        var out: [String] = [], cur = "", depth = 0, q: Character? = nil
        for c in s {
            if let qq = q { cur.append(c); if c == qq { q = nil }; continue }
            if c == "'" || c == "\"" { q = c; cur.append(c); continue }
            if c == "(" { depth += 1 } else if c == ")" { depth -= 1 }
            if c == "," && depth == 0 { out.append(cur.trimmingCharacters(in: .whitespaces)); cur = "" } else { cur.append(c) }
        }
        if !cur.trimmingCharacters(in: .whitespaces).isEmpty { out.append(cur.trimmingCharacters(in: .whitespaces)) }
        return out
    }
}
