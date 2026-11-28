import Foundation

/// Find / Replace matching rules shared by the datasheet Find dialog (Access: Match = Any Part of Field / Whole Field / Start of Field).
public struct FindSpec: Equatable {
    public enum Match: String, CaseIterable { case anyPart = "Any Part of Field", whole = "Whole Field", start = "Start of Field" }
    public var find = ""
    public var match = Match.anyPart
    public var matchCase = false
    public var field: Int? = nil           // nil = all fields
    public init(find: String = "", match: Match = .anyPart, matchCase: Bool = false, field: Int? = nil) { self.find = find; self.match = match; self.matchCase = matchCase; self.field = field }

    public func matches(_ text: String) -> Bool {
        guard !find.isEmpty else { return false }
        let opts: String.CompareOptions = matchCase ? [] : [.caseInsensitive]
        switch match {
        case .whole: return matchCase ? text == find : text.caseInsensitiveCompare(find) == .orderedSame
        case .start: return text.range(of: find, options: opts.union(.anchored)) != nil
        case .anyPart: return text.range(of: find, options: opts) != nil
        }
    }
    /// The text after replacing the matched part (whole field: the whole text; start: the prefix; any: every occurrence).
    public func replaced(_ text: String, with r: String) -> String {
        let opts: String.CompareOptions = matchCase ? [] : [.caseInsensitive]
        switch match {
        case .whole: return r
        case .start: if let range = text.range(of: find, options: opts.union(.anchored)) { return text.replacingCharacters(in: range, with: r) }; return text
        case .anyPart: return text.replacingOccurrences(of: find, with: r, options: opts)
        }
    }
}

public enum FindEngine {
    /// The next cell (row, column) after `from` that matches, searching forward or backward through the grid; wraps around once.
    public static func next(rows: Int, cols: Int, text: (Int, Int) -> String, from: (row: Int, col: Int)?, forward: Bool, spec: FindSpec) -> (row: Int, col: Int)? {
        guard rows > 0, cols > 0 else { return nil }
        let columns = spec.field.map { [$0] } ?? Array(0..<cols)
        guard !columns.isEmpty else { return nil }
        // linear cell order: row-major over the searched columns
        let total = rows * columns.count
        func cell(_ i: Int) -> (Int, Int) { (i / columns.count, columns[i % columns.count]) }
        var start: Int
        if let f = from {
            let ci = columns.firstIndex(of: f.col) ?? (forward ? -1 : columns.count)
            start = f.row * columns.count + ci
            start += forward ? 1 : -1
        } else { start = forward ? 0 : total - 1 }
        for step in 0..<total {
            var i = start + (forward ? step : -step)
            i = ((i % total) + total) % total
            let (r, c) = cell(i)
            if spec.matches(text(r, c)) { return (r, c) }
        }
        return nil
    }
}

public extension TableData {
    /// Replace All with the dialog's Match rules; every change goes through the normal edit path (validation, input masks, macros).
    @discardableResult func replaceAll(spec: FindSpec, with replacement: String) throws -> Int {
        var n = 0
        let columns = spec.field.map { [$0] } ?? Array(def.fields.indices)
        try project.db.transaction {
            for ci in columns {
                let f = def.fields[ci]
                guard [.shortText, .longText, .hyperlink].contains(f.type) else { continue }
                let rows = try project.db.query("SELECT rowid, \(quoteIdent(f.name)) FROM \(quoteIdent(table)) WHERE \(quoteIdent(f.name)) IS NOT NULL").rows
                for r in rows { let old = r[1].description; if spec.matches(old) { try update(rowid: r[0].intValue ?? 0, field: f.name, text: spec.replaced(old, with: replacement)); n += 1 } }
            }
        }
        return n
    }
}
