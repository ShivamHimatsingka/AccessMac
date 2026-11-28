import Foundation

/// A table linked to an external source file (Access "Linked Table Manager"). The data is read from the source when the table is
/// linked and whenever it is refreshed; linked tables are read-only here — change the source file and refresh.
public struct LinkInfo: Codable, Equatable {
    public var path: String
    public var kind: String          // csv, tsv, xlsx, json, xml, sqlite
    public var source: String        // sqlite: table name in the source database
    public var refreshed: Double     // seconds since 1970
    public var rows: Int
    public var writable: Bool? = nil       // Access back-end links: edits are written through to the source database
    public init(path: String, kind: String, source: String = "", refreshed: Double = Date().timeIntervalSince1970, rows: Int = 0, writable: Bool? = nil) { self.path = path; self.kind = kind; self.source = source; self.refreshed = refreshed; self.rows = rows; self.writable = writable }
}

public enum LinkedTables {
    nonisolated(unsafe) static var refreshing = false
    static func key(_ t: String) -> String { "link:\(t)" }

    public static func info(_ p: Project, _ table: String) -> LinkInfo? {
        guard let j = try? p.db.scalar("SELECT json FROM _mx_layout WHERE key=?", [.text(key(table))]), !j.isNull else { return nil }
        return try? JSONDecoder().decode(LinkInfo.self, from: Data(j.description.utf8))
    }
    public static func all(_ p: Project) -> [String: LinkInfo] {
        guard let r = try? p.db.query("SELECT key, json FROM _mx_layout WHERE key LIKE 'link:%'") else { return [:] }
        var out: [String: LinkInfo] = [:]
        for row in r.rows { if let i = try? JSONDecoder().decode(LinkInfo.self, from: Data(row[1].description.utf8)) { out[String(row[0].description.dropFirst(5))] = i } }
        return out
    }
    static func save(_ p: Project, _ table: String, _ i: LinkInfo) throws {
        try p.db.execute("INSERT OR REPLACE INTO _mx_layout(key, json) VALUES(?,?)", [.text(key(table)), .text(String(data: try JSONEncoder().encode(i), encoding: .utf8) ?? "{}")])
    }
    public static func unlink(_ p: Project, _ table: String) throws { try p.db.execute("DELETE FROM _mx_layout WHERE key=?", [.text(key(table))]) }
    public static func sourceChanged(_ i: LinkInfo) -> Bool {
        guard let m = (try? FileManager.default.attributesOfItem(atPath: i.path))?[.modificationDate] as? Date else { return false }
        return m.timeIntervalSince1970 > i.refreshed
    }

    /// Reads another Access database (.accdb/.mdb) into a throw-away working copy; returns its table names and the copy's path.
    static func accessSnapshot(_ url: URL) throws -> ([String], URL) {
        guard AccessBridge.isAvailable else { throw DBError(AccessBridge.missingReason) }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("linksnap-\(UUID().uuidString).sqlite")
        let tp = try Project(url: tmp)
        let res = try AccessBridge.importFile(project: tp, url: url)
        return (res.tables, tmp)
    }
    /// Lists the tables of an Access database (for the link dialog).
    public static func accessTables(_ url: URL) throws -> [String] {
        let (names, tmp) = try accessSnapshot(url); try? FileManager.default.removeItem(at: tmp); return names
    }

    /// Lists the tables of a SQLite file (for the link dialog).
    public static func sqliteTables(_ url: URL) throws -> [String] {
        let db = try SQLiteDB(path: url.path, readOnly: true)
        return try db.query("SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' AND name NOT LIKE '\\_mx\\_%' ESCAPE '\\' ORDER BY name").rows.map { $0[0].description }
    }

    static func read(_ i: LinkInfo) throws -> (headers: [String], rows: [[String]]) {
        let url = URL(fileURLWithPath: i.path)
        guard FileManager.default.fileExists(atPath: i.path) else { throw DBError("The source file '\(url.lastPathComponent)' was not found.") }
        switch i.kind {
        case "csv", "tsv":
            let all = CSV.parse(try String(contentsOf: url, encoding: .utf8), delimiter: i.kind == "tsv" ? "\t" : ",")
            guard let h = all.first else { throw DBError("The file is empty.") }
            let n = all.map(\.count).max() ?? h.count; var headers = h.map(ImportExport.sanitizeName); while headers.count < n { headers.append("Field\(headers.count + 1)") }
            return (headers, Array(all.dropFirst()))
        case "xlsx":
            let all = try ImportExport.readXLSX(url: url, sheet: i.source.isEmpty ? nil : i.source); guard let h = all.first else { throw DBError("The worksheet is empty.") }
            return (h.map(ImportExport.sanitizeName), all.dropFirst().map { r in (0..<h.count).map { r.indices.contains($0) ? r[$0] : "" } })
        case "xml": let r = try ImportExport.parseXML(url: url); return (r.headers.map(ImportExport.sanitizeName), r.rows)
        case "json":
            guard let arr = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [[String: Any]], !arr.isEmpty else { throw DBError("The JSON file must contain an array of objects.") }
            var h: [String] = []; for o in arr { for k in o.keys.sorted() where !h.contains(k) { h.append(k) } }
            return (h.map(ImportExport.sanitizeName), arr.map { o in h.map { k in o[k].map { "\($0)" } ?? "" } })
        case "sqlite":
            let db = try SQLiteDB(path: url.path, readOnly: true); let r = try db.query("SELECT * FROM \(quoteIdent(i.source))")
            return (r.columns.map(ImportExport.sanitizeName), r.rows.map { $0.map(\.description) })
        case "access":
            let (_, db) = try accessSnapshot(url); defer { try? FileManager.default.removeItem(atPath: db.path) }
            let r = try Project(url: db).db.query("SELECT * FROM \(quoteIdent(i.source))")
            return (r.columns.map(ImportExport.sanitizeName), r.rows.map { $0.map { $0.isNull ? "" : $0.description } })
        default: throw DBError("Unsupported link type '\(i.kind)'.")
        }
    }

    /// Creates `table` from the source and records the link.
    @discardableResult
    public static func link(project p: Project, url: URL, kind: String, source: String = "", table: String) throws -> Int {
        if kind == "access" { return try linkAccess(project: p, url: url, source: source, table: table, writable: true) }
        if (try p.tableNames()).contains(where: { $0.caseInsensitiveCompare(table) == .orderedSame }) { throw DBError("A table named '\(table)' already exists.") }
        var i = LinkInfo(path: url.path, kind: kind, source: source)
        let (h, rows) = try read(i)
        refreshing = true; defer { refreshing = false }
        let n = try ImportExport.importRows(project: p, headers: h, body: rows, table: table, createTable: true, mapping: nil)
        i.rows = n; i.refreshed = Date().timeIntervalSince1970; try save(p, table, i); return n
    }

    /// Re-reads the source: same columns → rows replaced in place (relationships stay); changed columns → table rebuilt.
    @discardableResult
    public static func refresh(project p: Project, table: String) throws -> Int {
        guard var i = info(p, table) else { throw DBError("'\(table)' is not a linked table.") }
        if i.kind == "access" {
            try flush(p)
            let (_, snapURL) = try accessSnapshot(URL(fileURLWithPath: i.path)); defer { for e in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: snapURL.path + e) } }
            let snap = try Project(url: snapURL); defer { snap.db.close() }
            refreshing = true; defer { refreshing = false }
            var n = 0
            try p.db.transaction { try p.db.execute("DELETE FROM \(quoteIdent(table))"); n = try copyRows(from: snap, i.source, to: p, table) }
            i.rows = n; i.refreshed = Date().timeIntervalSince1970 + 2; try save(p, table, i); return n
        }
        let (h, rows) = try read(i)
        refreshing = true; defer { refreshing = false }
        let existing = try p.loadTable(table).fields.map(\.name)
        var n = 0
        if existing.map({ $0.lowercased() }) == h.map({ $0.lowercased() }) {
            try p.db.transaction {
                try p.db.execute("DELETE FROM \(quoteIdent(table))")
                n = try ImportExport.importRows(project: p, headers: existing, body: rows, table: table, createTable: false, mapping: nil)
            }
        } else {
            try p.dropTable(table)
            n = try ImportExport.importRows(project: p, headers: h, body: rows, table: table, createTable: true, mapping: nil)
        }
        i.rows = n; i.refreshed = Date().timeIntervalSince1970; try save(p, table, i); return n
    }
}

/// Datasheet conditional formatting (Home ▸ Text Formatting ▸ Conditional Formatting): per-table rules saved in the database file.
public struct DatasheetRule: Codable, Equatable, Identifiable {
    public var id = UUID()
    public var field = ""                // empty = the whole row
    public var expression = ""           // Access expression over the table's fields, e.g. [UnitPrice] > 50 or IsNull([Email])
    public var foreColor = "#C00000", backColor = ""
    public var bold = false
    public init(field: String = "", expression: String = "") { self.field = field; self.expression = expression }
    enum CodingKeys: String, CodingKey { case id, field, expression, foreColor, backColor, bold }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID(); field = try c.decodeIfPresent(String.self, forKey: .field) ?? ""; expression = try c.decodeIfPresent(String.self, forKey: .expression) ?? ""
        foreColor = try c.decodeIfPresent(String.self, forKey: .foreColor) ?? "#C00000"; backColor = try c.decodeIfPresent(String.self, forKey: .backColor) ?? ""; bold = try c.decodeIfPresent(Bool.self, forKey: .bold) ?? false
    }
}
public extension Project {
    func datasheetRules(_ table: String) -> [DatasheetRule] {
        guard let j = try? db.scalar("SELECT json FROM _mx_layout WHERE key=?", [.text("dsrules:\(table)")]), !j.isNull else { return [] }
        return (try? JSONDecoder().decode([DatasheetRule].self, from: Data(j.description.utf8))) ?? []
    }
    func setDatasheetRules(_ table: String, _ rules: [DatasheetRule]) throws {
        let key = "dsrules:\(table)"; let r = rules.filter { !$0.expression.trimmingCharacters(in: .whitespaces).isEmpty }
        if r.isEmpty { try db.execute("DELETE FROM _mx_layout WHERE key=?", [.text(key)]) }
        else { try db.execute("INSERT OR REPLACE INTO _mx_layout(key,json) VALUES(?,?)", [.text(key), .text(String(data: try JSONEncoder().encode(r), encoding: .utf8) ?? "[]")]) }
    }
    /// For each rowid: which of `rules` hold (evaluated by SQLite with the table's own columns, Access dialect).
    func evaluateDatasheetRules(_ table: String, rules: [DatasheetRule], rowids: [Int64]) -> [Int64: [Bool]] {
        guard !rules.isEmpty, !rowids.isEmpty else { return [:] }
        let exprs = rules.map { "COALESCE((" + AccessSQL.translate($0.expression, bracketsAreColumns: true).sql + "), 0) != 0" }
        let sql = "SELECT rowid, " + exprs.joined(separator: ", ") + " FROM \(quoteIdent(table)) WHERE rowid IN (" + rowids.map(String.init).joined(separator: ",") + ")"
        guard let r = try? db.query(sql) else { return [:] }
        var out: [Int64: [Bool]] = [:]
        for row in r.rows { if let id = row[0].intValue { out[id] = (1..<row.count).map { (row[$0].intValue ?? 0) != 0 } } }
        return out
    }
}

/// A table's saved datasheet layout (column widths, hidden/frozen fields, row height, sort), kept in the database like Access does.
public struct DatasheetLayout: Codable, Equatable {
    public var widths: [String: Double] = [:]
    public var hidden: [String] = []
    public var frozen: [String] = []
    public var rowHeight: Double? = nil
    public var sortField: String? = nil
    public var sortAscending = true
    public var altRows = true, gridlines = true, bold = false
    public var fontSize: Double? = nil
    public var altColor = "#F4F4F4"          // alternate row background
    public init() {}
    enum CodingKeys: String, CodingKey { case widths, hidden, frozen, rowHeight, sortField, sortAscending, altRows, gridlines, bold, fontSize, altColor }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        widths = try c.decodeIfPresent([String: Double].self, forKey: .widths) ?? [:]; hidden = try c.decodeIfPresent([String].self, forKey: .hidden) ?? []
        frozen = try c.decodeIfPresent([String].self, forKey: .frozen) ?? []; rowHeight = try c.decodeIfPresent(Double.self, forKey: .rowHeight)
        sortField = try c.decodeIfPresent(String.self, forKey: .sortField); sortAscending = try c.decodeIfPresent(Bool.self, forKey: .sortAscending) ?? true
        altRows = try c.decodeIfPresent(Bool.self, forKey: .altRows) ?? true; gridlines = try c.decodeIfPresent(Bool.self, forKey: .gridlines) ?? true; bold = try c.decodeIfPresent(Bool.self, forKey: .bold) ?? false
        fontSize = try c.decodeIfPresent(Double.self, forKey: .fontSize); altColor = try c.decodeIfPresent(String.self, forKey: .altColor) ?? "#F4F4F4"
    }
}
public extension Project {
    func datasheetLayout(_ table: String) -> DatasheetLayout? {
        guard let j = try? db.scalar("SELECT json FROM _mx_layout WHERE key=?", [.text("dslayout:\(table)")]), !j.isNull else { return nil }
        return try? JSONDecoder().decode(DatasheetLayout.self, from: Data(j.description.utf8))
    }
    func setDatasheetLayout(_ table: String, _ l: DatasheetLayout?) {
        let key = "dslayout:\(table)"
        if let l = l, l != DatasheetLayout(), let d = try? JSONEncoder().encode(l) { try? db.execute("INSERT OR REPLACE INTO _mx_layout(key,json) VALUES(?,?)", [.text(key), .text(String(data: d, encoding: .utf8) ?? "{}")]) }
        else { try? db.execute("DELETE FROM _mx_layout WHERE key=?", [.text(key)]) }
    }
}
