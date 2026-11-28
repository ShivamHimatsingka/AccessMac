import Foundation

public enum FieldType: String, Codable, CaseIterable {
    case shortText = "Short Text", longText = "Long Text", integer = "Integer", bigInteger = "Big Integer"
    case decimal = "Decimal", currency = "Currency", single = "Single", double = "Double"
    case dateTime = "Date/Time", boolean = "Yes/No", autoNumber = "AutoNumber"
    case blob = "OLE Object", attachment = "Attachment", hyperlink = "Hyperlink", calculated = "Calculated"

    public var sqliteType: String {
        switch self {
        case .shortText, .longText, .dateTime, .hyperlink, .calculated: return "TEXT"
        case .integer, .bigInteger, .boolean, .autoNumber: return "INTEGER"
        case .decimal, .currency, .single, .double: return "REAL"
        case .blob, .attachment: return "BLOB"
        }
    }
    public var isNumeric: Bool { [.integer, .bigInteger, .decimal, .currency, .single, .double, .autoNumber].contains(self) }
}

public struct FieldDef: Codable, Equatable, Identifiable {
    public var id = UUID()
    public var name: String
    public var type: FieldType
    public var description: String = ""
    public var isPrimaryKey = false
    public var required = false
    public var unique = false
    public var indexed = false
    public var defaultValue: String = ""        // SQL expression/literal text
    public var validationRule: String = ""      // SQL boolean expression using the field name
    public var validationText: String = ""
    public var format: String = ""
    public var maxLength: Int = 255
    public var calculation: String = ""         // for .calculated: SQL expression (generated column)
    public var lookupSource: String = ""        // Lookup: value list "a;b;c", "Table.Field", "Table" (id, name) or a SELECT (bound column first)
    public var inputMask = ""                   // Access input mask, e.g. (000) 000-0000 or >LL00
    public var caption = ""                     // column heading shown instead of the field name
    public var decimalPlaces: Int? = nil        // Decimal Places for Single/Double/Decimal/Currency (nil = Auto)
    public var numberSize = "Long Integer"      // whole-number Field Size: Byte (0–255), Integer (16-bit), Long Integer (32-bit)
    public var allowZeroLength = true           // text fields: a typed "" is stored as an empty string (otherwise rejected)
    public var limitToList = true               // Lookup: only values from the list are accepted
    public init(name: String, type: FieldType, description: String = "", isPrimaryKey: Bool = false, required: Bool = false,
                unique: Bool = false, indexed: Bool = false, defaultValue: String = "", validationRule: String = "",
                validationText: String = "", format: String = "", calculation: String = "") {
        self.name = name; self.type = type; self.description = description; self.isPrimaryKey = isPrimaryKey
        self.required = required; self.unique = unique; self.indexed = indexed; self.defaultValue = defaultValue
        self.validationRule = validationRule; self.validationText = validationText; self.format = format; self.calculation = calculation
    }
    enum CodingKeys: String, CodingKey { case name, type, description, isPrimaryKey, required, unique, indexed, defaultValue, validationRule, validationText, format, maxLength, calculation, lookupSource, limitToList, inputMask, caption, allowZeroLength, numberSize, decimalPlaces }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name); type = try c.decode(FieldType.self, forKey: .type)
        description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        isPrimaryKey = try c.decodeIfPresent(Bool.self, forKey: .isPrimaryKey) ?? false
        required = try c.decodeIfPresent(Bool.self, forKey: .required) ?? false
        unique = try c.decodeIfPresent(Bool.self, forKey: .unique) ?? false
        indexed = try c.decodeIfPresent(Bool.self, forKey: .indexed) ?? false
        defaultValue = try c.decodeIfPresent(String.self, forKey: .defaultValue) ?? ""
        validationRule = try c.decodeIfPresent(String.self, forKey: .validationRule) ?? ""
        validationText = try c.decodeIfPresent(String.self, forKey: .validationText) ?? ""
        format = try c.decodeIfPresent(String.self, forKey: .format) ?? ""
        maxLength = try c.decodeIfPresent(Int.self, forKey: .maxLength) ?? 255
        calculation = try c.decodeIfPresent(String.self, forKey: .calculation) ?? ""
        allowZeroLength = try c.decodeIfPresent(Bool.self, forKey: .allowZeroLength) ?? true
        numberSize = try c.decodeIfPresent(String.self, forKey: .numberSize) ?? "Long Integer"
        decimalPlaces = try c.decodeIfPresent(Int.self, forKey: .decimalPlaces)
        lookupSource = try c.decodeIfPresent(String.self, forKey: .lookupSource) ?? ""; limitToList = try c.decodeIfPresent(Bool.self, forKey: .limitToList) ?? true
        inputMask = try c.decodeIfPresent(String.self, forKey: .inputMask) ?? ""; caption = try c.decodeIfPresent(String.self, forKey: .caption) ?? ""
    }
}

public enum RelationshipKind: String, Codable { case oneToOne = "One-To-One", oneToMany = "One-To-Many" }
public enum RefAction: String, Codable, CaseIterable { case none = "NO ACTION", cascade = "CASCADE", setNull = "SET NULL", restrict = "RESTRICT" }

public struct Relationship: Codable, Equatable, Identifiable {
    public var id: Int64 = 0
    public var name: String
    public var parentTable: String, parentField: String   // the "one" side
    public var childTable: String, childField: String     // the "many" side
    public var kind: RelationshipKind = .oneToMany
    public var enforceIntegrity = true
    public var cascadeUpdate = false
    public var cascadeDelete = false
    public init(name: String = "", parentTable: String, parentField: String, childTable: String, childField: String,
                kind: RelationshipKind = .oneToMany, enforceIntegrity: Bool = true, cascadeUpdate: Bool = false, cascadeDelete: Bool = false) {
        self.name = name.isEmpty ? "\(parentTable)_\(childTable)_\(childField)" : name
        self.parentTable = parentTable; self.parentField = parentField; self.childTable = childTable; self.childField = childField
        self.kind = kind; self.enforceIntegrity = enforceIntegrity; self.cascadeUpdate = cascadeUpdate; self.cascadeDelete = cascadeDelete
    }
}

public struct TableDef: Equatable {
    public var name: String
    public var fields: [FieldDef]
    public var description: String = ""
    public init(name: String, fields: [FieldDef], description: String = "") { self.name = name; self.fields = fields; self.description = description }
    public var primaryKeys: [FieldDef] { fields.filter { $0.isPrimaryKey } }
}

extension Project {
    /// Access default-value expression -> SQL usable in a column DEFAULT (double-quoted text becomes a single-quoted literal).
    static func defaultSQL(_ text: String) -> String {
        var sql = AccessSQL.translate(text.hasPrefix("=") ? String(text.dropFirst()) : text, bracketsAreColumns: true).sql
        var out = "", inSingle = false, i = sql.startIndex
        while i < sql.endIndex {
            let ch = sql[i]
            if ch == "'" { inSingle.toggle(); out.append(ch); i = sql.index(after: i); continue }
            if ch == "\"" && !inSingle, let e = sql[sql.index(after: i)...].firstIndex(of: "\"") {
                out += "'" + sql[sql.index(after: i)..<e].replacingOccurrences(of: "'", with: "''") + "'"; i = sql.index(after: e); continue
            }
            out.append(ch); i = sql.index(after: i)
        }
        sql = out; return sql
    }
}

public enum ObjectKind: String, Codable, CaseIterable {
    case table = "Tables", query = "Queries", form = "Forms", report = "Reports", macro = "Macros", module = "Modules"
    public var singular: String {
        switch self { case .table: return "Table"; case .query: return "Query"; case .form: return "Form"; case .report: return "Report"; case .macro: return "Macro"; case .module: return "Module" }
    }
}

public struct DBObject: Identifiable, Equatable {
    public var id: Int64
    public var kind: ObjectKind
    public var name: String
    public var folder: String
    public var definition: String   // JSON or source text
    public var modified: Date
}

/// Owns schema + metadata. All user objects live in a single SQLite file (the "project").
public final class Project {
    public let db: SQLiteDB
    public let url: URL
    public init(url: URL) throws {
        self.url = url
        db = try SQLiteDB(path: url.path)
        try migrate()
    }

    // MARK: migrations
    static let currentVersion = 1
    private func migrate() throws {
        let v = try db.scalar("PRAGMA user_version").intValue ?? 0
        if v < 1 {
            try db.transaction {
                try db.execute("""
                CREATE TABLE IF NOT EXISTS _mx_fields(tbl TEXT NOT NULL, ord INTEGER NOT NULL, json TEXT NOT NULL, PRIMARY KEY(tbl, ord));
                CREATE TABLE IF NOT EXISTS _mx_tables(name TEXT PRIMARY KEY, description TEXT DEFAULT '');
                CREATE TABLE IF NOT EXISTS _mx_relationships(id INTEGER PRIMARY KEY AUTOINCREMENT, json TEXT NOT NULL);
                CREATE TABLE IF NOT EXISTS _mx_objects(id INTEGER PRIMARY KEY AUTOINCREMENT, kind TEXT NOT NULL, name TEXT NOT NULL,
                    folder TEXT NOT NULL DEFAULT '', definition TEXT NOT NULL DEFAULT '', modified REAL NOT NULL, UNIQUE(kind, name));
                CREATE TABLE IF NOT EXISTS _mx_layout(key TEXT PRIMARY KEY, json TEXT NOT NULL);
                CREATE TABLE IF NOT EXISTS _mx_history(id INTEGER PRIMARY KEY AUTOINCREMENT, sql TEXT, at REAL);
                """)
                try db.execute("PRAGMA user_version = \(Project.currentVersion)")
            }
        }
    }

    // MARK: tables
    public func tableNames() throws -> [String] {
        try db.query("SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' AND name NOT LIKE '\\_mx\\_%' ESCAPE '\\' ORDER BY name COLLATE NOCASE").rows.map { $0[0].description }
    }

    public func loadTable(_ name: String) throws -> TableDef {
        let meta = try db.query("SELECT json FROM _mx_fields WHERE tbl=? ORDER BY ord", [.text(name)])
        let dec = JSONDecoder()
        var fields = try meta.rows.map { try dec.decode(FieldDef.self, from: Data($0[0].description.utf8)) }
        if fields.isEmpty {   // table created outside the app: derive from PRAGMA
            let info = try db.query("PRAGMA table_info(\(quoteIdent(name)))")
            fields = info.rows.map { r in
                let decl = r[2].description.uppercased()
                let t: FieldType = decl.contains("INT") ? (r[5].intValue ?? 0 > 0 && decl == "INTEGER" ? .autoNumber : .bigInteger)
                    : (decl.contains("REAL") || decl.contains("FLOA") || decl.contains("DOUB") || decl.contains("NUM") ? .double
                    : (decl.contains("BLOB") ? .blob : (decl.contains("DATE") || decl.contains("TIME") ? .dateTime : .shortText)))
                return FieldDef(name: r[1].description, type: t, isPrimaryKey: (r[5].intValue ?? 0) > 0, required: (r[3].intValue ?? 0) == 1)
            }
        }
        let desc = try db.scalar("SELECT description FROM _mx_tables WHERE name=?", [.text(name)]).description
        return TableDef(name: name, fields: fields, description: desc)
    }

    static func ddl(_ def: TableDef, name: String? = nil, fks: [Relationship]) throws -> String {
        guard !def.fields.isEmpty else { throw DBError("A table needs at least one field.") }
        var seen = Set<String>()
        var cols: [String] = []
        let pks = def.primaryKeys
        for f in def.fields {
            guard !f.name.trimmingCharacters(in: .whitespaces).isEmpty else { throw DBError("Field name cannot be empty.") }
            guard seen.insert(f.name.lowercased()).inserted else { throw DBError("Duplicate field name '\(f.name)'.") }
            var c = "\(quoteIdent(f.name)) \(f.type.sqliteType)"
            if f.type == .calculated {
                guard !f.calculation.isEmpty else { throw DBError("Calculated field '\(f.name)' needs an expression.") }
                c += " GENERATED ALWAYS AS (\(f.calculation)) VIRTUAL"
                cols.append(c); continue
            }
            if f.type == .autoNumber && pks.count == 1 && f.isPrimaryKey { c += " PRIMARY KEY AUTOINCREMENT" }
            else {
                if f.required || f.isPrimaryKey { c += " NOT NULL" }
                if f.unique { c += " UNIQUE" }
            }
            if !f.defaultValue.isEmpty { c += " DEFAULT (\(Project.defaultSQL(f.defaultValue)))" }
            if f.type == .boolean { c += " CHECK(\(quoteIdent(f.name)) IN (0,1) OR \(quoteIdent(f.name)) IS NULL)" }
            if !f.validationRule.isEmpty { c += " CHECK(\(quoteIdent(f.name)) IS NULL OR (\(AccessSQL.fieldRule(field: f.name, rule: f.validationRule))))" }
            cols.append(c)
        }
        let singleAutoPK = pks.count == 1 && pks[0].type == .autoNumber
        if !pks.isEmpty && !singleAutoPK { cols.append("PRIMARY KEY(" + pks.map { quoteIdent($0.name) }.joined(separator: ", ") + ")") }
        for r in fks where r.enforceIntegrity && r.childTable.lowercased() == def.name.lowercased() {
            var s = "FOREIGN KEY(\(quoteIdent(r.childField))) REFERENCES \(quoteIdent(r.parentTable))(\(quoteIdent(r.parentField)))"
            s += " ON DELETE " + (r.cascadeDelete ? "CASCADE" : "RESTRICT")
            s += " ON UPDATE " + (r.cascadeUpdate ? "CASCADE" : "RESTRICT")
            cols.append(s)
        }
        return "CREATE TABLE \(quoteIdent(name ?? def.name)) (\n  " + cols.joined(separator: ",\n  ") + "\n)"
    }

    private func saveMeta(_ def: TableDef) throws {
        try db.execute("DELETE FROM _mx_fields WHERE tbl=?", [.text(def.name)])
        let enc = JSONEncoder()
        for (i, f) in def.fields.enumerated() {
            let j = String(data: try enc.encode(f), encoding: .utf8)!
            try db.execute("INSERT INTO _mx_fields(tbl, ord, json) VALUES(?,?,?)", [.text(def.name), .int(Int64(i)), .text(j)])
        }
        try db.execute("INSERT INTO _mx_tables(name, description) VALUES(?,?) ON CONFLICT(name) DO UPDATE SET description=excluded.description", [.text(def.name), .text(def.description)])
        for f in def.fields where f.indexed && !f.unique && f.type != .calculated {
            try db.execute("CREATE INDEX IF NOT EXISTS \(quoteIdent("ix_\(def.name)_\(f.name)")) ON \(quoteIdent(def.name))(\(quoteIdent(f.name)))")
        }
    }

    public func createTable(_ def: TableDef) throws {
        guard !def.name.isEmpty, !def.name.hasPrefix("_mx_"), !def.name.hasPrefix("sqlite_") else { throw DBError("Invalid table name '\(def.name)'.") }
        if try tableNames().contains(where: { $0.lowercased() == def.name.lowercased() }) { throw DBError("Table '\(def.name)' already exists.") }
        try db.transaction {
            try db.execute(Project.ddl(def, fks: relationships()))
            try saveMeta(def)
        }
    }

    /// Rebuilds a table to apply a new design. `renames` maps old field name -> new field name.
    public func alterTable(_ oldName: String, to def: TableDef, renames: [String: String] = [:]) throws {
        try alterTableCore(oldName, to: def, renames: renames)
        if !renames.isEmpty { try autoCorrectFieldNames(table: def.name, renames: renames) }
    }
    private func alterTableCore(_ oldName: String, to def: TableDef, renames: [String: String] = [:]) throws {
        let old = try loadTable(oldName)
        try db.execute("PRAGMA foreign_keys = OFF")
        defer { _ = try? db.execute("PRAGMA foreign_keys = ON") }
        try db.transaction {
            var rels = try relationships()
            // keep relationships pointing at renamed table / fields
            for i in rels.indices {
                if rels[i].childTable == oldName { rels[i].childTable = def.name; if let n = renames[rels[i].childField] { rels[i].childField = n } }
                if rels[i].parentTable == oldName { rels[i].parentTable = def.name; if let n = renames[rels[i].parentField] { rels[i].parentField = n } }
            }
            let removed = Set(old.fields.map { $0.name }).subtracting(def.fields.map { f in renames.first(where: { $0.value == f.name })?.key ?? f.name })
            for r in rels where removed.contains(r.childField) && r.childTable == def.name || removed.contains(r.parentField) && r.parentTable == def.name {
                _ = r // relationship columns removed
            }
            rels.removeAll { r in (r.childTable == def.name && !def.fields.contains { $0.name == r.childField }) || (r.parentTable == def.name && !def.fields.contains { $0.name == r.parentField }) }
            let tmp = "_mx_tmp_\(def.name)"
            try db.execute(Project.ddl(def, name: tmp, fks: rels))
            var dst: [String] = [], src: [String] = []
            for f in def.fields where f.type != .calculated {
                let oldN = renames.first(where: { $0.value == f.name })?.key ?? f.name
                if old.fields.contains(where: { $0.name == oldN && $0.type != .calculated }) { dst.append(quoteIdent(f.name)); src.append(quoteIdent(oldN)) }
            }
            if !dst.isEmpty { try db.execute("INSERT INTO \(quoteIdent(tmp))(\(dst.joined(separator: ","))) SELECT \(src.joined(separator: ",")) FROM \(quoteIdent(oldName))") }
            try db.execute("DROP TABLE \(quoteIdent(oldName))")
            try db.execute("ALTER TABLE \(quoteIdent(tmp)) RENAME TO \(quoteIdent(def.name))")
            try db.execute("DELETE FROM _mx_fields WHERE tbl=?", [.text(oldName)])
            try db.execute("DELETE FROM _mx_tables WHERE name=?", [.text(oldName)])
            try saveMeta(def)
            try db.execute("DELETE FROM _mx_relationships")
            for r in rels { try insertRelationship(r) }
            if def.name != oldName {      // a renamed parent table: the child tables' FOREIGN KEY clauses must name the new table
                for child in Set(rels.filter { $0.parentTable == def.name && $0.childTable != def.name }.map(\.childTable)) { try rebuildTableInPlace(child) }
            }
            let fkErrors = try db.query("PRAGMA foreign_key_check").rows
            if !fkErrors.isEmpty { throw DBError("Existing data violates a relationship (\(fkErrors.count) orphaned rows).") }
        }
    }

    public func renameTable(_ old: String, _ new: String) throws {
        var def = try loadTable(old); def.name = new
        try alterTable(old, to: def)
    }

    public func dropTable(_ name: String) throws {
        let used = try relationships().filter { $0.parentTable == name && $0.childTable != name }
        if !used.isEmpty { throw DBError("Table '\(name)' is the parent in relationship with '\(used[0].childTable)'. Delete the relationship first.") }
        try db.transaction {
            try db.execute("DROP TABLE \(quoteIdent(name))")
            try db.execute("DELETE FROM _mx_fields WHERE tbl=?", [.text(name)])
            try db.execute("DELETE FROM _mx_tables WHERE name=?", [.text(name)])
            try db.execute("DELETE FROM _mx_objects WHERE kind=? AND name=?", [.text(ObjectKind.table.rawValue), .text(name)])
            try db.execute("DELETE FROM _mx_relationships WHERE json LIKE ?", [.text("%\"childTable\":\"\(name)\"%")])
        }
    }

    // MARK: relationships
    public func relationships() throws -> [Relationship] {
        let dec = JSONDecoder()
        return try db.query("SELECT id, json FROM _mx_relationships ORDER BY id").rows.map {
            var r = try dec.decode(Relationship.self, from: Data($0[1].description.utf8)); r.id = $0[0].intValue ?? 0; return r
        }
    }
    private func insertRelationship(_ r: Relationship) throws {
        let j = String(data: try JSONEncoder().encode(r), encoding: .utf8)!
        try db.execute("INSERT INTO _mx_relationships(json) VALUES(?)", [.text(j)])
    }

    /// Adds a relationship and enforces it in the database by rebuilding the child table with a FOREIGN KEY.
    public func addRelationship(_ r: Relationship) throws {
        let parent = try loadTable(r.parentTable), child = try loadTable(r.childTable)
        guard parent.fields.contains(where: { $0.name == r.parentField }) else { throw DBError("Field '\(r.parentField)' not found in \(r.parentTable).") }
        guard child.fields.contains(where: { $0.name == r.childField }) else { throw DBError("Field '\(r.childField)' not found in \(r.childTable).") }
        let pf = parent.fields.first { $0.name == r.parentField }!
        guard pf.isPrimaryKey || pf.unique else { throw DBError("'\(r.parentTable).\(r.parentField)' must be a primary key or unique to be the 'one' side.") }
        var rel = r
        if r.kind == .oneToOne, let i = child.fields.firstIndex(where: { $0.name == r.childField }) {
            var c2 = child; c2.fields[i].unique = true
            try alterTable(child.name, to: c2)
        }
        try db.transaction { try insertRelationship(rel) }
        do { try rebuildForRelationships(child.name) }
        catch { try db.execute("DELETE FROM _mx_relationships WHERE id=(SELECT MAX(id) FROM _mx_relationships)"); throw error }
        rel.id = try db.scalar("SELECT MAX(id) FROM _mx_relationships").intValue ?? 0
    }

    public func deleteRelationship(id: Int64) throws {
        guard let r = try relationships().first(where: { $0.id == id }) else { return }
        try db.execute("DELETE FROM _mx_relationships WHERE id=?", [.int(id)])
        try rebuildForRelationships(r.childTable)
    }

    /// Re-creates a table from its saved design (with current relationships) — no pragma / transaction handling; call inside one.
    private func rebuildTableInPlace(_ table: String) throws {
        let def = try loadTable(table); let tmp = "_mx_tmp_\(table)"
        try db.execute(Project.ddl(def, name: tmp, fks: relationships()))
        let cols = def.fields.filter { $0.type != .calculated }.map { quoteIdent($0.name) }.joined(separator: ",")
        try db.execute("INSERT INTO \(quoteIdent(tmp))(\(cols)) SELECT \(cols) FROM \(quoteIdent(table))")
        try db.execute("DROP TABLE \(quoteIdent(table))")
        try db.execute("ALTER TABLE \(quoteIdent(tmp)) RENAME TO \(quoteIdent(table))")
        for f in def.fields where f.indexed && !f.unique { try db.execute("CREATE INDEX IF NOT EXISTS \(quoteIdent("ix_\(table)_\(f.name)")) ON \(quoteIdent(table))(\(quoteIdent(f.name)))") }
    }
    private func rebuildForRelationships(_ table: String) throws {
        let def = try loadTable(table)
        try db.execute("PRAGMA foreign_keys = OFF")
        defer { _ = try? db.execute("PRAGMA foreign_keys = ON") }
        try db.transaction {
            let tmp = "_mx_tmp_\(table)"
            try db.execute(Project.ddl(def, name: tmp, fks: relationships()))
            let cols = def.fields.filter { $0.type != .calculated }.map { quoteIdent($0.name) }.joined(separator: ",")
            try db.execute("INSERT INTO \(quoteIdent(tmp))(\(cols)) SELECT \(cols) FROM \(quoteIdent(table))")
            try db.execute("DROP TABLE \(quoteIdent(table))")
            try db.execute("ALTER TABLE \(quoteIdent(tmp)) RENAME TO \(quoteIdent(table))")
            for f in def.fields where f.indexed && !f.unique { try db.execute("CREATE INDEX IF NOT EXISTS \(quoteIdent("ix_\(table)_\(f.name)")) ON \(quoteIdent(table))(\(quoteIdent(f.name)))") }
            if !(try db.query("PRAGMA foreign_key_check").rows.isEmpty) { throw DBError("Existing records violate this relationship (orphaned rows). Fix the data or turn off 'Enforce Referential Integrity'.") }
        }
    }

    // MARK: saved objects (queries, forms, reports, macros, modules)
    public func objects(_ kind: ObjectKind) throws -> [DBObject] {
        if kind == .table {
            let folders = Dictionary(uniqueKeysWithValues: try db.query("SELECT name, folder FROM _mx_objects WHERE kind=?", [.text(ObjectKind.table.rawValue)]).rows.map { ($0[0].description, $0[1].description) })
            return try tableNames().map { DBObject(id: 0, kind: .table, name: $0, folder: folders[$0] ?? "", definition: "", modified: Date(timeIntervalSince1970: 0)) }
        }
        return try db.query("SELECT id,kind,name,folder,definition,modified FROM _mx_objects WHERE kind=? ORDER BY name COLLATE NOCASE", [.text(kind.rawValue)]).rows.map {
            DBObject(id: $0[0].intValue ?? 0, kind: kind, name: $0[2].description, folder: $0[3].description, definition: $0[4].description, modified: Date(timeIntervalSince1970: $0[5].doubleValue ?? 0))
        }
    }
    public func saveObject(_ kind: ObjectKind, name: String, definition: String, folder: String? = nil) throws {
        guard !name.isEmpty else { throw DBError("Object name cannot be empty.") }
        try db.execute("""
            INSERT INTO _mx_objects(kind,name,folder,definition,modified) VALUES(?,?,?,?,?)
            ON CONFLICT(kind,name) DO UPDATE SET definition=excluded.definition, modified=excluded.modified\(folder != nil ? ", folder=excluded.folder" : "")
            """, [.text(kind.rawValue), .text(name), .text(folder ?? ""), .text(definition), .real(Date().timeIntervalSince1970)])
    }
    public func object(_ kind: ObjectKind, _ name: String) throws -> DBObject? { try objects(kind).first { $0.name == name } }
    public func renameObject(_ kind: ObjectKind, _ old: String, _ new: String) throws {
        if kind == .table { try renameTableWithAutoCorrect(old, new); return }
        try db.execute("UPDATE _mx_objects SET name=?, modified=? WHERE kind=? AND name=?", [.text(new), .real(Date().timeIntervalSince1970), .text(kind.rawValue), .text(old)])
    }
    public func deleteObject(_ kind: ObjectKind, _ name: String) throws {
        if kind == .table { try dropTable(name); return }
        try db.execute("DELETE FROM _mx_objects WHERE kind=? AND name=?", [.text(kind.rawValue), .text(name)])
    }
    public func duplicateObject(_ kind: ObjectKind, _ name: String) throws {
        let copy = "Copy of \(name)"
        if kind == .table {
            var def = try loadTable(name); def.name = copy
            try createTable(def)
            let cols = def.fields.filter { $0.type != .calculated }.map { quoteIdent($0.name) }.joined(separator: ",")
            try db.execute("INSERT INTO \(quoteIdent(copy))(\(cols)) SELECT \(cols) FROM \(quoteIdent(name))")
            return
        }
        guard let o = try object(kind, name) else { return }
        try saveObject(kind, name: copy, definition: o.definition, folder: o.folder)
    }
    public func setFolder(_ kind: ObjectKind, _ name: String, folder: String) throws {
        if kind == .table {
            try db.execute("INSERT INTO _mx_objects(kind,name,folder,definition,modified) VALUES(?,?,?,'',?) ON CONFLICT(kind,name) DO UPDATE SET folder=excluded.folder", [.text(kind.rawValue), .text(name), .text(folder), .real(Date().timeIntervalSince1970)])
            return
        }
        try db.execute("UPDATE _mx_objects SET folder=? WHERE kind=? AND name=?", [.text(folder), .text(kind.rawValue), .text(name)])
    }
}


public extension FieldDef {
    /// The text a datasheet shows for a numeric value: Decimal Places and Format honoured (named formats or custom pictures such as `#,##0.0`).
    func displayNumber(_ v: DBValue) -> String? {
        guard let d = v.doubleValue else { return nil }
        let named = ["Fixed", "Standard", "Percent", "Scientific", "Currency", "Euro", "General Number"]
        let fmt = named.first { $0.lowercased() == format.lowercased() } ?? format
        if type == .currency {
            if !format.isEmpty && !named.contains(fmt) { return AccessFormat.format(.real(d), format) }
            return NumberFormat.apply(String(d), format: fmt == "Euro" ? "Euro" : "Currency", decimals: decimalPlaces ?? 2)
        }
        if let dp = decimalPlaces { return NumberFormat.apply(String(d), format: format.isEmpty || !named.contains(fmt) ? "Fixed" : fmt, decimals: dp) }
        if format.isEmpty || fmt == "General Number" { return nil }
        if named.contains(fmt) { return NumberFormat.apply(String(d), format: fmt, decimals: nil) }
        return AccessFormat.format(.real(d), format)
    }
}
