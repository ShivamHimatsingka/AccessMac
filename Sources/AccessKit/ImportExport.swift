import Foundation

public struct ImportPreview { public var headers: [String]; public var rows: [[String]]; public var types: [FieldType]
    public init(headers: [String], rows: [[String]], types: [FieldType]) { self.headers = headers; self.rows = rows; self.types = types } }

public enum CSV {
    public static func parse(_ text: String, delimiter: Character = ",") -> [[String]] {
        var rows: [[String]] = [], row: [String] = [], field = "", inQ = false
        var it = text.makeIterator(); var pending: Character? = nil
        func next() -> Character? { if let p = pending { pending = nil; return p }; return it.next() }
        while let c = next() {
            if inQ {
                if c == "\"" { if let n = next() { if n == "\"" { field.append("\"") } else { inQ = false; pending = n } } else { inQ = false } }
                else { field.append(c) }
            } else if c == "\"" && field.isEmpty { inQ = true }
            else if c == delimiter { row.append(field); field = "" }
            else if c == "\n" || c == "\r\n" || c == "\r" { row.append(field); field = ""; rows.append(row); row = [] }
            else { field.append(c) }
        }
        if !field.isEmpty || !row.isEmpty { row.append(field); rows.append(row) }
        return rows.filter { !($0.count == 1 && $0[0].isEmpty) }
    }
    public static func escape(_ s: String, _ d: Character) -> String {
        s.contains(d) || s.contains("\"") || s.contains("\n") || s.contains("\r") ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
    }
    public static func write(headers: [String], rows: [[DBValue]], delimiter: Character = ",") -> String {
        var out = headers.map { escape($0, delimiter) }.joined(separator: String(delimiter)) + "\n"
        for r in rows { out += r.map { escape($0.description, delimiter) }.joined(separator: String(delimiter)) + "\n" }
        return out
    }
}

public enum TypeDetector {
    public static func detect(_ values: [String]) -> FieldType {
        let v = values.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if v.isEmpty { return .shortText }
        if v.allSatisfy({ Int64($0) != nil }) { return v.contains { abs(Int64($0)!) > 2147483647 } ? .bigInteger : .integer }
        if v.allSatisfy({ Double($0) != nil }) { return .double }
        if v.allSatisfy({ ["yes", "no", "true", "false"].contains($0.lowercased()) }) { return .boolean }
        if v.allSatisfy({ DateParsing.parse($0) != nil }) { return .dateTime }
        if v.contains(where: { $0.count > 255 || $0.contains("\n") }) { return .longText }
        return .shortText
    }
}

public enum ImportExport {
    public static func sanitizeName(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? "Field" : t
    }

    // MARK: CSV/TSV
    public static func previewDelimited(url: URL, delimiter: Character, hasHeader: Bool = true, limit: Int = 50) throws -> ImportPreview {
        let text = try String(contentsOf: url, encoding: .utf8)
        let all = CSV.parse(text, delimiter: delimiter)
        guard let first = all.first else { throw DBError("The file is empty.") }
        let n = all.map { $0.count }.max() ?? first.count
        var headers = hasHeader ? first : (1...n).map { "Field\($0)" }
        while headers.count < n { headers.append("Field\(headers.count + 1)") }
        let body = hasHeader ? Array(all.dropFirst()) : all
        let types = (0..<n).map { i in TypeDetector.detect(body.prefix(1000).map { $0.indices.contains(i) ? $0[i] : "" }) }
        return ImportPreview(headers: headers.map(sanitizeName), rows: Array(body.prefix(limit)), types: types)
    }

    /// Imports delimited text. `mapping` maps file column index -> existing field name (append) or nil to create a new table.
    @discardableResult
    public static func importDelimited(project: Project, url: URL, delimiter: Character, hasHeader: Bool = true, table: String,
                                       createTable: Bool = true, mapping: [Int: String]? = nil) throws -> Int {
        let text = try String(contentsOf: url, encoding: .utf8)
        let all = CSV.parse(text, delimiter: delimiter)
        guard let first = all.first else { throw DBError("The file is empty.") }
        let n = all.map { $0.count }.max() ?? first.count
        var headers = hasHeader ? first.map(sanitizeName) : (1...n).map { "Field\($0)" }
        while headers.count < n { headers.append("Field\(headers.count + 1)") }
        let body = Array(hasHeader ? all.dropFirst() : all[...])
        return try importRows(project: project, headers: headers, body: body, table: table, createTable: createTable, mapping: mapping)
    }

    static func importRows(project: Project, headers: [String], body: [[String]], table: String, createTable: Bool, mapping: [Int: String]?) throws -> Int {
        let n = headers.count
        if createTable {
            var seen = Set<String>(); var fields: [FieldDef] = []
            for i in 0..<n {
                var name = headers[i]; var k = 2
                while !seen.insert(name.lowercased()).inserted { name = "\(headers[i])\(k)"; k += 1 }
                fields.append(FieldDef(name: name, type: TypeDetector.detect(body.map { $0.indices.contains(i) ? $0[i] : "" })))
            }
            try project.createTable(TableDef(name: table, fields: fields))
        }
        let td = try TableData(project: project, table: table)
        let map: [Int: String] = mapping ?? Dictionary(uniqueKeysWithValues: (0..<n).map { ($0, td.def.fields.indices.contains($0) && createTable ? td.def.fields[$0].name : headers[$0]) })
        var count = 0
        try project.db.transaction {
            for (ri, r) in body.enumerated() {
                var vals: [String: String] = [:]
                for (i, name) in map { if r.indices.contains(i), !r[i].isEmpty { vals[name] = r[i] } }
                do { try td.insert(vals); count += 1 }
                catch { throw DBError("Row \(ri + 1): \((error as? DBError)?.message ?? "\(error)")") }
            }
        }
        return count
    }

    public static func exportDelimited(project: Project, table: String, to url: URL, delimiter: Character = ",") throws {
        let r = try project.db.query("SELECT * FROM \(quoteIdent(table))")
        try CSV.write(headers: r.columns, rows: r.rows, delimiter: delimiter).write(to: url, atomically: true, encoding: .utf8)
    }
    public static func exportResult(_ r: QueryResult, to url: URL, delimiter: Character = ",") throws {
        try CSV.write(headers: r.columns, rows: r.rows, delimiter: delimiter).write(to: url, atomically: true, encoding: .utf8)
    }

    // MARK: JSON
    public static func importJSON(project: Project, url: URL, table: String) throws -> Int {
        let obj = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
        guard let arr = obj as? [[String: Any]], !arr.isEmpty else { throw DBError("Expected a JSON array of objects.") }
        var headers: [String] = []
        for o in arr { for k in o.keys.sorted() where !headers.contains(k) { headers.append(k) } }
        let body = arr.map { o in headers.map { k -> String in
            switch o[k] { case nil, is NSNull: return ""
            case let n as NSNumber where CFGetTypeID(n) == CFBooleanGetTypeID(): return n.boolValue ? "Yes" : "No"
            case let s as String: return s
            case let v?: return (try? String(data: JSONSerialization.data(withJSONObject: v, options: [.fragmentsAllowed]), encoding: .utf8)) ?? "\(v)" } } }
        return try importRows(project: project, headers: headers, body: body, table: table, createTable: true, mapping: nil)
    }
    public static func exportJSON(project: Project, table: String, to url: URL) throws {
        let r = try project.db.query("SELECT * FROM \(quoteIdent(table))")
        try exportJSON(r, to: url)
    }
    public static func exportJSON(_ r: QueryResult, to url: URL) throws {
        let arr: [[String: Any]] = r.rows.map { row in
            var o: [String: Any] = [:]
            for (i, c) in r.columns.enumerated() {
                switch row[i] { case .null: o[c] = NSNull(); case .int(let v): o[c] = v; case .real(let v): o[c] = v; case .text(let s): o[c] = s; case .blob(let d): o[c] = d.base64EncodedString() }
            }
            return o }
        try JSONSerialization.data(withJSONObject: arr, options: [.prettyPrinted, .sortedKeys]).write(to: url)
    }

    // MARK: SQLite
    /// Imports all tables from another SQLite database, preserving schema (types, PKs) and foreign keys.
    public static func importSQLite(project: Project, url: URL) throws -> [String] {
        let src = try SQLiteDB(path: url.path, readOnly: true)
        let names = try src.query("SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' AND name NOT LIKE '\\_mx\\_%' ESCAPE '\\'").rows.map { $0[0].description }
        var done: [String] = []
        var rels: [Relationship] = []
        for t in names {
            let info = try src.query("PRAGMA table_info(\(quoteIdent(t)))").rows
            let pkCount = info.filter { ($0[5].intValue ?? 0) > 0 }.count
            let fields: [FieldDef] = info.map { r in
                let decl = r[2].description.uppercased(); let isPK = (r[5].intValue ?? 0) > 0
                let t: FieldType = decl.contains("INT") ? (isPK && pkCount == 1 && decl == "INTEGER" ? .autoNumber : .bigInteger)
                    : (decl.contains("REAL") || decl.contains("FLOA") || decl.contains("DOUB") ? .double : (decl.contains("NUM") || decl.contains("DEC") ? .decimal
                    : (decl.contains("BLOB") ? .blob : (decl.contains("DATE") || decl.contains("TIME") ? .dateTime : (decl.contains("BOOL") ? .boolean : (decl.contains("TEXT") && decl != "TEXT" ? .longText : .shortText))))))
                return FieldDef(name: r[1].description, type: t, isPrimaryKey: isPK, required: (r[3].intValue ?? 0) == 1 && !isPK)
            }
            let uniqueName = (try? project.tableNames().contains { $0.lowercased() == t.lowercased() }) == true ? "\(t)_imported" : t
            try project.createTable(TableDef(name: uniqueName, fields: fields.map { var f = $0; f.maxLength = 0; if f.type == .shortText { f.type = .longText }; return f }))
            let cols = fields.map { quoteIdent($0.name) }.joined(separator: ",")
            let data = try src.query("SELECT \(cols) FROM \(quoteIdent(t))")
            let ph = fields.map { _ in "?" }.joined(separator: ",")
            try project.db.execute("PRAGMA foreign_keys = OFF")
            try project.db.transaction { for r in data.rows { try project.db.execute("INSERT INTO \(quoteIdent(uniqueName))(\(cols)) VALUES(\(ph))", r) } }
            try project.db.execute("PRAGMA foreign_keys = ON")
            for fk in try src.query("PRAGMA foreign_key_list(\(quoteIdent(t)))").rows {
                rels.append(Relationship(parentTable: fk[2].description, parentField: fk[4].description, childTable: uniqueName, childField: fk[3].description))
            }
            done.append(uniqueName)
        }
        for r in rels { try? project.addRelationship(r) }
        return done
    }

    /// Exports the whole project as a plain SQLite database (user tables + FKs only, no app metadata).
    public static func exportSQLite(project: Project, to url: URL) throws {
        try? FileManager.default.removeItem(at: url)
        let dest = try SQLiteDB(path: url.path)
        let rels = try project.relationships()
        try dest.execute("PRAGMA foreign_keys = OFF")
        for t in try project.tableNames() {
            try dest.execute(Project.ddl(try project.loadTable(t), fks: rels))
            let def = try project.loadTable(t)
            let cols = def.fields.filter { $0.type != .calculated }.map { quoteIdent($0.name) }.joined(separator: ",")
            let data = try project.db.query("SELECT \(cols) FROM \(quoteIdent(t))")
            let ph = data.columns.map { _ in "?" }.joined(separator: ",")
            try dest.transaction { for r in data.rows { try dest.execute("INSERT INTO \(quoteIdent(t))(\(cols)) VALUES(\(ph))", r) } }
        }
        dest.close()
    }

    // MARK: XLSX (minimal OOXML via system zip/unzip)
    /// `dateColumns`: indexes whose text values are written as real Excel dates; `currencyColumns`: shown with a currency format.
    public static func exportXLSX(headers: [String], rows: [[DBValue]], to url: URL, dateColumns: Set<Int> = [], currencyColumns: Set<Int> = []) throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("xlsx-\(UUID().uuidString)")
        let fm = FileManager.default
        try fm.createDirectory(at: dir.appendingPathComponent("_rels"), withIntermediateDirectories: true)
        try fm.createDirectory(at: dir.appendingPathComponent("xl/_rels"), withIntermediateDirectories: true)
        try fm.createDirectory(at: dir.appendingPathComponent("xl/worksheets"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        func w(_ p: String, _ s: String) throws { try s.write(to: dir.appendingPathComponent(p), atomically: true, encoding: .utf8) }
        try w("[Content_Types].xml", #"<?xml version="1.0" encoding="UTF-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/></Types>"#)
        try w("xl/styles.xml", #"<?xml version="1.0" encoding="UTF-8"?><styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><numFmts count="2"><numFmt numFmtId="164" formatCode="yyyy\-mm\-dd\ hh:mm"/><numFmt numFmtId="165" formatCode="&quot;$&quot;#,##0.00"/></numFmts><fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts><fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill><fill><patternFill patternType="solid"><fgColor rgb="FFD9E1F2"/></patternFill></fill></fills><borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="4"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/><xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1"/><xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/><xf numFmtId="165" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/></cellXfs></styleSheet>"#)
        try w("_rels/.rels", #"<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>"#)
        try w("xl/workbook.xml", #"<?xml version="1.0" encoding="UTF-8"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="Sheet1" sheetId="1" r:id="rId1"/></sheets></workbook>"#)
        try w("xl/_rels/workbook.xml.rels", #"<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>"#)
        func esc(_ s: String) -> String { s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;") }
        func col(_ i: Int) -> String { var n = i, s = ""; repeat { s = String(UnicodeScalar(UInt8(65 + n % 26))) + s; n = n / 26 - 1 } while n >= 0; return s }
        let widths = headers.indices.map { i in min(60, max(headers[i].count + 3, (rows.prefix(200).map { $0.indices.contains(i) ? $0[i].description.count : 0 }.max() ?? 0) + 2, 8)) }
        var xml = #"<?xml version="1.0" encoding="UTF-8"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews><cols>"#
        for (i, wd) in widths.enumerated() { xml += "<col min=\"\(i + 1)\" max=\"\(i + 1)\" width=\"\(wd)\" customWidth=\"1\"/>" }
        xml += "</cols><sheetData>"
        func excelSerial(_ text: String) -> Double? {
            guard let norm = DateParsing.parse(text) else { return nil }
            let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC")
            for fmt in ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd"] { f.dateFormat = fmt; if let d = f.date(from: norm) { return d.timeIntervalSince1970 / 86400 + 25569 } }
            return nil
        }
        func rowXML(_ r: Int, _ cells: [DBValue], header: Bool = false) -> String {
            var s = "<row r=\"\(r)\">"
            for (i, c) in cells.enumerated() {
                let ref = "\(col(i))\(r)"
                if header { s += "<c r=\"\(ref)\" s=\"1\" t=\"inlineStr\"><is><t xml:space=\"preserve\">\(esc(c.description))</t></is></c>"; continue }
                switch c { case .null: break
                case .int(let v): s += "<c r=\"\(ref)\"\(currencyColumns.contains(i) ? " s=\"3\"" : "")><v>\(v)</v></c>"
                case .real(let v): s += "<c r=\"\(ref)\"\(currencyColumns.contains(i) ? " s=\"3\"" : "")><v>\(v)</v></c>"
                default:
                    if dateColumns.contains(i), let ser = excelSerial(c.description) { s += "<c r=\"\(ref)\" s=\"2\"><v>\(ser)</v></c>" }
                    else { s += "<c r=\"\(ref)\" t=\"inlineStr\"><is><t xml:space=\"preserve\">\(esc(c.description))</t></is></c>" } }
            }
            return s + "</row>"
        }
        xml += rowXML(1, headers.map { .text($0) }, header: true)
        for (i, r) in rows.enumerated() { xml += rowXML(i + 2, r) }
        xml += "</sheetData>" + (headers.isEmpty ? "" : "<autoFilter ref=\"A1:\(col(headers.count - 1))\(rows.count + 1)\"/>") + "</worksheet>"
        try w("xl/worksheets/sheet1.xml", xml)
        try? fm.removeItem(at: url)
        try shell("/usr/bin/zip", ["-q", "-r", "-X", url.path, "[Content_Types].xml", "_rels", "xl"], cwd: dir)
    }

    public static func exportXLSX(project: Project, table: String, to url: URL) throws {
        let r = try project.db.query("SELECT * FROM \(quoteIdent(table))")
        let def = try? project.loadTable(table)
        let types = r.columns.map { c in def?.fields.first { $0.name == c }?.type }
        try exportXLSX(headers: r.columns, rows: r.rows, to: url, dateColumns: Set(types.indices.filter { types[$0] == .dateTime }), currencyColumns: Set(types.indices.filter { types[$0] == .currency }))
    }

    /// Reads first worksheet of an .xlsx into rows of strings.
    /// The worksheets of a workbook in tab order: (name, path inside the zip).
    public static func xlsxSheets(url: URL) throws -> [(name: String, path: String)] {
        func entry(_ p: String) -> Data? { try? shellData("/usr/bin/unzip", ["-p", url.path, p]) }
        guard let wb = entry("xl/workbook.xml"), !wb.isEmpty else { return [("Sheet1", "xl/worksheets/sheet1.xml")] }
        final class WB: NSObject, XMLParserDelegate {
            var sheets: [(String, String)] = []; var rels: [String: String] = [:]
            func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) {
                if e == "sheet", let n = a["name"], let rid = a["r:id"] ?? a.first(where: { $0.key.hasSuffix(":id") })?.value { sheets.append((n, rid)) }
                if e == "Relationship", let id = a["Id"], let t = a["Target"] { rels[id] = t }
            }
        }
        let w = WB(); let x = XMLParser(data: wb); x.delegate = w; x.parse()
        if let rd = entry("xl/_rels/workbook.xml.rels") { let rp = XMLParser(data: rd); rp.delegate = w; rp.parse() }
        let out = w.sheets.map { (name, rid) -> (String, String) in
            var t = w.rels[rid] ?? "worksheets/sheet1.xml"; if t.hasPrefix("/") { t.removeFirst() } else { t = "xl/" + t }
            return (name, t)
        }
        return out.isEmpty ? [("Sheet1", "xl/worksheets/sheet1.xml")] : out
    }
    public static func readXLSX(url: URL, sheet: String? = nil) throws -> [[String]] {
        func entry(_ p: String) -> Data? { try? shellData("/usr/bin/unzip", ["-p", url.path, p]) }
        var shared: [String] = []
        if let d = entry("xl/sharedStrings.xml") { let p = SSParser(); let x = XMLParser(data: d); x.delegate = p; x.parse(); shared = p.items }
        let sheets = try xlsxSheets(url: url)
        guard let pick = sheet.flatMap({ n in sheets.first { $0.name.caseInsensitiveCompare(n) == .orderedSame } }) ?? sheets.first else { throw DBError("The workbook has no worksheets.") }
        guard let data = entry(pick.path), !data.isEmpty else { throw DBError("Could not read worksheet '\(pick.name)' from the workbook.") }
        var dateStyles = Set<Int>()
        if let st = entry("xl/styles.xml"), let txt = String(data: st, encoding: .utf8) {      // cell formats that show dates / times
            var customDate = Set<Int>()
            for m in (try? NSRegularExpression(pattern: "<numFmt\\s+numFmtId=\"(\\d+)\"\\s+formatCode=\"([^\"]*)\""))?.matches(in: txt, range: NSRange(txt.startIndex..., in: txt)) ?? [] {
                if let a = Range(m.range(at: 1), in: txt), let b = Range(m.range(at: 2), in: txt), let id = Int(txt[a]) {
                    let code = txt[b].lowercased().replacingOccurrences(of: "&quot;[^&]*&quot;", with: "", options: .regularExpression)
                    if code.range(of: "[ymdhs]", options: .regularExpression) != nil && !code.contains("0.0") { customDate.insert(id) }
                }
            }
            if let xfs = txt.range(of: "<cellXfs[^>]*>.*?</cellXfs>", options: [.regularExpression]) {
                let block = String(txt[xfs]); var i = 0
                for m in (try? NSRegularExpression(pattern: "<xf\\b[^>]*>"))?.matches(in: block, range: NSRange(block.startIndex..., in: block)) ?? [] {
                    if let r = Range(m.range, in: block), let n = block[r].range(of: "numFmtId=\"(\\d+)\"", options: .regularExpression), let id = Int(block[r][n].filter(\.isNumber)) {
                        if (14...22).contains(id) || (45...47).contains(id) || customDate.contains(id) { dateStyles.insert(i) }
                    }
                    i += 1
                }
            }
        }
        let p = SheetParser(shared: shared, dateStyles: dateStyles); let x = XMLParser(data: data); x.delegate = p; x.parse()
        return p.rows
    }
    public static func importXLSX(project: Project, url: URL, table: String, sheet: String? = nil) throws -> Int {
        let all = try readXLSX(url: url, sheet: sheet)
        guard let h = all.first else { throw DBError("The worksheet is empty.") }
        return try importRows(project: project, headers: h.map(sanitizeName), body: Array(all.dropFirst()).map { r in (0..<h.count).map { r.indices.contains($0) ? r[$0] : "" } }, table: table, createTable: true, mapping: nil)
    }

    // MARK: MDB / ACCDB (compatibility subsystem; read-only via mdbtools)
    public static var mdbToolsAvailable: Bool { mdbBin("mdb-tables") != nil }
    static func mdbBin(_ n: String) -> String? { ["/opt/homebrew/bin/", "/usr/local/bin/", "/usr/bin/"].map { $0 + n }.first { FileManager.default.isExecutableFile(atPath: $0) } }

    /// Warnings from the most recent Access import (e.g. skipped relationships, unconverted objects).
    public static var lastAccessWarnings: [String] = []

    public static func importAccessFile(project: Project, url: URL) throws -> [String] {
        lastAccessWarnings = []
        if AccessBridge.isAvailable {
            let r = try AccessBridge.importFile(project: project, url: url); lastAccessWarnings = r.warnings; return r.tables
        }
        lastAccessWarnings = ["Imported with mdbtools (data only, types re-detected). Install a JDK for full schema/relationship import: brew install openjdk"]
        guard let tables = mdbBin("mdb-tables"), let export = mdbBin("mdb-export") else {
            throw DBError("Reading .mdb/.accdb needs mdbtools. Install with: brew install mdbtools")
        }
        let names = String(data: try shellData(tables, ["-1", url.path]), encoding: .utf8)!.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
        var done: [String] = []
        for n in names {
            let csv = String(data: try shellData(export, ["-D", "%Y-%m-%d %H:%M:%S", url.path, n]), encoding: .utf8) ?? ""
            let rows = CSV.parse(csv)
            guard let h = rows.first else { continue }
            let tname = (try project.tableNames()).contains { $0.lowercased() == n.lowercased() } ? "\(n)_imported" : n
            let body = rows.dropFirst().map { r in (0..<h.count).map { r.indices.contains($0) ? r[$0] : "" } }
            _ = try importRows(project: project, headers: h.map(sanitizeName), body: Array(body), table: tname, createTable: true, mapping: nil)
            done.append(tname)
        }
        return done
    }

    // MARK: process helpers
    @discardableResult
    static func shell(_ exe: String, _ args: [String], cwd: URL? = nil) throws -> Int32 {
        let p = Process(); p.executableURL = URL(fileURLWithPath: exe); p.arguments = args; p.currentDirectoryURL = cwd
        let err = Pipe(); p.standardError = err; p.standardOutput = Pipe()
        try p.run(); p.waitUntilExit()
        if p.terminationStatus != 0 { throw DBError("\(exe) failed: " + (String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "")) }
        return p.terminationStatus
    }
    static func shellData(_ exe: String, _ args: [String]) throws -> Data {
        let p = Process(); p.executableURL = URL(fileURLWithPath: exe); p.arguments = args
        let out = Pipe(), err = Pipe(); p.standardOutput = out; p.standardError = err
        try p.run()
        let d = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
        if p.terminationStatus != 0 { throw DBError("\(exe) failed: " + (String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "")) }
        return d
    }
}

final class SSParser: NSObject, XMLParserDelegate {
    var items: [String] = []; var cur = ""; var inT = false; var inSI = false
    func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) { if e == "si" { cur = ""; inSI = true }; if e == "t" { inT = true } }
    func parser(_ p: XMLParser, foundCharacters s: String) { if inT && inSI { cur += s } }
    func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) { if e == "t" { inT = false }; if e == "si" { items.append(cur); inSI = false } }
}
final class SheetParser: NSObject, XMLParserDelegate {
    let shared: [String]; var rows: [[String]] = []; var row: [String] = []; var t = ""; var ref = ""; var val = ""; var inV = false; var inT = false
    var dateStyles = Set<Int>(); var style = -1
    init(shared: [String], dateStyles: Set<Int> = []) { self.shared = shared; self.dateStyles = dateStyles }
    /// Excel serial (days since 1899-12-30) -> ISO date or date-time text.
    static func isoDate(fromSerial v: Double) -> String {
        let d = Date(timeIntervalSince1970: (v - 25569) * 86400); var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.calendar = cal; f.timeZone = cal.timeZone
        f.dateFormat = v == v.rounded(.down) ? "yyyy-MM-dd" : "yyyy-MM-dd HH:mm:ss"; return f.string(from: d)
    }
    static func colIndex(_ ref: String) -> Int { var n = 0; for c in ref.unicodeScalars where c.value >= 65 && c.value <= 90 { n = n * 26 + Int(c.value - 64) }; return n - 1 }
    func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) {
        if e == "row" { row = [] }
        if e == "c" { t = a["t"] ?? ""; ref = a["r"] ?? ""; val = ""; style = Int(a["s"] ?? "") ?? -1 }
        if e == "v" { inV = true }; if e == "t" { inT = true }
    }
    func parser(_ p: XMLParser, foundCharacters s: String) { if inV || inT { val += s } }
    func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) {
        if e == "v" { inV = false }; if e == "t" { inT = false }
        if e == "c" {
            let idx = SheetParser.colIndex(ref); while row.count < idx { row.append("") }
            if t == "s" { row.append(shared.indices.contains(Int(val) ?? -1) ? shared[Int(val)!] : "") }
            else if (t == "" || t == "n"), dateStyles.contains(style), let d = Double(val) { row.append(SheetParser.isoDate(fromSerial: d)) }
            else { row.append(val) }
        }
        if e == "row" { rows.append(row) }
    }
}

// MARK: HTML and XML (Access "Export ▸ XML File / HTML Document")
extension ImportExport {
    static func esc(_ s: String) -> String { s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;") }
    /// Access encodes characters that are illegal in XML names as `_xHHHH_` (a space becomes `_x0020_`).
    public static func xmlName(_ s: String) -> String {
        var out = ""
        for (i, u) in s.unicodeScalars.enumerated() {
            let ok = (u.properties.isAlphabetic || u == "_" || (i > 0 && (u.properties.numericType != nil || u == "-" || u == ".")))
            out += ok ? String(u) : String(format: "_x%04X_", u.value)
        }
        return out.isEmpty ? "_" : out
    }
    public static func xmlUnname(_ s: String) -> String {
        var out = ""; var i = s.startIndex
        while i < s.endIndex {
            if s[i...].hasPrefix("_x"), let e = s.index(i, offsetBy: 6, limitedBy: s.endIndex), e < s.endIndex, s[e] == "_", let v = UInt32(s[s.index(i, offsetBy: 2)..<e], radix: 16), let u = UnicodeScalar(v) { out.unicodeScalars.append(u); i = s.index(after: e) }
            else { out.append(s[i]); i = s.index(after: i) }
        }
        return out
    }
    public static func exportHTML(headers: [String], rows: [[DBValue]], title: String, to url: URL) throws {
        var h = "<!DOCTYPE html>\n<html><head><meta charset=\"utf-8\"><title>\(esc(title))</title><style>table{border-collapse:collapse;font-family:Calibri,Helvetica,sans-serif}th,td{border:1px solid #bbb;padding:2px 8px}th{background:#dfe3e8}</style></head><body>\n<h2>\(esc(title))</h2>\n<table>\n<tr>" + headers.map { "<th>\(esc($0))</th>" }.joined() + "</tr>\n"
        for r in rows { h += "<tr>" + r.map { "<td>\(esc($0.description))</td>" }.joined() + "</tr>\n" }
        h += "</table>\n</body></html>\n"
        try h.write(to: url, atomically: true, encoding: .utf8)
    }
    public static func exportXML(headers: [String], rows: [[DBValue]], rowName: String, to url: URL) throws {
        let rn = xmlName(rowName); var x = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<dataroot>\n"
        for r in rows {
            x += "<\(rn)>"
            for (i, h) in headers.enumerated() where !r[i].isNull { let n = xmlName(h); x += "<\(n)>\(esc(r[i].description))</\(n)>" }
            x += "</\(rn)>\n"
        }
        x += "</dataroot>\n"; try x.write(to: url, atomically: true, encoding: .utf8)
    }
    public static func exportHTML(project: Project, table: String, to url: URL) throws {
        let r = try project.db.query("SELECT * FROM \(quoteIdent(table))"); try exportHTML(headers: r.columns, rows: r.rows, title: table, to: url)
    }
    public static func exportXML(project: Project, table: String, to url: URL) throws {
        let r = try project.db.query("SELECT * FROM \(quoteIdent(table))"); try exportXML(headers: r.columns, rows: r.rows, rowName: table, to: url)
    }

    /// Reads `<dataroot><Row><Field>…</Field></Row>…</dataroot>` (or any two-level XML) into headers and rows.
    public static func parseXML(url: URL) throws -> (headers: [String], rows: [[String]]) {
        final class P: NSObject, XMLParserDelegate {
            var depth = 0; var headers: [String] = []; var rows: [[String: String]] = []; var cur: [String: String] = [:]; var field = ""; var text = ""
            func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
                depth += 1; if depth == 2 { cur = [:] } else if depth == 3 { field = ImportExport.xmlUnname(e); text = "" }
            }
            func parser(_ p: XMLParser, foundCharacters s: String) { if depth == 3 { text += s } }
            func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) {
                if depth == 3 { cur[field] = text; if !headers.contains(field) { headers.append(field) } } else if depth == 2 { rows.append(cur) }
                depth -= 1
            }
        }
        let parser = XMLParser(contentsOf: url) ?? XMLParser(data: Data()); let d = P(); parser.delegate = d
        guard parser.parse(), !d.headers.isEmpty else { throw DBError("The XML file doesn't contain any records (expected <dataroot><Table><Field>…).") }
        return (d.headers, d.rows.map { r in d.headers.map { r[$0] ?? "" } })
    }
    public static func importXML(project: Project, url: URL, table: String) throws -> Int {
        let (h, rows) = try parseXML(url: url)
        let exists = (try? project.tableNames().contains { $0.caseInsensitiveCompare(table) == .orderedSame }) ?? false
        return try importRows(project: project, headers: h, body: rows, table: table, createTable: !exists, mapping: nil)
    }
}
