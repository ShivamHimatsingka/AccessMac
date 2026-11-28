import Foundation

/// Switchboard Manager: a menu form whose buttons open forms, reports, tables or queries (each button runs a small generated macro).
public enum Switchboard {
    public struct Item: Equatable { public var kind: ObjectKind; public var name: String; public var label: String
        public init(kind: ObjectKind, name: String, label: String? = nil) { self.kind = kind; self.name = name; self.label = label ?? name } }

    /// Parses "form:Orders, report:Sales = Sales Report, table:Items" (kind:name[=label]).
    public static func parse(_ text: String) -> [Item] {
        text.split(separator: ",").compactMap { part in
            let t = part.trimmingCharacters(in: .whitespaces); guard let c = t.firstIndex(of: ":") else { return nil }
            let k = t[..<c].lowercased(); var rest = String(t[t.index(after: c)...]).trimmingCharacters(in: .whitespaces); var label: String? = nil
            if let e = rest.firstIndex(of: "=") { label = rest[rest.index(after: e)...].trimmingCharacters(in: .whitespaces); rest = rest[..<e].trimmingCharacters(in: .whitespaces) }
            let kind: ObjectKind? = ["form": .form, "report": .report, "table": .table, "query": .query, "macro": .macro][k]
            return kind.map { Item(kind: $0, name: rest, label: label) }
        }
    }

    @discardableResult
    public static func create(_ p: Project, name: String = "Switchboard", title: String = "Main Switchboard", items: [Item]) throws -> FormDef {
        guard !items.isEmpty else { throw DBError("Add at least one switchboard item.") }
        for it in items { guard try p.object(it.kind, it.name) != nil || (it.kind == .table && (try p.tableNames()).contains(it.name)) else { throw DBError("\(it.kind.singular) '\(it.name)' was not found.") } }
        var f = FormDef(); f.title = title; f.width = 420; f.height = Double(120 + items.count * 46); f.showHeader = true; f.headerHeight = 54; f.recordSelectors = false; f.navigationButtons = false
        var head = ControlDef(type: .label, name: "lblTitle", x: 20, y: 12, w: 380, h: 30, caption: title); head.fontSize = 20; head.bold = true; f.controls.append(head)
        for (i, it) in items.enumerated() {
            let macro = "\(name): \(it.label)"
            let step: MacroStep
            switch it.kind {
            case .form: step = MacroStep(.openForm, ["form": it.name]); case .report: step = MacroStep(.openReport, ["report": it.name])
            case .query: step = MacroStep(.runQuery, ["query": it.name]); case .macro: step = MacroStep(.runMacro, ["macro": it.name]); default: step = MacroStep(.openTable, ["table": it.name])
            }
            try p.saveObject(.macro, name: macro, definition: MacroDef(steps: [step]).json())
            var b = ControlDef(type: .button, name: "btn\(i + 1)", x: 60, y: 24 + Double(i) * 46, w: 300, h: 36, caption: it.label); b.onClick = "macro:\(macro)"; b.fontSize = 13
            f.controls.append(b)
        }
        f.controls = f.controls.enumerated().map { var c = $0.element; c.y += $0.offset == 0 ? 0 : 40; return c }
        try p.saveObject(.form, name: name, definition: f.json())
        return f
    }
}

/// Saved Imports / Saved Exports: a named, re-runnable import or export, stored as a macro ("Export: Name" / "Import: Name").
public enum SavedSpecs {
    public static let exportPrefix = "Export: ", importPrefix = "Import: "
    public static func save(_ p: Project, export: Bool, name: String, format: String, table: String, path: String) throws {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty, !table.isEmpty, !path.isEmpty else { throw DBError("A saved specification needs a name, a table and a file path.") }
        guard try p.tableNames().contains(table) else { throw DBError("Table '\(table)' was not found.") }
        let step = MacroStep(export ? .exportData : .importData, ["table": table, "path": path, "format": format])
        try p.saveObject(.macro, name: (export ? exportPrefix : importPrefix) + name, definition: MacroDef(steps: [step]).json())
    }
    public static func list(_ p: Project, export: Bool) -> [String] {
        ((try? p.objects(.macro)) ?? []).map(\.name).filter { $0.hasPrefix(export ? exportPrefix : importPrefix) }.map { String($0.dropFirst((export ? exportPrefix : importPrefix).count)) }
    }
    public static func run(_ p: Project, export: Bool, name: String) throws {
        guard let o = try p.object(.macro, (export ? exportPrefix : importPrefix) + name) else { throw DBError("Saved specification '\(name)' was not found.") }
        try MacroEngine(project: p).run(MacroDef.from(json: o.definition))
    }
}
