import Foundation

/// Table Analyzer: moves repeating fields of a table into their own lookup table and links the two with a relationship.
public enum TableAnalyzer {
    /// Fields whose values repeat most (candidates to split out): name → distinct/total ratio (lower = more repetition).
    public static func repetitionReport(_ p: Project, table: String) throws -> [(field: String, distinct: Int, total: Int)] {
        let def = try p.loadTable(table)
        let total = try p.db.scalar("SELECT COUNT(*) FROM \(quoteIdent(table))").intValue ?? 0
        return try def.fields.filter { !$0.isPrimaryKey && $0.type != .calculated && $0.type != .blob && $0.type != .attachment }.map { f in
            (f.name, Int(try p.db.scalar("SELECT COUNT(DISTINCT \(quoteIdent(f.name))) FROM \(quoteIdent(table))").intValue ?? 0), Int(total))
        }
    }

    /// Moves `fields` of `table` into a new table `lookup` (one row per distinct combination) and replaces them with a `<lookup>ID` foreign key.
    @discardableResult
    public static func split(_ p: Project, table: String, fields: [String], lookup: String) throws -> Int {
        let def = try p.loadTable(table)
        guard !fields.isEmpty, fields.allSatisfy({ n in def.fields.contains { $0.name == n && !$0.isPrimaryKey } }) else { throw DBError("Choose one or more non-key fields to move.") }
        guard !(try p.tableNames()).contains(where: { $0.caseInsensitiveCompare(lookup) == .orderedSame }) else { throw DBError("A table named '\(lookup)' already exists.") }
        let fk = lookup + "ID"
        guard !def.fields.contains(where: { $0.name.caseInsensitiveCompare(fk) == .orderedSame }) else { throw DBError("The table already has a field named '\(fk)'.") }
        let moved = fields.compactMap { n in def.fields.first { $0.name == n } }
        var created = 0
        try p.withForeignKeysOff { try p.db.transaction {
            var l = TableDef(name: lookup, fields: [FieldDef(name: fk, type: .autoNumber, isPrimaryKey: true)] + moved.map { var f = $0; f.isPrimaryKey = false; f.required = false; f.unique = false; f.indexed = false; return f })
            l.fields = l.fields.map { var f = $0; if f.type == .autoNumber && !f.isPrimaryKey { f.type = .integer }; return f }
            try p.createTable(l)
            let cols = fields.map(quoteIdent).joined(separator: ",")
            try p.db.execute("INSERT INTO \(quoteIdent(lookup))(\(cols)) SELECT DISTINCT \(cols) FROM \(quoteIdent(table))")
            created = Int(try p.db.scalar("SELECT COUNT(*) FROM \(quoteIdent(lookup))").intValue ?? 0)
            var withFK = def; withFK.fields.append(FieldDef(name: fk, type: .integer))
            try p.alterTable(table, to: withFK)
            let cond = fields.map { "\(quoteIdent(lookup)).\(quoteIdent($0)) IS \(quoteIdent(table)).\(quoteIdent($0))" }.joined(separator: " AND ")
            try p.db.execute("UPDATE \(quoteIdent(table)) SET \(quoteIdent(fk)) = (SELECT \(quoteIdent(fk)) FROM \(quoteIdent(lookup)) WHERE \(cond) LIMIT 1)")
            var slim = withFK; slim.fields.removeAll { fields.contains($0.name) }
            try p.alterTable(table, to: slim)
        } }
        try p.addRelationship(Relationship(name: "\(lookup)_\(table)", parentTable: lookup, parentField: fk, childTable: table, childField: fk))
        return created
    }
}
