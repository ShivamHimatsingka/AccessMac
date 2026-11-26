import Foundation

/// Access data-definition SQL (CREATE TABLE with Access type names, ALTER TABLE ADD/DROP/ALTER COLUMN, DROP TABLE,
/// CREATE/DROP INDEX, FOREIGN KEY constraints). Runs through the Project API so field types, keys and relationships are tracked
/// exactly as when created in Design view.
public enum AccessDDL {
    public static func isDDL(_ sql: String) -> Bool {
        let u = sql.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if u.hasPrefix("CREATE TABLE"), u.contains(" AS SELECT") || u.contains(" AS WITH") { return false }    // plain SQLite make-table
        return u.hasPrefix("CREATE TABLE") || u.hasPrefix("ALTER TABLE") || u.hasPrefix("DROP TABLE") || u.hasPrefix("CREATE INDEX") || u.hasPrefix("CREATE UNIQUE INDEX") || u.hasPrefix("DROP INDEX")
    }

    // MARK: tokenizing helpers
    static func tokens(_ s: String) -> [String] {
        var out: [String] = []; var cur = ""; var i = s.startIndex
        func flush() { if !cur.isEmpty { out.append(cur); cur = "" } }
        while i < s.endIndex {
            let c = s[i]
            if c == "[" , let e = s[i...].firstIndex(of: "]") { flush(); out.append(String(s[s.index(after: i)..<e])); i = s.index(after: e); continue }
            if c == "\"" || c == "'" , let e = s[s.index(after: i)...].firstIndex(of: c) { flush(); out.append(String(s[i...e])); i = s.index(after: e); continue }
            if c == "(" || c == ")" || c == "," || c == ";" { flush(); out.append(String(c)); i = s.index(after: i); continue }
            if c == " " || c == "\n" || c == "\t" || c == "\r" { flush(); i = s.index(after: i); continue }
            cur.append(c); i = s.index(after: i)
        }
        flush(); return out
    }
    /// Split a token list on top-level commas.
    static func splitTop(_ t: [String]) -> [[String]] {
        var out: [[String]] = [[]]; var depth = 0
        for x in t { if x == "(" { depth += 1 } else if x == ")" { depth -= 1 }
            if x == "," && depth == 0 { out.append([]) } else { out[out.count - 1].append(x) } }
        return out.filter { !$0.isEmpty }
    }
    static func unquote(_ s: String) -> String { (s.hasPrefix("\"") && s.hasSuffix("\"") || s.hasPrefix("'") && s.hasSuffix("'")) && s.count >= 2 ? String(s.dropFirst().dropLast()) : s }

    /// Maps an Access/SQL type name (one or two words, optional size) to a field type.
    static func fieldType(_ words: [String]) -> (FieldType, Int, Int)? {   // type, words consumed, max length
        func t(_ s: String) -> FieldType? {
            switch s.uppercased() {
            case "TEXT", "CHAR", "CHARACTER", "VARCHAR", "STRING", "NCHAR", "SHORTTEXT": return .shortText
            case "MEMO", "LONGTEXT", "NOTE", "LONGCHAR", "NTEXT": return .longText
            case "INTEGER", "INT", "LONG", "SHORT", "SMALLINT", "BYTE", "TINYINT", "INTEGER4", "INTEGER2": return .integer
            case "BIGINT": return .bigInteger
            case "COUNTER", "AUTOINCREMENT", "AUTONUMBER", "IDENTITY": return .autoNumber
            case "SINGLE", "FLOAT4", "REAL": return .single
            case "DOUBLE", "FLOAT", "FLOAT8", "NUMBER": return .double
            case "CURRENCY", "MONEY": return .currency
            case "DECIMAL", "NUMERIC": return .decimal
            case "DATE", "TIME", "DATETIME", "TIMESTAMP": return .dateTime
            case "YESNO", "BIT", "BOOLEAN", "LOGICAL", "BOOL": return .boolean
            case "OLEOBJECT", "BINARY", "VARBINARY", "IMAGE", "LONGBINARY", "GENERAL", "BLOB": return .blob
            case "HYPERLINK": return .hyperlink
            case "ATTACHMENT": return .attachment
            default: return nil }
        }
        guard let first = words.first else { return nil }
        if words.count >= 2, let ft = t(first + words[1]) { return (ft, 2, 255) }          // LONG TEXT, OLE OBJECT, YES NO
        if let ft = t(first) { return (ft, 1, 255) }
        return nil
    }

    // MARK: execution
    @discardableResult
    public static func run(_ sql: String, project p: Project) throws -> String {
        let t = tokens(sql.trimmingCharacters(in: .whitespacesAndNewlines))
        let u = t.map { $0.uppercased() }
        guard u.count >= 3 else { throw DBError("Incomplete SQL statement.") }
        switch (u[0], u[1]) {
        case ("CREATE", "TABLE"): return try createTable(Array(t.dropFirst(2)), p)
        case ("DROP", "TABLE"):
            let n = unquote(t[2]); guard (try p.tableNames()).contains(where: { $0.caseInsensitiveCompare(n) == .orderedSame }) else { throw DBError("Table '\(n)' does not exist.") }
            try p.dropTable(n); return "Table \(n) deleted."
        case ("ALTER", "TABLE"): return try alterTable(Array(t.dropFirst(2)), p)
        case ("CREATE", "INDEX"), ("CREATE", "UNIQUE"): return try createIndex(t, p)
        case ("DROP", "INDEX"):
            let name = unquote(t[2]); try p.db.execute("DROP INDEX IF EXISTS \(quoteIdent(name))"); return "Index \(name) deleted."
        default: throw DBError("Unsupported data-definition statement.")
        }
    }

    /// One column definition: name type [(n)] [NOT NULL] [NULL] [PRIMARY KEY] [UNIQUE] [DEFAULT x] [CHECK (...)] [REFERENCES t(c)]
    static func parseColumn(_ tk: [String]) throws -> (FieldDef, (String, String)?) {
        guard tk.count >= 2 else { throw DBError("Column definition needs a name and a data type.") }
        let name = unquote(tk[0])
        var rest = Array(tk.dropFirst())
        guard let (ft, consumed, _) = fieldType(rest) else { throw DBError("Unknown data type '\(rest[0])' for column \(name).") }
        rest.removeFirst(consumed)
        var f = FieldDef(name: name, type: ft)
        // (n) or (p, s) or (seed, increment) after the type
        if rest.first == "(" , let close = rest.firstIndex(of: ")") {
            let inner = rest[1..<close].filter { $0 != "," }
            if ft == .shortText, let n = inner.first.flatMap({ Int($0) }) { f.maxLength = max(1, min(255, n)) }
            rest.removeSubrange(0...close)
        }
        var ref: (String, String)? = nil
        var i = 0; let ur = rest.map { $0.uppercased() }
        while i < rest.count {
            switch ur[i] {
            case "NOT" where i + 1 < ur.count && ur[i + 1] == "NULL": f.required = true; i += 2
            case "NULL": i += 1
            case "PRIMARY" where i + 1 < ur.count && ur[i + 1] == "KEY": f.isPrimaryKey = true; f.required = true; i += 2
            case "UNIQUE": f.unique = true; i += 1
            case "AUTOINCREMENT": if f.type == .integer { f.type = .autoNumber }; i += 1
            case "DEFAULT": if i + 1 < rest.count { f.defaultValue = unquote(rest[i + 1]) == rest[i + 1] ? rest[i + 1] : "'" + unquote(rest[i + 1]) + "'"; i += 2 } else { i += 1 }
            case "CHECK":
                if i + 1 < rest.count, rest[i + 1] == "(" { var d = 0; var j = i + 1; var parts: [String] = []
                    while j < rest.count { if rest[j] == "(" { d += 1; if d == 1 { j += 1; continue } } else if rest[j] == ")" { d -= 1; if d == 0 { break } }; parts.append(rest[j]); j += 1 }
                    f.validationRule = parts.joined(separator: " "); i = j + 1 } else { i += 1 }
            case "REFERENCES":
                if i + 1 < rest.count { let pt = unquote(rest[i + 1]); var pc = "ID"
                    if i + 3 < rest.count, rest[i + 2] == "(" { pc = unquote(rest[i + 3]) }
                    ref = (pt, pc) }
                while i < rest.count, ur[i] != "NOT", ur[i] != "UNIQUE" { i += 1 }
            default: i += 1
            }
        }
        return (f, ref)
    }

    static func createTable(_ t: [String], _ p: Project) throws -> String {
        guard let name = t.first.map(unquote), t.count >= 3, t[1] == "(" else { throw DBError("CREATE TABLE needs a table name and a column list in parentheses.") }
        if (try p.tableNames()).contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) { throw DBError("Table '\(name)' already exists.") }
        guard let close = t.lastIndex(of: ")") else { throw DBError("Missing closing parenthesis.") }
        var fields: [FieldDef] = []; var refs: [(String, String, String, String)] = []   // child col, parent table, parent col
        for def in splitTop(Array(t[2..<close])) {
            let u = def.map { $0.uppercased() }
            if u[0] == "CONSTRAINT", def.count > 2 { try constraint(Array(def.dropFirst(2)), &fields, &refs, table: name) }
            else if u[0] == "PRIMARY" || u[0] == "UNIQUE" || u[0] == "FOREIGN" { try constraint(def, &fields, &refs, table: name) }
            else { let (f, r) = try parseColumn(def); if fields.contains(where: { $0.name.caseInsensitiveCompare(f.name) == .orderedSame }) { throw DBError("Duplicate column '\(f.name)'.") }
                fields.append(f); if let r = r { refs.append((f.name, r.0, r.1, name)) } }
        }
        guard !fields.isEmpty else { throw DBError("A table needs at least one column.") }
        // a lone AutoNumber primary key stays AutoNumber; a single integer PK named COUNTER etc. is already handled
        try p.createTable(TableDef(name: name, fields: fields))
        for r in refs { try p.addRelationship(Relationship(parentTable: r.1, parentField: r.2, childTable: name, childField: r.0)) }
        return "Table \(name) created."
    }

    static func constraint(_ d: [String], _ fields: inout [FieldDef], _ refs: inout [(String, String, String, String)], table: String) throws {
        let u = d.map { $0.uppercased() }
        func cols(after idx: Int) -> [String] {
            guard idx < d.count, d[idx] == "(", let close = d[idx...].firstIndex(of: ")") else { return [] }
            return d[(idx + 1)..<close].filter { $0 != "," }.map(unquote).map { $0.replacingOccurrences(of: " ASC", with: "") }
        }
        if u.count >= 2, u[0] == "PRIMARY", u[1] == "KEY" { for c in cols(after: 2) { if let i = fields.firstIndex(where: { $0.name.caseInsensitiveCompare(c) == .orderedSame }) { fields[i].isPrimaryKey = true; fields[i].required = true } else { throw DBError("Column '\(c)' not found for PRIMARY KEY.") } } }
        else if u[0] == "UNIQUE" { let c = cols(after: 1); if c.count == 1, let i = fields.firstIndex(where: { $0.name.caseInsensitiveCompare(c[0]) == .orderedSame }) { fields[i].unique = true } }
        else if u.count >= 2, u[0] == "FOREIGN", u[1] == "KEY" {
            let c = cols(after: 2); guard let ri = u.firstIndex(of: "REFERENCES"), ri + 1 < d.count, let child = c.first else { throw DBError("FOREIGN KEY needs (column) REFERENCES table(column).") }
            let pt = unquote(d[ri + 1]); let pc = ri + 3 < d.count && d[ri + 2] == "(" ? unquote(d[ri + 3]) : "ID"
            refs.append((child, pt, pc, table))
        }
    }

    static func alterTable(_ t: [String], _ p: Project) throws -> String {
        guard t.count >= 3 else { throw DBError("Incomplete ALTER TABLE statement.") }
        let name = unquote(t[0]); let u = t.map { $0.uppercased() }
        guard let real = (try p.tableNames()).first(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) else { throw DBError("Table '\(name)' does not exist.") }
        var def = try p.loadTable(real); var renames: [String: String] = [:]
        var msg = ""
        switch u[1] {
        case "ADD":
            var body = Array(t.dropFirst(2)); if body.first?.uppercased() == "COLUMN" { body.removeFirst() }
            if body.first?.uppercased() == "CONSTRAINT" { body.removeFirst(2) }
            if let k = body.first?.uppercased(), k == "PRIMARY" || k == "UNIQUE" || k == "FOREIGN" {
                var refs: [(String, String, String, String)] = []; try constraint(body, &def.fields, &refs, table: real)
                try p.alterTable(real, to: def)
                for r in refs { try p.addRelationship(Relationship(parentTable: r.1, parentField: r.2, childTable: real, childField: r.0)) }
                return "Constraint added to \(real)."
            }
            for d in splitTop(body) { let (f, _) = try parseColumn(d)
                if def.fields.contains(where: { $0.name.caseInsensitiveCompare(f.name) == .orderedSame }) { throw DBError("Column '\(f.name)' already exists.") }
                def.fields.append(f) }
            msg = "Column added to \(real)."
        case "DROP":
            var i = 2; if u[i] == "COLUMN" { i += 1 }
            guard i < t.count else { throw DBError("DROP needs a column name.") }
            if u[i - 1] == "CONSTRAINT" { throw DBError("DROP CONSTRAINT is not supported; delete the relationship in the Relationships window.") }
            let c = unquote(t[i]); guard let idx = def.fields.firstIndex(where: { $0.name.caseInsensitiveCompare(c) == .orderedSame }) else { throw DBError("Column '\(c)' not found.") }
            def.fields.remove(at: idx); guard !def.fields.isEmpty else { throw DBError("A table must keep at least one column.") }
            msg = "Column \(c) deleted."
        case "ALTER":
            var body = Array(t.dropFirst(2)); if body.first?.uppercased() == "COLUMN" { body.removeFirst() }
            let (f, _) = try parseColumn(body)
            guard let idx = def.fields.firstIndex(where: { $0.name.caseInsensitiveCompare(f.name) == .orderedSame }) else { throw DBError("Column '\(f.name)' not found.") }
            var nf = def.fields[idx]; nf.type = f.type; nf.maxLength = f.maxLength; if f.required { nf.required = true }
            def.fields[idx] = nf; msg = "Column \(f.name) changed."
        default: throw DBError("Unsupported ALTER TABLE action '\(t[1])'.")
        }
        try p.alterTable(real, to: def, renames: renames); renames = [:]
        return msg
    }

    static func createIndex(_ t: [String], _ p: Project) throws -> String {
        var i = 1; var unique = false
        if t[i].uppercased() == "UNIQUE" { unique = true; i += 1 }
        guard i + 3 < t.count, t[i].uppercased() == "INDEX" else { throw DBError("CREATE INDEX name ON table (columns)") }
        let idx = unquote(t[i + 1]); guard t[i + 2].uppercased() == "ON" else { throw DBError("CREATE INDEX needs ON table (columns).") }
        let table = unquote(t[i + 3])
        guard let open = t.firstIndex(of: "("), let close = t.lastIndex(of: ")") else { throw DBError("CREATE INDEX needs a column list in parentheses.") }
        let cols = t[(open + 1)..<close].filter { $0 != "," && !["ASC", "DESC"].contains($0.uppercased()) }.map(unquote)
        guard !cols.isEmpty else { throw DBError("CREATE INDEX needs at least one column.") }
        try p.db.execute("CREATE \(unique ? "UNIQUE " : "")INDEX \(quoteIdent(idx)) ON \(quoteIdent(table)) (\(cols.map(quoteIdent).joined(separator: ", ")))")
        return "Index \(idx) created."
    }
}

/// `TRANSFORM agg SELECT … FROM … GROUP BY … PIVOT col [IN (…)]` — Access crosstab queries, expanded into conditional aggregates.
public enum AccessCrosstab {
    public static func isCrosstab(_ sql: String) -> Bool { sql.trimmingCharacters(in: .whitespacesAndNewlines).uppercased().hasPrefix("TRANSFORM") }

    public struct Parts { var aggFunc: String; var aggArg: String; var alias: String; var select: String; var pivot: String; var inList: [String]? }

    /// Splits the statement into its parts (text keywords matched outside quotes/brackets/parentheses).
    public static func parse(_ sql: String) throws -> Parts {
        var s = sql.trimmingCharacters(in: .whitespacesAndNewlines); if s.hasSuffix(";") { s.removeLast() }
        func find(_ kw: String, in text: String) -> Range<String.Index>? {
            var depth = 0; var q: Character? = nil; var i = text.startIndex
            while i < text.endIndex {
                let c = text[i]
                if let qq = q { if c == qq || (qq == "[" && c == "]") { q = nil } }
                else if c == "'" || c == "\"" || c == "[" { q = c }
                else if c == "(" { depth += 1 } else if c == ")" { depth -= 1 }
                else if depth == 0, text[i...].uppercased().hasPrefix(kw) {
                    let before = i == text.startIndex ? " " : text[text.index(before: i)]
                    let end = text.index(i, offsetBy: kw.count, limitedBy: text.endIndex) ?? text.endIndex
                    let after = end == text.endIndex ? " " : text[end]
                    if !(before.isLetter || before.isNumber || before == "_") && !(after.isLetter || after.isNumber || after == "_") { return i..<end }
                }
                i = text.index(after: i)
            }
            return nil
        }
        guard let selR = find("SELECT", in: s), let pivR = find("PIVOT", in: s) else { throw DBError("A crosstab query needs TRANSFORM … SELECT … PIVOT.") }
        let transform = String(s[s.index(s.startIndex, offsetBy: 9)..<selR.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        let body = String(s[selR.lowerBound..<pivR.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        var pivot = String(s[pivR.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        var inList: [String]? = nil
        if let inR = find("IN", in: pivot) {
            let list = String(pivot[inR.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            pivot = String(pivot[..<inR.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            let inner = list.hasPrefix("(") && list.hasSuffix(")") ? String(list.dropFirst().dropLast()) : list
            inList = inner.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "'\"")) }
        }
        // aggregate: Func(arg) [AS alias]
        var agg = transform; var alias = ""
        if let asR = find("AS", in: transform) { agg = String(transform[..<asR.lowerBound]).trimmingCharacters(in: .whitespaces); alias = String(transform[asR.upperBound...]).trimmingCharacters(in: CharacterSet(charactersIn: " []\"")) }
        guard let open = agg.firstIndex(of: "("), agg.hasSuffix(")") else { throw DBError("TRANSFORM needs an aggregate such as Sum([Amount]).") }
        let fn = String(agg[..<open]).trimmingCharacters(in: .whitespaces)
        let arg = String(agg[agg.index(after: open)..<agg.index(before: agg.endIndex)]).trimmingCharacters(in: .whitespaces)
        return Parts(aggFunc: fn, aggArg: arg, alias: alias, select: body, pivot: pivot, inList: inList)
    }

    /// Builds the expanded SQL for the given pivot values (already Access-dialect; the caller translates it).
    public static func expand(_ p: Parts, values: [String]) -> String {
        // the SELECT body: insert the pivot columns right after the select list (before FROM)
        var body = p.select
        guard let fromR = body.range(of: " FROM ", options: [.caseInsensitive]) else { return body }
        let cols = values.map { v -> String in
            let lit = "'" + v.replacingOccurrences(of: "'", with: "''") + "'"
            let arg = p.aggArg == "*" ? "1" : p.aggArg
            return "\(p.aggFunc)(CASE WHEN \(p.pivot) = \(lit) THEN \(arg) END) AS [\(v)]"
        }
        body.replaceSubrange(fromR.lowerBound..<fromR.lowerBound, with: (cols.isEmpty ? "" : ", " + cols.joined(separator: ", ")))
        return body
    }
}
