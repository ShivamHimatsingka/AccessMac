import Foundation

public struct TableStats { public var name: String; public var rows: Int; public var fields: Int; public var indexes: Int }
public struct DuplicateGroup { public var values: [DBValue]; public var count: Int }

/// Database management tools: backup/restore, compact, integrity, stats, docs, dependencies, duplicates.
public final class DatabaseTools {
    public let project: Project
    public init(project: Project) { self.project = project }

    /// Consistent online backup (VACUUM INTO produces a defragmented, transactionally-consistent copy).
    public func backup(to url: URL) throws {
        try? FileManager.default.removeItem(at: url)
        try project.db.execute("VACUUM INTO \(quoteLiteral(url.path))")
    }
    public static func restore(from backup: URL, to target: URL) throws {
        let check = try SQLiteDB(path: backup.path, readOnly: true)
        guard try check.scalar("PRAGMA integrity_check").description == "ok" else { throw DBError("The backup file failed its integrity check; it was not restored.") }
        check.close()
        let fm = FileManager.default
        for ext in ["", "-wal", "-shm"] { try? fm.removeItem(atPath: target.path + ext) }
        try fm.copyItem(at: backup, to: target)
    }
    public func compactAndOptimize() throws { try project.db.execute("PRAGMA wal_checkpoint(TRUNCATE); VACUUM; ANALYZE; PRAGMA optimize") }
    public func integrityCheck() throws -> [String] {
        var out = try project.db.query("PRAGMA integrity_check").rows.map { $0[0].description }
        let fk = try project.db.query("PRAGMA foreign_key_check").rows
        if !fk.isEmpty { out += fk.map { "Foreign key violation in \($0[0]) (rowid \($0[1])) -> \($0[2])" } }
        return out
    }
    public func statistics() throws -> [TableStats] {
        try project.tableNames().map { t in
            TableStats(name: t, rows: Int(try project.db.scalar("SELECT COUNT(*) FROM \(quoteIdent(t))").intValue ?? 0),
                       fields: try project.loadTable(t).fields.count,
                       indexes: try project.db.query("PRAGMA index_list(\(quoteIdent(t)))").rows.count)
        }
    }
    public func fileSize() -> Int64 { ((try? FileManager.default.attributesOfItem(atPath: project.url.path))?[.size] as? Int64) ?? 0 }

    // Indexes
    public func indexes(table: String) throws -> [(name: String, unique: Bool, columns: [String])] {
        try project.db.query("PRAGMA index_list(\(quoteIdent(table)))").rows.map { r in
            let cols = try project.db.query("PRAGMA index_info(\(quoteIdent(r[1].description)))").rows.map { $0[2].description }
            return (r[1].description, r[2].intValue == 1, cols)
        }
    }
    public func createIndex(table: String, name: String, columns: [String], unique: Bool) throws {
        try project.db.execute("CREATE \(unique ? "UNIQUE " : "")INDEX \(quoteIdent(name)) ON \(quoteIdent(table))(\(columns.map(quoteIdent).joined(separator: ",")))")
    }
    public func dropIndex(_ name: String) throws { try project.db.execute("DROP INDEX \(quoteIdent(name))") }

    public func findDuplicates(table: String, fields: [String]) throws -> [DuplicateGroup] {
        let cols = fields.map(quoteIdent).joined(separator: ",")
        return try project.db.query("SELECT \(cols), COUNT(*) c FROM \(quoteIdent(table)) GROUP BY \(cols) HAVING c > 1 ORDER BY c DESC").rows.map {
            DuplicateGroup(values: Array($0.dropLast()), count: Int($0.last?.intValue ?? 0)) }
    }
    /// Query plan inspection.
    public func queryPlan(_ sql: String) throws -> [String] { try QueryRunner(project: project).explain(sql) }

    /// Objects that reference `name` (relationships, saved queries/forms/reports/macros).
    public func dependencies(of name: String) throws -> [String] {
        var out: [String] = []
        for r in try project.relationships() where r.parentTable == name || r.childTable == name { out.append("Relationship: \(r.parentTable).\(r.parentField) → \(r.childTable).\(r.childField)") }
        for k in ObjectKind.allCases where k != .table {
            for o in try project.objects(k) where o.definition.contains("\"\(name)\"") || o.definition.localizedCaseInsensitiveContains(name) { out.append("\(k.singular): \(o.name)") }
        }
        return out
    }

    public func documentation() throws -> String {
        var s = "# Database Documentation\n\nFile: \(project.url.lastPathComponent) (\(fileSize()) bytes)\n\n"
        for t in try project.tableNames() {
            let d = try project.loadTable(t)
            s += "## Table: \(t)\n\(d.description)\n\n| Field | Type | Key | Required | Default | Validation | Description |\n|---|---|---|---|---|---|---|\n"
            for f in d.fields { s += "| \(f.name) | \(f.type.rawValue) | \(f.isPrimaryKey ? "PK" : "") | \(f.required ? "Yes" : "") | \(f.defaultValue) | \(f.validationRule) | \(f.description) |\n" }
            s += "\n"
        }
        let rels = try project.relationships()
        if !rels.isEmpty { s += "## Relationships\n\n"; for r in rels { s += "- \(r.parentTable).\(r.parentField) 1—∞ \(r.childTable).\(r.childField) (\(r.kind.rawValue)\(r.enforceIntegrity ? ", integrity enforced" : "")\(r.cascadeUpdate ? ", cascade update" : "")\(r.cascadeDelete ? ", cascade delete" : ""))\n" } }
        for k in [ObjectKind.query, .form, .report, .macro, .module] { let os = try project.objects(k); if !os.isEmpty { s += "\n## \(k.rawValue)\n" + os.map { "- \($0.name)" }.joined(separator: "\n") + "\n" } }
        return s
    }
}
