import Foundation

public struct SortSpec: Equatable { public var field: String; public var ascending: Bool
    public init(field: String, ascending: Bool = true) { self.field = field; self.ascending = ascending } }

/// Record-level operations for a single table (datasheet / form binding).
public final class TableData {
    public let project: Project
    public let table: String
    public private(set) var def: TableDef
    public var filter: String = ""        // SQL WHERE fragment (Filter By Selection / Advanced Filter)
    public var sorts: [SortSpec] = []
    public var search: String = ""

    private var dataMacros: [String: MacroDef] = [:]
    private var tableProps = TableProperties()
    /// Set when this table is linked to an external file (read-only).
    public var linked: LinkInfo? { LinkedTables.info(project, table) }
    private func guardLinked() throws {
        if !LinkedTables.refreshing, let l = linked, l.writable != true { throw DBError("'\(table)' is a linked table and can't be edited. Change the source file (\((l.path as NSString).lastPathComponent)) and refresh the link.") }
    }
    public init(project: Project, table: String) throws {
        self.project = project; self.table = table; self.def = try project.loadTable(table)
        tableProps = project.tableProperties(table)
        for e in Project.dataMacroEvents { if let m = project.dataMacro(table: table, event: e) { dataMacros[e] = m } }
    }
    private func fetchRow(_ rowid: Int64) -> [String: String] {
        guard let r = try? project.db.query("SELECT * FROM \(quoteIdent(table)) WHERE rowid=?", [.int(rowid)]), let row = r.rows.first else { return [:] }
        var out: [String: String] = [:]; for (i, c) in r.columns.enumerated() { out[c] = row[i].description }; return out
    }
    /// Runs a table-event data macro; returns the SetField results.
    private func runDataMacro(_ event: String, new: [String: String], old: [String: String]?) throws -> [String: String] {
        guard let m = dataMacros[event] else { return [:] }
        let eng = MacroEngine(project: project, host: nil)
        var rec = new.isEmpty ? (old ?? [:]) : new; for (k, v) in old ?? [:] { rec["Old." + k] = v }
        eng.record = rec
        try eng.run(m)
        return eng.fieldWrites
    }
    public func reloadDef() throws { def = try project.loadTable(table) }

    public var columns: [String] { def.fields.map { $0.name } }

    private func whereClause() -> (String, [DBValue]) {
        var parts: [String] = []; var params: [DBValue] = []
        if !filter.trimmingCharacters(in: .whitespaces).isEmpty { parts.append("(\(filter))") }
        if !search.isEmpty {
            let like = def.fields.map { "CAST(\(quoteIdent($0.name)) AS TEXT) LIKE ?" }.joined(separator: " OR ")
            parts.append("(\(like))"); params += def.fields.map { _ in .text("%\(search)%") }
        }
        return (parts.isEmpty ? "" : " WHERE " + parts.joined(separator: " AND "), params)
    }

    public func count() throws -> Int {
        let (w, p) = whereClause()
        return Int(try project.db.scalar("SELECT COUNT(*) FROM \(quoteIdent(table))\(w)", p).intValue ?? 0)
    }

    /// Aggregate (SUM/AVG/COUNT/MIN/MAX) over the currently filtered/searched rows, for the datasheet Totals row.
    public func aggregate(_ fn: String, field: String) throws -> DBValue {
        let allowed = ["SUM", "AVG", "COUNT", "MIN", "MAX"]; guard allowed.contains(fn.uppercased()) else { throw DBError("Unknown total function") }
        guard def.fields.contains(where: { $0.name == field }) else { throw DBError("Unknown field") }
        let (w, p) = whereClause()
        return try project.db.scalar("SELECT \(fn.uppercased())(\(quoteIdent(field))) FROM \(quoteIdent(table))\(w)", p)
    }

    /// Returns rows as [rowid] + field values.
    public func fetch(offset: Int = 0, limit: Int = 1000) throws -> (ids: [Int64], rows: [[DBValue]]) {
        let (w, p) = whereClause()
        var order = ""
        if !sorts.isEmpty { order = " ORDER BY " + sorts.map { "\(quoteIdent($0.field)) \($0.ascending ? "ASC" : "DESC")" }.joined(separator: ", ") }
        let cols = def.fields.map { quoteIdent($0.name) }.joined(separator: ", ")
        let r = try project.db.query("SELECT rowid, \(cols) FROM \(quoteIdent(table))\(w)\(order) LIMIT \(limit) OFFSET \(offset)", p)
        return (r.rows.map { $0[0].intValue ?? 0 }, r.rows.map { Array($0.dropFirst()) })
    }

    // MARK: validation
    /// Convert user text to a DBValue appropriate for the field, or throw a friendly error.
    public func coerce(_ text: String, for f: FieldDef) throws -> DBValue {
        var t = text.trimmingCharacters(in: .whitespaces)
        if !t.isEmpty, !f.lookupSource.isEmpty, f.type != .calculated {       // Lookup field: accept a stored value or its displayed text
            let opts = project.lookupOptions(f)
            if !opts.isEmpty {
                if let o = opts.first(where: { $0.value == t }) ?? opts.first(where: { $0.display.caseInsensitiveCompare(t) == .orderedSame }) { t = o.value }
                else if f.limitToList { throw DBError("The text you entered isn't an item in the list.\n\nSelect an item from the list, or enter text that matches one of the listed items.") }
            }
        }
        if t == "\"\"", [.shortText, .longText, .hyperlink].contains(f.type) {      // typing "" enters a zero-length string
            if f.allowZeroLength { return .text("") }
            throw DBError("The field '\(f.name)' cannot contain a zero-length string.")
        }
        if t.isEmpty {
            if f.required && f.type != .autoNumber { throw DBError("Field '\(f.name)' cannot contain a Null value because the Required property is set to True.") }
            return .null
        }
        if !t.isEmpty, !f.inputMask.isEmpty, f.type == .shortText || f.type == .hyperlink {
            guard let m = InputMask.apply(t, mask: f.inputMask) else { throw DBError("The value you entered doesn't match the format specified by the InputMask property of '\(f.name)' (\(f.inputMask)).") }
            t = m
        }
        switch f.type {
        case .integer, .bigInteger, .autoNumber:
            guard let v = Int64(t) else { throw DBError("The value '\(t)' isn't valid for field '\(f.name)' (whole number expected).") }
            if f.type == .integer {
                let (lo, hi, label): (Int64, Int64, String) = f.numberSize == "Byte" ? (0, 255, "Byte (0 to 255)") : (f.numberSize == "Integer" ? (-32768, 32767, "Integer (-32,768 to 32,767)") : (-2147483648, 2147483647, "Long Integer"))
                if v < lo || v > hi { throw DBError("The value \(v) is out of range for '\(f.name)' (Field Size \(label)).") }
            }
            return .int(v)
        case .decimal, .currency, .single, .double:
            let cleaned = t.replacingOccurrences(of: "$", with: "").replacingOccurrences(of: ",", with: "")
            guard let v = Double(cleaned) else { throw DBError("The value '\(t)' isn't valid for field '\(f.name)' (number expected).") }
            return .real(v)
        case .boolean:
            switch t.lowercased() {
            case "yes", "true", "1", "-1", "on", "y": return .int(1)
            case "no", "false", "0", "off", "n": return .int(0)
            default: throw DBError("'\(f.name)' accepts Yes/No only.")
            }
        case .dateTime:
            if DateParsing.parse(t) == nil { throw DBError("The value '\(t)' isn't a valid date/time for field '\(f.name)'.") }
            return .text(DateParsing.parse(t)!)
        case .shortText:
            if t.count > f.maxLength && f.maxLength > 0 { throw DBError("Text too long for '\(f.name)' (max \(f.maxLength) characters).") }
            return .text(f.inputMask.isEmpty ? text : t)
        default: return .text(text)
        }
    }

    private func friendly(_ e: Error, field: FieldDef? = nil) -> Error {
        guard let d = e as? DBError else { return e }
        let m = d.message
        if m.contains("CHECK constraint") {
            if let f = def.fields.first(where: { !$0.validationRule.isEmpty && m.contains($0.name) }) {
                return DBError(f.validationText.isEmpty ? "Validation rule violated for field '\(f.name)': \(f.validationRule)" : f.validationText)
            }
            return DBError("A validation rule was violated. (\(m))")
        }
        if m.contains("FOREIGN KEY") { return DBError("You cannot add or change a record because a related record is required in another table (referential integrity).") }
        if m.contains("UNIQUE constraint") { return DBError("The changes you requested to the table were not successful because they would create duplicate values in a unique/primary key field.") }
        if m.contains("NOT NULL constraint") { return DBError("A required field cannot contain a Null value.") }
        return e
    }

    // MARK: edits
    @discardableResult
    public func insert(_ values: [String: String]) throws -> Int64 {
        if !dataMacros.isEmpty || !tableProps.validationRule.isEmpty { return try project.db.transaction { try insertCore(values) } }
        return try insertCore(values)
    }
    private func insertCore(_ values0: [String: String]) throws -> Int64 {
        try guardLinked()
        var values = values0
        for (k, v) in try runDataMacro("BeforeChange", new: values, old: nil) { values[k] = v }
        var cols: [String] = [], params: [DBValue] = []
        for f in def.fields where f.type != .calculated {
            if let t = values[f.name] { cols.append(quoteIdent(f.name)); params.append(try coerce(t, for: f)) }
            else if f.required && f.defaultValue.isEmpty && f.type != .autoNumber { throw DBError("Field '\(f.name)' cannot contain a Null value because the Required property is set to True.") }
        }
        let sql = cols.isEmpty ? "INSERT INTO \(quoteIdent(table)) DEFAULT VALUES"
            : "INSERT INTO \(quoteIdent(table))(\(cols.joined(separator: ","))) VALUES(\(cols.map { _ in "?" }.joined(separator: ",")))"
        do { try project.db.execute(sql, params.isEmpty ? [] : params); if params.isEmpty { /* no params path ok */ } }
        catch { throw friendly(error) }
        let newID = project.db.lastInsertRowID
        LinkedTables.markDirty(project, table)
        try project.checkTableRule(table, rowid: newID, props: tableProps)
        _ = try runDataMacro("AfterInsert", new: fetchRow(newID), old: nil)
        return newID
    }

    public func update(rowid: Int64, field: String, text: String) throws {
        if !dataMacros.isEmpty || !tableProps.validationRule.isEmpty { try project.db.transaction { try updateCore(rowid: rowid, field: field, text: text) }; return }
        try updateCore(rowid: rowid, field: field, text: text)
    }
    private func updateCore(rowid: Int64, field: String, text: String) throws {
        try guardLinked()
        let old = dataMacros.isEmpty ? [:] : fetchRow(rowid)
        var newRow = old; newRow[field] = text
        let writes = try runDataMacro("BeforeChange", new: newRow, old: old)
        defer { }
        guard let f = def.fields.first(where: { $0.name == field }) else { throw DBError("Unknown field \(field)") }
        guard f.type != .calculated else { throw DBError("'\(field)' is a calculated field and can't be edited.") }
        let v = try coerce(text, for: f)
        do { try project.db.execute("UPDATE \(quoteIdent(table)) SET \(quoteIdent(field))=? WHERE rowid=?", [v, .int(rowid)]) }
        catch { throw friendly(error) }
        for (k, val) in writes where k != field {        // SetField from a BeforeChange macro
            guard let wf = def.fields.first(where: { $0.name == k }), wf.type != .calculated else { continue }
            do { try project.db.execute("UPDATE \(quoteIdent(table)) SET \(quoteIdent(k))=? WHERE rowid=?", [try coerce(val, for: wf), .int(rowid)]) } catch { throw friendly(error) }
        }
        try project.checkTableRule(table, rowid: rowid, props: tableProps)
        LinkedTables.markDirty(project, table)
        if !dataMacros.isEmpty { _ = try runDataMacro("AfterUpdate", new: fetchRow(rowid), old: old) }
    }

    public func delete(rowids: [Int64]) throws {
        try guardLinked()
        do {
            try project.db.transaction {
                for id in rowids {
                    let old = dataMacros.isEmpty ? [:] : fetchRow(id)
                    _ = try runDataMacro("BeforeDelete", new: [:], old: old)
                    try project.db.execute("DELETE FROM \(quoteIdent(table)) WHERE rowid=?", [.int(id)])
                    _ = try runDataMacro("AfterDelete", new: [:], old: old)
                }
            }
            LinkedTables.markDirty(project, table)
        } catch { throw friendly(error) }
    }

    public func findReplace(find: String, replace: String, field: String?, matchCase: Bool = false) throws -> Int {
        var n = 0
        let targets = def.fields.filter { ($0.type == .shortText || $0.type == .longText || $0.type == .hyperlink) && (field == nil || $0.name == field) }
        try project.db.transaction {
            for f in targets {
                let col = quoteIdent(f.name)
                let cond = matchCase ? "instr(\(col), ?) > 0" : "instr(lower(\(col)), lower(?)) > 0"
                let rows = try project.db.query("SELECT rowid, \(col) FROM \(quoteIdent(table)) WHERE \(cond)", [.text(find)]).rows
                for r in rows {
                    let old = r[1].description
                    let new = matchCase ? old.replacingOccurrences(of: find, with: replace) : old.replacingOccurrences(of: find, with: replace, options: .caseInsensitive)
                    try project.db.execute("UPDATE \(quoteIdent(table)) SET \(col)=? WHERE rowid=?", [.text(new), r[0]]); n += 1
                }
            }
        }
        return n
    }
}

public enum DateParsing {
    static let fmts = ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd", "M/d/yyyy", "M/d/yyyy HH:mm", "MM/dd/yyyy", "d MMM yyyy", "MMM d, yyyy"]
    public static func parse(_ s: String) -> String? {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = .current
        for fmt in fmts {
            f.dateFormat = fmt
            if let d = f.date(from: s) {
                let hasTime = fmt.contains("HH")
                let o = DateFormatter(); o.locale = f.locale; o.timeZone = .current
                o.dateFormat = hasTime ? "yyyy-MM-dd HH:mm:ss" : "yyyy-MM-dd"
                return o.string(from: d)
            }
        }
        return nil
    }
}


/// A Lookup field choice: `value` is what is stored, `display` what the datasheet shows (they differ for Table/Query lookups with an ID column).
public struct LookupOption: Equatable { public var value: String; public var display: String
    public init(value: String, display: String) { self.value = value; self.display = display } }

extension Project {
    /// The choices of a Lookup field (Row Source): a value list, `Table.Field`, a table (first column bound, second displayed) or a SELECT.
    public func lookupOptions(_ f: FieldDef, limit: Int = 2000) -> [LookupOption] {
        let src = f.lookupSource.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !src.isEmpty else { return [] }
        func rows(_ sql: String) -> [LookupOption] {
            let t = AccessSQL.translate(sql, knownColumns: knownColumnNames())
            guard t.parameters.isEmpty, let r = try? db.query(t.sql + (t.sql.uppercased().contains(" LIMIT ") ? "" : " LIMIT \(limit)")) else { return [] }
            return r.rows.compactMap { row in
                guard let v = row.first, !v.isNull else { return nil }
                return LookupOption(value: v.description, display: row.count > 1 ? row[1].description : v.description) }
        }
        if src.uppercased().hasPrefix("SELECT") { return rows(src) }
        if src.contains(";") {
            return src.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }.filter { !$0.isEmpty }.map { LookupOption(value: $0, display: $0) }
        }
        let names = (try? tableNames()) ?? []
        if src.contains("."), case let parts = src.split(separator: ".", maxSplits: 1).map(String.init), let t = names.first(where: { $0.caseInsensitiveCompare(parts[0]) == .orderedSame }) {
            return rows("SELECT DISTINCT \(quoteIdent(parts[1])) FROM \(quoteIdent(t)) WHERE \(quoteIdent(parts[1])) IS NOT NULL ORDER BY 1")
        }
        if let t = names.first(where: { $0.caseInsensitiveCompare(src) == .orderedSame }), let d = try? loadTable(t) {
            let cols = d.fields.prefix(2).map { quoteIdent($0.name) }
            return rows("SELECT \(cols.joined(separator: ", ")) FROM \(quoteIdent(t)) ORDER BY \(cols.last ?? "1")")
        }
        return []
    }
}
