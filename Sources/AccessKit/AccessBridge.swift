import Foundation

/// Reads and writes Microsoft Access files (.mdb / .accdb) through `tools/AccessBridge.jar`
/// (a thin CLI over the open-source Jackcess library). This is a *compatibility subsystem*: the native format stays SQLite.
/// Requires a Java runtime (`brew install openjdk`) and the bridge jar (`scripts/setup_access_bridge.sh`).
public enum AccessBridge {
    public struct ImportResult { public var tables: [String]; public var warnings: [String] }

    // MARK: discovery
    public static var javaPath: String? {
        let env = ProcessInfo.processInfo.environment
        var c: [String] = []
        if let h = env["JAVA_HOME"] { c.append(h + "/bin/java") }
        c += ["/opt/homebrew/opt/openjdk/bin/java", "/usr/local/opt/openjdk/bin/java", "/opt/homebrew/opt/openjdk@21/bin/java", "/opt/homebrew/opt/openjdk@17/bin/java"]
        if let hit = c.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) { return hit }
        // /usr/bin/java is a stub that errors when no JDK is installed, so verify it.
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/libexec/java_home"); let out = Pipe(); p.standardOutput = out; p.standardError = Pipe()
        if (try? p.run()) != nil { p.waitUntilExit()
            if p.terminationStatus == 0, let s = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty,
               FileManager.default.isExecutableFile(atPath: s + "/bin/java") { return s + "/bin/java" } }
        return nil
    }
    public static var jarPath: String? {
        var cands: [String] = []
        if let e = ProcessInfo.processInfo.environment["ACCESSMAC_BRIDGE"] { cands.append(e) }
        if let r = Bundle.main.resourcePath { cands.append(r + "/accessbridge/AccessBridge.jar") }
        var dir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        for _ in 0..<6 { cands.append(dir.appendingPathComponent("tools/AccessBridge.jar").path); dir.deleteLastPathComponent() }
        var exe = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
        for _ in 0..<8 { cands.append(exe.appendingPathComponent("tools/AccessBridge.jar").path); exe.deleteLastPathComponent() }
        return cands.first { FileManager.default.fileExists(atPath: $0) }
    }
    public static var isAvailable: Bool { javaPath != nil && jarPath != nil }
    public static var missingReason: String {
        if javaPath == nil { return "A Java runtime is required to read/write Access files.\nInstall one with:  brew install openjdk" }
        if jarPath == nil { return "The Access bridge (tools/AccessBridge.jar) was not found.\nBuild it with:  scripts/setup_access_bridge.sh" }
        return ""
    }

    @discardableResult
    static func run(_ args: [String]) throws -> Data {
        guard let java = javaPath, let jar = jarPath else { throw DBError(missingReason) }
        let p = Process(); p.executableURL = URL(fileURLWithPath: java); p.arguments = ["-Xmx1g", "-jar", jar] + args
        let out = Pipe(), err = Pipe(); p.standardOutput = out; p.standardError = err
        try p.run()
        let errTask = DispatchQueue.global().async { }  // keep stderr drained
        _ = errTask
        var errData = Data(); let g = DispatchGroup(); g.enter()
        DispatchQueue.global().async { errData = err.fileHandleForReading.readDataToEndOfFile(); g.leave() }
        let data = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); g.wait()
        if p.terminationStatus != 0 {
            var m = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Access bridge failed"
            if m.hasPrefix("ERROR: ") { m.removeFirst(7) }
            throw DBError(m.isEmpty ? "Access bridge failed" : m)
        }
        return data
    }

    // MARK: import
    static func mapType(_ c: [String: Any]) -> FieldType {
        let t = c["type"] as? String ?? "TEXT"
        let scale = c["scale"] as? Int ?? 0
        switch t {
        case "BOOLEAN": return .boolean
        case "BYTE", "INT": return .integer
        case "LONG": return (c["auto"] as? Bool ?? false) ? .autoNumber : .integer
        case "BIG_INT": return .bigInteger
        case "NUMERIC": return scale == 0 ? .bigInteger : .decimal
        case "MONEY": return .currency
        case "FLOAT": return .single
        case "DOUBLE": return .double
        case "SHORT_DATE_TIME", "EXT_DATE_TIME": return .dateTime
        case "MEMO": return (c["hyperlink"] as? Bool ?? false) ? .hyperlink : .longText
        case "OLE", "BINARY": return .blob
        case "COMPLEX_TYPE": return .attachment
        default: return .shortText   // TEXT, GUID, …
        }
    }

    public static func importFile(project: Project, url: URL) throws -> ImportResult {
        let schemaData = try run(["inspect", url.path])
        guard let schema = try JSONSerialization.jsonObject(with: schemaData) as? [String: Any], let tables = schema["tables"] as? [[String: Any]] else { throw DBError("Could not read the Access schema.") }
        var created: [String] = [], warnings: [String] = []
        var nameMap: [String: String] = [:]          // Access table name -> our table name
        let existing = Set(try project.tableNames().map { $0.lowercased() })
        var pending: [(table: String, access: String, types: [FieldType], colNames: [String], indexes: [[String: Any]])] = []

        for t in tables {
            let aName = t["name"] as! String
            let cols = t["columns"] as? [[String: Any]] ?? []
            var tname = aName; if existing.contains(tname.lowercased()) || created.contains(where: { $0.lowercased() == tname.lowercased() }) { tname += "_imported" }
            nameMap[aName] = tname
            var fields: [FieldDef] = []
            for c in cols {
                let ft = mapType(c)
                var f = FieldDef(name: c["name"] as! String, type: ft, isPrimaryKey: c["pk"] as? Bool ?? false, required: (c["required"] as? Bool ?? false) && !(c["pk"] as? Bool ?? false))
                if ft == .shortText { f.maxLength = c["length"] as? Int ?? 255 }
                fields.append(f)
            }
            // AutoNumber only works as a single-column primary key in this engine; otherwise keep it numeric.
            let pks = fields.filter { $0.isPrimaryKey }
            for i in fields.indices where fields[i].type == .autoNumber && !(pks.count == 1 && fields[i].isPrimaryKey) { fields[i].type = .integer; warnings.append("\(aName).\(fields[i].name): AutoNumber that is not the sole primary key was imported as a plain number.") }
            try project.createTable(TableDef(name: tname, fields: fields)); created.append(tname)
            pending.append((tname, aName, fields.map(\.type), fields.map(\.name), t["indexes"] as? [[String: Any]] ?? []))
        }

        try project.db.execute("PRAGMA foreign_keys = OFF")
        defer { _ = try? project.db.execute("PRAGMA foreign_keys = ON") }
        for t in pending {
            let data = try run(["rows", url.path, t.access])
            let text = String(decoding: data, as: UTF8.self)
            var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            if lines.last == "" { lines.removeLast() }
            guard lines.count > 0 else { continue }
            let headerCols = lines[0].split(separator: "\t", omittingEmptySubsequences: false).map { unescape(String($0)) ?? "" }
            let colIndex = t.colNames.map { n in headerCols.firstIndex(of: n) }
            let placeholders = t.colNames.map { _ in "?" }.joined(separator: ",")
            let sql = "INSERT INTO \(quoteIdent(t.table))(\(t.colNames.map(quoteIdent).joined(separator: ","))) VALUES(\(placeholders))"
            try project.db.transaction {
                for ln in lines.dropFirst() {
                    let cells = ln.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
                    var params: [DBValue] = []
                    for (i, ft) in t.types.enumerated() {
                        guard let ci = colIndex[i], cells.indices.contains(ci), let v = unescape(cells[ci]) else { params.append(.null); continue }
                        params.append(dbValue(v, ft))
                    }
                    try project.db.execute(sql, params)
                }
            }
            if lines.count - 1 > 0 { _ = try? project.db.execute("UPDATE sqlite_sequence SET seq = (SELECT MAX(rowid) FROM \(quoteIdent(t.table))) WHERE name = ?", [.text(t.table)]) }
            // secondary indexes
            for ix in t.indexes {
                let cols = ix["columns"] as? [String] ?? []; guard !cols.isEmpty else { continue }
                let nm = "ix_\(t.table)_\(cols.joined(separator: "_"))"
                do { try project.db.execute("CREATE \((ix["unique"] as? Bool ?? false) ? "UNIQUE " : "")INDEX \(quoteIdent(nm)) ON \(quoteIdent(t.table))(\(cols.map(quoteIdent).joined(separator: ",")))") }
                catch { warnings.append("Index \(ix["name"] ?? "") on \(t.access) was skipped: \((error as? DBError)?.message ?? "\(error)")") }
            }
        }

        // relationships
        for r in (schema["relationships"] as? [[String: Any]]) ?? [] {
            let pc = r["parentColumns"] as? [String] ?? [], cc = r["childColumns"] as? [String] ?? []
            guard let pT = nameMap[r["parent"] as? String ?? ""], let cT = nameMap[r["child"] as? String ?? ""], pc.count == 1, cc.count == 1 else {
                warnings.append("Relationship \(r["name"] ?? "") was skipped (multi-column or unknown table)."); continue }
            let rel = Relationship(parentTable: pT, parentField: pc[0], childTable: cT, childField: cc[0],
                                   kind: (r["oneToOne"] as? Bool ?? false) ? .oneToOne : .oneToMany,
                                   enforceIntegrity: r["enforce"] as? Bool ?? false, cascadeUpdate: r["cascadeUpdate"] as? Bool ?? false, cascadeDelete: r["cascadeDelete"] as? Bool ?? false)
            do { try project.addRelationship(rel) } catch { warnings.append("Relationship \(pT).\(pc[0]) → \(cT).\(cc[0]) was skipped: \((error as? DBError)?.message ?? "\(error)")") }
        }
        warnings.append("Queries, forms, reports, macros and VBA stored in the Access file are not converted.")
        return ImportResult(tables: created, warnings: warnings)
    }

    static func unescape(_ s: String) -> String? {
        if s == "\\N" { return nil }
        guard s.contains("\\") else { return s }
        var out = ""; var it = s.makeIterator()
        while let c = it.next() { if c == "\\", let n = it.next() { out.append(n == "t" ? "\t" : (n == "n" ? "\n" : (n == "r" ? "\r" : n))) } else { out.append(c) } }
        return out
    }
    static func esc(_ s: String) -> String { s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\t", with: "\\t").replacingOccurrences(of: "\n", with: "\\n").replacingOccurrences(of: "\r", with: "\\r") }

    static func dbValue(_ v: String, _ t: FieldType) -> DBValue {
        switch t {
        case .integer, .bigInteger, .autoNumber, .boolean:
            if let i = Int64(v) { return .int(i) }; if let d = Double(v) { return .int(Int64(d)) }; return .null
        case .decimal, .currency, .single, .double: return Double(v).map { .real($0) } ?? .null
        case .blob, .attachment: return v.hasPrefix("base64:") ? (Data(base64Encoded: String(v.dropFirst(7))).map { .blob($0) } ?? .null) : .null
        default: return .text(v)
        }
    }

    // MARK: export (creates a NEW .mdb / .accdb)
    public static func export(project: Project, to url: URL) throws {
        let ext = url.pathExtension.lowercased()
        guard ext == "mdb" || ext == "accdb" else { throw DBError("Choose a .accdb or .mdb file name.") }
        var spec = "FORMAT\t\(ext == "mdb" ? "V2000" : "V2016")\n"
        let rels = try project.relationships()
        for tn in try project.tableNames() {
            let def = try project.loadTable(tn)
            let fields = def.fields.filter { $0.type != .calculated }
            spec += "T\t\(esc(tn))\n"
            for f in fields {
                let (code, auto): (String, Bool)
                switch f.type {
                case .shortText: (code, auto) = ("TEXT", false)
                case .longText: (code, auto) = ("MEMO", false)
                case .hyperlink: (code, auto) = ("HYPERLINK", false)
                case .integer: (code, auto) = ("LONG", false)
                case .autoNumber: (code, auto) = ("LONG", true)
                case .bigInteger: (code, auto) = ("BIGINT", false)
                case .decimal, .double: (code, auto) = ("DOUBLE", false)
                case .single: (code, auto) = ("FLOAT", false)
                case .currency: (code, auto) = ("MONEY", false)
                case .dateTime: (code, auto) = ("DATE", false)
                case .boolean: (code, auto) = ("BOOL", false)
                case .blob, .attachment: (code, auto) = ("OLE", false)
                case .calculated: continue
                }
                spec += "C\t\(esc(f.name))\t\(code)\t\(f.isPrimaryKey ? 1 : 0)\t\(f.required ? 1 : 0)\t\(auto ? 1 : 0)\t\(f.maxLength)\n"
            }
            for f in fields where !f.isPrimaryKey && (f.unique || f.indexed) { spec += "\(f.unique ? "U" : "I")\t\(esc("ix_\(tn)_\(f.name)"))\t\(esc(f.name))\n" }
            let cols = fields.map { quoteIdent($0.name) }.joined(separator: ",")
            let res = try project.db.query("SELECT \(cols) FROM \(quoteIdent(tn))")
            for row in res.rows {
                spec += "D"
                for v in row { spec += "\t"; switch v { case .null: spec += "\\N"; case .int(let i): spec += String(i); case .real(let d): spec += String(d); case .text(let s): spec += esc(s); case .blob(let d): spec += "base64:" + d.base64EncodedString() } }
                spec += "\n"
            }
        }
        for r in rels where r.parentTable != r.childTable || true {
            spec += "REL\t\(esc(r.name))\t\(esc(r.parentTable))\t\(esc(r.parentField))\t\(esc(r.childTable))\t\(esc(r.childField))\t\(r.enforceIntegrity ? 1 : 0)\t\(r.cascadeUpdate ? 1 : 0)\t\(r.cascadeDelete ? 1 : 0)\n"
        }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("accessspec-\(UUID().uuidString).tsv")
        try spec.write(to: tmp, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: tmp) }
        // write to a temp name first so a failure never leaves a half-written file at the destination
        let staged = url.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString.prefix(8))-\(url.lastPathComponent)")
        defer { try? FileManager.default.removeItem(at: staged) }
        try run(["write", staged.path, tmp.path])
        try? FileManager.default.removeItem(at: url)
        try FileManager.default.moveItem(at: staged, to: url)
    }
}
