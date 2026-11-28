import Foundation

/// Name AutoCorrect: when a table is renamed, objects that refer to it by name are updated (forms, reports, queries, macros, layouts, properties).
public extension Project {
    /// Runs `body` with foreign-key enforcement off (PRAGMA foreign_keys is ignored inside a transaction, so it is switched outside it).
    func withForeignKeysOff<T>(_ body: () throws -> T) throws -> T {
        try db.execute("PRAGMA foreign_keys = OFF"); defer { _ = try? db.execute("PRAGMA foreign_keys = ON") }
        return try body()
    }
    func renameTableWithAutoCorrect(_ old: String, _ new: String) throws {
        try withForeignKeysOff { try db.transaction {
            try renameTable(old, new)
            try autoCorrectTableName(old, new)
        } }
    }

    internal func autoCorrectTableName(_ old: String, _ new: String) throws {
        func swapWord(_ s: String) -> String {      // whole-word, case-insensitive; also [Old] and "Old"
            let esc = NSRegularExpression.escapedPattern(for: old)
            return s.replacingOccurrences(of: "(?<![A-Za-z0-9_])\(esc)(?![A-Za-z0-9_])", with: NSRegularExpression.escapedTemplate(for: new), options: [.regularExpression, .caseInsensitive])
        }
        let lower = old.lowercased()
        for o in try objects(.form) {
            var f = FormDef.from(json: o.definition); var changed = false
            if f.recordSource.lowercased() == lower { f.recordSource = new; changed = true }
            for i in f.controls.indices {
                let rs = f.controls[i].rowSource
                if !rs.isEmpty, !rs.contains(";") { let n = swapWord(rs); if n != rs { f.controls[i].rowSource = n; changed = true } }
            }
            if changed { try saveObject(.form, name: o.name, definition: f.json()) }
        }
        for o in try objects(.report) {
            var r = ReportDef.from(json: o.definition)
            if r.recordSource.lowercased() == lower { r.recordSource = new; try saveObject(.report, name: o.name, definition: r.json()) }
        }
        let enc = JSONEncoder(), dec = JSONDecoder()
        for o in try objects(.query) {
            guard var q = try? dec.decode(QueryDef.self, from: Data(o.definition.utf8)) ?? (try? dec.decode(QueryDef.self, from: Data(o.definition.utf8))) else { continue }
            var changed = false
            for i in q.tables.indices where q.tables[i].lowercased() == lower { q.tables[i] = new; changed = true }
            for i in q.fields.indices where q.fields[i].table.lowercased() == lower { q.fields[i].table = new; changed = true }
            for i in q.joins.indices { if q.joins[i].leftTable.lowercased() == lower { q.joins[i].leftTable = new; changed = true }; if q.joins[i].rightTable.lowercased() == lower { q.joins[i].rightTable = new; changed = true } }
            if q.targetTable.lowercased() == lower { q.targetTable = new; changed = true }
            if let raw = q.rawSQL, !raw.isEmpty { let n = swapWord(raw); if n != raw { q.rawSQL = n; changed = true } }
            if changed, let d = try? enc.encode(q) { try saveObject(.query, name: o.name, definition: String(data: d, encoding: .utf8) ?? o.definition) }
        }
        for o in try objects(.macro) {
            var m = MacroDef.from(json: o.definition); var changed = false
            func fix(_ steps: inout [MacroStep]) {
                for i in steps.indices {
                    for (k, v) in steps[i].args where ["table", "source"].contains(k) && v.lowercased() == lower { steps[i].args[k] = new; changed = true }
                    for (k, v) in steps[i].args where ["sql", "filter", "where"].contains(k) { let n = swapWord(v); if n != v { steps[i].args[k] = n; changed = true } }
                    fix(&steps[i].children); fix(&steps[i].elseChildren)
                }
            }
            fix(&m.steps); if changed { try saveObject(.macro, name: o.name, definition: m.json()) }
        }
        // per-table settings stored by name
        for (prefix, sep) in [("dslayout:", ""), ("link:", ""), ("tprops:", ""), ("dsrules:", "")] {
            try db.execute("UPDATE _mx_layout SET key=? WHERE key=?", [.text(prefix + new + sep), .text(prefix + old + sep)])
        }
        let like = "datamacro:\(old):%"
        for r in try db.query("SELECT key FROM _mx_layout WHERE key LIKE ?", [.text(like)]).rows {
            let k = r[0].description; try db.execute("UPDATE _mx_layout SET key=? WHERE key=?", [.text("datamacro:\(new):" + k.dropFirst("datamacro:\(old):".count)), .text(k)])
        }
        // lookup fields whose row source names the table
        for t in try tableNames() {
            var def = try loadTable(t); var changed = false
            for i in def.fields.indices where !def.fields[i].lookupSource.isEmpty && !def.fields[i].lookupSource.contains(";") {
                let n = swapWord(def.fields[i].lookupSource); if n != def.fields[i].lookupSource { def.fields[i].lookupSource = n; changed = true }
            }
            if changed { try alterTable(t, to: def) }
        }
    }
}


public extension Project {
    /// Name AutoCorrect for fields: renamed fields are updated in forms, reports and queries that use the table.
    internal func autoCorrectFieldNames(table: String, renames: [String: String]) throws {
        let ren = Dictionary(uniqueKeysWithValues: renames.map { ($0.key.lowercased(), $0.value) })
        func fix(_ n: String) -> String { ren[n.lowercased()] ?? n }
        for o in try objects(.form) {
            var f = FormDef.from(json: o.definition); guard f.recordSource.lowercased() == table.lowercased() else { continue }
            var changed = false
            for i in f.controls.indices {
                let c = f.controls[i]
                if !c.field.isEmpty, !c.field.hasPrefix("="), fix(c.field) != c.field { f.controls[i].field = fix(c.field); changed = true }
                else if c.field.hasPrefix("=") { var e = c.field; for (a, b) in renames { e = e.replacingOccurrences(of: "[\(a)]", with: "[\(b)]", options: .caseInsensitive) }; if e != c.field { f.controls[i].field = e; changed = true } }
            }
            if !f.orderBy.isEmpty, fix(f.orderBy) != f.orderBy { f.orderBy = fix(f.orderBy); changed = true }
            if changed { try saveObject(.form, name: o.name, definition: f.json()) }
        }
        for o in try objects(.report) {
            var r = ReportDef.from(json: o.definition); guard r.recordSource.lowercased() == table.lowercased() else { continue }
            var changed = false
            for i in r.columns.indices where fix(r.columns[i].field) != r.columns[i].field { if r.columns[i].header == r.columns[i].field { r.columns[i].header = fix(r.columns[i].field) }; r.columns[i].field = fix(r.columns[i].field); changed = true }
            for kp in [\ReportDef.groupBy, \ReportDef.groupBy2, \ReportDef.sortBy] where fix(r[keyPath: kp]) != r[keyPath: kp] { r[keyPath: kp] = fix(r[keyPath: kp]); changed = true }
            if changed { try saveObject(.report, name: o.name, definition: r.json()) }
        }
        let enc = JSONEncoder(), dec = JSONDecoder()
        for o in try objects(.query) {
            guard var q = try? dec.decode(QueryDef.self, from: Data(o.definition.utf8)) else { continue }
            var changed = false
            for i in q.fields.indices where q.fields[i].table.lowercased() == table.lowercased() && fix(q.fields[i].field) != q.fields[i].field { q.fields[i].field = fix(q.fields[i].field); changed = true }
            for i in q.joins.indices {
                if q.joins[i].leftTable.lowercased() == table.lowercased(), fix(q.joins[i].leftField) != q.joins[i].leftField { q.joins[i].leftField = fix(q.joins[i].leftField); changed = true }
                if q.joins[i].rightTable.lowercased() == table.lowercased(), fix(q.joins[i].rightField) != q.joins[i].rightField { q.joins[i].rightField = fix(q.joins[i].rightField); changed = true }
            }
            if var raw = q.rawSQL, !raw.isEmpty {
                for (a, b) in renames {
                    let t = NSRegularExpression.escapedPattern(for: table), f = NSRegularExpression.escapedPattern(for: a)
                    raw = raw.replacingOccurrences(of: "(\\[?\(t)\\]?)\\.\\[?\(f)\\]?(?![A-Za-z0-9_])", with: "$1.\(NSRegularExpression.escapedTemplate(for: b))", options: [.regularExpression, .caseInsensitive])
                }
                if raw != q.rawSQL { q.rawSQL = raw; changed = true }
            }
            if changed, let d = try? enc.encode(q) { try saveObject(.query, name: o.name, definition: String(data: d, encoding: .utf8) ?? o.definition) }
        }
    }
}

/// Navigation Pane "Hide in this Group".
public extension Project {
    private func hiddenKey(_ k: ObjectKind, _ n: String) -> String { "hidden:\(k.rawValue):\(n)" }
    func isHidden(_ k: ObjectKind, _ n: String) -> Bool { ((try? db.scalar("SELECT COUNT(*) FROM _mx_layout WHERE key=?", [.text(hiddenKey(k, n))]).intValue) ?? 0) > 0 }
    func setHidden(_ k: ObjectKind, _ n: String, _ hidden: Bool) throws {
        if hidden { try db.execute("INSERT OR REPLACE INTO _mx_layout(key, json) VALUES(?, '1')", [.text(hiddenKey(k, n))]) }
        else { try db.execute("DELETE FROM _mx_layout WHERE key=?", [.text(hiddenKey(k, n))]) }
    }
}
