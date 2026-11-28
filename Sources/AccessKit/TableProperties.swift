import Foundation

/// A multi-field (composite) index from the Table Design ▸ Indexes window.
public struct CompositeIndex: Codable, Equatable, Identifiable {
    public var id: String { name }
    public var name: String
    public var fields: [String]
    public var unique = false
    public init(name: String, fields: [String], unique: Bool = false) { self.name = name; self.fields = fields; self.unique = unique }
}

/// Table-level properties: validation rule/text (checked after each record change) and named composite indexes.
public struct TableProperties: Codable, Equatable {
    public var validationRule = "", validationText = ""
    public var indexes: [CompositeIndex] = []
    public init() {}
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        validationRule = try c.decodeIfPresent(String.self, forKey: .validationRule) ?? ""; validationText = try c.decodeIfPresent(String.self, forKey: .validationText) ?? ""
        indexes = try c.decodeIfPresent([CompositeIndex].self, forKey: .indexes) ?? []
    }
}

public extension Project {
    private func tpKey(_ t: String) -> String { "tprops:\(t)" }
    func tableProperties(_ table: String) -> TableProperties {
        guard let v = try? db.scalar("SELECT json FROM _mx_layout WHERE key=?", [.text(tpKey(table))]), !v.isNull,
              let p = try? JSONDecoder().decode(TableProperties.self, from: Data(v.description.utf8)) else { return TableProperties() }
        return p
    }
    /// Saves the properties and (re)creates the composite indexes as real database indexes.
    func setTableProperties(_ table: String, _ p: TableProperties) throws {
        let old = tableProperties(table)
        let cols = Set(try loadTable(table).fields.map(\.name))
        for ix in p.indexes {
            guard !ix.name.isEmpty, !ix.fields.isEmpty, ix.fields.allSatisfy({ cols.contains($0) }) else { throw DBError("Index '\(ix.name)' must name at least one existing field.") }
        }
        try db.transaction {
            for ix in old.indexes { try db.execute("DROP INDEX IF EXISTS \(quoteIdent("cx_\(table)_\(ix.name)"))") }
            for ix in p.indexes {
                try db.execute("CREATE \(ix.unique ? "UNIQUE " : "")INDEX \(quoteIdent("cx_\(table)_\(ix.name)")) ON \(quoteIdent(table))(\(ix.fields.map(quoteIdent).joined(separator: ",")))")
            }
            try db.execute("INSERT OR REPLACE INTO _mx_layout(key, json) VALUES(?,?)", [.text(tpKey(table)), .text(String(data: try JSONEncoder().encode(p), encoding: .utf8) ?? "{}")])
        }
    }
    /// Throws when the table-level validation rule is false for the record.
    func checkTableRule(_ table: String, rowid: Int64, props: TableProperties) throws {
        let rule = props.validationRule.trimmingCharacters(in: .whitespaces)
        guard !rule.isEmpty else { return }
        let sql = "SELECT (\(AccessSQL.translate(rule, bracketsAreColumns: true).sql)) FROM \(quoteIdent(table)) WHERE rowid=?"
        let r = try db.scalar(sql, [.int(rowid)])
        if !r.isNull, (r.doubleValue ?? 1) == 0 { throw DBError(props.validationText.isEmpty ? "Validation rule violated for table '\(table)': \(rule)" : props.validationText) }
    }
}

public extension TableProperties {
    /// Index list as editable text, one per line: `Name: Field1, Field2` with `(unique)` appended for unique indexes.
    var indexText: String { indexes.map { "\($0.name): \($0.fields.joined(separator: ", "))\($0.unique ? " (unique)" : "")" }.joined(separator: "\n") }
    static func parseIndexes(_ text: String) -> [CompositeIndex] {
        text.split(separator: "\n").compactMap { line in
            var l = String(line).trimmingCharacters(in: .whitespaces); guard let c = l.firstIndex(of: ":") else { return nil }
            let name = l[..<c].trimmingCharacters(in: .whitespaces); l = String(l[l.index(after: c)...])
            var unique = false; if let r = l.range(of: "(unique)", options: .caseInsensitive) { unique = true; l.removeSubrange(r) }
            let fields = l.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            return name.isEmpty || fields.isEmpty ? nil : CompositeIndex(name: name, fields: fields, unique: unique)
        }
    }
}
