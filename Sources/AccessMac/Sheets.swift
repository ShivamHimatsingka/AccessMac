import SwiftUI
import AppKit
import PDFKit
import AccessKit

struct SheetHost: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) var dismiss
    let kind: AppState.SheetKind
    /// Sheets that bring their own Cancel / Close / OK buttons don't get the host's Close button on top of them.
    var showsHostClose: Bool {
        switch kind { case .labels, .linkManager, .importWizard, .exportDialog, .findReplace, .wizard, .dbProperties, .prefs: return false; default: return true }
    }
    var body: some View {
        Group {
            switch kind {
            case .labels: LabelWizardSheet()
            case .linkManager: LinkedTableManagerSheet()
            case .importWizard(let u): ImportWizard(url: u)
            case .exportDialog(let t): ExportDialog(table: t)
            case .findReplace(let t): FindReplaceSheet(table: t)
            case .wizard(let k): WizardSheet(kind: k)
            case .documenter: TextReport(title: "Database Documenter") { try DatabaseTools(project: $0).documentation() }
            case .stats: StatsSheet()
            case .integrity: TextReport(title: "Integrity Check") { p in
                let r = try DatabaseTools(project: p).integrityCheck(); return r == ["ok"] ? "✓ Database integrity check passed. No problems found." : r.joined(separator: "\n") }
            case .dependencies(let t): TextReport(title: "Object Dependencies: \(t)") { p in let d = try DatabaseTools(project: p).dependencies(of: t); return d.isEmpty ? "Nothing depends on '\(t)'." : d.joined(separator: "\n") }
            case .indexes(let t): IndexSheet(table: t)
            case .duplicates(let t): DuplicatesSheet(table: t)
            case .planner: PlannerSheet()
            case .prefs: PrefsSheet()
            case .dbProperties: DatabasePropertiesSheet()
            default: Text("Not available")
            }
        }.overlay(alignment: .bottomTrailing) { if showsHostClose { Button("Close") { dismiss() }.keyboardShortcut(.cancelAction).padding(12) } }
    }
}

struct TextReport: View {
    @EnvironmentObject var app: AppState
    let title: String; let body_: (Project) throws -> String
    @State private var text = ""
    init(title: String, _ b: @escaping (Project) throws -> String) { self.title = title; body_ = b }
    var body: some View {
        VStack(alignment: .leading) { Text(title).font(.headline)
            ScrollView { Text(text).font(.system(.body, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }.padding(6).background(Color.white).border(Theme.ribbonBorder)
            HStack { Button("Copy") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string) }
                Button("Save…") { let s = NSSavePanel(); s.nameFieldStringValue = "\(title).md"; if s.runModal() == .OK, let u = s.url { try? text.write(to: u, atomically: true, encoding: .utf8) } }; Spacer() }.padding(.bottom, 34)
        }.padding(14).frame(width: 720, height: 520).onAppear { do { text = try body_(app.project!) } catch { text = "Error: \(error)" } }
    }
}

struct StatsSheet: View {
    @EnvironmentObject var app: AppState
    @State private var stats: [TableStats] = []; @State private var size: Int64 = 0
    var body: some View {
        VStack(alignment: .leading) { Text("Database Statistics").font(.headline)
            Text("File size: \(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))  •  Tables: \(stats.count)  •  Total records: \(stats.reduce(0) { $0 + $1.rows })")
            Table(stats.map { StatRow(s: $0) }) { TableColumn("Table", value: \.name); TableColumn("Records") { Text("\($0.s.rows)") }; TableColumn("Fields") { Text("\($0.s.fields)") }; TableColumn("Indexes") { Text("\($0.s.indexes)") } }.frame(height: 300)
            Spacer().frame(height: 34)
        }.padding(14).frame(width: 560, height: 460).onAppear { if let p = app.project { let t = DatabaseTools(project: p); stats = (try? t.statistics()) ?? []; size = t.fileSize() } }
    }
    struct StatRow: Identifiable { let s: TableStats; var id: String { s.name }; var name: String { s.name } }
}

struct IndexSheet: View {
    @EnvironmentObject var app: AppState; let table: String
    @State private var idx: [(name: String, unique: Bool, columns: [String])] = []
    @State private var name = ""; @State private var col = ""; @State private var unique = false
    var fields: [String] { (try? app.project?.loadTable(table).fields.map(\.name)) ?? [] }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) { Text("Indexes: \(table)").font(.headline)
            List { ForEach(idx, id: \.name) { i in HStack { Text(i.name); Spacer(); Text(i.columns.joined(separator: ", ")).foregroundColor(.secondary); if i.unique { Text("unique").font(.caption) }
                if !i.name.hasPrefix("sqlite_autoindex") { Button(role: .destructive) { try? DatabaseTools(project: app.project!).dropIndex(i.name); load() } label: { Image(systemName: "trash") }.buttonStyle(.plain) } } } }.frame(height: 220)
            HStack { TextField("Index name", text: $name).frame(width: 150); Picker("Field", selection: $col) { ForEach(fields, id: \.self) { Text($0).tag($0) } }.frame(width: 190); Toggle("Unique", isOn: $unique)
                Button("Create") { do { try DatabaseTools(project: app.project!).createIndex(table: table, name: name.isEmpty ? "ix_\(table)_\(col)" : name, columns: [col], unique: unique); name = ""; load() } catch { app.showError(error) } } }
            Spacer().frame(height: 30)
        }.padding(14).frame(width: 600, height: 400).onAppear { load(); col = fields.first ?? "" }
    }
    func load() { idx = (try? DatabaseTools(project: app.project!).indexes(table: table)) ?? [] }
}

struct DuplicatesSheet: View {
    @EnvironmentObject var app: AppState; let table: String
    @State private var chosen: Set<String> = []; @State private var groups: [DuplicateGroup] = []; @State private var ran = false
    var fields: [String] { (try? app.project?.loadTable(table).fields.map(\.name)) ?? [] }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) { Text("Find Duplicates: \(table)").font(.headline)
            Text("Choose the fields that must match:").font(.caption)
            ScrollView { VStack(alignment: .leading) { ForEach(fields, id: \.self) { f in Toggle(f, isOn: Binding(get: { chosen.contains(f) }, set: { if $0 { chosen.insert(f) } else { chosen.remove(f) } })) } } }.frame(height: 110).border(Theme.ribbonBorder)
            Button("Find") { groups = (try? DatabaseTools(project: app.project!).findDuplicates(table: table, fields: fields.filter { chosen.contains($0) })) ?? []; ran = true }.disabled(chosen.isEmpty)
            List(Array(groups.enumerated()), id: \.offset) { _, g in HStack { Text(g.values.map(\.description).joined(separator: "  |  ")); Spacer(); Text("×\(g.count)").foregroundColor(.red) } }.frame(height: 160)
            if ran { Text("\(groups.count) duplicate group(s) found.").font(.caption) }
            Spacer().frame(height: 30)
        }.padding(14).frame(width: 560, height: 470)
    }
}

struct PlannerSheet: View {
    @EnvironmentObject var app: AppState
    @State private var sql = "SELECT * FROM "; @State private var plan = ""; @State private var timing = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 8) { Text("Performance Analyzer (query plan)").font(.headline)
            TextEditor(text: $sql).font(.system(.body, design: .monospaced)).frame(height: 100).border(Theme.ribbonBorder)
            HStack { Button("Analyze") { run() }; Text(timing).font(.caption).foregroundColor(.secondary) }
            ScrollView { Text(plan).font(.system(.caption, design: .monospaced)).frame(maxWidth: .infinity, alignment: .leading) }.padding(6).background(Color.white).border(Theme.ribbonBorder).frame(height: 160)
            Text("“SCAN” means a full table scan — consider adding an index on the filtered/joined fields (Database Tools ▸ Indexes).").font(.caption).foregroundColor(.secondary)
            Spacer().frame(height: 30)
        }.padding(14).frame(width: 640, height: 460)
    }
    func run() {
        guard let p = app.project else { return }
        do { plan = try DatabaseTools(project: p).queryPlan(sql).joined(separator: "\n"); let r = try QueryRunner(project: p).execute(sql: sql); timing = "\(r.rows.count) rows in \(String(format: "%.2f", r.elapsed * 1000)) ms" } catch { plan = "\(error)" }
    }
}

struct FindReplaceSheet: View {
    @EnvironmentObject var app: AppState; @Environment(\.dismiss) var dismiss
    let table: String
    @State private var find = ""; @State private var rep = ""; @State private var field = ""; @State private var matchCase = false
    @State private var match = FindSpec.Match.anyPart; @State private var forward = true; @State private var status = ""
    var fieldNames: [String] { (try? app.project?.loadTable(table).fields.map(\.name)) ?? [] }
    var spec: FindSpec { FindSpec(find: find, match: match, matchCase: matchCase, field: field.isEmpty ? nil : fieldNames.firstIndex(of: field)) }
    func next(_ fwd: Bool) {
        guard !find.isEmpty else { status = "Enter the text to find."; return }
        status = app.activeController?.findNext?(spec, fwd) ?? "Search key not found."
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) { Text("Find and Replace").font(.headline)
            Grid(alignment: .leading) {
                GridRow { Text("Find What:"); TextField("", text: $find).frame(width: 260) }
                GridRow { Text("Replace With:"); TextField("", text: $rep).frame(width: 260) }
                GridRow { Text("Look In:"); Picker("", selection: $field) { Text("All fields").tag(""); ForEach(fieldNames, id: \.self) { Text($0).tag($0) } }.labelsHidden().frame(width: 260) }
                GridRow { Text("Match:"); Picker("", selection: $match) { ForEach(FindSpec.Match.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.labelsHidden().frame(width: 260) }
                GridRow { Text("Search:"); Picker("", selection: $forward) { Text("Down").tag(true); Text("Up").tag(false) }.pickerStyle(.segmented).labelsHidden().frame(width: 260) }
            }
            Toggle("Match Case", isOn: $matchCase)
            Text(status).font(.system(size: 11)).foregroundColor(.secondary).frame(height: 16)
            HStack { Button("Find Next") { next(forward) }.keyboardShortcut(.defaultAction)
                Button("Replace") {
                    if app.activeController?.replaceCurrent?(spec, rep) == true { next(forward) } else { next(forward); if status.hasPrefix("Found") { status += " (click Replace again to replace it)" } }
                }
                Button("Replace All") {
                    app.confirm("Replace All", "Replace all occurrences of “\(find)” with “\(rep)” in \(table)? This can't be undone.", ok: "Replace") {
                        do { let n = try TableData(project: app.project!, table: table).replaceAll(spec: spec, with: rep); app.openDocRefresh(table); status = "Replaced \(n) value\(n == 1 ? "" : "s")." } catch { app.showError(error) }
                    } }
                Spacer(); Button("Close") { dismiss() }.keyboardShortcut(.cancelAction) }
        }.padding(16).frame(width: 470, height: 310)
    }
}

struct ImportWizard: View {
    @EnvironmentObject var app: AppState; @Environment(\.dismiss) var dismiss
    let url: URL
    @State private var preview: ImportPreview?; @State private var hasHeader = true
    @State private var table = ""; @State private var append = false; @State private var existing = ""
    @State private var err = ""
    @State private var sheetNames: [String] = []
    @State private var sheet = ""
    var ext: String { url.pathExtension.lowercased() }
    var delim: Character { ext == "tsv" ? "\t" : "," }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Import: \(url.lastPathComponent)").font(.headline)
            if ["csv", "tsv", "txt"].contains(ext) { Toggle("First row contains field names", isOn: $hasHeader).onChange(of: hasHeader) { _ in load() }
                Picker("Delimiter", selection: Binding(get: { delimChoice }, set: { delimChoice = $0; load() })) { Text("Comma").tag(","); Text("Tab").tag("\t"); Text("Semicolon").tag(";"); Text("Fixed width").tag("F") }.pickerStyle(.segmented).frame(width: 280) }
            if ext == "xlsx", sheetNames.count > 1 { Picker("Worksheet", selection: Binding(get: { sheet }, set: { sheet = $0; load() })) { ForEach(sheetNames, id: \.self) { Text($0).tag($0) } }.frame(width: 320) }
            Picker("Destination", selection: $append) { Text("New table").tag(false); Text("Append to existing table").tag(true) }.pickerStyle(.segmented).frame(width: 320)
            if append { Picker("Table", selection: $existing) { ForEach((try? app.project?.tableNames()) ?? [], id: \.self) { Text($0).tag($0) } }.frame(width: 300) } else { TextField("New table name", text: $table).frame(width: 300) }
            if let p = preview {
                Text("Preview (detected types shown under field names). Fields are matched to the destination by name when appending.").font(.caption).foregroundColor(.secondary)
                ScrollView([.horizontal, .vertical]) { Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 2) {
                    GridRow { ForEach(Array(p.headers.enumerated()), id: \.offset) { _, h in Text(h).bold() } }
                    GridRow { ForEach(Array(p.types.enumerated()), id: \.offset) { _, t in Text(t.rawValue).font(.caption).foregroundColor(.blue) } }
                    Divider()
                    ForEach(Array(p.rows.prefix(25).enumerated()), id: \.offset) { _, r in GridRow { ForEach(Array(p.headers.indices), id: \.self) { i in Text(r.indices.contains(i) ? r[i] : "").lineLimit(1) } } } }.padding(6) }.background(Color.white).border(Theme.ribbonBorder).frame(height: 230)
            }
            if !err.isEmpty { Text(err).foregroundColor(.red).font(.caption) }
            HStack { Spacer(); Button("Cancel") { dismiss() }; Button("Import") { doImport() }.keyboardShortcut(.defaultAction).disabled(table.isEmpty && !append) }
        }.padding(16).frame(width: 720, height: 560).onAppear { table = url.deletingPathExtension().lastPathComponent.replacingOccurrences(of: " ", with: "_"); existing = ((try? app.project?.tableNames()) ?? []).first ?? ""; delimChoice = ext == "tsv" ? "\t" : ","; load() }
    }
    @State private var delimChoice = ","
    /// Fixed-width files are converted to a temporary tab-separated copy that the delimited import then reads.
    var srcURL: URL {
        guard delimChoice == "F", let text = try? String(contentsOf: url, encoding: .utf8) else { return url }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("fixedwidth-\(abs(url.path.hashValue)).tsv")
        try? FixedWidth.toTabSeparated(text).write(to: tmp, atomically: true, encoding: .utf8); return tmp
    }
    var srcDelim: Character { delimChoice == "F" ? "\t" : Character(delimChoice) }
    func load() {
        err = ""
        do {
            switch ext {
            case "xlsx":
                if sheetNames.isEmpty { sheetNames = (try? ImportExport.xlsxSheets(url: url).map(\.name)) ?? []; if sheet.isEmpty { sheet = sheetNames.first ?? "" } }
                let rows = try ImportExport.readXLSX(url: url, sheet: sheet.isEmpty ? nil : sheet); guard let h = rows.first else { return }
                let n = h.count; let body = Array(rows.dropFirst()); preview = ImportPreview(headers: h, rows: Array(body.prefix(25)), types: (0..<n).map { i in TypeDetector.detect(body.map { $0.indices.contains(i) ? $0[i] : "" }) })
            case "json":
                let arr = (try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [[String: Any]]) ?? []; var h: [String] = []; for o in arr { for k in o.keys.sorted() where !h.contains(k) { h.append(k) } }
                let body = arr.map { o in h.map { "\(o[$0] ?? "")" } }; preview = ImportPreview(headers: h, rows: Array(body.prefix(25)), types: (0..<h.count).map { i in TypeDetector.detect(body.map { $0[i] }) })
            default: preview = try ImportExport.previewDelimited(url: srcURL, delimiter: srcDelim, hasHeader: hasHeader)
            }
        } catch { err = "\(error)"; preview = nil }
    }
    func doImport() {
        guard let p = app.project else { return }
        let t = append ? existing : table
        do {
            let n: Int
            switch ext {
            case "xlsx":
                if append { let rows = try ImportExport.readXLSX(url: url, sheet: sheet.isEmpty ? nil : sheet); let h = rows[0]; let td = try TableData(project: p, table: t); n = try p.db.transaction { var c = 0; for r in rows.dropFirst() { var v: [String: String] = [:]; for (i, name) in h.enumerated() where r.indices.contains(i) && !r[i].isEmpty && td.def.fields.contains(where: { $0.name == name }) { v[name] = r[i] }; try td.insert(v); c += 1 }; return c } }
                else { n = try ImportExport.importXLSX(project: p, url: url, table: t, sheet: sheet.isEmpty ? nil : sheet) }
            case "json": n = try ImportExport.importJSON(project: p, url: url, table: t)
            default:
                if append { let pv = try ImportExport.previewDelimited(url: srcURL, delimiter: srcDelim, hasHeader: hasHeader, limit: 1); let td = try TableData(project: p, table: t)
                    var map: [Int: String] = [:]; for (i, h) in pv.headers.enumerated() where td.def.fields.contains(where: { $0.name.lowercased() == h.lowercased() }) { map[i] = td.def.fields.first { $0.name.lowercased() == h.lowercased() }!.name }
                    guard !map.isEmpty else { err = "No field names in the file match the destination table."; return }
                    n = try ImportExport.importDelimited(project: p, url: srcURL, delimiter: srcDelim, hasHeader: hasHeader, table: t, createTable: false, mapping: map) }
                else { n = try ImportExport.importDelimited(project: p, url: srcURL, delimiter: srcDelim, hasHeader: hasHeader, table: t) }
            }
            app.navVersion += 1; app.openDocRefresh(t); dismiss(); app.info("Imported \(n) record(s) into '\(t)'.", title: "Import")
        } catch { err = (error as? DBError)?.message ?? "\(error)" }
    }
}

struct ExportDialog: View {
    @EnvironmentObject var app: AppState; @Environment(\.dismiss) var dismiss
    @State var table: String
    @State private var fmt = "export.csv"
    var body: some View {
        VStack(alignment: .leading, spacing: 10) { Text("Export").font(.headline)
            Picker("Table", selection: $table) { ForEach((try? app.project?.tableNames()) ?? [], id: \.self) { Text($0).tag($0) } }.frame(width: 320)
            Picker("Format", selection: $fmt) { Text("Text / CSV").tag("export.csv"); Text("Tab-separated").tag("export.tsv"); Text("Excel (.xlsx)").tag("export.xlsx"); Text("JSON").tag("export.json"); Text("HTML document").tag("export.html"); Text("XML file").tag("export.xml"); Text("Fixed-width text").tag("export.txt"); Text("Rich Text / Word (.rtf)").tag("export.rtf"); Text("SQLite database (whole project)").tag("export.sqlite") }.frame(width: 320)
            HStack { Spacer(); Button("Cancel") { dismiss() }; Button("Export…") { go() }.keyboardShortcut(.defaultAction) }
        }.padding(16).frame(width: 400, height: 200).onAppear { fmt = app.exportFormat; if table.isEmpty { table = ((try? app.project?.tableNames()) ?? []).first ?? "" } }
    }
    func go() {
        guard let p = app.project else { return }
        let ext = String(fmt.dropFirst(7)); let sp = NSSavePanel(); sp.nameFieldStringValue = fmt == "export.sqlite" ? "\(app.document?.url.deletingPathExtension().lastPathComponent ?? "database").sqlite" : "\(table).\(ext)"
        guard sp.runModal() == .OK, let u = sp.url else { return }
        do {
            switch ext { case "csv": try ImportExport.exportDelimited(project: p, table: table, to: u); case "tsv": try ImportExport.exportDelimited(project: p, table: table, to: u, delimiter: "\t")
            case "xlsx": try ImportExport.exportXLSX(project: p, table: table, to: u); case "json": try ImportExport.exportJSON(project: p, table: table, to: u); case "html": try ImportExport.exportHTML(project: p, table: table, to: u); case "xml": try ImportExport.exportXML(project: p, table: table, to: u); case "txt": try ImportExport.exportFixedWidth(project: p, table: table, to: u); case "rtf": try ImportExport.exportRTF(project: p, table: table, to: u); default: try ImportExport.exportSQLite(project: p, to: u) }
            dismiss(); app.info("Exported to \(u.lastPathComponent).", title: "Export")
        } catch { app.showError(error) }
    }
}

/// Application-wide preferences (File ▸ Options), stored in the user defaults. `AppOptions` is what the rest of the app reads.
enum AppOptions {
    static var d: UserDefaults { .standard }
    static func bool(_ k: String, _ def: Bool) -> Bool { d.object(forKey: k) == nil ? def : d.bool(forKey: k) }
    static var confirmRecordDeletions: Bool { bool("confirmRecordDeletions", true) }
    static var confirmDocumentDeletions: Bool { bool("confirmDocumentDeletions", true) }
    static var confirmActionQueries: Bool { bool("confirmActionQueries", true) }
    static var defaultGridlines: Bool { bool("dsGridlines", true) }
    static var defaultStripes: Bool { bool("dsStripes", true) }
    static var defaultFontSize: Double { d.object(forKey: "dsFontSize") == nil ? 12 : d.double(forKey: "dsFontSize") }
    static var defaultFormat: String { d.string(forKey: "defaultFormat") ?? "accdb" }
    static var defaultFolder: URL? { (d.string(forKey: "defaultFolder")).flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) } }
    /// Seconds between automatic saves of a changed database; -1 = never (only ⌘S / closing).
    static var autosaveSeconds: Int { d.object(forKey: "autosaveSeconds") == nil ? 2 : d.integer(forKey: "autosaveSeconds") }
    /// "prompt" (ask every run), "disable" (never run scripts / VBA) or "enable" (run without asking).
    static var scriptSecurity: String { d.string(forKey: "scriptSecurity") ?? "prompt" }
}

struct PrefsSheet: View {
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var app: AppState
    @State private var page = "General"
    @State private var autoSave = UserDefaults.standard.bool(forKey: "autoSaveDesign")
    @State private var confirmRecords = AppOptions.confirmRecordDeletions
    @State private var confirmDocs = AppOptions.confirmDocumentDeletions
    @State private var confirmQueries = AppOptions.confirmActionQueries
    @State private var gridlines = AppOptions.defaultGridlines
    @State private var stripes = AppOptions.defaultStripes
    @State private var fontSize = AppOptions.defaultFontSize
    @State private var format = AppOptions.defaultFormat
    @State private var folder = UserDefaults.standard.string(forKey: "defaultFolder") ?? ""
    @State private var security = AppOptions.scriptSecurity
    @State private var autosaveSeconds = AppOptions.autosaveSeconds
    @State private var compactOnClose = false
    @State private var appTitle = ""
    let pages = ["General", "Current Database", "Datasheet", "Client Settings", "Trust Center"]
    func heading(_ t: String) -> some View { VStack(alignment: .leading, spacing: 3) { Text(t).font(.system(size: 12, weight: .semibold)).foregroundColor(StartTheme.text); Rectangle().fill(Color(white: 0.8)).frame(height: 1) }.padding(.top, 10) }
    func check(_ t: String, _ b: Binding<Bool>) -> some View { Toggle(t, isOn: b).toggleStyle(.checkbox).font(.system(size: 12)) }
    var header: (String, String) {
        switch page {
        case "General": return ("slider.horizontal.3", "General options for working with Access.")
        case "Current Database": return ("cylinder", "Options for the current database.")
        case "Datasheet": return ("tablecells", "Change the look of datasheets.")
        case "Client Settings": return ("gearshape", "Change advanced options for working with Access.")
        default: return ("lock.shield", "Help keep your documents safe and your computer secure and healthy.")
        }
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack { Text("Access Options").font(.system(size: 12)).foregroundColor(StartTheme.text); Spacer() }.padding(.horizontal, 10).frame(height: 26).background(Color.white)
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(pages, id: \.self) { t in
                        Text(t).font(.system(size: 12)).foregroundColor(StartTheme.text).padding(.leading, 8).frame(maxWidth: .infinity, alignment: .leading).frame(height: 22)
                            .overlay(page == t ? RoundedRectangle(cornerRadius: 2).stroke(Color.black, lineWidth: 2) : nil).contentShape(Rectangle()).onTapGesture { page = t }
                    }
                    Spacer()
                }.padding(6).frame(width: 140).frame(maxHeight: .infinity).background(Color.white).overlay(Rectangle().stroke(Color(white: 0.78), lineWidth: 1))
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) { Image(systemName: header.0).font(.system(size: 20, weight: .light)).foregroundColor(StartTheme.muted); Text(header.1).font(.system(size: 12)).foregroundColor(StartTheme.text) }
                        switch page {
                        case "General":
                            heading("Creating databases")
                            Picker("Default file format for Blank Database:", selection: $format) { Text("Access 2007 - 2016").tag("accdb"); Text("Access 2000").tag("mdb") }.font(.system(size: 12)).frame(width: 460)
                            HStack { Text("Default database folder:").font(.system(size: 12)); TextField("~/Documents", text: $folder).textFieldStyle(.roundedBorder).frame(width: 240); Button("Browse…") { let o = NSOpenPanel(); o.canChooseDirectories = true; o.canChooseFiles = false; if o.runModal() == .OK, let u = o.url { folder = u.path } } }
                            heading("Saving")
                            Picker("Save data changes to the file:", selection: $autosaveSeconds) { Text("Right away").tag(2); Text("Every 30 seconds").tag(30); Text("Every 5 minutes").tag(300); Text("Only when I save (⌘S) or close").tag(-1) }.font(.system(size: 12)).frame(width: 460)
                            check("Save object designs automatically when closing", $autoSave)
                        case "Current Database":
                            heading("Application Options")
                            HStack { Text("Application Title:").font(.system(size: 12)); TextField("", text: $appTitle).textFieldStyle(.roundedBorder).frame(width: 260) }
                            check("Compact on Close", $compactOnClose)
                        case "Datasheet":
                            heading("Default datasheet appearance")
                            check("Show gridlines", $gridlines); check("Alternate row color", $stripes)
                            HStack { Text("Default font size:").font(.system(size: 12)); Picker("", selection: $fontSize) { ForEach([9.0, 10, 11, 12, 14, 16, 18], id: \.self) { Text("\(Int($0))").tag($0) } }.labelsHidden().frame(width: 80) }
                        case "Client Settings":
                            heading("Confirm")
                            check("Record changes: deleting records", $confirmRecords); check("Document deletions: tables, queries, forms…", $confirmDocs); check("Action queries: update, delete, append, make-table", $confirmQueries)
                        default:
                            heading("Macro and script security")
                            Picker("", selection: $security) { Text("Disable all scripts and VBA").tag("disable"); Text("Ask me each time (recommended)").tag("prompt"); Text("Enable all scripts without asking").tag("enable") }.pickerStyle(.radioGroup).labelsHidden()
                            Text("Scripts run in a sandbox with only the permissions they declare.").font(.system(size: 11)).foregroundColor(.secondary)
                        }
                        Spacer()
                    }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
                }.background(Color.white)
            }.frame(maxHeight: .infinity)
            HStack { Spacer()
                Button("OK") { save(); dismiss() }.keyboardShortcut(.defaultAction).frame(width: 80)
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).frame(width: 80)
            }.padding(10).background(Color.white)
        }.frame(width: 700, height: 460).overlay(Rectangle().stroke(StartTheme.accent, lineWidth: 1))
        .onAppear { if let p = app.project { let pr = p.properties; compactOnClose = pr.compactOnClose; appTitle = pr.title } }
    }
    func save() {
        let d = UserDefaults.standard
        d.set(autoSave, forKey: "autoSaveDesign"); d.set(confirmRecords, forKey: "confirmRecordDeletions"); d.set(confirmDocs, forKey: "confirmDocumentDeletions"); d.set(confirmQueries, forKey: "confirmActionQueries")
        d.set(gridlines, forKey: "dsGridlines"); d.set(stripes, forKey: "dsStripes"); d.set(fontSize, forKey: "dsFontSize"); d.set(format, forKey: "defaultFormat"); d.set(folder, forKey: "defaultFolder"); d.set(security, forKey: "scriptSecurity"); d.set(autosaveSeconds, forKey: "autosaveSeconds")
        if let p = app.project { var pr = p.properties; if pr.compactOnClose != compactOnClose || pr.title != appTitle { pr.compactOnClose = compactOnClose; pr.title = appTitle; try? p.setProperties(pr); app.navVersion += 1 } }
    }
}


/// Form / Report / Query Wizard: pick a table and fields, then build the object.
struct WizardSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) var dismiss
    let kind: String
    @State private var table = ""
    @State private var chosen: [String] = []
    @State private var groupBy = ""
    @State private var layout = "Columnar"
    @State private var name = ""
    var tables: [String] { (try? app.project?.tableNames()) ?? [] }
    var fields: [FieldDef] { (try? app.project?.loadTable(table).fields) ?? [] }
    var heading: String { kind == "form" ? "Form Wizard" : (kind == "report" ? "Report Wizard" : "Simple Query Wizard") }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack { Text(heading).font(.system(size: 12)); Spacer() }.padding(.horizontal, 10).frame(height: 30).background(Color(hex: 0xEBF1DD))
            VStack(alignment: .leading, spacing: 12) {
                Text("Which fields do you want on your \(kind)?").font(.system(size: 13))
                HStack(spacing: 8) { Text("Tables:").font(.system(size: 12)); AccessPicker(selection: $table, options: tables.map { ($0, $0) }, width: 200) }
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) { Text("Available Fields:").font(.system(size: 12))
                        ScrollView { VStack(alignment: .leading, spacing: 0) { ForEach(fields.filter { !chosen.contains($0.name) }) { f in
                            Text(f.name).font(.system(size: 12)).padding(.horizontal, 5).frame(maxWidth: .infinity, alignment: .leading).frame(height: 20).contentShape(Rectangle()).onTapGesture(count: 2) { chosen.append(f.name) } } } }
                            .frame(width: 190, height: 150).background(Color.white).overlay(Rectangle().stroke(Color(white: 0.72), lineWidth: 1)) }
                    VStack(spacing: 6) {
                        flat(">") { if let f = fields.first(where: { !chosen.contains($0.name) }) { chosen.append(f.name) } }
                        flat(">>") { chosen = fields.map(\.name) }
                        flat("<") { _ = chosen.popLast() }
                        flat("<<") { chosen = [] }
                    }.padding(.top, 22)
                    VStack(alignment: .leading, spacing: 4) { Text("Selected Fields:").font(.system(size: 12))
                        ScrollView { VStack(alignment: .leading, spacing: 0) { ForEach(chosen, id: \.self) { n in
                            Text(n).font(.system(size: 12)).padding(.horizontal, 5).frame(maxWidth: .infinity, alignment: .leading).frame(height: 20).contentShape(Rectangle()).onTapGesture(count: 2) { chosen.removeAll { $0 == n } } } } }
                            .frame(width: 190, height: 150).background(Color.white).overlay(Rectangle().stroke(Color(white: 0.72), lineWidth: 1)) }
                }
                if kind == "form" { HStack(spacing: 8) { Text("Layout:").font(.system(size: 12)); AccessPicker(selection: $layout, options: [("Columnar", "Columnar"), ("Tabular", "Tabular"), ("Datasheet", "Datasheet")], width: 160) } }
                if kind == "report" { HStack(spacing: 8) { Text("Group by:").font(.system(size: 12)); AccessPicker(selection: $groupBy, options: [("(none)", "")] + chosen.map { ($0, $0) }, width: 200) } }
                HStack(spacing: 8) { Text(kind == "form" ? "Form title:" : (kind == "report" ? "Report title:" : "Query title:")).font(.system(size: 12)); TextField("", text: $name).textFieldStyle(.plain).padding(.horizontal, 5).frame(width: 240, height: 22).background(Color.white).overlay(Rectangle().stroke(Color(white: 0.72), lineWidth: 1)) }
                HStack { Spacer(); flat("Cancel", w: 90) { dismiss() }; flat("Finish", w: 90, primary: true, enabled: !chosen.isEmpty && !name.isEmpty) { finish() } }
            }.padding(16)
        }.frame(width: 560).background(Color(hex: 0xF0F0F0)).onAppear { table = app.currentTableName().flatMap { tables.contains($0) ? $0 : nil } ?? tables.first ?? ""; name = "" }
        .onChange(of: table) { _ in chosen = []; name = table }
    }
    func flat(_ t: String, w: CGFloat = 34, primary: Bool = false, enabled: Bool = true, _ a: @escaping () -> Void) -> some View {
        Button(action: a) { Text(t).font(.system(size: 12)).foregroundColor(enabled ? Theme.text : Theme.textDisabled).frame(width: w, height: 24).background(Color(white: 0.98)).overlay(Rectangle().stroke(primary ? Color.black.opacity(0.75) : Color(white: 0.72), lineWidth: primary ? 1.5 : 1)) }.buttonStyle(.plain).disabled(!enabled)
    }
    func unique(_ k: ObjectKind, _ base: String) -> String {
        let ex = ((try? app.project?.objects(k)) ?? []).map(\.name); var n = base; var i = 2; while ex.contains(n) { n = "\(base) \(i)"; i += 1 }; return n
    }
    func finish() {
        guard let p = app.project, let def = try? p.loadTable(table) else { return }
        let picked = chosen.compactMap { n in def.fields.first { $0.name == n } }
        do {
            switch kind {
            case "form":
                var f = FormDef.generate(for: TableDef(name: def.name, fields: picked)); f.title = name; f.recordSource = table
                if layout == "Datasheet" { f.defaultView = "Datasheet" } else if layout == "Tabular" { f.defaultView = "Continuous Forms" }
                let n = unique(.form, name); try p.saveObject(.form, name: n, definition: f.json()); app.navVersion += 1; dismiss(); app.openDoc(.form(n))
            case "report":
                var r = ReportDef.generate(for: TableDef(name: def.name, fields: picked)); r.recordSource = table; r.title = name; r.groupBy = groupBy
                let w = 532.0 / Double(max(picked.count, 1)); for i in r.columns.indices { r.columns[i].width = w }
                let n = unique(.report, name); try p.saveObject(.report, name: n, definition: r.json()); app.navVersion += 1; dismiss(); app.openDoc(.report(n))
            default:
                var q = QueryDef(); q.tables = [table]; q.fields = picked.map { QueryField(table: table, field: $0.name) }
                let n = unique(.query, name); try p.saveObject(.query, name: n, definition: QueryDefBox(def: q).json()); app.navVersion += 1; dismiss(); app.openDoc(.query(n))
            }
        } catch { app.showError(error) }
    }
}


/// External Data ▸ Linked Table Manager: every linked table with its source, row count and last refresh; refresh, relink to a new file, or convert to a local table.
struct LinkedTableManagerSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) var dismiss
    @State private var links: [(String, LinkInfo)] = []
    @State private var selected: Set<String> = []
    @State private var status = ""
    func reload() { links = (app.project.map { LinkedTables.all($0) } ?? [:]).sorted { $0.key < $1.key }.map { ($0.key, $0.value) } }
    func fmt(_ t: Double) -> String { let d = DateFormatter(); d.dateStyle = .short; d.timeStyle = .short; return d.string(from: Date(timeIntervalSince1970: t)) }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Linked Table Manager").font(.headline)
            if links.isEmpty { Text("There are no linked tables. Use External Data ▸ Link to Data Source.").foregroundColor(.secondary).padding(.vertical, 30).frame(maxWidth: .infinity) }
            else {
                List(selection: $selected) {
                    ForEach(links, id: \.0) { name, i in
                        HStack(spacing: 10) {
                            AccessIcon(name: "link", size: 14)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(name).font(.system(size: 12, weight: .semibold))
                                Text((i.path as NSString).abbreviatingWithTildeInPath + (i.source.isEmpty ? "" : "  ▸  \(i.source)")).font(.system(size: 11)).foregroundColor(.secondary).lineLimit(1).truncationMode(.middle)
                            }
                            Spacer()
                            if !FileManager.default.fileExists(atPath: i.path) { Text("source missing").font(.system(size: 11)).foregroundColor(.red) }
                            else if LinkedTables.sourceChanged(i) { Text("changed").font(.system(size: 11)).foregroundColor(.orange) }
                            Text("\(i.rows) rows · \(fmt(i.refreshed))").font(.system(size: 11)).foregroundColor(.secondary)
                        }.tag(name)
                    }
                }.frame(width: 640, height: 220)
            }
            if !status.isEmpty { Text(status).font(.caption).foregroundColor(.secondary) }
            HStack {
                Button("Refresh Selected") { run { p, t in "\(t): \(try LinkedTables.refresh(project: p, table: t)) rows" } }.disabled(selected.isEmpty)
                Button("Refresh All") { selected = Set(links.map(\.0)); run { p, t in "\(t): \(try LinkedTables.refresh(project: p, table: t)) rows" } }.disabled(links.isEmpty)
                Button("Convert to Local") { run { p, t in try LinkedTables.unlink(p, t); return "\(t): now a local table" } }.disabled(selected.isEmpty)
                Spacer(); Button("Close") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.padding(16).onAppear { reload() }
    }
    func run(_ f: (Project, String) throws -> String) {
        guard let p = app.project else { return }
        status = selected.sorted().map { t in (try? f(p, t)) ?? "\(t): failed" }.joined(separator: "   ")
        app.navVersion += 1; reload()
    }
}


/// Create ▸ Labels: pick a table, write the label text with [Field] placeholders, choose a label sheet, preview or print.
struct LabelWizardSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) var dismiss
    @State private var table = ""
    @State private var template = ""
    @State private var sheetIdx = 0
    @State private var skip = 0
    @State private var filter = ""
    @State private var fontSize = 10.0
    @State private var status = ""
    var tables: [String] { (try? app.project?.tableNames()) ?? [] }
    var fields: [String] { (try? app.project?.loadTable(table).fields.map(\.name)) ?? [] }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Label Wizard").font(.headline)
            Picker("Table", selection: $table) { ForEach(tables, id: \.self) { Text($0).tag($0) } }.frame(width: 420)
                .onChange(of: table) { _ in if template.isEmpty || template.contains("[") { template = defaultTemplate() } }
            Picker("Label sheet", selection: $sheetIdx) { ForEach(LabelSheet.all.indices, id: \.self) { Text(LabelSheet.all[$0].name).tag($0) } }.frame(width: 520)
            Text("Label text — put field names in square brackets. Lines that end up empty are left out.").font(.caption).foregroundColor(.secondary)
            TextEditor(text: $template).font(.system(size: 13, design: .monospaced)).frame(width: 520, height: 90).border(Color(white: 0.75))
            ScrollView(.horizontal) { HStack { ForEach(fields, id: \.self) { f in Button("[\(f)]") { template += (template.isEmpty || template.hasSuffix("\n") || template.hasSuffix(" ") ? "" : " ") + "[\(f)]" }.buttonStyle(.bordered).font(.system(size: 11)) } } }.frame(width: 520, height: 34)
            HStack { Text("Font size"); TextField("", value: $fontSize, formatter: NumberFormatter()).frame(width: 40); Stepper("", value: $fontSize, in: 6...18).labelsHidden()
                Text("Skip labels"); TextField("", value: $skip, formatter: NumberFormatter()).frame(width: 40) }
            HStack { Text("Only records where"); TextField("optional, e.g. [Country] = \"UK\"", text: $filter).textFieldStyle(.roundedBorder).frame(width: 330) }
            if !status.isEmpty { Text(status).font(.caption).foregroundColor(.secondary) }
            HStack { Spacer(); Button("Close") { dismiss() }; Button("Print…") { go(print: true) }.disabled(table.isEmpty); Button("Preview") { go(print: false) }.keyboardShortcut(.defaultAction).disabled(table.isEmpty) }
        }.padding(16).frame(width: 560).onAppear { table = app.currentTableName().flatMap { tables.contains($0) ? $0 : nil } ?? tables.first ?? ""; template = defaultTemplate() }
    }
    func defaultTemplate() -> String {
        let f = fields; let pick = { (names: [String]) in f.first { n in names.contains { n.localizedCaseInsensitiveContains($0) } } }
        let name = pick(["name", "company", "contact"]) ?? f.dropFirst().first ?? f.first ?? ""
        let rest = [pick(["address", "street"]), pick(["city"]), pick(["country", "state"])].compactMap { $0 }
        return ([name] + rest).map { "[\($0)]" }.joined(separator: "\n")
    }
    func go(print: Bool) {
        guard let p = app.project else { return }
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("labels-\(UUID().uuidString.prefix(6)).pdf")
        do {
            let n = try LabelEngine.renderPDF(project: p, table: table, template: template, sheet: LabelSheet.all[sheetIdx], filter: filter, skip: max(0, skip), fontSize: fontSize, to: out)
            status = "\(n) sheet(s) created."
            if print { guard let doc = PDFDocument(url: out) else { return }; doc.printOperation(for: NSPrintInfo.shared, scalingMode: .pageScaleNone, autoRotate: false)?.run() }
            else { NSWorkspace.shared.open(out) }
        } catch { app.showError(error) }
    }
}


/// File ▸ Info ▸ Database Properties: one dialog for the summary properties stored in the database file.
struct DatabasePropertiesSheet: View {
    @EnvironmentObject var app: AppState; @Environment(\.dismiss) var dismiss
    @State private var p = DatabaseProperties()
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Database Properties").font(.headline)
            Grid(alignment: .leading, verticalSpacing: 6) {
                GridRow { Text("Title:"); TextField("", text: $p.title).frame(width: 300) }
                GridRow { Text("Subject:"); TextField("", text: $p.subject) }
                GridRow { Text("Author:"); TextField("", text: $p.author) }
                GridRow { Text("Manager:"); TextField("", text: $p.manager) }
                GridRow { Text("Company:"); TextField("", text: $p.company) }
                GridRow { Text("Category:"); TextField("", text: $p.category) }
                GridRow { Text("Keywords:"); TextField("", text: $p.keywords) }
                GridRow { Text("Comments:"); TextField("", text: $p.comments) }
            }
            Toggle("Compact on Close", isOn: $p.compactOnClose)
            if let d = app.document { Text("\(d.url.path)\n\(ByteCountFormatter.string(fromByteCount: ((try? FileManager.default.attributesOfItem(atPath: d.url.path))?[.size] as? Int64) ?? 0, countStyle: .file))  •  Access \(d.format.replacingOccurrences(of: "V", with: ""))").font(.system(size: 11)).foregroundColor(.secondary) }
            HStack { Spacer(); Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction); Button("OK") { if let pr = app.project { try? pr.setProperties(p) }; app.navVersion += 1; dismiss() }.keyboardShortcut(.defaultAction) }
            Spacer().frame(height: 14)
        }.padding(16).frame(width: 430, height: 400)
        .onAppear { if let pr = app.project { p = pr.properties } }
    }
}
