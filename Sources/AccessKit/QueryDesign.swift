import Foundation

public enum QueryType: String, Codable, CaseIterable { case select = "Select", append = "Append", update = "Update", delete = "Delete", makeTable = "Make Table", crosstab = "Crosstab" }
public enum JoinType: String, Codable, CaseIterable { case inner = "INNER JOIN", left = "LEFT JOIN", cross = "CROSS JOIN"
    public var label: String { switch self { case .inner: return "Inner"; case .left: return "Left Outer"; case .cross: return "Cross" } } }
public enum Aggregate: String, Codable, CaseIterable { case groupBy = "Group By", sum = "Sum", avg = "Avg", min = "Min", max = "Max", count = "Count", expression = "Expression", where_ = "Where" }

public struct QueryField: Codable, Equatable, Identifiable {
    public var id = UUID()
    public var table: String = ""        // empty for calculated column
    public var field: String = ""        // field name, or expression when table is empty
    public var alias: String = ""
    public var show = true
    public var sort: String = ""         // "", "ASC", "DESC"
    public var criteria: String = ""     // e.g. ">5", "= 'x'", "LIKE 'a%'", "[Enter Name]"
    public var or: [String] = []         // additional OR criteria rows
    public var aggregate: Aggregate = .groupBy
    public var updateTo: String = ""     // for Update queries
    public var crosstab: String = ""     // "Row Heading", "Column Heading", "Value"
    enum CodingKeys: String, CodingKey { case id, table, field, alias, show, sort, criteria, or, aggregate, updateTo, crosstab }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID(); table = try c.decodeIfPresent(String.self, forKey: .table) ?? ""; field = try c.decodeIfPresent(String.self, forKey: .field) ?? ""
        alias = try c.decodeIfPresent(String.self, forKey: .alias) ?? ""; show = try c.decodeIfPresent(Bool.self, forKey: .show) ?? true; sort = try c.decodeIfPresent(String.self, forKey: .sort) ?? ""
        criteria = try c.decodeIfPresent(String.self, forKey: .criteria) ?? ""; or = try c.decodeIfPresent([String].self, forKey: .or) ?? []; aggregate = try c.decodeIfPresent(Aggregate.self, forKey: .aggregate) ?? .groupBy
        updateTo = try c.decodeIfPresent(String.self, forKey: .updateTo) ?? ""; crosstab = try c.decodeIfPresent(String.self, forKey: .crosstab) ?? ""
    }
    public init(table: String = "", field: String, alias: String = "", show: Bool = true, sort: String = "", criteria: String = "", aggregate: Aggregate = .groupBy) {
        self.table = table; self.field = field; self.alias = alias; self.show = show; self.sort = sort; self.criteria = criteria; self.aggregate = aggregate
    }
}

public struct QueryJoin: Codable, Equatable { public var leftTable: String, leftField: String, rightTable: String, rightField: String; public var type: JoinType = .inner
    public init(leftTable: String, leftField: String, rightTable: String, rightField: String, type: JoinType = .inner) {
        self.leftTable = leftTable; self.leftField = leftField; self.rightTable = rightTable; self.rightField = rightField; self.type = type } }

public struct QueryDef: Codable, Equatable {
    public var type: QueryType = .select
    public var tables: [String] = []
    public var joins: [QueryJoin] = []
    public var fields: [QueryField] = []
    public var distinct = false
    public var top: Int = 0
    public var useGrouping = false     // "Totals" row visible
    public var targetTable = ""        // for Append / Make Table
    public var rawSQL: String? = nil   // SQL view override
    public var passThrough = false     // Pass-Through query: the SQL goes to the database engine (SQLite) exactly as written
    public var parameterTypes: [String: String] = [:]   // Query ▸ Parameters: name → Text / Number / Date/Time / Yes/No
    public init() {}
    enum CodingKeys: String, CodingKey { case type, tables, joins, fields, distinct, top, useGrouping, targetTable, rawSQL, parameterTypes, passThrough }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        type = try c.decodeIfPresent(QueryType.self, forKey: .type) ?? .select; tables = try c.decodeIfPresent([String].self, forKey: .tables) ?? []
        joins = try c.decodeIfPresent([QueryJoin].self, forKey: .joins) ?? []; fields = try c.decodeIfPresent([QueryField].self, forKey: .fields) ?? []
        passThrough = try c.decodeIfPresent(Bool.self, forKey: .passThrough) ?? false
        distinct = try c.decodeIfPresent(Bool.self, forKey: .distinct) ?? false; top = try c.decodeIfPresent(Int.self, forKey: .top) ?? 0
        useGrouping = try c.decodeIfPresent(Bool.self, forKey: .useGrouping) ?? false; targetTable = try c.decodeIfPresent(String.self, forKey: .targetTable) ?? ""; rawSQL = try c.decodeIfPresent(String.self, forKey: .rawSQL); parameterTypes = try c.decodeIfPresent([String: String].self, forKey: .parameterTypes) ?? [:]
    }

    /// Converts a prompted value using the declared parameter type (no declared type keeps the old behaviour: numbers are numbers, the rest text).
    public static func typedParameter(_ v: String, type: String, name: String) throws -> DBValue {
        let t = v.trimmingCharacters(in: .whitespaces)
        switch type {
        case "Text": return .text(v)
        case "Number": guard let d = Double(t.replacingOccurrences(of: ",", with: "")) else { throw DBError("'\(v)' is not a valid number for parameter [\(name)].") }; return d == d.rounded() && abs(d) < 9e15 ? .int(Int64(d)) : .real(d)
        case "Date/Time": guard let d = AccessDates.parse(t) else { throw DBError("'\(v)' is not a valid date for parameter [\(name)].") }; return .text(AccessDates.iso(d, includeTime: t.contains(":")))
        case "Yes/No": switch t.lowercased() { case "yes", "true", "1", "-1", "on": return .int(1); case "no", "false", "0", "off": return .int(0); default: throw DBError("Parameter [\(name)] must be Yes or No.") }
        default: return Double(v) != nil ? .real(Double(v)!) : .text(v)
        }
    }

    public var parameters: [String] {
        var out: [String] = []
        let all = fields.flatMap { [$0.criteria] + $0.or }
        for c in all {
            var cur = c[...]
            while let o = cur.firstIndex(of: "["), let e = cur[o...].firstIndex(of: "]") {
                let p = String(cur[cur.index(after: o)..<e]); if !out.contains(p) { out.append(p) }; cur = cur[cur.index(after: e)...]
            }
        }
        return out
    }

    func ref(_ f: QueryField) -> String { f.table.isEmpty ? f.field : "\(quoteIdent(f.table)).\(quoteIdent(f.field))" }

    /// Replace [Param] placeholders with ? and collect names in order.
    public static func bindParams(_ s: String) -> (String, [String]) {
        var out = "", names: [String] = [], i = s.startIndex
        while i < s.endIndex {
            if s[i] == "[", let e = s[i...].firstIndex(of: "]") { names.append(String(s[s.index(after: i)..<e])); out += "?"; i = s.index(after: e) }
            else { out.append(s[i]); i = s.index(after: i) }
        }
        return (out, names)
    }

    private func criteriaSQL(_ f: QueryField) -> String? {
        let all = ([f.criteria] + f.or).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if all.isEmpty { return nil }
        let col = ref(f)
        let parts = all.map { c -> String in
            let u = c.uppercased()
            if u.hasPrefix("LIKE ") || u.hasPrefix("IN ") || u.hasPrefix("BETWEEN ") || u.hasPrefix("IS ") || u.hasPrefix("NOT ") { return "\(col) \(c)" }
            if let first = c.first, "<>=".contains(first) { return "\(col) \(c)" }
            if c.hasPrefix("[") { return "\(col) = \(c)" }
            if Double(c) != nil { return "\(col) = \(c)" }
            if c.hasPrefix("'") { return "\(col) = \(c)" }
            return "\(col) = \(quoteLiteral(c))"
        }
        return parts.count == 1 ? parts[0] : "(" + parts.joined(separator: " OR ") + ")"
    }

    /// Generates SQLite SQL; parameter placeholders become `?`, returned with their names.
    public func generateSQL(knownColumns: Set<String>? = nil) throws -> (sql: String, params: [String]) {
        if let raw = rawSQL, !raw.isEmpty { if passThrough { return (raw, []) }; let r = AccessSQL.translate(AccessDML.rewrite(raw), knownColumns: knownColumns); return (r.sql, r.parameters) }
        guard !tables.isEmpty else { throw DBError("Add at least one table to the query.") }
        var sql: String
        switch type {
        case .select, .makeTable, .append: sql = try selectSQL()
        case .update:
            let sets = fields.filter { !$0.updateTo.isEmpty }
            guard !sets.isEmpty else { throw DBError("Enter an 'Update To' value for at least one field.") }
            sql = "UPDATE \(quoteIdent(tables[0])) SET " + sets.map { "\(quoteIdent($0.field)) = \($0.updateTo)" }.joined(separator: ", ")
            let w = fields.compactMap { criteriaSQL($0) }
            if !w.isEmpty { sql += " WHERE " + w.joined(separator: " AND ") }
        case .delete:
            sql = "DELETE FROM \(quoteIdent(tables[0]))"
            let w = fields.compactMap { criteriaSQL($0) }
            if !w.isEmpty { sql += " WHERE " + w.joined(separator: " AND ") }
        case .crosstab: sql = try crosstabSQL()
        }
        let r = AccessSQL.translate(sql, knownColumns: knownColumns)
        return (r.sql, r.parameters)
    }

    private func fromClause() -> String {
        var s = quoteIdent(tables[0]); var done: Set<String> = [tables[0]]
        var pending = joins
        while !pending.isEmpty {
            guard let i = pending.firstIndex(where: { done.contains($0.leftTable) || done.contains($0.rightTable) }) else { break }
            let j = pending.remove(at: i)
            let newT = done.contains(j.leftTable) ? j.rightTable : j.leftTable
            s += " \(j.type.rawValue) \(quoteIdent(newT)) ON \(quoteIdent(j.leftTable)).\(quoteIdent(j.leftField)) = \(quoteIdent(j.rightTable)).\(quoteIdent(j.rightField))"
            done.insert(newT)
        }
        for t in tables where !done.contains(t) { s += " CROSS JOIN \(quoteIdent(t))" }
        return s
    }

    private func selectSQL() throws -> String {
        let cols = fields.filter { $0.show }
        guard !cols.isEmpty || !fields.isEmpty else { throw DBError("Add at least one field to the query grid.") }
        func item(_ f: QueryField) -> String {
            var e = ref(f)
            if useGrouping {
                switch f.aggregate {
                case .sum: e = "SUM(\(e))"; case .avg: e = "AVG(\(e))"; case .min: e = "MIN(\(e))"; case .max: e = "MAX(\(e))"
                case .count: e = "COUNT(\(e))"
                default: break
                }
            }
            let a = f.alias.isEmpty ? (useGrouping && ![.groupBy, .expression, .where_].contains(f.aggregate) ? "\(f.aggregate.rawValue)Of\(f.field)" : "") : f.alias
            return a.isEmpty ? e : "\(e) AS \(quoteIdent(a))"
        }
        let shown = fields.filter { $0.show && $0.aggregate != .where_ }
        var sql = "SELECT " + (distinct ? "DISTINCT " : "") + (shown.isEmpty ? "*" : shown.map(item).joined(separator: ", "))
        sql += " FROM " + fromClause()
        var where_: [String] = [], having: [String] = []
        for f in fields { guard let c = criteriaSQL(f) else { continue }
            if useGrouping, [.sum, .avg, .min, .max, .count].contains(f.aggregate) {
                let fn = f.aggregate == .count ? "COUNT" : f.aggregate.rawValue.uppercased()
                having.append(c.replacingOccurrences(of: ref(f), with: "\(fn)(\(ref(f)))"))
            } else { where_.append(c) } }
        if !where_.isEmpty { sql += " WHERE " + where_.joined(separator: " AND ") }
        if useGrouping { let g = shown.filter { $0.aggregate == .groupBy }.map(ref); if !g.isEmpty { sql += " GROUP BY " + g.joined(separator: ", ") } }
        if !having.isEmpty { sql += " HAVING " + having.joined(separator: " AND ") }
        let ord = fields.filter { !$0.sort.isEmpty }.map { "\(f_ref($0)) \($0.sort)" }
        if !ord.isEmpty { sql += " ORDER BY " + ord.joined(separator: ", ") }
        if top > 0 { sql += " LIMIT \(top)" }
        if type == .makeTable { guard !targetTable.isEmpty else { throw DBError("Enter a table name for the Make Table query.") }
            return "CREATE TABLE \(quoteIdent(targetTable)) AS " + sql }
        if type == .append { guard !targetTable.isEmpty else { throw DBError("Choose the table to append to.") }
            return "INSERT INTO \(quoteIdent(targetTable))(" + shown.map { quoteIdent($0.alias.isEmpty ? $0.field : $0.alias) }.joined(separator: ", ") + ") " + sql }
        return sql
    }
    private func f_ref(_ f: QueryField) -> String { f.alias.isEmpty ? ref(f) : quoteIdent(f.alias) }

    /// Crosstab built with conditional aggregation. Column headings are resolved against live data.
    public var crosstabColumnValues: [String] = []
    private func crosstabSQL() throws -> String {
        guard let rowF = fields.filter({ $0.crosstab == "Row Heading" }) as [QueryField]?, !rowF.isEmpty,
              let colF = fields.first(where: { $0.crosstab == "Column Heading" }),
              let valF = fields.first(where: { $0.crosstab == "Value" }) else { throw DBError("A crosstab needs Row Heading, Column Heading and Value fields.") }
        let agg = valF.aggregate == .groupBy || valF.aggregate == .expression ? "SUM" : valF.aggregate.rawValue.uppercased()
        var cols = rowF.map { "\(ref($0))" }
        for v in crosstabColumnValues {
            cols.append("\(agg)(CASE WHEN \(ref(colF)) = \(quoteLiteral(v)) THEN \(ref(valF)) END) AS \(quoteIdent(v))")
        }
        return "SELECT " + cols.joined(separator: ", ") + " FROM " + fromClause() + " GROUP BY " + rowF.map(ref).joined(separator: ", ")
    }
}

extension Project {
    /// Every table column name (lower-cased) — lets the Access SQL translator tell `[Field]` from a `[Parameter]` prompt.
    public func knownColumnNames() -> Set<String> {
        var out = Set<String>()
        for t in (try? tableNames()) ?? [] { out.insert(t.lowercased()); for f in (try? loadTable(t))?.fields ?? [] { out.insert(f.name.lowercased()) } }
        for q in (try? objects(.query)) ?? [] { out.insert(q.name.lowercased()) }
        return out
    }
}

public final class QueryRunner {
    public let project: Project
    public init(project: Project) { self.project = project }

    /// Data-definition and TRANSFORM/PIVOT statements are handled before dialect translation.
    private func special(_ raw: String, _ parameters: [String: String]) throws -> QueryResult? {
        if AccessDDL.isDDL(raw) { let m = try AccessDDL.run(raw, project: project); return QueryResult(columns: ["Result"], rows: [[.text(m)]]) }
        if AccessCrosstab.isCrosstab(raw) { return try runCrosstab(raw, parameters) }
        return nil
    }

    func runCrosstab(_ raw: String, _ parameters: [String: String]) throws -> QueryResult {
        let parts = try AccessCrosstab.parse(raw)
        let cols = project.knownColumnNames()
        func bound(_ sql: String) throws -> (String, [DBValue]) {
            let t = AccessSQL.translate(sql, knownColumns: cols)
            return (t.sql, try t.parameters.map { n -> DBValue in
                guard let v = parameters[n] else { throw DBError("Parameter value required: [\(n)]") }
                return Double(v) != nil ? .real(Double(v)!) : .text(v) })
        }
        var values = parts.inList ?? []
        if parts.inList == nil {
            guard let fromR = parts.select.range(of: " FROM ", options: .caseInsensitive) else { throw DBError("The crosstab query needs a FROM clause.") }
            var fromPart = String(parts.select[fromR.upperBound...])
            if let g = fromPart.range(of: " GROUP BY", options: .caseInsensitive) { fromPart = String(fromPart[..<g.lowerBound]) }
            if let o = fromPart.range(of: " ORDER BY", options: .caseInsensitive) { fromPart = String(fromPart[..<o.lowerBound]) }
            let (sql, params) = try bound("SELECT DISTINCT \(parts.pivot) FROM \(fromPart) ORDER BY 1")
            values = try project.db.query(sql, params).rows.compactMap { $0.first }.filter { !$0.isNull }.map { $0.description }
        }
        let (sql, params) = try bound(AccessCrosstab.expand(parts, values: values))
        return try execute(sql: sql, params: params.isEmpty ? [] : params, alreadyTranslated: true)
    }

    public func run(_ q: QueryDef, parameters: [String: String] = [:]) throws -> QueryResult {
        var q = q
        if let raw = q.rawSQL, !raw.isEmpty, let r = try special(raw, parameters) { return r }
        if q.type == .crosstab, q.rawSQL == nil, let c = q.fields.first(where: { $0.crosstab == "Column Heading" }) {
            let r = try project.db.query("SELECT DISTINCT \(quoteIdent(c.table)).\(quoteIdent(c.field)) FROM \(quoteIdent(q.tables.first ?? c.table)) ORDER BY 1")
            q.crosstabColumnValues = r.rows.map { $0[0].description }
        }
        let (sql, names) = try q.generateSQL(knownColumns: project.knownColumnNames())
        let params = try names.map { n -> DBValue in
            guard let v = parameters[n] ?? (n.hasPrefix("Forms!") ? AccessSQL.formValueResolver?(n) : nil) else { throw DBError(n.hasPrefix("Forms!") ? "The form in \(n) is not open." : "Parameter value required: [\(n)]") }
            return try QueryDef.typedParameter(v, type: q.parameterTypes[n] ?? "", name: n)
        }
        return try execute(sql: sql, params: params)
    }

    public func execute(sql: String, params: [DBValue] = [], alreadyTranslated: Bool = false, recordHistory: Bool = true) throws -> QueryResult {
        var sql = sql, params = params
        if !alreadyTranslated { sql = AccessDML.rewrite(sql) }
        if !alreadyTranslated, params.isEmpty, let r = try special(sql, [:]) { return r }
        if !alreadyTranslated, params.isEmpty { let t = AccessSQL.translate(sql, knownColumns: project.knownColumnNames()); if t.parameters.isEmpty { sql = t.sql } }   // raw SQL typed in SQL view / Database Tools
        let r = try project.db.query(sql, params)
        if recordHistory { _ = try? project.db.execute("INSERT INTO _mx_history(sql, at) VALUES(?,?)", [.text(sql), .real(Date().timeIntervalSince1970)]) }
        return r
    }
    public func history(limit: Int = 100) throws -> [String] {
        try project.db.query("SELECT sql FROM _mx_history ORDER BY id DESC LIMIT \(limit)").rows.map { $0[0].description }
    }
    /// Validate SQL without executing it (EXPLAIN compiles the statement).
    public func validate(_ sql: String) -> String? {
        if AccessDDL.isDDL(sql) { return nil }
        if AccessCrosstab.isCrosstab(sql) { do { _ = try AccessCrosstab.parse(sql); return nil } catch { return (error as? DBError)?.message ?? "\(error)" } }
        do { _ = try project.db.query("EXPLAIN " + AccessSQL.translate(sql, knownColumns: project.knownColumnNames()).sql); return nil } catch { return (error as? DBError)?.message ?? "\(error)" }
    }
    public func explain(_ sql: String) throws -> [String] {
        try project.db.query("EXPLAIN QUERY PLAN " + AccessSQL.translate(sql, knownColumns: project.knownColumnNames()).sql).rows.map { $0.last?.description ?? "" }
    }
}
