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
