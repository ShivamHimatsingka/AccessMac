import Foundation

/// Tracks which writable (back-end) linked tables have edits that still have to be written to the back-end database.
final class PendingPushes: @unchecked Sendable {
    static let shared = PendingPushes()
    private let lock = NSLock(); private var map: [ObjectIdentifier: Set<String>] = [:]
    func add(_ p: Project, _ t: String) { lock.lock(); map[ObjectIdentifier(p), default: []].insert(t); lock.unlock() }
    func take(_ p: Project) -> Set<String> { lock.lock(); defer { lock.unlock() }; return map.removeValue(forKey: ObjectIdentifier(p)) ?? [] }
    func has(_ p: Project) -> Bool { lock.lock(); defer { lock.unlock() }; return !(map[ObjectIdentifier(p)]?.isEmpty ?? true) }
}

public extension LinkedTables {
    /// A table linked to an Access back-end that accepts edits.
    static func isWritable(_ p: Project, _ table: String) -> Bool { info(p, table)?.writable == true }
    static func markDirty(_ p: Project, _ table: String) { if isWritable(p, table) { PendingPushes.shared.add(p, table) } }
    static func hasPendingPushes(_ p: Project) -> Bool { PendingPushes.shared.has(p) }

    /// Links a table of another Access database. The local copy keeps the table design (types, keys); writable links write edits back to the back end.
    @discardableResult
    static func linkAccess(project p: Project, url: URL, source: String, table: String, writable: Bool) throws -> Int {
        if (try p.tableNames()).contains(where: { $0.caseInsensitiveCompare(table) == .orderedSame }) { throw DBError("A table named '\(table)' already exists.") }
        let (_, snapURL) = try accessSnapshot(url); defer { for e in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: snapURL.path + e) } }
        let snap = try Project(url: snapURL); defer { snap.db.close() }
        guard (try snap.tableNames()).contains(source) else { throw DBError("Table '\(source)' was not found in \(url.lastPathComponent).") }
        refreshing = true; defer { refreshing = false }
        var def = try snap.loadTable(source); def.name = table
        try p.createTable(def)
        let n = try copyRows(from: snap, source, to: p, table)
        try save(p, table, LinkInfo(path: url.path, kind: "access", source: source, refreshed: Date().timeIntervalSince1970, rows: n, writable: writable))
        return n
    }
    static func copyRows(from: Project, _ src: String, to: Project, _ dst: String) throws -> Int {
        let def = try to.loadTable(dst)
        let cols = def.fields.filter { $0.type != .calculated }.map(\.name)
        let have = Set(try from.db.query("SELECT * FROM \(quoteIdent(src)) LIMIT 0").columns)
        let use = cols.filter { have.contains($0) }
        guard !use.isEmpty else { return 0 }
        let r = try from.db.query("SELECT \(use.map(quoteIdent).joined(separator: ",")) FROM \(quoteIdent(src))")
        let sql = "INSERT INTO \(quoteIdent(dst))(\(use.map(quoteIdent).joined(separator: ","))) VALUES(\(use.map { _ in "?" }.joined(separator: ",")))"
        try to.db.transaction { for row in r.rows { try to.db.execute(sql, row) } }
        return r.rows.count
    }

    /// Writes the edited rows of every writable linked table into its back-end database (one open/save per back end).
    static func flush(_ p: Project) throws {
        let dirty = PendingPushes.shared.take(p); guard !dirty.isEmpty else { return }
        var byFile: [String: [(String, LinkInfo)]] = [:]
        for t in dirty { if let i = info(p, t), i.writable == true { byFile[i.path, default: []].append((t, i)) } }
        for (path, items) in byFile {
            let doc = try AccessDocument.open(url: URL(fileURLWithPath: path))
            do {
                try doc.project.db.execute("PRAGMA foreign_keys=OFF")
                for (t, i) in items {
                    let bdef = try doc.project.loadTable(i.source)
                    let cols = bdef.fields.filter { $0.type != .calculated }.map(\.name)
                    let have = Set(try p.db.query("SELECT * FROM \(quoteIdent(t)) LIMIT 0").columns); let use = cols.filter { have.contains($0) }
                    let r = try p.db.query("SELECT \(use.map(quoteIdent).joined(separator: ",")) FROM \(quoteIdent(t))")
                    try doc.project.db.transaction {
                        try doc.project.db.execute("DELETE FROM \(quoteIdent(i.source))")
                        let sql = "INSERT INTO \(quoteIdent(i.source))(\(use.map(quoteIdent).joined(separator: ","))) VALUES(\(use.map { _ in "?" }.joined(separator: ",")))"
                        for row in r.rows { try doc.project.db.execute(sql, row) }
                    }
                    var li = i; li.rows = r.rows.count; li.refreshed = Date().timeIntervalSince1970 + 2; try save(p, t, li)
                }
                try doc.close()
            } catch { try? doc.close(save: false); for (t, _) in items { PendingPushes.shared.add(p, t) }; throw error }
        }
    }
}

/// Database Splitter (Database Tools ▸ Move Data ▸ Access Database): the tables and their data move to a back-end file; this file keeps
/// forms, reports, queries and macros plus linked tables that read and write the back end.
public enum DatabaseSplitter {
    @discardableResult
    public static func split(_ doc: AccessDocument, backendURL: URL) throws -> [String] {
        let p = doc.project
        guard AccessDocument.isAccessFile(backendURL) else { throw DBError("The back-end must be an .accdb or .mdb file.") }
        guard !FileManager.default.fileExists(atPath: backendURL.path) else { throw DBError("\(backendURL.lastPathComponent) already exists. Choose a new name for the back-end database.") }
        let tables = try p.tableNames().filter { LinkedTables.info(p, $0) == nil }
        guard !tables.isEmpty else { throw DBError("There are no local tables to move.") }
        let rels = try p.relationships()
        // 1. build the back end with the same design, data and relationships
        let back = try AccessDocument.create(at: backendURL)
        do {
            for t in tables { var d = try p.loadTable(t); d.fields = d.fields.map { var f = $0; f.type = $0.type; return f }; try back.project.createTable(d) }
            for t in tables { _ = try LinkedTables.copyRows(from: p, t, to: back.project, t) }
            for r in rels where tables.contains(r.parentTable) && tables.contains(r.childTable) { var rr = r; rr.id = 0; try back.project.addRelationship(rr) }
            for t in tables { let tp = p.tableProperties(t); if tp != TableProperties() { try back.project.setTableProperties(t, tp) } }
            try back.close()
        } catch { try? back.close(save: false); try? FileManager.default.removeItem(at: backendURL); throw error }
        // 2. replace the local tables with writable links
        try p.db.execute("PRAGMA foreign_keys=OFF")
        defer { try? p.db.execute("PRAGMA foreign_keys=ON") }
        try p.db.execute("DELETE FROM _mx_relationships")
        for t in tables { try p.dropTableForSplit(t) }
        for t in tables { try LinkedTables.linkAccess(project: p, url: backendURL, source: t, table: t, writable: true) }
        return tables
    }
}

extension Project {
    /// DROP TABLE without the relationship check (the relationships have moved to the back end).
    func dropTableForSplit(_ name: String) throws {
        try db.transaction {
            try db.execute("DROP TABLE \(quoteIdent(name))")
            try db.execute("DELETE FROM _mx_fields WHERE tbl=?", [.text(name)])
            try db.execute("DELETE FROM _mx_tables WHERE name=?", [.text(name)])
            try db.execute("DELETE FROM _mx_objects WHERE kind=? AND name=?", [.text(ObjectKind.table.rawValue), .text(name)])
            try db.execute("DELETE FROM _mx_layout WHERE key=?", [.text("link:\(name)")])
        }
    }
}
