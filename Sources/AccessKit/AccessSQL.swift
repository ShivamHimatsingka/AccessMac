import Foundation

/// Translates the Access (Jet/ACE) SQL dialect to SQLite so queries written in Access — or imported from an .accdb —
/// run unchanged. Handles `[bracketed names]`, `Table!Field`, `#date#` literals, `True/False`, `Like "A*"` wildcards,
/// `SELECT TOP n`, `DISTINCTROW`, `Mod`, `\` integer division and `Date()/Now()/Time()`. Access functions (IIf, Nz, Format, Left,
/// DateAdd, DLookup …) are registered on the connection by `AccessFunctions`.
///
/// A `[name]` that is not a known column or alias and has no table qualifier is an Access *parameter* prompt: it becomes `?`
/// and its name is returned in order.
public enum AccessSQL {
    /// Resolves `Forms!FormName!Control` references (parameter name `Forms!FormName!Control`) to the open form's current value.
    public nonisolated(unsafe) static var formValueResolver: ((String) -> String?)?
    public struct Result { public var sql: String; public var parameters: [String] }

    public static func translate(_ sql: String, knownColumns: Set<String>? = nil, bracketsAreColumns: Bool = false) -> Result {
        // VBA string functions written with a type-declaration suffix: Left$(…), Format$(…), Date$ …
        let sql = sql.replacingOccurrences(of: "(?i)\\b(left|right|mid|ucase|lcase|trim|ltrim|rtrim|format|chr|space|str|string|date|time|hex|oct|instr|strreverse|replace)\\$", with: "$1", options: .regularExpression)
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
        var topN: String? = nil; var topPercent = false

        func isIdentChar(_ c: Character) -> Bool { c.isLetter || c.isNumber || c == "_" }
        func nextNonSpace(_ from: Int) -> Character? { var k = from; while k < chars.count, chars[k] == " " || chars[k] == "\t" || chars[k] == "\n" { k += 1 }; return k < chars.count ? chars[k] : nil }
        func prevNonSpaceOut() -> Character? { out.reversed().first { $0 != " " && $0 != "\t" && $0 != "\n" } }

        func formsRef(_ start: Int) -> (Int, String)? {      // [Forms]![Form]![Control]  or  Forms!Form!Control[.Value]
            var k = start
            func readName() -> String? {
                guard k < chars.count else { return nil }
                if chars[k] == "[", let e = chars[k...].firstIndex(of: "]") { let n = String(chars[(k + 1)..<e]); k = e + 1; return n }
                var w = ""; while k < chars.count, isIdentChar(chars[k]) { w.append(chars[k]); k += 1 }
                return w.isEmpty ? nil : w
            }
            guard let kind = readName(), kind.lowercased() == "forms", k < chars.count, chars[k] == "!" else { return nil }; k += 1
            guard let form = readName(), k < chars.count, chars[k] == "!" else { return nil }; k += 1
            guard let ctl = readName() else { return nil }
            if k + 6 <= chars.count, String(chars[k..<(k + 6)]).lowercased() == ".value" { k += 6 }
            return (k, "Forms!\(form)!\(ctl)")
        }

        while i < chars.count {
            let c = chars[i]
            if (c == "[" || c.isLetter), i == 0 || !isIdentChar(chars[i - 1]), chars[i - (i > 0 ? 1 : 0)] != ".", let (e, name) = formsRef(i) {
                out += "?"; params.append(name); i = e; prevWord = ""; continue
            }
            // single-quoted string
            if c == "'" {
                var lit = "'"; i += 1
                while i < chars.count { lit.append(chars[i]); if chars[i] == "'" { if i + 1 < chars.count, chars[i + 1] == "'" { lit.append("'"); i += 2; continue }; i += 1; break }; i += 1 }
                if prevWord == "LIKE" { if needsGlob(lit), out.range(of: "LIKE", options: [.caseInsensitive, .backwards]) != nil { replaceLastLike(&out); lit = globPattern(lit) } else { lit = likePattern(lit) } }
                out += lit; prevWord = ""; continue
            }
            // double-quoted: a string literal in Access; wildcard patterns after LIKE
            if c == "\"" {
                var body = ""; i += 1
                while i < chars.count { if chars[i] == "\"" { if i + 1 < chars.count, chars[i + 1] == "\"" { body.append("\""); i += 2; continue }; i += 1; break }; body.append(chars[i]); i += 1 }
                if prevWord == "LIKE" {
                    let q = "'" + body.replacingOccurrences(of: "'", with: "''") + "'"
                    if needsGlob(q) { replaceLastLike(&out); out += globPattern(q) } else { out += likePattern(q) }
                }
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
            if c == "^" || c == "\\" {   // power / integer-division operators: Left op Right -> AccPow / AccIDiv(Left, Right)
                let leftRe = "(?:[A-Za-z_][A-Za-z0-9_]*\\s*)?\\((?:[^()]|\\((?:[^()]|\\([^()]*\\))*\\))*\\)$|\"[^\"]*\"(?:\\.\"[^\"]*\")?$|[A-Za-z0-9_\\.]+$"
                while out.hasSuffix(" ") { out.removeLast() }
                if var r = out.range(of: leftRe, options: .regularExpression) {
                    let kw: Set<String> = ["SELECT", "WHERE", "AND", "OR", "NOT", "ON", "BY", "BETWEEN", "THEN", "ELSE", "WHEN", "CASE", "IN", "BY", "HAVING", "SET", "AS", "DISTINCT", "TOP"]
                    if let m = out[r].range(of: "^[A-Za-z_][A-Za-z0-9_]*\\s+(?=\\()", options: .regularExpression), kw.contains(out[r][m].trimmingCharacters(in: .whitespaces).uppercased()) { r = m.upperBound..<r.upperBound }
                    let left = String(out[r]); var j = i + 1
                    while j < chars.count, chars[j] == " " { j += 1 }
                    var right = ""
                    if j < chars.count, chars[j] == "-" || chars[j] == "+" { right.append(chars[j]); j += 1 }
                    if j < chars.count, chars[j] == "(" { var d = 0; while j < chars.count { right.append(chars[j]); if chars[j] == "(" { d += 1 } else if chars[j] == ")" { d -= 1; if d == 0 { j += 1; break } }; j += 1 } }
                    else { while j < chars.count, isIdentChar(chars[j]) || chars[j] == "." { right.append(chars[j]); j += 1 } }
                    if !right.isEmpty { out.replaceSubrange(r, with: "\(c == "^" ? "AccPow" : "AccIDiv")(\(left), \(right))"); i = j; prevWord = ""; continue }
                }
                if c == "\\" { out += "/"; i += 1; continue }
            }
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
                        if s + 6 < chars.count, String(chars[s..<(s + 7)]).uppercased() == "PERCENT" { k = s + 7; topPercent = true } }
                    else { out += w }
                default: out += w
                }
                prevWord = u
                i = k; continue
            }
            if c != " " && c != "\n" && c != "\t" { prevWord = "" }
            out.append(c); i += 1
        }
        var result = nullSafeConcat(out).trimmingCharacters(in: .whitespacesAndNewlines)
        if let n = topN {
            var trailing = ""
            if result.hasSuffix(";") { result.removeLast(); trailing = ";" }
            if topPercent {      // TOP n PERCENT: the first ceil(n% of the rows)
                params += params
                result = "SELECT * FROM (\(result)) LIMIT (SELECT (COUNT(*) * \(n) + 99) / 100 FROM (\(result)))" + trailing
            } else { result += " LIMIT \(n)" + trailing }
        }
        return Result(sql: result, parameters: params)
    }

    /// `*` `?` `#` → SQL LIKE wildcards inside a quoted pattern.
    /// Patterns with `[list]` / `[!list]` classes or `#` (one digit) need SQLite GLOB (made case-insensitive by expanding letters).
    static func needsGlob(_ quoted: String) -> Bool { let inner = quoted.dropFirst().dropLast(); return inner.contains("[") || inner.contains("#") }
    static func replaceLastLike(_ out: inout String) { if let r = out.range(of: "LIKE", options: [.caseInsensitive, .backwards]) { out.replaceSubrange(r, with: "GLOB") } }
    static func globPattern(_ quoted: String) -> String {
        let chars = Array(quoted.dropFirst().dropLast().replacingOccurrences(of: "''", with: "'")); var out = ""; var i = 0
        func both(_ c: Character) -> String { c.isLetter && c.lowercased() != c.uppercased() ? "[\(c.lowercased())\(c.uppercased())]" : (c == "*" || c == "?" || c == "[" ? "[\(c)]" : String(c)) }
        while i < chars.count {
            let c = chars[i]
            switch c {
            case "*": out += "*"; i += 1
            case "?": out += "?"; i += 1
            case "#": out += "[0-9]"; i += 1
            case "[":
                guard let e = chars[(i + 1)...].firstIndex(of: "]") else { out += "[[]"; i += 1; break }
                var body = Array(chars[(i + 1)..<e]); var neg = false
                if body.first == "!" || body.first == "^" { neg = true; body.removeFirst() }
                var cls = ""; var j = 0
                while j < body.count {
                    if j + 2 < body.count, body[j + 1] == "-" { let a = body[j], b = body[j + 2]; cls += "\(a)-\(b)"; if a.isLetter && b.isLetter { cls += "\(Character(a.lowercased() == String(a) ? a.uppercased() : a.lowercased()))-\(Character(b.lowercased() == String(b) ? b.uppercased() : b.lowercased()))" }; j += 3 }
                    else { let x = body[j]; cls += String(x); if x.isLetter { cls += x.lowercased() == String(x) ? x.uppercased() : x.lowercased() }; j += 1 }
                }
                out += "[" + (neg ? "^" : "") + cls + "]"; i = e + 1
            default: out += both(c); i += 1
            }
        }
        return "'" + out.replacingOccurrences(of: "'", with: "''") + "'"
    }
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
            // a bare value (a lone quoted string or number) means "equals"
            if let q = c.first, q == "\"" || q == "'", c.count >= 2, !c.dropFirst().dropLast().contains(q) || c.dropFirst().dropLast().replacingOccurrences(of: String([q, q]), with: "").contains(q) == false, c.last == q { return "\(col) = \(c)" }
            if Double(c) != nil { return "\(col) = \(c)" }
            return c
        }
        var out = ""
        for (k, c) in fixed.enumerated() { out += c; if k < seps.count { out += " \(seps[k]) " } }
        return out
    }

    /// Access `&` treats Null as an empty string; SQLite's `||` yields Null. Wraps both operands of every `||` in `AccStr(…)` (Null → "", whole numbers without a trailing .0).
    static func nullSafeConcat(_ text: String) -> String {
        var c = Array(text)
        func isIdent(_ ch: Character) -> Bool { ch.isLetter || ch.isNumber || ch == "_" || ch == "?" }
        func skipQuotedBack(_ end: Int) -> Int {       // end is index of closing quote; returns index of opening quote
            let q = c[end]; var k = end - 1
            while k >= 0 { if c[k] == q { if k > 0, c[k - 1] == q { k -= 2; continue }; return k }; k -= 1 }
            return 0
        }
        func primaryStart(before end: Int) -> Int? {   // end = index of last char of the operand
            var k = end
            while true {
                if c[k] == ")" {
                    var d = 0; var j = k
                    while j >= 0 {
                        if c[j] == "'" || c[j] == "\"" { j = skipQuotedBack(j) - 1; continue }      // parentheses inside string literals don't count
                        if c[j] == ")" { d += 1 } else if c[j] == "(" { d -= 1; if d == 0 { break } }
                        j -= 1
                    }
                    if j < 0 { return nil }; k = j - 1
                    while k >= 0, isIdent(c[k]) { k -= 1 }
                    return finishQualified(k + 1)
                } else if c[k] == "'" || c[k] == "\"" { return finishQualified(skipQuotedBack(k)) }
                else if isIdent(c[k]) { var j = k; while j >= 0, isIdent(c[j]) { j -= 1 }; return finishQualified(j + 1) }
                else { return nil }
            }
        }
        func finishQualified(_ start: Int) -> Int {      // table.field
            if start >= 2, c[start - 1] == ".", let s2 = primaryStart(before: start - 2) { return s2 }
            return start
        }
        func primaryEnd(from start: Int) -> Int? {     // returns index just past the operand
            var k = start
            func skipQuoted() -> Int { let q = c[k]; k += 1; while k < c.count { if c[k] == q { if k + 1 < c.count, c[k + 1] == q { k += 2; continue }; k += 1; break }; k += 1 }; return k }
            func skipParen() -> Int {
                var d = 0
                while k < c.count {
                    if c[k] == "'" || c[k] == "\"" { _ = skipQuoted(); continue }
                    if c[k] == "(" { d += 1 } else if c[k] == ")" { d -= 1; if d == 0 { k += 1; break } }
                    k += 1
                }
                return k
            }
            guard k < c.count else { return nil }
            if c[k] == "'" || c[k] == "\"" { k = skipQuoted() }
            else if c[k] == "(" { k = skipParen() }
            else if isIdent(c[k]) || c[k] == "-" { k += 1; while k < c.count, isIdent(c[k]) { k += 1 }; if k < c.count, c[k] == "(" { k = skipParen() } }
            else { return nil }
            if k < c.count, c[k] == ".", k + 1 < c.count { k += 1; return primaryEnd(from: k) }
            return k
        }
        var i = 0
        while i + 1 < c.count {
            // skip string literals
            if c[i] == "'" { i += 1; while i < c.count { if c[i] == "'" { if i + 1 < c.count, c[i + 1] == "'" { i += 2; continue }; break }; i += 1 }; i += 1; continue }
            if c[i] == "|", c[i + 1] == "|" {
                var l = i - 1; while l >= 0, c[l] == " " { l -= 1 }
                var r = i + 2; while r < c.count, c[r] == " " { r += 1 }
                guard l >= 0, let ls = primaryStart(before: l), let re = primaryEnd(from: r) else { i += 2; continue }
                let left = String(c[ls...l]), right = String(c[r..<re])
                let wl = left.lowercased().hasPrefix("accstr(") ? left : "AccStr(\(left))"
                let wr = right.lowercased().hasPrefix("accstr(") ? right : "AccStr(\(right))"
                let repl = Array(wl + " || " + wr)
                c.replaceSubrange(ls..<re, with: repl)
                i = ls + repl.count; continue
            }
            i += 1
        }
        return String(c)
    }

    /// One Filter-By-Form cell: plain text means "equals" (with `*`/`?` meaning LIKE); operators, Like, Between, In, Is Null, And/Or work as in a rule.
    public static func criteria(field: String, text: String) -> String {
        let t = text.trimmingCharacters(in: .whitespaces); let u = t.uppercased()
        let col = quoteIdent(field)
        let isRule = t.hasPrefix("<") || t.hasPrefix(">") || t.hasPrefix("=") || ["LIKE ", "BETWEEN ", "IN ", "IN(", "IS ", "NOT "].contains { u.hasPrefix($0) } || u.contains(" AND ") || u.contains(" OR ")
        if isRule { return "(" + fieldRule(field: field, rule: t) + ")" }
        var lit = t; if (lit.hasPrefix("\"") && lit.hasSuffix("\"")) || (lit.hasPrefix("'") && lit.hasSuffix("'")), lit.count >= 2 { lit = String(lit.dropFirst().dropLast()) }
        if lit.contains("*") || lit.contains("?") { return "\(col) LIKE \(quoteLiteral(lit.replacingOccurrences(of: "*", with: "%").replacingOccurrences(of: "?", with: "_")))" }
        if let _ = Double(lit) { return "\(col) = \(lit)" }
        if let d = AccessDates.parse(lit), lit.contains("/") { return "\(col) = \(quoteLiteral(AccessDates.iso(d, includeTime: lit.contains(":"))))" }
        return "\(col) = \(quoteLiteral(lit))"
    }
}
