import SwiftUI
import AppKit
import AccessKit
import UniformTypeIdentifiers

enum DocKind: Hashable {
    case datasheet(String), tableDesign(String), query(String), sql(String), relationships
    case form(String), formDesign(String), report(String), macro(String), module(String)
}

struct DocTab: Identifiable, Hashable {
    let id = UUID()
    var kind: DocKind
    var title: String
    var icon: String
    var color: Color
    static func == (a: DocTab, b: DocTab) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

/// Per-document hooks so ribbon / QAT / menus can drive the active document.
final class DocController: ObservableObject {
    var save: (() -> Void)?
    var undo: (() -> Void)?
    var redo: (() -> Void)?
    var run: (() -> Void)?
    var refresh: (() -> Void)?
    var exportCSV: (() -> Void)?
    @Published var dirty = false
    var queryTop = 0
    var queryType = "Select"    // drives the highlighted Query Type button
    var selectedField: FieldDef?     // datasheet: the field of the current column (drives the Table Fields ribbon)
    @Published var viewMode = 0     // meaning depends on doc type
    var perform: ((String) -> Void)? // generic ribbon command dispatch
    var findNext: ((FindSpec, Bool) -> String?)?     // datasheet Find dialog: spec, forward -> status message (nil = no match)
    var replaceCurrent: ((FindSpec, String) -> Bool)?
}

final class AppState: ObservableObject, MacroHost {
    @Published var project: Project?
    @Published var document: AccessDocument?
    var _lastSaveError: String?
    @Published var tabs: [DocTab] = []
    @Published var activeTab: UUID?
    @Published var ribbonTab = "Home"
    @Published var showBackstage = false
    var navClipboard: (kind: ObjectKind, name: String, cut: Bool)? = nil
    @Published var showHiddenObjects = false
    @Published var navVersion = 0                 // bump to refresh nav pane + open docs
    @Published var statusText = "Ready"
    @Published var navCollapsed = false
    @Published var zoom: Double = 1.0
    @Published var alert: AlertInfo?
    @Published var sheet: SheetKind?
    @Published var navFilter = ""
    @Published var navSortByDate = false
    @Published var navGroup = "Object Type"       // or "Tables and Related Views"
    @Published var recent: [URL] = []
    @Published var favorites: [URL] = (UserDefaults.standard.stringArray(forKey: "favoriteDatabases") ?? []).map { URL(fileURLWithPath: $0) }
    func toggleFavorite(_ u: URL) { if let i = favorites.firstIndex(of: u) { favorites.remove(at: i) } else { favorites.append(u) }; UserDefaults.standard.set(favorites.map(\.path), forKey: "favoriteDatabases") }
    var controllers: [UUID: DocController] = [:]
    let scriptEngine: ScriptEngine? = nil

    struct AlertInfo: Identifiable { let id = UUID(); var title: String; var message: String; var primary: String = "OK"; var action: (() -> Void)? = nil; var cancel = false }
    enum SheetKind: Identifiable { case dbProperties, labels, linkManager, newTable, wizard(String), importWizard(URL), exportDialog(String), findReplace(String), backup, backupRestore, documenter, stats, integrity, dependencies(String), indexes(String), duplicates(String), planner, relEdit(Int64), prefs, about
        var id: String { "\(self)" } }

    private init() { loadRecent() }

    var activeController: DocController? { activeTab.flatMap { controllers[$0] } }
    func controller(for id: UUID) -> DocController { if let c = controllers[id] { return c }; let c = DocController(); controllers[id] = c; return c }
    var activeDoc: DocTab? { tabs.first { $0.id == activeTab } }

    func showError(_ e: Error, title: String = "Microsoft Access Alternative") { alert = AlertInfo(title: title, message: (e as? DBError)?.message ?? e.localizedDescription) }
    func info(_ m: String, title: String = "Message") { alert = AlertInfo(title: title, message: m) }
    /// Like `confirm`, but runs `action` straight away when the Options setting for this kind of confirmation is off.
    func confirm(unless setting: Bool, _ title: String, _ message: String, ok: String = "Yes", action: @escaping () -> Void) { if setting { confirm(title, message, ok: ok, action: action) } else { action() } }
    func confirm(_ title: String, _ message: String, ok: String = "Yes", action: @escaping () -> Void) { alert = AlertInfo(title: title, message: message, primary: ok, action: action, cancel: true) }

    // MARK: document lifecycle — the .accdb/.mdb file is the database
    static let shared = AppState()
    static let accdbType = UTType(filenameExtension: "accdb") ?? .data
    static let mdbType = UTType(filenameExtension: "mdb") ?? .data
    private var autosaveTimer: Timer?
    private var saving = false

    func newDatabase() {
        let p = NSSavePanel(); p.title = "New Database"; p.nameFieldStringValue = "Database1.\(AppOptions.defaultFormat)"; p.directoryURL = AppOptions.defaultFolder; p.allowedContentTypes = [Self.accdbType, Self.mdbType]; p.prompt = "Create"
        guard p.runModal() == .OK, var url = p.url else { return }
        if !AccessDocument.isAccessFile(url) { url.appendPathExtension("accdb") }
        guard closeCurrent() else { return }
        do { try? FileManager.default.removeItem(at: url); attach(try AccessDocument.create(at: url)); createObject(.table) } catch { showError(error, title: "Cannot create database") }   // like Access: a new blank database opens with Table1 in Datasheet view
    }
    /// Opens a database that cannot be changed (the working copy rejects writes and nothing is saved back).
    func openDatabaseReadOnly() {
        let p = NSOpenPanel(); p.allowedContentTypes = [Self.accdbType, Self.mdbType]; p.title = "Open Database Read-Only"; p.allowsMultipleSelection = false; p.directoryURL = AppOptions.defaultFolder
        guard p.runModal() == .OK, let url = p.url else { return }
        open(url: url)
        if let d = document, d.url.standardizedFileURL == url.standardizedFileURL { d.project.db.setReadOnly(true); d.isReadOnly = true; statusText = "Opened \(url.lastPathComponent) read-only."; navVersion += 1 }
    }
    func openDatabase() {
        let p = NSOpenPanel(); p.allowedContentTypes = [Self.accdbType, Self.mdbType]; p.title = "Open Database"; p.allowsMultipleSelection = false; p.directoryURL = AppOptions.defaultFolder
        if p.runModal() == .OK, let url = p.url { open(url: url) }
    }
    func open(url: URL) {
        guard AccessDocument.isAccessFile(url) else { alert = .init(title: "Unsupported file", message: "Only Microsoft Access databases (.accdb, .mdb) can be opened. Use External Data ▸ Import for other formats."); return }
        guard AccessBridge.isAvailable else { alert = .init(title: "Access support not installed", message: AccessBridge.missingReason); return }
        if let d = document, d.url.standardizedFileURL == url.standardizedFileURL { showBackstage = false; return }
        guard closeCurrent() else { return }
        var recover = false
        if ProcessInfo.processInfo.environment["ACCESSMAC_AUTOMATION"] != nil { AccessDocument.discardWorkingCopy(for: url) }   // test automation: never prompt
        if let when = AccessDocument.pendingRecovery(for: url) {
            let a = AccessAlert(); a.messageText = "Recover unsaved changes?"
            a.informativeText = "\(url.lastPathComponent) was not closed properly. Changes made up to \(when.formatted(date: .abbreviated, time: .standard)) were not yet written to the file.\n\nRecover them, or open the file as it was last saved?"
            a.addButton(withTitle: "Recover Changes"); a.addButton(withTitle: "Open Last Saved"); a.addButton(withTitle: "Cancel")
            switch a.runModal() { case .alertFirstButtonReturn: recover = true; case .alertSecondButtonReturn: AccessDocument.discardWorkingCopy(for: url); default: return }
        }
        statusText = "Opening \(url.lastPathComponent)…"; NSCursor.arrow.push(); defer { NSCursor.pop() }
        do {
            let doc = try AccessDocument.open(url: url, recover: recover)
            if !doc.foreignObjects.isEmpty {
                let a = AccessAlert(); a.alertStyle = .warning; a.messageText = "This database contains objects that can't be edited here"
                a.informativeText = doc.foreignObjects.prefix(10).joined(separator: "\n") + (doc.foreignObjects.count > 10 ? "\n…" : "") + "\n\nTables, data, keys, indexes and relationships were read. These queries, forms, reports, macros or VBA modules are not understood by this app and would be lost if the file were saved over.\n\nOpen a converted copy to keep the original untouched."
                a.addButton(withTitle: "Open Copy…"); a.addButton(withTitle: "Open Original (objects lost on save)"); a.addButton(withTitle: "Cancel")
                switch a.runModal() {
                case .alertFirstButtonReturn:
                    let sp = NSSavePanel(); sp.title = "Save converted copy"; sp.nameFieldStringValue = url.deletingPathExtension().lastPathComponent + " (converted)." + url.pathExtension; sp.allowedContentTypes = [Self.accdbType, Self.mdbType]
                    guard sp.runModal() == .OK, let out = sp.url else { try? doc.close(save: false); return }
                    do { try doc.saveAs(out) } catch { try? doc.close(save: false); showError(error); return }
                case .alertSecondButtonReturn: doc.mayDiscardForeignObjects = true
                default: try? doc.close(save: false); return
                }
            }
            attach(doc)
        } catch { statusText = "Ready"; showError(error, title: "Cannot open database") }
    }

    func attach(_ doc: AccessDocument) {
        if !unlockIfNeeded(doc.project, name: doc.url.lastPathComponent) { try? doc.close(); statusText = "The database was not opened."; return }
        tabs = []; activeTab = nil; controllers = [:]
        document = doc; project = doc.project; showBackstage = false; statusText = "Opened \(doc.url.lastPathComponent)"
        addRecent(doc.url); navVersion += 1
        NSApp.mainWindow?.title = doc.url.lastPathComponent
        autosaveTimer?.invalidate()
        autosaveTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in self?.autosaveTick() }
        DispatchQueue.main.async { self.runStartup() }
    }

    /// Opens the startup form and runs the AutoExec macro, like Access (hold ⇧ while opening to bypass).
    func runStartup() {
        guard let p = project, !NSEvent.modifierFlags.contains(.shift), !CommandLine.arguments.contains("--no-startup") else { return }
        if let f = p.startupForm, (try? p.object(.form, f)) != nil { openDoc(.form(f)) }
        if (try? p.object(.macro, "AutoExec")) != nil {
            do { try MacroEngine(project: p, host: self).run(named: "AutoExec") } catch { showError(error) }
        }
    }

    /// Writes pending changes to the Access file off the main thread.
    private var lastAutosave = Date.distantPast
    private func autosaveTick() {
        document?.noteDirtyState()
        guard let doc = document, doc.isDirty, !saving else { return }
        let every = AppOptions.autosaveSeconds                       // File ▸ Options ▸ General; 0 = only on ⌘S / close
        guard every >= 0, Date().timeIntervalSince(lastAutosave) >= Double(every) else { return }
        lastAutosave = Date()
        saving = true; statusText = "Saving…"
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let r = Result { try doc.save() }
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.saving = false
                switch r {
                case .success: self.statusText = "All changes saved to \(doc.url.lastPathComponent)"
                case .failure(let e): self.statusText = "Save failed"; if self.lastSaveError != "\(e)" { self.lastSaveError = "\(e)"; self.showError(e, title: "Could not save to \(doc.url.lastPathComponent)") }
                }
            }
        }
    }
    var lastSaveError: String? { get { _lastSaveError } set { _lastSaveError = newValue } }

    /// Synchronous save (⌘S, close, quit). Returns false if it failed.
    @discardableResult func saveDocumentNow() -> Bool {
        guard let doc = document else { return true }
        while saving { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
        do { try doc.save(); statusText = "All changes saved to \(doc.url.lastPathComponent)"; return true }
        catch { showError(error, title: "Could not save to \(doc.url.lastPathComponent)"); return false }
    }
    /// Saves and closes the current database. Returns false if the user cancelled / save failed.
    @discardableResult func closeCurrent() -> Bool {
        guard let doc = document else { return true }
        for t in tabs { controllers[t.id]?.save?() }
        if doc.project.properties.compactOnClose { try? DatabaseTools(project: doc.project).compactAndOptimize() }
        if doc.isDirty || !doc.foreignObjects.isEmpty && doc.mayDiscardForeignObjects {
            do { try doc.save() } catch {
                let a = AccessAlert(); a.alertStyle = .critical; a.messageText = "Could not save \(doc.url.lastPathComponent)"; a.informativeText = "\((error as? DBError)?.message ?? error.localizedDescription)\n\nClose anyway? Your unsaved changes stay in a recovery copy and are offered the next time you open the file."
                a.addButton(withTitle: "Cancel"); a.addButton(withTitle: "Close Anyway")
                if a.runModal() != .alertSecondButtonReturn { return false }
                autosaveTimer?.invalidate(); document = nil; project = nil; tabs = []; activeTab = nil
                doc.project.db.close()      // keep the working copy for recovery
                return true
            }
        }
        autosaveTimer?.invalidate(); autosaveTimer = nil
        try? doc.close(save: false)
        document = nil; project = nil; tabs = []; activeTab = nil; controllers = [:]
        return true
    }
    func closeDatabase() { if closeCurrent() { NSApp.mainWindow?.title = "Access Alternative"; statusText = "Ready" } }
    func saveAs() {
        guard let doc = document else { return }
        let p = NSSavePanel(); p.nameFieldStringValue = doc.url.lastPathComponent; p.allowedContentTypes = [Self.accdbType, Self.mdbType]; p.title = "Save Database As"
        guard p.runModal() == .OK, let u = p.url else { return }
        do { try doc.saveAs(u); addRecent(u); statusText = "Saved as \(u.lastPathComponent)"; NSApp.mainWindow?.title = u.lastPathComponent; navVersion += 1 } catch { showError(error) }
    }

    private var recentKey: String { "recentDatabases" }
    func loadRecent() { var seen = Set<String>(); recent = (UserDefaults.standard.stringArray(forKey: recentKey) ?? []).map { URL(fileURLWithPath: $0).resolvingSymlinksInPath() }.filter { seen.insert($0.path).inserted }.filter { AccessDocument.isAccessFile($0) && FileManager.default.fileExists(atPath: $0.path) } }
    /// Most-recent-first list without duplicates (the same file reached through /tmp and /private/tmp counts once).
    func addRecent(_ u: URL) {
        let key = u.resolvingSymlinksInPath().path
        recent.removeAll { $0.resolvingSymlinksInPath().path == key }
        recent.insert(u.resolvingSymlinksInPath(), at: 0); recent = Array(recent.prefix(10)); saveRecent()
    }
    func saveRecent() { UserDefaults.standard.set(recent.map(\.path), forKey: recentKey) }

    // MARK: tabs
    func openDoc(_ kind: DocKind) {
        if let t = tabs.first(where: { $0.kind == kind }) { activeTab = t.id; return }
        let (title, icon, color): (String, String, Color)
        switch kind {
        case .datasheet(let n): (title, icon, color) = (n, "tablecells", objectIcon(.table).1)
        case .tableDesign(let n): (title, icon, color) = (n, "ruler", objectIcon(.table).1)
        case .query(let n): (title, icon, color) = (n, objectIcon(.query).0, objectIcon(.query).1)
        case .sql(let n): (title, icon, color) = (n, "chevron.left.forwardslash.chevron.right", objectIcon(.query).1)
        case .relationships: (title, icon, color) = ("Relationships", "point.3.connected.trianglepath.dotted", Theme.hex(0x2E75B6))
        case .form(let n): (title, icon, color) = (n, objectIcon(.form).0, objectIcon(.form).1)
        case .formDesign(let n): (title, icon, color) = (n, objectIcon(.form).0, objectIcon(.form).1)
        case .report(let n): (title, icon, color) = (n, objectIcon(.report).0, objectIcon(.report).1)
        case .macro(let n): (title, icon, color) = (n, objectIcon(.macro).0, objectIcon(.macro).1)
        case .module(let n): (title, icon, color) = (n, objectIcon(.module).0, objectIcon(.module).1)
        }
        let t = DocTab(kind: kind, title: title, icon: icon, color: color); tabs.append(t); activeTab = t.id
        ribbonTab = defaultRibbonTab(for: kind)
    }
    func kindLabel(_ k: DocKind) -> (String, String)? {
        switch k { case .tableDesign(let n): return ("table", n); case .query(let n), .sql(let n): return ("query", n); case .formDesign(let n): return ("form", n); case .report(let n): return ("report", n)
        case .macro(let n): return ("macro", n); case .module(let n): return ("module", n); case .relationships: return ("relationships layout", ""); default: return nil }
    }
    /// Closes a document tab; like Access, asks to save a modified design first.
    @discardableResult func close(_ id: UUID, prompt: Bool = true) -> Bool {
        guard let i = tabs.firstIndex(where: { $0.id == id }) else { return true }
        if prompt, let c = controllers[id], c.dirty, let (kind, name) = kindLabel(tabs[i].kind) {
            let a = AccessAlert(); a.messageText = "Microsoft Access Alternative"; a.alertStyle = .warning
            a.informativeText = "Do you want to save changes to the design of \(kind)\(name.isEmpty ? "" : " '\(name)'")?"
            a.addButton(withTitle: "Yes"); a.addButton(withTitle: "No"); a.addButton(withTitle: "Cancel")
            switch a.runModal() { case .alertFirstButtonReturn: c.save?(); c.dirty = false; case .alertSecondButtonReturn: break; default: return false }
        }
        tabs.remove(at: i); controllers[id] = nil
        if activeTab == id { activeTab = tabs.indices.contains(i) ? tabs[i].id : tabs.last?.id }
        if ribbonTab.hasSuffix("Design") || ribbonTab.contains("Fields") { ribbonTab = "Home" }
        return true
    }
    func closeTabs(for kindMatch: (DocKind) -> Bool) { for t in tabs where kindMatch(t.kind) { close(t.id, prompt: false) } }
    func defaultRibbonTab(for k: DocKind) -> String {
        switch k { case .tableDesign: return "Table Design"; case .query, .sql: return "Query Design"; case .formDesign: return "Form Design"; case .report: return "Report Design"; case .relationships: return "Relationships Design"; case .macro: return "Macro Design"; default: return "Home" }
    }
    /// Contextual ribbon tabs (shown in accent color) for the active document.
    var contextualTabs: [String] {
        guard let k = activeDoc?.kind else { return [] }
        switch k {
        case .datasheet: return ["Table Fields"]
        case .tableDesign: return ["Table Design"]
        case .query, .sql: return ["Query Design"]
        case .formDesign, .form: return ["Form Design", "Arrange", "Format"]
        case .report: return ["Report Design", "Page Setup"]
        case .relationships: return ["Relationships Design"]
        case .macro: return ["Macro Design"]
        case .module: return ["Script"]
        }
    }

    // MARK: object ops
    func createObject(_ kind: ObjectKind) {
        guard let p = project else { return }
        let existing = ((try? p.objects(kind)) ?? []).map(\.name)
        func uniq(_ base: String) -> String { var i = 1; while existing.contains("\(base)\(i)") { i += 1 }; return "\(base)\(i)" }
        switch kind {
        case .table:
            let n = uniq("Table")
            do { try p.createTable(TableDef(name: n, fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true)])); navVersion += 1; openDoc(.datasheet(n)) } catch { showError(error) }
        case .query: let n = uniq("Query"); try? p.saveObject(.query, name: n, definition: QueryDefBox(def: QueryDef()).json()); navVersion += 1; openDoc(.query(n))
        case .form:
            guard let t = (try? p.tableNames())?.first else { info("Create a table first."); return }
            let n = uniq("Form"); var f = FormDef(); f.recordSource = t; try? p.saveObject(.form, name: n, definition: f.json()); navVersion += 1; openDoc(.formDesign(n))
        case .report:
            guard let t = (try? p.tableNames())?.first else { info("Create a table first."); return }
            let n = uniq("Report"); if let d = try? p.loadTable(t) { try? p.saveObject(.report, name: n, definition: ReportDef.generate(for: d).json()) }; navVersion += 1; openDoc(.report(n))
        case .macro: let n = uniq("Macro"); try? p.saveObject(.macro, name: n, definition: MacroDef().json()); navVersion += 1; openDoc(.macro(n))
        case .module: let n = uniq("Script"); try? p.saveObject(.module, name: n, definition: "// @permissions read\n// Scripts run in a sandbox: only db, app and console are available.\nconsole.log(db.tables().join(', '));\n"); navVersion += 1; openDoc(.module(n))
        }
    }
    /// Like Access's Create ▸ Form: the generated form also embeds a datasheet of each related (child) table.
    func autoForm(for table: String) -> FormDef? {
        guard let p = project, let d = try? p.loadTable(table) else { return nil }
        var f = FormDef.generate(for: d)
        var y = f.height + 4
        for r in ((try? p.relationships()) ?? []) where r.parentTable == table && r.childTable != table && ProcessInfo.processInfo.environment["ACCESSMAC_NOSUB"] == nil {
            let subName = "\(r.childTable) Subform"
            if (try? p.object(.form, subName)) == nil, let cd = try? p.loadTable(r.childTable) {
                var sub = FormDef.generate(for: cd); sub.title = subName; sub.defaultView = "Datasheet"; sub.showHeader = false
                try? p.saveObject(.form, name: subName, definition: sub.json())
            }
            var sc = ControlDef(type: .subform, name: "sub\(r.childTable)", x: 20, y: y, w: 920, h: 190); sc.subformName = subName; sc.linkChild = r.childField; sc.linkMaster = r.parentField
            f.controls.append(sc); y += 200
        }
        f.height = max(f.height, y + 10)
        return f
    }
    func createFormForTable(_ table: String) {
        guard let p = project, let f = autoForm(for: table) else { return }
        var n = "\(table) Form"; var i = 2; let ex = ((try? p.objects(.form)) ?? []).map(\.name); while ex.contains(n) { n = "\(table) Form \(i)"; i += 1 }
        try? p.saveObject(.form, name: n, definition: f.json()); navVersion += 1; openDoc(.form(n))
    }
    func createReportForTable(_ table: String) {
        guard let p = project, let d = try? p.loadTable(table) else { return }
        var n = "\(table) Report"; var i = 2; let ex = ((try? p.objects(.report)) ?? []).map(\.name); while ex.contains(n) { n = "\(table) Report \(i)"; i += 1 }
        try? p.saveObject(.report, name: n, definition: ReportDef.generate(for: d).json()); navVersion += 1; openDoc(.report(n))
    }
    func open(_ kind: ObjectKind, _ name: String, design: Bool = false) {
        switch kind {
        case .table: openDoc(design ? .tableDesign(name) : .datasheet(name))
        case .query: openDoc(.query(name))
        case .form: openDoc(design ? .formDesign(name) : .form(name))
        case .report: openDoc(.report(name))
        case .macro: openDoc(.macro(name))
        case .module: openDoc(.module(name))
        }
    }
    func rename(_ kind: ObjectKind, _ old: String, _ new: String) {
        guard let p = project, !new.isEmpty, new != old else { return }
        do { try p.renameObject(kind, old, new); closeTabs { k in k == .datasheet(old) || k == .tableDesign(old) || k == .query(old) || k == .form(old) || k == .formDesign(old) || k == .report(old) || k == .macro(old) || k == .module(old) }; navVersion += 1 } catch { showError(error) }
    }
    func delete(_ kind: ObjectKind, _ name: String) {
        confirm(unless: AppOptions.confirmDocumentDeletions, "Delete", "Do you want to permanently delete the \(kind.singular.lowercased()) '\(name)'?\n\nYou can't undo this action.", ok: "Delete") { [self] in
            guard let p = project else { return }
            do { try p.deleteObject(kind, name); closeTabs { k in k == .datasheet(name) || k == .tableDesign(name) || k == .query(name) || k == .form(name) || k == .formDesign(name) || k == .report(name) || k == .macro(name) || k == .module(name) }; navVersion += 1 } catch { showError(error) }
        }
    }
    func duplicate(_ kind: ObjectKind, _ name: String) { do { try project?.duplicateObject(kind, name); navVersion += 1 } catch { showError(error) } }

    // MARK: MacroHost
    func openForm(_ name: String, filter: String) { DispatchQueue.main.async { self.openDoc(.form(name)) } }
    func closeForm(_ name: String) { DispatchQueue.main.async { self.closeTabs { $0 == .form(name) || $0 == .formDesign(name) } } }
    func openReport(_ name: String, filter: String) { DispatchQueue.main.async { self.openDoc(.report(name)) } }
    func openQuery(_ name: String) { DispatchQueue.main.async { self.openDoc(.query(name)) } }
    func openTable(_ name: String) { DispatchQueue.main.async { self.openDoc(.datasheet(name)) } }
    func requery() { DispatchQueue.main.async { self.command("record.refresh") } }
    func saveRecord() { DispatchQueue.main.async { self.command("save") } }
    func deleteRecord() { DispatchQueue.main.async { self.command("record.delete") } }
    func runMenuCommand(_ name: String) {
        let key = name.lowercased().replacingOccurrences(of: " ", with: "")
        if key == "undo" { DispatchQueue.main.async { self.undo() }; return }
        if key == "redo" { DispatchQueue.main.async { self.redo() }; return }
        let map = ["save": "save", "copy": "copy", "paste": "paste", "cut": "cut", "selectall": "select.all", "refresh": "record.refresh", "newrecord": "record.new", "deleterecord": "record.delete"]
        let id = map[key] ?? name
        DispatchQueue.main.async { self.command(id) }
    }
    func beep() { NSSound.beep() }
    func quitApplication() { DispatchQueue.main.async { NSApp.terminate(nil) } }
    func closeWindow(type: String, name: String) {
        DispatchQueue.main.async {
            if name.isEmpty { if let id = self.activeTab { self.close(id) } }
            else { self.closeTabs { k in "\(k)".lowercased().contains(name.lowercased()) && (type.isEmpty || "\(k)".lowercased().contains(type.lowercased())) } }
        }
    }
    func setProperty(item: String, property: String, value: String) {
        var name = item; if let r = name.range(of: "!", options: .backwards) { name = String(name[r.upperBound...]) }
        name = name.trimmingCharacters(in: CharacterSet(charactersIn: "[] ")); let key = property.lowercased().replacingOccurrences(of: " ", with: "")
        DispatchQueue.main.async { FormRuntime.current(self)?.overrides[name, default: [:]][key] = value }
    }
    func goToControl(_ name: String) { DispatchQueue.main.async { FormRuntime.current(self)?.focusControl = name.trimmingCharacters(in: CharacterSet(charactersIn: "[] ")) } }
    func applyFilter(_ filter: String) { activeController?.perform?("filter:" + filter) }
    func goToRecord(_ which: String) { activeController?.perform?("goto:" + which) }
    func message(_ text: String, title: String) { DispatchQueue.main.async { self.info(text, title: title) } }
    var formValues: [String: String] = [:]
    func controlValue(_ name: String) -> String? { formValues[name] }
    func formControl(form: String, control: String) -> String? { FormRuntime.lookup("Forms!\(form)!\(control)") }
    func setFormControl(form: String, control: String, value: String) { FormRuntime.assign(form: form, control: control, value: value) }
    func setControlValue(_ name: String, _ value: String) { formValues[name] = value; activeController?.perform?("set:\(name)=\(value)") }
    func runScript(_ name: String) throws {
        guard let p = project, let o = try p.object(.module, name) else { throw DBError("Script '\(name)' not found.") }
        _ = try runScriptWithConsent(name: name, source: o.definition)
    }
    /// Shows a native permission prompt before any script executes.
    func runScriptWithConsent(name: String, source: String) throws -> String {
        guard let p = project else { throw DBError("No database open.") }
        let eng = ScriptEngine(project: p, host: self)
        eng.consent = { n, perms in
            if AppOptions.scriptSecurity == "enable" { return true }
            if AppOptions.scriptSecurity == "disable" { DispatchQueue.main.async { self.info("Scripts and VBA are disabled in File ▸ Options ▸ Trust Center.", title: "Script blocked") }; return false }
            let a = AccessAlert(); a.messageText = "Allow script “\(n)” to run?"
            a.informativeText = perms.isEmpty ? "This script requests no permissions. It can only compute values and print to the log." : "This script is requesting permission to:\n\n• " + perms.names.joined(separator: "\n• ") + "\n\nScripts run in a sandbox without file-system or network access."
            a.addButton(withTitle: "Allow Once"); a.addButton(withTitle: "Cancel"); a.alertStyle = .warning
            return a.runModal() == .alertFirstButtonReturn
        }
        return try eng.run(name: name, source: source)
    }
}

/// QueryDef wrapper adding JSON helpers.
struct QueryDefBox { var def: QueryDef
    func json() -> String { String(data: (try? JSONEncoder().encode(def)) ?? Data(), encoding: .utf8) ?? "{}" }
    static func from(_ s: String) -> QueryDef { (try? JSONDecoder().decode(QueryDef.self, from: Data(s.utf8))) ?? QueryDef() }
}
