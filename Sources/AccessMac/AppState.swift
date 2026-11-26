import SwiftUI
import AppKit
import AccessKit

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
    @Published var viewMode = 0     // meaning depends on doc type
    var perform: ((String) -> Void)? // generic ribbon command dispatch
}

final class AppState: ObservableObject, MacroHost {
    @Published var project: Project?
    @Published var tabs: [DocTab] = []
    @Published var activeTab: UUID?
    @Published var ribbonTab = "Home"
    @Published var showBackstage = false
    @Published var navVersion = 0                 // bump to refresh nav pane + open docs
    @Published var statusText = "Ready"
    @Published var navCollapsed = false
    @Published var alert: AlertInfo?
    @Published var sheet: SheetKind?
    @Published var navFilter = ""
    @Published var navSortByDate = false
    @Published var navGroup = "Object Type"       // or "Tables and Related Views"
    @Published var recent: [URL] = []
    var controllers: [UUID: DocController] = [:]
    let scriptEngine: ScriptEngine? = nil

    struct AlertInfo: Identifiable { let id = UUID(); var title: String; var message: String; var primary: String = "OK"; var action: (() -> Void)? = nil; var cancel = false }
    enum SheetKind: Identifiable { case newTable, importWizard(URL), exportDialog(String), findReplace(String), backup, backupRestore, documenter, stats, integrity, dependencies(String), indexes(String), duplicates(String), planner, relEdit(Int64), prefs, about
        var id: String { "\(self)" } }

    init() { loadRecent() }

    var activeController: DocController? { activeTab.flatMap { controllers[$0] } }
    func controller(for id: UUID) -> DocController { if let c = controllers[id] { return c }; let c = DocController(); controllers[id] = c; return c }
    var activeDoc: DocTab? { tabs.first { $0.id == activeTab } }

    func showError(_ e: Error, title: String = "Microsoft Access Alternative") { alert = AlertInfo(title: title, message: (e as? DBError)?.message ?? e.localizedDescription) }
    func info(_ m: String, title: String = "Message") { alert = AlertInfo(title: title, message: m) }
    func confirm(_ title: String, _ message: String, ok: String = "Yes", action: @escaping () -> Void) { alert = AlertInfo(title: title, message: message, primary: ok, action: action, cancel: true) }

    // MARK: project lifecycle
    func newDatabase() {
        let p = NSSavePanel(); p.title = "New Database"; p.nameFieldStringValue = "Database1.macdb"; p.allowedContentTypes = [.init(filenameExtension: "macdb")!]; p.prompt = "Create"
        guard p.runModal() == .OK, let url = p.url else { return }
        do { try? FileManager.default.removeItem(at: url); open(url: url) } catch { showError(error) }
    }
    func openDatabase() {
        let p = NSOpenPanel(); p.allowedContentTypes = ["macdb", "sqlite", "sqlite3", "db", "mdb", "accdb"].compactMap { .init(filenameExtension: $0) }
        p.allowsOtherFileTypes = true; p.title = "Open Database"
        if p.runModal() == .OK, let url = p.url { open(url: url) }
    }
    func open(url: URL) {
        let ext = url.pathExtension.lowercased()
        if ext == "mdb" || ext == "accdb" { openAccessFile(url); return }
        do {
            tabs = []; activeTab = nil; controllers = [:]
            project = try Project(url: url); showBackstage = false; statusText = "Opened \(url.lastPathComponent)"
            recent.removeAll { $0 == url }; recent.insert(url, at: 0); recent = Array(recent.prefix(10)); saveRecent(); navVersion += 1
            NSApp.mainWindow?.title = url.lastPathComponent
        } catch { showError(error, title: "Cannot open database") }
    }
    /// Microsoft Access files are READ via the mdbtools-based compatibility subsystem and converted into a new native project.
    func openAccessFile(_ url: URL) {
        guard AccessBridge.isAvailable || ImportExport.mdbToolsAvailable else { alert = .init(title: "Access support not installed", message: AccessBridge.missingReason); return }
        let dest = url.deletingPathExtension().appendingPathExtension("macdb")
        let p = NSSavePanel(); p.title = "Convert Access database to…"; p.message = "The Access file is not modified. A native project is created from its tables, data, keys, indexes and relationships."; p.nameFieldStringValue = dest.lastPathComponent
        guard p.runModal() == .OK, let out = p.url else { return }
        do {
            try? FileManager.default.removeItem(at: out)
            let proj = try Project(url: out)
            let names = try ImportExport.importAccessFile(project: proj, url: url)
            proj.db.close(); open(url: out)
            info("Imported \(names.count) table(s) from \(url.lastPathComponent).\n\n" + ImportExport.lastAccessWarnings.joined(separator: "\n") + "\n\nUse Database ▸ Export ▸ Access to write changes back to a new .accdb/.mdb.", title: "Access import")
        } catch { try? FileManager.default.removeItem(at: out); showError(error, title: "Access import failed") }
    }

    func closeDatabase() { tabs = []; activeTab = nil; project = nil; controllers = [:]; NSApp.mainWindow?.title = "Access Alternative" }

    private var recentKey: String { "recentDatabases" }
    func loadRecent() { recent = (UserDefaults.standard.stringArray(forKey: recentKey) ?? []).map { URL(fileURLWithPath: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) } }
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
    func close(_ id: UUID) {
        guard let i = tabs.firstIndex(where: { $0.id == id }) else { return }
        tabs.remove(at: i); controllers[id] = nil
        if activeTab == id { activeTab = tabs.indices.contains(i) ? tabs[i].id : tabs.last?.id }
        if ribbonTab.hasSuffix("Design") || ribbonTab.contains("Fields") { ribbonTab = "Home" }
    }
    func closeTabs(for kindMatch: (DocKind) -> Bool) { for t in tabs where kindMatch(t.kind) { close(t.id) } }
    func defaultRibbonTab(for k: DocKind) -> String {
        switch k { case .tableDesign: return "Table Design"; case .query, .sql: return "Query Design"; case .formDesign: return "Form Design"; case .report: return "Report Design"; case .relationships: return "Relationship Design"; case .macro: return "Macro Design"; default: return "Home" }
    }
    /// Contextual ribbon tabs (shown in accent color) for the active document.
    var contextualTabs: [String] {
        guard let k = activeDoc?.kind else { return [] }
        switch k {
        case .datasheet: return ["Table Fields"]
        case .tableDesign: return ["Table Design"]
        case .query, .sql: return ["Query Design"]
        case .formDesign, .form: return ["Form Design", "Arrange"]
        case .report: return ["Report Design"]
        case .relationships: return ["Relationship Design"]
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
    func createFormForTable(_ table: String) {
        guard let p = project, let d = try? p.loadTable(table) else { return }
        var n = "\(table) Form"; var i = 2; let ex = ((try? p.objects(.form)) ?? []).map(\.name); while ex.contains(n) { n = "\(table) Form \(i)"; i += 1 }
        try? p.saveObject(.form, name: n, definition: FormDef.generate(for: d).json()); navVersion += 1; openDoc(.form(n))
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
        confirm("Delete", "Do you want to permanently delete the \(kind.singular.lowercased()) '\(name)'?\n\nYou can't undo this action.", ok: "Delete") { [self] in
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
    func applyFilter(_ filter: String) { activeController?.perform?("filter:" + filter) }
    func goToRecord(_ which: String) { activeController?.perform?("goto:" + which) }
    func message(_ text: String, title: String) { DispatchQueue.main.async { self.info(text, title: title) } }
    var formValues: [String: String] = [:]
    func controlValue(_ name: String) -> String? { formValues[name] }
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
            let a = NSAlert(); a.messageText = "Allow script “\(n)” to run?"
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
