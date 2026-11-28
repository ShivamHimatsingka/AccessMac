import SwiftUI
import AppKit
import AccessKit
import UniformTypeIdentifiers

func promptText(_ title: String, _ message: String = "", initial: String = "") -> String? {
    let a = AccessAlert(); a.messageText = title; a.informativeText = message
    let f = NSTextField(frame: NSRect(x: 0, y: 0, width: max(260, min(380, 140 + initial.count * 6)), height: 24)); f.stringValue = initial; a.accessoryView = f
    a.addButton(withTitle: "OK"); a.addButton(withTitle: "Cancel");
    return a.runModal() == .alertFirstButtonReturn ? f.stringValue : nil
}

/// Access's Zoom box (Shift+F2): a large editor for a long text value. Returns the edited text, or nil if cancelled.
func promptZoom(_ title: String, initial: String) -> String? {
    let a = AccessAlert(); a.messageText = title; a.informativeText = ""
    let sv = NSScrollView(frame: NSRect(x: 0, y: 0, width: 460, height: 220)); sv.hasVerticalScroller = true; sv.borderType = .bezelBorder
    let tv = NSTextView(frame: sv.bounds); tv.isRichText = false; tv.font = NSFont.systemFont(ofSize: 13); tv.string = initial; tv.autoresizingMask = [.width]; tv.isVerticallyResizable = true
    sv.documentView = tv; a.accessoryView = sv; a.addButton(withTitle: "OK"); a.addButton(withTitle: "Cancel")
    return a.runModal() == .alertFirstButtonReturn ? tv.string : nil
}
/// The Date Picker shown beside date fields: pick a date (and optionally a time). Returns ISO text.
func promptDate(_ title: String, initial: String) -> String? {
    let a = AccessAlert(); a.messageText = title; a.informativeText = ""
    let dp = NSDatePicker(frame: NSRect(x: 0, y: 0, width: 280, height: 170)); dp.datePickerStyle = .clockAndCalendar; dp.datePickerElements = [.yearMonthDay, .hourMinuteSecond]
    dp.dateValue = AccessDates.parse(initial) ?? Date()
    a.accessoryView = dp; a.addButton(withTitle: "OK"); a.addButton(withTitle: "Cancel")
    guard a.runModal() == .alertFirstButtonReturn else { return nil }
    let withTime = initial.contains(":") || Calendar.current.dateComponents([.hour, .minute, .second], from: dp.dateValue) != Calendar.current.dateComponents([.hour, .minute, .second], from: AccessDates.parse(initial) ?? Date())
    return AccessDates.iso(dp.dateValue, includeTime: withTime)
}

func promptSecret(_ title: String, _ message: String = "") -> String? {
    let a = AccessAlert(); a.messageText = title; a.informativeText = message
    let f = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24)); a.accessoryView = f
    a.addButton(withTitle: "OK"); a.addButton(withTitle: "Cancel")
    return a.runModal() == .alertFirstButtonReturn ? f.stringValue : nil
}

extension AppState {
    /// Asks for the database password (3 tries). Returns false when the user cancels or fails.
    func unlockIfNeeded(_ p: Project, name: String) -> Bool {
        guard p.hasPassword else { return true }
        for attempt in 0..<3 {
            guard let pw = promptSecret("Password Required", attempt == 0 ? "Enter the password for \(name)." : "Incorrect password. Try again.") else { return false }
            if p.verifyPassword(pw) { return true }
        }
        return false
    }
    func undo() { if let u = activeController?.undo { u() } else { NSApp.sendAction(Selector(("undo:")), to: nil, from: nil) } }
    func redo() { if let r = activeController?.redo { r() } else { NSApp.sendAction(Selector(("redo:")), to: nil, from: nil) } }
    func saveActive() { activeController?.save?(); activeController?.dirty = false; if saveDocumentNow() { statusText = "Saved" } }

    func command(_ id: String) {
        let needsDB = !["new.db", "open.db", "help.docs", "help.shortcuts", "help.about"].contains(id)
        if needsDB && project == nil { info("Create or open a database first (File ▸ New / Open)."); return }
        switch id {
        case "save": saveActive()
        case "help.docs": info("Everything you create lives inside the .accdb / .mdb file itself.\n\n• Home ▸ View switches Datasheet / Design views.\n• Create builds tables, queries, forms, reports and macros.\n• Double-click an object in the Navigation Pane to open it; right-click for more.\n• Use 'Tell me what you want to do' to find any command.", title: "Help")
        case "help.shortcuts": info("⌘N New database    ⌘O Open    ⌘S Save    ⌘Z Undo    ⇧⌘Z Redo\n⌥⌘D Datasheet view    ⌘R Run    ⌘, Settings\nF11-style Navigation Pane toggle: use the « button.", title: "Keyboard Shortcuts")
        case "help.about": info("Access for Mac — an independent, native database app that reads and writes Microsoft Access (.accdb / .mdb) files.", title: "About")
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
        case "new.formwizard": sheet = .wizard("form")
        case "new.reportwizard": sheet = .wizard("report")
        case "new.labels": sheet = .labels
        case "new.querywizard": sheet = .wizard("query")
        case "new.navform":
            guard let p = project else { break }
            let forms = ((try? p.objects(.form)) ?? []).map(\.name)
            guard !forms.isEmpty else { info("Create at least one form first; a navigation form shows your forms as tabs.", title: "Navigation Form"); break }
            guard let v = promptText("Navigation Form", "Forms to show as navigation tabs (comma separated):", initial: forms.joined(separator: ", ")) else { break }
            let chosen = v.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { forms.contains($0) }
            guard !chosen.isEmpty else { info("None of those are existing forms."); break }
            var n = "Navigation Form"; var i = 2; while forms.contains(n) { n = "Navigation Form \(i)"; i += 1 }
            do { try p.saveObject(.form, name: n, definition: FormDef.navigation(title: n, forms: chosen).json()); navVersion += 1; openDoc(.form(n)) } catch { showError(error) }
        case "edit.pasteappend":
            guard let p = project, let t = currentTableName() ?? pickTable((try? p.tableNames()) ?? [], "Paste the clipboard rows as new records in which table?") else { break }
            guard let text = NSPasteboard.general.string(forType: .string), !text.isEmpty else { info("The clipboard has no rows to paste."); break }
            do { let n = try TableData(project: p, table: t).pasteAppend(text: text); navVersion += 1; openDocRefresh(t); statusText = "Pasted \(n) record\(n == 1 ? "" : "s") into \(t)." } catch { showError(error) }
        case "file.saveobjectas":
            guard let p = project, let k = activeDoc?.kind, let (label, name) = kindLabel(k) ?? { if case .datasheet(let n) = k { return ("table", n) }; if case .form(let n) = k { return ("form", n) }; return nil }() else { info("Open a table, query, form, report, macro or module first.", title: "Save Object As"); break }
            let kind: ObjectKind = ["table": .table, "query": .query, "form": .form, "report": .report, "macro": .macro, "module": .module][label] ?? .query
            guard let n = promptText("Save As", "Save \(label) '\(name)' to:", initial: "Copy of \(name)") else { break }
            do { try p.copyObject(kind, name, n); navVersion += 1; statusText = "Saved \(label) '\(name)' as '\(n)'." } catch { showError(error) }
        case "tools.split":
            guard let d = document, let p = project else { break }
            confirm("Database Splitter", "The Database Splitter moves your tables and their data into a new back-end database. This file keeps its forms, reports, queries and macros, with linked tables that read and write the back end.\n\nSplit '\(d.url.lastPathComponent)' now?", ok: "Split Database") { [self] in
                let sp = NSSavePanel(); sp.title = "Create Back-end Database"; sp.nameFieldStringValue = d.url.deletingPathExtension().lastPathComponent + "_be." + d.url.pathExtension; sp.allowedContentTypes = [Self.accdbType, Self.mdbType]
                guard sp.runModal() == .OK, let u = sp.url else { return }
                do {
                    for t in tabs { controllers[t.id]?.save?() }
                    try d.save()
                    let moved = try DatabaseSplitter.split(d, backendURL: u)
                    closeTabs { _ in true }; navVersion += 1
                    info("Moved \(moved.count) table\(moved.count == 1 ? "" : "s") to \(u.lastPathComponent). This database now links to them.", title: "Database Splitter")
                } catch { showError(error) }
            }
        case "tools.analyzetable":
            guard let p = project, let t = currentTableName() ?? pickTable((try? p.tableNames()) ?? [], "Analyze which table?") else { break }
            guard let rep = try? TableAnalyzer.repetitionReport(p, table: t) else { break }
            let hint = rep.filter { $0.total > 1 && $0.distinct > 0 && $0.distinct < $0.total }.map { "\($0.field) (\($0.distinct) distinct of \($0.total))" }.joined(separator: ", ")
            guard let v = promptText("Table Analyzer", "Fields that repeat: \(hint.isEmpty ? "none" : hint)\n\nFields to move into a new table (comma separated):", initial: "") , !v.isEmpty else { break }
            guard let name = promptText("Table Analyzer", "Name for the new table:", initial: "\(t)Lookup") else { break }
            do { let n = try TableAnalyzer.split(p, table: t, fields: v.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }, lookup: name); navVersion += 1; openDocRefresh(t); info("Created '\(name)' with \(n) records and linked it to '\(t)'.", title: "Table Analyzer") } catch { showError(error) }
        case "new.switchboard":
            guard let p = project else { break }
            guard let v = promptText("Switchboard Manager", "Items: kind:Name[=Button text], comma separated (forms, reports, tables, queries, macros):", initial: ((try? p.objects(.form)) ?? []).prefix(3).map { "form:\($0.name)" }.joined(separator: ", ")) else { break }
            do { try Switchboard.create(p, items: Switchboard.parse(v)); navVersion += 1; openDoc(.form("Switchboard")) } catch { showError(error) }
        case "spec.save":
            guard let p = project, let name = promptText("Save Export", "Name for this saved export:", initial: "Export1"),
                  let t = pickTable((try? p.tableNames()) ?? [], "Table to export:"), let fmt = promptText("Save Export", "Format (csv, json, xlsx):", initial: "csv"),
                  let path = promptText("Save Export", "File path to write each time:", initial: "~/Documents/\(t).\(fmt)") else { break }
            do { try SavedSpecs.save(p, export: true, name: name, format: fmt.lowercased(), table: t, path: path); navVersion += 1; statusText = "Saved export '\(name)'." } catch { showError(error) }
        case "spec.run":
            guard let p = project else { break }
            let names = SavedSpecs.list(p, export: true)
            guard !names.isEmpty else { info("There are no saved exports yet. Use Saved Exports ▸ Save Export.", title: "Saved Exports"); break }
            guard let n = pickTable(names, "Run which saved export?") else { break }
            do { try SavedSpecs.run(p, export: true, name: n); statusText = "Ran saved export '\(n)'." } catch { showError(error) }
        case "tools.relreport":
            guard let p = project else { break }
            let sp = NSSavePanel(); sp.title = "Relationship Report"; sp.nameFieldStringValue = "Relationships.pdf"
            guard sp.runModal() == .OK, let u = sp.url else { break }
            do { try RelationshipReport.render(project: p, to: u); NSWorkspace.shared.open(u) } catch { showError(error) }
        case "new.passthrough":
            guard project != nil else { break }
            saveWizardQuery(named: "Pass-Through Query", sql: "SELECT sqlite_version() AS engine_version", passThrough: true)
        case let w where w.hasPrefix("window.tab:"): if let id = UUID(uuidString: String(w.dropFirst(11))) { activeTab = id }
        case "window.fit": statusText = "Size to Fit Form: the form window fits its design."
        case "macro.runany":
            guard let p = project else { break }
            let macros = ((try? p.objects(.macro)) ?? []).map(\.name)
            guard !macros.isEmpty else { info("There are no macros in this database.", title: "Run Macro"); break }
            if let n = pickTable(macros, "Macro Name:"), let o = try? p.object(.macro, n) { do { try MacroEngine(project: p, host: self).run(MacroDef.from(json: o.definition)) } catch { showError(error) } }
        case "report.html": exportReportHTML()
        case "tools.properties": if project != nil { sheet = .dbProperties }
        case "new.dupquery":
            guard let p = project else { break }
            let tables = (try? p.tableNames()) ?? []
            guard let t = pickTable(tables, "Find duplicates in which table?"), let d = try? p.loadTable(t) else { break }
            guard let f = promptText("Find Duplicates", "Fields that may contain duplicate values (comma separated):\n\(d.fields.map(\.name).joined(separator: ", "))", initial: d.fields.dropFirst().first?.name ?? d.fields.first?.name ?? "") else { break }
            let names = f.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { n in d.fields.contains { $0.name.caseInsensitiveCompare(n) == .orderedSame } }
            guard !names.isEmpty else { info("None of those are fields of \(t)."); break }
            saveWizardQuery(named: "Find duplicates for \(t)", sql: QueryWizards.duplicatesSQL(table: t, fields: names))
        case "new.unmatchedquery":
            guard let p = project else { break }
            let tables = (try? p.tableNames()) ?? []
            guard let a = pickTable(tables, "Which table has the records you want to see (no match in the other table)?"), let b = pickTable(tables.filter { $0 != a } + [a], "Compare against which table?"),
                  let da = try? p.loadTable(a), let db = try? p.loadTable(b), let fa = pickTable(da.fields.map(\.name), "Field in \(a):"), let fb = pickTable(db.fields.map(\.name), "Matching field in \(b):") else { break }
            saveWizardQuery(named: "\(a) Without Matching \(b)", sql: QueryWizards.unmatchedSQL(table: a, field: fa, other: b, otherField: fb))
        case "new.macro": createObject(.macro)
        case "new.module": createObject(.module)
        case "new.classmodule":
            guard let p = project else { break }
            var n = "Class1"; var i = 1; let have = Set(((try? p.objects(.module)) ?? []).map(\.name)); while have.contains(n) { i += 1; n = "Class\(i)" }
            try? p.saveObject(.module, name: n, definition: "' @classmodule\n' @permissions read, write\nOption Explicit\n\n' Use from any module:  Dim x As New \(n)\nPrivate mValue As Long\n\nPublic Property Get Value() As Long\n    Value = mValue\nEnd Property\n\nPublic Property Let Value(ByVal v As Long)\n    mValue = v\nEnd Property\n\nPublic Sub Class_Initialize()\n    mValue = 0\nEnd Sub\n")
            navVersion += 1; openDoc(.module(n))
        case "new.vba":
            guard let p = project else { break }
            var n = "Module1"; var i = 1; let have = Set(((try? p.objects(.module)) ?? []).map(\.name)); while have.contains(n) { i += 1; n = "Module\(i)" }
            try? p.saveObject(.module, name: n, definition: "' @permissions read, write, ui\nOption Explicit\n\n' VBA subset: Sub/Function, Dim, If/For/Do/Select Case, DoCmd.*, CurrentDb.OpenRecordset, MsgBox, Debug.Print\nSub Main()\n    Dim t As Variant\n    For Each t In CurrentDb.OpenRecordset(\"SELECT name FROM sqlite_master WHERE type='table'\")\n        Debug.Print t!name\n    Next t\nEnd Sub\n")
            navVersion += 1; openDoc(.module(n))
        case "tools.relationships": openDoc(.relationships)
        case "tools.compact":
            guard let d = document else { return }
            runTool("Compact & Repair") { p in try DatabaseTools(project: p).compactAndOptimize(); try d.save(force: true)
                return "The database was compacted and rewritten to \(d.url.lastPathComponent) (\(ByteCountFormatter.string(fromByteCount: DatabaseTools(project: p).fileSize(), countStyle: .file)))." }
        case "tools.password":
            guard let p = project else { break }
            let note = "This password is enforced by this app only. The .accdb file is NOT encrypted: other programs, including Microsoft Access, can still open it without the password."
            if p.hasPassword {
                guard let cur = promptSecret("Change or Remove Password", "Enter the current password."), p.verifyPassword(cur) else { info("That password is not correct."); break }
                guard let new = promptSecret("New Password", "Enter a new password, or leave blank to remove the password.\n\n" + note) else { break }
                if new.isEmpty { try? p.setPassword(nil); info("The database password was removed.", title: "Database Password") }
                else if let again = promptSecret("Confirm Password", "Enter the new password again."), again == new { try? p.setPassword(new); info("Password changed.", title: "Database Password") } else { info("The passwords did not match.") }
            } else {
                guard let new = promptSecret("Set Database Password", note), !new.isEmpty else { break }
                if let again = promptSecret("Confirm Password", "Enter the password again."), again == new { try? p.setPassword(new); info("Password set. It will be requested the next time this app opens the database.", title: "Database Password") } else { info("The passwords did not match.") }
            }
            saveActive()
        case "tools.startup":
            guard let p = project else { break }
            let forms = ((try? p.objects(.form)) ?? []).map(\.name)
            if let f = pickTable(["(none)"] + forms, "Display this form when the database opens (a macro named AutoExec also runs at startup; hold ⇧ to bypass):") { p.startupForm = f == "(none)" ? nil : f; info(f == "(none)" ? "No startup form." : "Startup form: \(f).", title: "Startup Options") }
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
        case "link.csv", "link.xlsx", "link.xml", "link.json", "link.sqlite", "link.access": linkDataSource(String(id.dropFirst(5)))
        case "link.manager": sheet = .linkManager
        case "link.refreshall":
            guard let p = project else { break }
            let links = LinkedTables.all(p); if links.isEmpty { info("There are no linked tables. Use External Data ▸ Link to Data Source."); break }
            var done: [String] = []
            for t in links.keys.sorted() { do { let n = try LinkedTables.refresh(project: p, table: t); done.append("\(t): \(n) rows") } catch { done.append("\(t): \((error as? DBError)?.message ?? "\(error)")") } }
            navVersion += 1; info(done.joined(separator: "\n"), title: "Linked Table Manager")
        case "link.refresh":
            guard let p = project, let t = pickTable(Array(LinkedTables.all(p).keys.sorted()), "Refresh which linked table?") else { break }
            do { let n = try LinkedTables.refresh(project: p, table: t); navVersion += 1; info("\(t) refreshed: \(n) rows.", title: "Linked Table Manager") } catch { showError(error) }
        case "link.unlink":
            guard let p = project, let t = pickTable(Array(LinkedTables.all(p).keys.sorted()), "Convert which linked table to a local table?") else { break }
            do { try LinkedTables.unlink(p, t); navVersion += 1; info("\(t) is now a regular, editable table.", title: "Linked Table Manager") } catch { showError(error) }
        case "import.xml":
            let o = NSOpenPanel(); o.title = "Import XML"; o.allowedContentTypes = [UTType.xml]
            if o.runModal() == .OK, let u = o.url, let p = project {
                do { let name = ImportExport.sanitizeName(u.deletingPathExtension().lastPathComponent); let n = try ImportExport.importXML(project: p, url: u, table: name); navVersion += 1; info("Imported \(n) records into \(name).", title: "Import XML") } catch { showError(error) }
            }
        case "import.sqlite":
            let p = NSOpenPanel(); p.title = "Import SQLite database"
            if p.runModal() == .OK, let u = p.url, let proj = project { do { let n = try ImportExport.importSQLite(project: proj, url: u); navVersion += 1; info("Imported \(n.count) table(s): \(n.joined(separator: ", ")).\nRelationships were preserved where present.") } catch { showError(error) } }
        case "import.access":
            let p = NSOpenPanel(); p.title = "Import from Access (.mdb / .accdb)"; p.allowedContentTypes = ["mdb", "accdb"].compactMap { UTType(filenameExtension: $0) }
            guard p.runModal() == .OK, let u = p.url, let proj = project else { return }
            guard AccessBridge.isAvailable || ImportExport.mdbToolsAvailable else { info(AccessBridge.missingReason); return }
            do { let n = try ImportExport.importAccessFile(project: proj, url: u); navVersion += 1; info("Imported \(n.count) table(s) from the Access file.\n\n" + ImportExport.lastAccessWarnings.joined(separator: "\n"), title: "Access import") } catch { showError(error) }
        case "export.accdb", "export.mdb": exportAccess(id == "export.mdb" ? "mdb" : "accdb")
        case "export.csv", "export.tsv", "export.xlsx", "export.json", "export.html", "export.xml", "export.txt", "export.rtf", "export.sqlite": exportFormat = id; sheet = .exportDialog(currentTableName() ?? "")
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
        case let z where z.hasPrefix("zoom:"): zoom = (Double(z.dropFirst(5)) ?? 100) / 100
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
        let a = AccessAlert(); a.messageText = message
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

    /// External Data ▸ Link to Data Source: creates a read-only table whose rows come from the file (refresh to re-read it).
    func linkDataSource(_ kind: String) {
        guard let p = project else { return }
        let exts: [String: [String]] = ["csv": ["csv", "txt"], "xlsx": ["xlsx"], "xml": ["xml"], "json": ["json"], "sqlite": ["sqlite", "sqlite3", "db"], "access": ["accdb", "mdb"]]
        let o = NSOpenPanel(); o.title = "Link to data source"; o.allowedContentTypes = (exts[kind] ?? []).compactMap { UTType(filenameExtension: $0) }
        guard o.runModal() == .OK, let u = o.url else { return }
        do {
            var source = ""; var name = ImportExport.sanitizeName(u.deletingPathExtension().lastPathComponent); var k = kind
            if kind == "xlsx" { let names = (try? ImportExport.xlsxSheets(url: u).map(\.name)) ?? []; if names.count > 1 { guard let n = pickTable(names, "Link which worksheet?") else { return }; source = n; name = ImportExport.sanitizeName(u.deletingPathExtension().lastPathComponent + "_" + n) } else { source = names.first ?? "" } }
            if kind == "access" { let tabs = try LinkedTables.accessTables(u); guard let t = pickTable(tabs, "Link which table?") else { return }; source = t; name = ImportExport.sanitizeName(t) }
            if kind == "sqlite" { let tabs = try LinkedTables.sqliteTables(u); guard let t = pickTable(tabs, "Link which table?") else { return }; source = t; name = t }
            if kind == "csv", u.pathExtension.lowercased() == "tsv" { k = "tsv" }
            var final = name; var i = 2; let have = Set(((try? p.tableNames()) ?? []).map { $0.lowercased() }); while have.contains(final.lowercased()) { final = "\(name)\(i)"; i += 1 }
            let n = try LinkedTables.link(project: p, url: u, kind: k, source: source, table: final); navVersion += 1
            info("Linked \(final) to \(u.lastPathComponent) (\(n) rows). Linked tables are read-only; change the source file and refresh.", title: "Link")
        } catch { showError(error) }
    }
    /// Saves SQL produced by a query wizard as a new query (unique name) and opens it.
    func saveWizardQuery(named base: String, sql: String, passThrough: Bool = false) {
        guard let p = project else { return }
        let existing = Set(((try? p.objects(.query)) ?? []).map(\.name)); var n = base; var i = 2; while existing.contains(n) { n = "\(base) \(i)"; i += 1 }
        var q = QueryDef(); q.rawSQL = sql; q.passThrough = passThrough
        do { try p.saveObject(.query, name: n, definition: QueryDefBox(def: q).json()); navVersion += 1; openDoc(.query(n)) } catch { showError(error) }
    }
    /// Navigation Pane Paste: copies (or moves, when cut) an object; a copy gets the name "Copy of …".
    func pasteObject(_ kind: ObjectKind, _ name: String, cut: Bool) {
        guard let p = project else { return }
        var n = "Copy of \(name)"; var i = 2; let have = Set(((try? p.objects(kind)) ?? []).map(\.name)); while have.contains(n) { n = "Copy of \(name) (\(i))"; i += 1 }
        do { try p.copyObject(kind, name, n); navVersion += 1; statusText = "Pasted \(kind.singular.lowercased()) '\(n)'." } catch { showError(error) }
    }
    func importFile(_ id: String) {
        let exts: [String: [String]] = ["import.csv": ["csv", "txt"], "import.tsv": ["tsv", "txt"], "import.xlsx": ["xlsx"], "import.json": ["json"]]
        let p = NSOpenPanel(); p.title = "Import"; p.allowedContentTypes = (exts[id] ?? []).compactMap { UTType(filenameExtension: $0) }
        if p.runModal() == .OK, let u = p.url { sheet = .importWizard(u) }
    }

    /// A backup is simply another Access file.
    func backupDatabase() {
        guard let d = document else { return }
        let s = NSSavePanel(); let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd_HHmm"; s.title = "Back Up Database As"
        s.nameFieldStringValue = d.url.deletingPathExtension().lastPathComponent + "_backup_" + f.string(from: Date()) + "." + d.url.pathExtension; s.allowedContentTypes = [Self.accdbType, Self.mdbType]
        guard s.runModal() == .OK, let u = s.url else { return }
        do { try d.saveCopy(to: u); info("Backup saved to \(u.lastPathComponent).", title: "Back Up Database") } catch { showError(error) }
    }
    func restoreDatabase() {
        guard let d = document else { return }
        let o = NSOpenPanel(); o.title = "Choose a backup to restore"; o.allowedContentTypes = [Self.accdbType, Self.mdbType]
        guard o.runModal() == .OK, let u = o.url else { return }
        confirm("Restore Backup", "This replaces \(d.url.lastPathComponent) with the backup \(u.lastPathComponent). Unsaved changes are discarded. Continue?", ok: "Restore") { [self] in
            let target = d.url
            do {
                let check = try AccessDocument.open(url: u); try check.close(save: false)     // verify the backup is readable before touching anything
                let staged = target.deletingLastPathComponent().appendingPathComponent(".restore-\(UUID().uuidString.prefix(6))-" + target.lastPathComponent)
                try FileManager.default.copyItem(at: u, to: staged)
                try? document?.close(save: false); document = nil; project = nil; tabs = []; activeTab = nil
                _ = try FileManager.default.replaceItemAt(target, withItemAt: staged)
                open(url: target); info("Database restored from backup.")
            } catch { showError(error, title: "Restore failed"); if document == nil { open(url: target) } }
        }
    }
}

extension AppState {
    /// Creates a database from one of the start-screen templates (asks where to save it).
    func newDatabaseFromTemplate(_ t: DatabaseTemplates.Template) {
        let sp = NSSavePanel(); sp.title = "New Database"; sp.nameFieldStringValue = "\(t.name).\(AppOptions.defaultFormat)"; sp.directoryURL = AppOptions.defaultFolder; sp.allowedContentTypes = [Self.accdbType, Self.mdbType]; sp.prompt = "Create"
        guard sp.runModal() == .OK, var url = sp.url else { return }
        if !AccessDocument.isAccessFile(url) { url.appendPathExtension("accdb") }
        guard closeCurrent() else { return }
        do { try? FileManager.default.removeItem(at: url); let d = try AccessDocument.create(at: url); attach(d); let main = try DatabaseTemplates.create(t, in: d.project); navVersion += 1; openDoc(.datasheet(main)) } catch { showError(error, title: "Cannot create database") }
    }
    func newSampleDatabase() {
        let p = NSSavePanel(); p.title = "New Sample Database"; p.nameFieldStringValue = "Sales Sample.accdb"; p.allowedContentTypes = [Self.accdbType, Self.mdbType]
        guard p.runModal() == .OK, var url = p.url else { return }
        if !AccessDocument.isAccessFile(url) { url.appendPathExtension("accdb") }
        guard closeCurrent() else { return }
        do { try? FileManager.default.removeItem(at: url); attach(try SampleDatabase.createDocument(at: url)) } catch { showError(error) }
    }
    /// `--open <path>` and `--sample <path>` launch arguments (used for automation / demos).
    func handleLaunchArguments() {
        let a = CommandLine.arguments
        if let i = a.firstIndex(of: "--sample"), a.indices.contains(i + 1) {
            let url = URL(fileURLWithPath: a[i + 1]); if let d = try? SampleDatabase.createDocument(at: url) { attach(d) }
        } else if let i = a.firstIndex(of: "--open"), a.indices.contains(i + 1) { open(url: URL(fileURLWithPath: a[i + 1])) }
        if let i = a.firstIndex(of: "--menu-test"), a.indices.contains(i + 1) {   // opens a real menu panel and captures only that panel's window
            let out = a[i + 1]
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                let items: [MenuEntry] = [MenuEntry(title: "Open", icon: "arrow.up.right.square", bold: true), MenuEntry(title: "Design View", icon: "ruler"), .divider, MenuEntry(title: "Rename", icon: "pencil"), MenuEntry(title: "Delete", icon: "xmark", tint: Color(hex: 0xC0392B))]
                let w = NSApp.windows.first(where: { $0.isVisible })?.frame ?? NSRect(x: 200, y: 600, width: 400, height: 400)
                AccessMenuController.shared.show(items, topLeft: NSPoint(x: w.minX + 300, y: w.maxY - 200))
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    if let n = AccessMenuController.shared.windowNumber,
                       let cg = CGWindowListCreateImage(.null, .optionIncludingWindow, CGWindowID(n), [.boundsIgnoreFraming]) {
                        let rep = NSBitmapImageRep(cgImage: cg); try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out)); exit(0)
                    }
                    exit(4)
                }
            }
        }
        if let i = a.firstIndex(of: "--reldialog-snapshot"), a.indices.contains(i + 1) {
            let out = a[i + 1]
            let r = Relationship(parentTable: "Customers", parentField: "CustomerID", childTable: "Orders", childField: "CustomerID", cascadeUpdate: true)
            let v = RelEditor(edit: RelationshipsView.RelEdit(rel: r, isNew: false), onDone: {}).environmentObject(self).padding(30).background(Color(hex: 0xE9EBEE))
            DispatchQueue.main.async { let rr = ImageRenderer(content: v); rr.scale = 2
                if let img = rr.nsImage, let t = img.tiffRepresentation, let rep = NSBitmapImageRep(data: t) { try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out)) }; exit(0) }
        }
        if let i = a.firstIndex(of: "--dialog-snapshot"), a.indices.contains(i + 1) {
            let out = a[i + 1]
            let v = AccessAlertView(title: "Microsoft Access Alternative", message: "Do you want to save changes to the design of form 'Customers'?", style: .warning, buttons: ["Yes", "No", "Cancel"], accessory: nil, choose: { _ in }).padding(30).background(Color(hex: 0xF0F0F0))
            DispatchQueue.main.async { let r = ImageRenderer(content: v); r.scale = 2
                if let img = r.nsImage, let t = img.tiffRepresentation, let rep = NSBitmapImageRep(data: t) { try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out)) }; exit(0) }
        }
        if let i = a.firstIndex(of: "--menu-snapshot"), a.indices.contains(i + 1) {
            let out = a[i + 1]
            let ctx: [MenuEntry] = [MenuEntry(title: "Open", icon: "arrow.up.right.square", bold: true), MenuEntry(title: "Design View", icon: "ruler"), .divider, MenuEntry(title: "Rename", icon: "pencil"), MenuEntry(title: "Duplicate", icon: "plus.square.on.square"), MenuEntry(title: "Move to Folder…", icon: "folder"), MenuEntry(title: "Delete", icon: "xmark", tint: Color(hex: 0xC0392B)), .divider, MenuEntry(title: "Object Dependencies", icon: "link")]
            let nav: [MenuEntry] = [.header("Navigate To Category"), MenuEntry(title: "Object Type", checked: true), MenuEntry(title: "Created Date"), MenuEntry(title: "Modified Date"), .header("Sort By"), MenuEntry(title: "Name", checked: true), MenuEntry(title: "Modified Date")]
            let view: [MenuEntry] = [MenuEntry(title: "Form View", icon: "rectangle.and.pencil.and.ellipsis", large: true), MenuEntry(title: "Datasheet View", icon: "tablecells", large: true), MenuEntry(title: "Layout View", icon: "square.grid.2x2", large: true), MenuEntry(title: "Design View", icon: "ruler", checked: true, large: true)]
            let content = HStack(alignment: .top, spacing: 20) { AccessMenuView(entries: ctx, minWidth: 200, dismiss: {}); AccessMenuView(entries: nav, minWidth: 200, dismiss: {}); AccessMenuView(entries: view, minWidth: 150, dismiss: {}) }.padding(20).background(Color(hex: 0xF0F0F0))
            DispatchQueue.main.async {
                let r = ImageRenderer(content: content); r.scale = 2
                if let img = r.nsImage, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) { try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out)) }
                exit(0)
            }
        }
        if let i = a.firstIndex(of: "--snapshot"), a.indices.contains(i + 1) {
            let out = a[i + 1]
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) {
                guard let v = NSApp.windows.first(where: { $0.contentView != nil && $0.isVisible })?.contentView?.superview ?? NSApp.windows.first?.contentView else { exit(2) }
                guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { exit(3) }
                v.cacheDisplay(in: v.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out)); exit(0)
            }
        }
        if let i = a.firstIndex(of: "--size"), a.indices.contains(i + 1) {      // render at an exact logical window size (for pixel comparison)
            let wh = a[i + 1].split(separator: "x").compactMap { Double($0) }
            if wh.count == 2 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { if let w = NSApp.windows.first(where: { $0.isVisible }) { w.setContentSize(NSSize(width: wh[0], height: wh[1])) } } }
        }
        if let i = a.firstIndex(of: "--run-commands"), a.indices.contains(i + 1) {     // automation: dispatch ribbon commands to the active document (comma separated)
            let cmds = a[i + 1].split(separator: ",").map(String.init)
            for (n, c) in cmds.enumerated() { DispatchQueue.main.asyncAfter(deadline: .now() + 1.6 + Double(n) * 0.5) { self.command(c) } }
        }
        if let i = a.firstIndex(of: "--lookup-pick"), a.indices.contains(i + 1) {       // automation: row,col,value
            let p = a[i + 1].split(separator: ",", maxSplits: 2).map(String.init)
            if p.count == 3, let r = Int(p[0]), let c = Int(p[1]) { DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { GridCoordinator.last?.pickLookup(row: r, col: c, value: p[2]) } }
        }
        if let i = a.firstIndex(of: "--print-pdf"), a.indices.contains(i + 1) {      // automation: write what File ▸ Print would print to a PDF, then quit
            let dest = URL(fileURLWithPath: a[i + 1])
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                if let r = try? self.printablePDF() { try? FileManager.default.removeItem(at: dest); try? FileManager.default.copyItem(at: r.0, to: dest) }
                exit(0)
            }
        }
        if a.contains("--backstage") { showBackstage = true }
        defer { if let t = ProcessInfo.processInfo.environment["ACCESSMAC_RIBBON"] { ribbonTab = t } }
        if let i = a.firstIndex(of: "--autoform"), a.indices.contains(i + 1) { createFormForTable(a[i + 1]) }
        if let i = a.firstIndex(of: "--doc"), a.indices.contains(i + 1) {
            let parts = a[i + 1].split(separator: ":", maxSplits: 1).map(String.init)
            if parts.count == 2 { switch parts[0] { case "table": openDoc(.datasheet(parts[1])); case "design": openDoc(.tableDesign(parts[1])); case "query": openDoc(.query(parts[1])); case "form": openDoc(.form(parts[1])); case "formdesign": openDoc(.formDesign(parts[1])); case "report": openDoc(.report(parts[1])); case "macro": openDoc(.macro(parts[1])); case "module": openDoc(.module(parts[1])); default: break } }
            else if a[i + 1] == "relationships" { openDoc(.relationships) }
        }
    }
}

extension AppState {
    /// Export ▸ Access: saves a copy of the whole database (including forms, reports, macros and scripts) as a new Access file.
    func exportAccess(_ ext: String) {
        guard let d = document else { return }
        let s = NSSavePanel(); s.title = "Export a copy as Access database"; s.nameFieldStringValue = d.url.deletingPathExtension().lastPathComponent + " copy." + ext; s.allowedContentTypes = [ext == "mdb" ? Self.mdbType : Self.accdbType]
        guard s.runModal() == .OK, var u = s.url else { return }
        if u.pathExtension.lowercased() != ext { u.deletePathExtension(); u.appendPathExtension(ext) }
        do { try d.saveCopy(to: u); info("Saved a copy as \(u.lastPathComponent).", title: "Export") } catch { showError(error, title: "Export failed") }
    }
}
