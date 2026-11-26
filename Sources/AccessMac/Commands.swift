import SwiftUI
import AppKit
import AccessKit
import UniformTypeIdentifiers

func promptText(_ title: String, _ message: String = "", initial: String = "") -> String? {
    let a = NSAlert(); a.messageText = title; a.informativeText = message
    let f = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24)); f.stringValue = initial; a.accessoryView = f
    a.addButton(withTitle: "OK"); a.addButton(withTitle: "Cancel"); a.window.initialFirstResponder = f
    return a.runModal() == .alertFirstButtonReturn ? f.stringValue : nil
}

extension AppState {
    func undo() { if let u = activeController?.undo { u() } else { NSApp.sendAction(Selector(("undo:")), to: nil, from: nil) } }
    func redo() { if let r = activeController?.redo { r() } else { NSApp.sendAction(Selector(("redo:")), to: nil, from: nil) } }
    func saveActive() { activeController?.save?() ; statusText = "Saved" }

    func command(_ id: String) {
        let needsDB = !["new.db", "open.db"].contains(id)
        if needsDB && project == nil { info("Create or open a database first (File ▸ New / Open)."); return }
        switch id {
        case "save": saveActive()
        case "run": activeController?.run?()
        case "new.table": createObject(.table)
        case "new.tabledesign":
            guard let p = project else { return }
            var i = 1; let ex = (try? p.tableNames()) ?? []; while ex.contains("Table\(i)") { i += 1 }
            do { try p.createTable(TableDef(name: "Table\(i)", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true)])); navVersion += 1; openDoc(.tableDesign("Table\(i)")) } catch { showError(error) }
        case "new.query": createObject(.query)
        case "new.sql":
            guard let p = project else { return }
            var i = 1; let ex = ((try? p.objects(.query)) ?? []).map(\.name); while ex.contains("SQL Query\(i)") { i += 1 }
            var q = QueryDef(); q.rawSQL = "SELECT * FROM " + quoteIdent(((try? p.tableNames()) ?? ["Table1"]).first ?? "Table1") + ";"
            try? p.saveObject(.query, name: "SQL Query\(i)", definition: QueryDefBox(def: q).json()); navVersion += 1; openDoc(.sql("SQL Query\(i)"))
        case "new.form", "new.blankform", "new.formdesign":
            guard let p = project else { return }
            let tables = (try? p.tableNames()) ?? []
            guard !tables.isEmpty else { info("Create a table first."); return }
            let t: String
            if case .datasheet(let n)? = activeDoc?.kind { t = n } else if tables.count == 1 { t = tables[0] } else { guard let s = pickTable(tables, "Select the table or query that the form is based on") else { return }; t = s }
            if id == "new.form" { createFormForTable(t) }
            else {
                var n = "Form1"; var i = 1; let ex = ((try? p.objects(.form)) ?? []).map(\.name); while ex.contains(n) { i += 1; n = "Form\(i)" }
                var f = FormDef(); f.recordSource = t; f.title = n
                try? p.saveObject(.form, name: n, definition: f.json()); navVersion += 1; openDoc(.formDesign(n))
            }
        case let s where s.hasPrefix("new.formtpl:"):
            guard let p = project, let t = (try? p.tableNames())?.first, let tpl = FormDef.templates.first(where: { $0.name == String(s.dropFirst(12)) }), let d = try? p.loadTable(t) else { return }
            var table = t
            if case .datasheet(let n)? = activeDoc?.kind { table = n } else if let tables = try? p.tableNames(), tables.count > 1, let sel = pickTable(tables, "Select the table for the form template") { table = sel }
            let def = (try? p.loadTable(table)) ?? d
            var n = "\(table) Form"; var i = 2; let ex = ((try? p.objects(.form)) ?? []).map(\.name); while ex.contains(n) { n = "\(table) Form \(i)"; i += 1 }
            try? p.saveObject(.form, name: n, definition: tpl.build(def).json()); navVersion += 1; openDoc(.form(n))
        case "new.report", "new.blankreport", "new.reportdesign":
            guard let p = project else { return }
            let tables = (try? p.tableNames()) ?? []
            guard !tables.isEmpty else { info("Create a table first."); return }
            let t: String
            if case .datasheet(let n)? = activeDoc?.kind { t = n } else if tables.count == 1 { t = tables[0] } else { guard let s = pickTable(tables, "Select the table or query that the report is based on") else { return }; t = s }
            createReportForTable(t)
        case "new.macro": createObject(.macro)
        case "new.module": createObject(.module)
        case "tools.relationships": openDoc(.relationships)
        case "tools.compact": runTool("Compact & Repair") { try DatabaseTools(project: $0).compactAndOptimize(); return "The database was compacted and optimized." }
        case "tools.integrity": sheet = .integrity
        case "tools.stats": sheet = .stats
        case "tools.documenter": sheet = .documenter
        case "tools.planner": sheet = .planner
        case "tools.backup": backupDatabase()
        case "tools.restore": restoreDatabase()
        case "tools.dependencies": if let t = tableForTools("Check dependencies of which table?") { sheet = .dependencies(t) }
        case "tools.indexes": if let t = tableForTools("Manage indexes for which table?") { sheet = .indexes(t) }
        case "tools.duplicates": if let t = tableForTools("Find duplicates in which table?") { sheet = .duplicates(t) }
        case "import.csv", "import.tsv", "import.xlsx", "import.json": importFile(id)
        case "import.sqlite":
            let p = NSOpenPanel(); p.title = "Import SQLite database"
            if p.runModal() == .OK, let u = p.url, let proj = project { do { let n = try ImportExport.importSQLite(project: proj, url: u); navVersion += 1; info("Imported \(n.count) table(s): \(n.joined(separator: ", ")).\nRelationships were preserved where present.") } catch { showError(error) } }
        case "import.access":
            let p = NSOpenPanel(); p.title = "Import from Access (.mdb / .accdb)"; p.allowedContentTypes = ["mdb", "accdb"].compactMap { UTType(filenameExtension: $0) }
            guard p.runModal() == .OK, let u = p.url, let proj = project else { return }
            guard AccessBridge.isAvailable || ImportExport.mdbToolsAvailable else { info(AccessBridge.missingReason); return }
            do { let n = try ImportExport.importAccessFile(project: proj, url: u); navVersion += 1; info("Imported \(n.count) table(s) from the Access file.\n\n" + ImportExport.lastAccessWarnings.joined(separator: "\n"), title: "Access import") } catch { showError(error) }
        case "export.accdb", "export.mdb": exportAccess(id == "export.mdb" ? "mdb" : "accdb")
        case "export.csv", "export.tsv", "export.xlsx", "export.json", "export.sqlite": exportFormat = id; sheet = .exportDialog(currentTableName() ?? "")
        case "find": if let t = currentTableName() { activeController?.perform?("find") ; _ = t } 
        case "replace": if let t = currentTableName() { sheet = .findReplace(t) } else { info("Open a table first.") }
        case "view.datasheet":
            switch activeDoc?.kind { case .tableDesign(let n)?: replaceActive(.datasheet(n)); default: activeController?.perform?(id) }
        case "view.design":
            switch activeDoc?.kind {
            case .datasheet(let n)?: replaceActive(.tableDesign(n))
            case .form(let n)?: replaceActive(.formDesign(n))
            default: activeController?.perform?(id) }
        case "view.form":
            if case .formDesign(let n)? = activeDoc?.kind { replaceActive(.form(n)) } else { activeController?.perform?(id) }
        case "view.layout":
            if case .form(let n)? = activeDoc?.kind { replaceActive(.formDesign(n)); activeController?.perform?("view.layout") } else { activeController?.perform?(id) }
        case "tools.reportpdf": break
        default: activeController?.perform?(id)
        }
    }

    var exportFormat: String { get { UserDefaults.standard.string(forKey: "exportFmt") ?? "export.csv" } set { UserDefaults.standard.set(newValue, forKey: "exportFmt") } }

    func replaceActive(_ kind: DocKind) {
        guard let cur = activeDoc, let i = tabs.firstIndex(where: { $0.id == cur.id }) else { return }
        if let existing = tabs.first(where: { $0.kind == kind }) { close(cur.id); activeTab = existing.id; return }
        close(cur.id)
        openDoc(kind)
        if let t = tabs.firstIndex(where: { $0.kind == kind }), t != i, i < tabs.count { let x = tabs.remove(at: t); tabs.insert(x, at: min(i, tabs.count)) }
    }

    func currentTableName() -> String? {
        switch activeDoc?.kind { case .datasheet(let n)?, .tableDesign(let n)?: return n; default: return nil }
    }
    func pickTable(_ tables: [String], _ message: String) -> String? {
        let a = NSAlert(); a.messageText = message
        let pop = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 260, height: 26)); pop.addItems(withTitles: tables); a.accessoryView = pop
        a.addButton(withTitle: "OK"); a.addButton(withTitle: "Cancel")
        return a.runModal() == .alertFirstButtonReturn ? pop.titleOfSelectedItem : nil
    }
    func tableForTools(_ msg: String) -> String? {
        if let t = currentTableName() { return t }
        let tables = (try? project?.tableNames()) ?? []
        if tables.isEmpty { info("This database has no tables yet."); return nil }
        return pickTable(tables ?? [], msg)
    }

    func runTool(_ title: String, _ body: (Project) throws -> String) {
        guard let p = project else { return }
        do { let msg = try body(p); info(msg, title: title) } catch { showError(error, title: title) }
    }

    func importFile(_ id: String) {
        let exts: [String: [String]] = ["import.csv": ["csv", "txt"], "import.tsv": ["tsv", "txt"], "import.xlsx": ["xlsx"], "import.json": ["json"]]
        let p = NSOpenPanel(); p.title = "Import"; p.allowedContentTypes = (exts[id] ?? []).compactMap { UTType(filenameExtension: $0) }
        if p.runModal() == .OK, let u = p.url { sheet = .importWizard(u) }
    }

    func backupDatabase() {
        guard let p = project else { return }
        let s = NSSavePanel(); let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd_HHmm"
        s.nameFieldStringValue = p.url.deletingPathExtension().lastPathComponent + "_backup_" + f.string(from: Date()) + ".macdb"
        guard s.runModal() == .OK, let u = s.url else { return }
        do { try DatabaseTools(project: p).backup(to: u); info("Backup saved to \(u.lastPathComponent).", title: "Back Up Database") } catch { showError(error) }
    }
    func restoreDatabase() {
        guard let p = project else { return }
        let o = NSOpenPanel(); o.title = "Choose a backup to restore"
        guard o.runModal() == .OK, let u = o.url else { return }
        confirm("Restore Backup", "This replaces the current database (\(p.url.lastPathComponent)) with the backup. Continue?", ok: "Restore") { [self] in
            let target = p.url; p.db.close()
            do { try DatabaseTools.restore(from: u, to: target); open(url: target); info("Database restored from backup.") } catch { open(url: target); showError(error) }
        }
    }
}

extension AppState {
    func newSampleDatabase() {
        let p = NSSavePanel(); p.title = "New Sample Database"; p.nameFieldStringValue = "Sales Sample.macdb"
        guard p.runModal() == .OK, let url = p.url else { return }
        do { let proj = try SampleDatabase.create(at: url); proj.db.close(); open(url: url) } catch { showError(error) }
    }
    /// `--open <path>` and `--sample <path>` launch arguments (used for automation / demos).
    func handleLaunchArguments() {
        let a = CommandLine.arguments
        if let i = a.firstIndex(of: "--sample"), a.indices.contains(i + 1) {
            let url = URL(fileURLWithPath: a[i + 1]); if let p = try? SampleDatabase.create(at: url) { p.db.close(); open(url: url) }
        } else if let i = a.firstIndex(of: "--open"), a.indices.contains(i + 1) { open(url: URL(fileURLWithPath: a[i + 1])) }
        if let i = a.firstIndex(of: "--snapshot"), a.indices.contains(i + 1) {
            let out = a[i + 1]
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) {
                guard let v = NSApp.windows.first(where: { $0.contentView != nil && $0.isVisible })?.contentView?.superview ?? NSApp.windows.first?.contentView else { exit(2) }
                guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { exit(3) }
                v.cacheDisplay(in: v.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out)); exit(0)
            }
        }
        if let i = a.firstIndex(of: "--doc"), a.indices.contains(i + 1) {
            let parts = a[i + 1].split(separator: ":", maxSplits: 1).map(String.init)
            if parts.count == 2 { switch parts[0] { case "table": openDoc(.datasheet(parts[1])); case "design": openDoc(.tableDesign(parts[1])); case "query": openDoc(.query(parts[1])); case "form": openDoc(.form(parts[1])); case "formdesign": openDoc(.formDesign(parts[1])); case "report": openDoc(.report(parts[1])); case "macro": openDoc(.macro(parts[1])); default: break } }
            else if a[i + 1] == "relationships" { openDoc(.relationships) }
        }
    }
}

extension AppState {
    /// Writes the whole project to a NEW Access file (tables, data, keys, indexes, relationships). Queries/forms/reports stay in the .macdb.
    func exportAccess(_ ext: String) {
        guard let p = project else { return }
        guard AccessBridge.isAvailable else { info(AccessBridge.missingReason, title: "Export to Access"); return }
        let s = NSSavePanel(); s.title = "Export to Access"; s.nameFieldStringValue = p.url.deletingPathExtension().lastPathComponent + "." + ext
        guard s.runModal() == .OK, var u = s.url else { return }
        if u.pathExtension.lowercased() != ext { u.deletePathExtension(); u.appendPathExtension(ext) }
        statusText = "Exporting to Access…"
        DispatchQueue.global().async {
            do {
                try AccessBridge.export(project: p, to: u)
                DispatchQueue.main.async { self.statusText = "Exported \(u.lastPathComponent)"; self.info("Exported tables, data, keys, indexes and relationships to \(u.lastPathComponent).\n\nQueries, forms, reports, macros and scripts stay in your .macdb project — Access can't store them in this format.", title: "Export to Access") }
            } catch { DispatchQueue.main.async { self.statusText = "Export failed"; self.showError(error, title: "Export to Access failed") } }
        }
    }
}
