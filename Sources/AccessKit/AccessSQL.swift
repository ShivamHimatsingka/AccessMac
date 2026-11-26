import Foundation

/// Translates the Access (Jet/ACE) SQL dialect to SQLite so queries written in Access — or imported from an .accdb —
/// run unchanged. Handles `[bracketed names]`, `Table!Field`, `#date#` literals, `True/False`, `Like "A*"` wildcards,
/// `SELECT TOP n`, `DISTINCTROW`, `Mod`, `\` integer division and `Date()/Now()/Time()`. Access functions (IIf, Nz, Format, Left,
/// DateAdd, DLookup …) are registered on the connection by `AccessFunctions`.
///
/// A `[name]` that is not a known column or alias and has no table qualifier is an Access *parameter* prompt: it becomes `?`
/// and its name is returned in order.
public enum AccessSQL {
    public struct Result { public var sql: String; public var parameters: [String] }

    public static func translate(_ sql: String, knownColumns: Set<String>? = nil, bracketsAreColumns: Bool = false) -> Result {
        let chars = Array(sql)
        // aliases introduced with AS [Name] count as identifiers
        var known = Set((knownColumns ?? []).map { $0.lowercased() })
        var j = 0
        while j < chars.count - 3 {
            if (chars[j] == "A" || chars[j] == "a"), (chars[j + 1] == "S" || chars[j + 1] == "s"), chars[j + 2] == " ", (j == 0 || !(chars[j - 1].isLetter || chars[j - 1].isNumber || chars[j - 1] == "_")) {
                var k = j + 3; while k < chars.count, chars[k] == " " { k += 1 }
                if k < chars.count, chars[k] == "[", let e = chars[k...].firstIndex(of: "]") { known.insert(String(chars[(k + 1)..<e]).lowercased()) }
            }
            j += 1
        }
        var out = ""; var params: [String] = []
        var i = 0; var prevWord = ""
        var topN: String? = nil

        func isIdentChar(_ c: Character) -> Bool { c.isLetter || c.isNumber || c == "_" }
        func nextNonSpace(_ from: Int) -> Character? { var k = from; while k < chars.count, chars[k] == " " || chars[k] == "\t" || chars[k] == "\n" { k += 1 }; return k < chars.count ? chars[k] : nil }
        func prevNonSpaceOut() -> Character? { out.reversed().first { $0 != " " && $0 != "\t" && $0 != "\n" } }

        while i < chars.count {
            let c = chars[i]
            // single-quoted string
            if c == "'" {
                var lit = "'"; i += 1
                while i < chars.count { lit.append(chars[i]); if chars[i] == "'" { if i + 1 < chars.count, chars[i + 1] == "'" { lit.append("'"); i += 2; continue }; i += 1; break }; i += 1 }
                if prevWord == "LIKE" { lit = likePattern(lit) }
                out += lit; prevWord = ""; continue
            }
            // double-quoted: a string literal in Access; wildcard patterns after LIKE
            if c == "\"" {
                var body = ""; i += 1
                while i < chars.count { if chars[i] == "\"" { if i + 1 < chars.count, chars[i + 1] == "\"" { body.append("\""); i += 2; continue }; i += 1; break }; body.append(chars[i]); i += 1 }
                if prevWord == "LIKE" { out += likePattern("'" + body.replacingOccurrences(of: "'", with: "''") + "'") }
                else { out += "\"" + body.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }   // SQLite falls back to a string when no such column exists
                prevWord = ""; continue
            }
            // [bracketed name]
            if c == "[" {
                guard let e = chars[(i + 1)...].firstIndex(of: "]") else { out.append(c); i += 1; continue }
                let name = String(chars[(i + 1)..<e])
                let qualified = prevNonSpaceOut() == "." || nextNonSpace(e + 1) == "." || nextNonSpace(e + 1) == "!"
                if qualified || bracketsAreColumns || known.contains(name.lowercased()) { out += "\"" + name.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
                else { out += "?"; params.append(name) }
                i = e + 1; prevWord = ""; continue
            }
            // #date# literal
            if c == "#" {
                if let e = chars[(i + 1)...].firstIndex(of: "#"), let iso = dateLiteral(String(chars[(i + 1)..<e])) { out += "'" + iso + "'"; i = e + 1; prevWord = ""; continue }
                out.append(c); i += 1; continue
            }
            // Table!Field
            if c == "!" { out.append("."); i += 1; continue }
            if c == "&" { out += "||"; i += 1; continue }
            if c == "\\" { out += "/"; i += 1; continue }
            if isIdentChar(c) {
                var w = ""; var k = i
                while k < chars.count, isIdentChar(chars[k]) { w.append(chars[k]); k += 1 }
                let u = w.uppercased()
                let after = nextNonSpace(k)
                let prev = prevNonSpaceOut()
                switch u {
                case "TRUE" where after != "(" && prev != ".": out += "1"
                case "FALSE" where after != "(" && prev != ".": out += "0"
                case "ISNULL" where after == "(": out += "AccIsNull"      // ISNULL is a SQLite operator keyword
                case "MOD": out += "%"
                case "DISTINCTROW": out += "DISTINCT"
                case "DATE" where after == "(":
                    // Date() -> current date (skip the empty parentheses)
                    var p = k; while p < chars.count, chars[p] == " " { p += 1 }
                    if p + 1 < chars.count, chars[p] == "(", nextNonSpace(p + 1) == ")" { var q = p + 1; while chars[q] != ")" { q += 1 }; out += "date('now','localtime')"; k = q + 1 } else { out += w }
                case "NOW" where after == "(":
                    var p = k; while p < chars.count, chars[p] == " " { p += 1 }
                    if p + 1 < chars.count, chars[p] == "(", nextNonSpace(p + 1) == ")" { var q = p + 1; while chars[q] != ")" { q += 1 }; out += "datetime('now','localtime')"; k = q + 1 } else { out += w }
                case "TIME" where after == "(":
                    var p = k; while p < chars.count, chars[p] == " " { p += 1 }
                    if p + 1 < chars.count, chars[p] == "(", nextNonSpace(p + 1) == ")" { var q = p + 1; while chars[q] != ")" { q += 1 }; out += "time('now','localtime')"; k = q + 1 } else { out += w }
                case "TOP" where prevWord == "SELECT" && topN == nil:
                    // SELECT TOP n [PERCENT]  ->  LIMIT n appended at the end
                    var p = k; while p < chars.count, chars[p] == " " { p += 1 }
                    var num = ""; while p < chars.count, chars[p].isNumber { num.append(chars[p]); p += 1 }
                    if !num.isEmpty { topN = num; k = p; var s = p; while s < chars.count, chars[s] == " " { s += 1 }
                        if s + 6 < chars.count, String(chars[s..<(s + 7)]).uppercased() == "PERCENT" { k = s + 7 } }
                    else { out += w }
                default: out += w
                }
                prevWord = u
                i = k; continue
            }
            if c != " " && c != "\n" && c != "\t" { prevWord = "" }
            out.append(c); i += 1
        }
        var result = out.trimmingCharacters(in: .whitespacesAndNewlines)
        if let n = topN {
            var trailing = ""
            if result.hasSuffix(";") { result.removeLast(); trailing = ";" }
            result += " LIMIT \(n)" + trailing
        }
        return Result(sql: result, parameters: params)
    }

    /// `*` `?` `#` → SQL LIKE wildcards inside a quoted pattern.
    static func likePattern(_ quoted: String) -> String {
        var s = quoted
        guard s.count >= 2 else { return s }
        let inner = String(s.dropFirst().dropLast())
        if inner.contains("%") || inner.contains("_") { return s }
        s = "'" + inner.replacingOccurrences(of: "*", with: "%").replacingOccurrences(of: "?", with: "_").replacingOccurrences(of: "#", with: "_") + "'"
        return s
    }

    /// `#1/15/2026#`, `#2026-01-15#`, `#1/15/2026 3:30 PM#` → ISO text, or nil when it is not a date.
    static func dateLiteral(_ s: String) -> String? {
        let t = s.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, t.first!.isNumber else { return nil }
        guard let d = AccessDates.parse(t) else { return nil }
        return AccessDates.iso(d, includeTime: t.contains(":"))
    }

    /// An Access field validation rule: it may omit the field name (`>=0 And <=100`, `Like "A*"`, `<>""`). Returns a full SQL boolean
    /// expression with the implicit field name filled in and the dialect translated.
    public static func fieldRule(field: String, rule: String) -> String {
        let t = translate(rule, bracketsAreColumns: true).sql
        let chars = Array(t); var clauses: [String] = []; var seps: [String] = []
        var start = 0, i = 0, depth = 0; var q: Character? = nil
        func boundary(_ k: Int) -> Bool { k < 0 || k >= chars.count || !(chars[k].isLetter || chars[k].isNumber || chars[k] == "_") }
        scan: while i < chars.count {
            let c = chars[i]
            if let qq = q { if c == qq { q = nil }; i += 1; continue }
            if c == "'" || c == "\"" { q = c; i += 1; continue }
            if c == "(" { depth += 1 } else if c == ")" { depth -= 1 }
            else if depth == 0 {
                for kw in ["AND", "OR"] where i + kw.count <= chars.count && String(chars[i..<(i + kw.count)]).uppercased() == kw && boundary(i - 1) && boundary(i + kw.count) {
                    // BETWEEN x AND y keeps its AND
                    let before = String(chars[start..<i]).uppercased()
                    if kw == "AND", before.contains("BETWEEN"), !before.contains(" AND ") { break }
                    clauses.append(String(chars[start..<i])); seps.append(kw); i += kw.count; start = i; continue scan
                }
            }
            i += 1
        }
        clauses.append(String(chars[start...]))
        let col = quoteIdent(field)
        let ops = ["<", ">", "=", "LIKE", "BETWEEN", "IN ", "IN(", "IS ", "NOT "]
        let fixed = clauses.map { raw -> String in
            let c = raw.trimmingCharacters(in: .whitespaces)
            let u = c.uppercased()
            if c.isEmpty { return c }
            if ops.contains(where: { u.hasPrefix($0) }) { return "\(col) \(c)" }
            return c
        }
        var out = ""
        for (k, c) in fixed.enumerated() { out += c; if k < seps.count { out += " \(seps[k]) " } }
        return out
    }
}
