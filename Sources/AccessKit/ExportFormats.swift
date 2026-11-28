import Foundation

public extension ImportExport {
    /// Fixed-width text (Access "Export Text File ▸ Fixed Width"): each column padded to its widest value.
    static func fixedWidthText(headers: [String], rows: [[DBValue]]) -> String {
        let cells = rows.map { $0.map { $0.isNull ? "" : $0.description.replacingOccurrences(of: "\n", with: " ") } }
        let widths = headers.indices.map { i in max(headers[i].count, cells.map { $0.indices.contains(i) ? $0[i].count : 0 }.max() ?? 0) }
        func line(_ c: [String]) -> String { zip(c, widths).map { $0.padding(toLength: $1, withPad: " ", startingAt: 0) }.joined(separator: " ").replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression) }
        return ([line(headers), widths.map { String(repeating: "-", count: $0) }.joined(separator: " ")] + cells.map(line)).joined(separator: "\n") + "\n"
    }
    static func exportFixedWidth(headers: [String], rows: [[DBValue]], to url: URL) throws { try fixedWidthText(headers: headers, rows: rows).write(to: url, atomically: true, encoding: .utf8) }
    static func exportFixedWidth(project: Project, table: String, to url: URL) throws {
        let r = try project.db.query("SELECT * FROM \(quoteIdent(table))"); try exportFixedWidth(headers: r.columns, rows: r.rows, to: url)
    }

    /// Rich Text Format table (opens in Word / TextEdit), like Access "Export ▸ Word RTF".
    static func rtfDocument(headers: [String], rows: [[DBValue]], title: String) -> String {
        func esc(_ s: String) -> String {
            var o = ""
            for u in s.unicodeScalars {
                switch u { case "\\": o += "\\\\"; case "{": o += "\\{"; case "}": o += "\\}"; case "\n": o += "\\line "
                default: if u.value < 128 { o.unicodeScalars.append(u) } else if u.value < 65536 { o += "\\u\(Int16(bitPattern: UInt16(u.value)))?" } else { o += "?" } }
            }
            return o
        }
        let n = max(headers.count, 1), cw = 9000 / n
        var rtf = "{\\rtf1\\ansi\\deff0{\\fonttbl{\\f0 Calibri;}}\\fs22 {\\b\\fs32 \(esc(title))}\\par\\par\n"
        func row(_ cells: [String], bold: Bool) -> String {
            var r = "\\trowd\\trgaph80"
            for i in 0..<n { r += "\\clbrdrt\\brdrs\\clbrdrl\\brdrs\\clbrdrb\\brdrs\\clbrdrr\\brdrs\\cellx\(cw * (i + 1))" }
            for i in 0..<n { let t = i < cells.count ? esc(cells[i]) : ""; r += "\\pard\\intbl " + (bold ? "{\\b \(t)}" : t) + "\\cell" }
            return r + "\\row\n"
        }
        rtf += row(headers, bold: true)
        for r in rows { rtf += row(r.map { $0.isNull ? "" : $0.description }, bold: false) }
        return rtf + "}"
    }
    static func exportRTF(headers: [String], rows: [[DBValue]], title: String, to url: URL) throws { try rtfDocument(headers: headers, rows: rows, title: title).write(to: url, atomically: true, encoding: .utf8) }
    static func exportRTF(project: Project, table: String, to url: URL) throws {
        let r = try project.db.query("SELECT * FROM \(quoteIdent(table))"); try exportRTF(headers: r.columns, rows: r.rows, title: table, to: url)
    }
}

public extension TableData {
    /// Paste Append: adds each clipboard row (tab-separated) as a new record. A first row that names the table's fields is treated as a header
    /// (and fields are matched by name); otherwise values fill the editable fields in table order. Returns the number of records added.
    @discardableResult func pasteAppend(text: String) throws -> Int {
        var rows = text.split(whereSeparator: \.isNewline).map { $0.split(separator: "\t", omittingEmptySubsequences: false).map(String.init) }
        guard !rows.isEmpty else { return 0 }
        let editable = def.fields.filter { $0.type != .calculated && $0.type != .autoNumber && $0.type != .blob && $0.type != .attachment }
        var order = editable.map(\.name)
        let names = Dictionary(uniqueKeysWithValues: def.fields.map { ($0.name.lowercased(), $0.name) })
        if rows[0].count > 0, rows[0].allSatisfy({ names[$0.trimmingCharacters(in: .whitespaces).lowercased()] != nil }) {
            order = rows[0].map { names[$0.trimmingCharacters(in: .whitespaces).lowercased()]! }; rows.removeFirst()
        }
        var added = 0
        try project.db.transaction {
            for r in rows {
                var v: [String: String] = [:]
                for (i, cell) in r.enumerated() where i < order.count && !cell.isEmpty { v[order[i]] = cell }
                _ = try insert(v); added += 1
            }
        }
        return added
    }
}

/// Fixed-width text import (Import Text Wizard ▸ Fixed Width): column boundaries are found where every line has a blank.
public enum FixedWidth {
    /// Character positions where a new column starts (always includes 0).
    public static func detectBreaks(_ lines: [String]) -> [Int] {
        let rows = lines.map { Array($0) }.filter { !$0.isEmpty }
        guard !rows.isEmpty else { return [0] }
        let width = rows.map(\.count).max() ?? 0
        func blank(_ c: Int) -> Bool { rows.allSatisfy { c >= $0.count || $0[c] == " " } }
        var breaks = [0]; var c = 0
        while c < width {
            if blank(c) { var e = c; while e < width, blank(e) { e += 1 }; if e < width, c > 0 || breaks.count > 0 { if e > c, !(breaks.last == e) { breaks.append(e) } }; c = e } else { c += 1 }
        }
        return Array(Set(breaks)).sorted()
    }
    public static func split(_ line: String, breaks: [Int]) -> [String] {
        let ch = Array(line)
        return breaks.indices.map { i in
            let s = breaks[i], e = i + 1 < breaks.count ? breaks[i + 1] : ch.count
            return s >= ch.count ? "" : String(ch[s..<min(e, ch.count)]).trimmingCharacters(in: .whitespaces)
        }
    }
    /// Re-encodes the text as tab-separated values (tabs/newlines inside cells become spaces).
    public static func toTabSeparated(_ text: String, breaks: [Int]? = nil) -> String {
        let lines = text.split(whereSeparator: \.isNewline).map(String.init).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let b = breaks ?? detectBreaks(lines)
        return lines.map { split($0, breaks: b).map { $0.replacingOccurrences(of: "\t", with: " ") }.joined(separator: "\t") }.joined(separator: "\n") + "\n"
    }
}
