import SwiftUI
import AppKit
import AccessKit

extension Color {
    init(hexString: String) {
        var v: UInt64 = 0; Scanner(string: hexString.replacingOccurrences(of: "#", with: "")).scanHexInt64(&v)
        self.init(red: Double((v >> 16) & 255) / 255, green: Double((v >> 8) & 255) / 255, blue: Double(v & 255) / 255)
    }
    func hexString() -> String {
        let c = NSColor(self).usingColorSpace(.sRGB) ?? .black
        return String(format: "#%02X%02X%02X", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
    }
}

/// Live, data-bound record navigation + editing for a form (or subform).
final class FormRuntime: ObservableObject {
    let project: Project
    @Published var def: FormDef
    @Published var ids: [Int64] = []
    @Published var idx = 0
    @Published var values: [String: String] = [:]
    @Published var isNew = false
    @Published var pending: [String: String] = [:]     // unsaved values on a new record
    @Published var filter = ""
    @Published var tabPage: [UUID: String] = [:]
    @Published var overrides: [String: [String: String]] = [:]      // SetProperty: control name → property → value
    @Published var revision = 0                                   // bumps when an edit is rejected so text boxes show the stored value again
    @Published var splitVersion = 0                               // bumps when records change (Split Form datasheet reload)
    @Published var focusControl: String?                           // GoToControl
    private var inCurrent = false
    var td: TableData?
    var readOnlyRows: QueryResult?
    let name: String
    weak var app: AppState?
    var onError: (Error) -> Void = { _ in }

    /// Open forms (for `Forms!Name!Control` references in queries and expressions).
    nonisolated(unsafe) static var live: [WeakRuntime] = []
    final class WeakRuntime { weak var rt: FormRuntime?; init(_ r: FormRuntime) { rt = r } }
    /// The runtime of the form currently shown (for SetProperty / GoToControl).
    static func current(_ app: AppState) -> FormRuntime? {
        live.removeAll { $0.rt == nil }
        let all = live.compactMap(\.rt)
        if let d = app.activeDoc, case .form(let n) = d.kind, let r = all.last(where: { $0.name == n }) { return r }
        return all.last
    }
    static func lookup(_ ref: String) -> String? {       // "Forms!Form!Control"
        let p = ref.split(separator: "!").map(String.init); guard p.count == 3 else { return nil }
        live.removeAll { $0.rt == nil }
        guard let rt = live.compactMap(\.rt).last(where: { $0.name.caseInsensitiveCompare(p[1]) == .orderedSame }) else { return nil }
        let all = rt.values.merging(rt.pending) { $1 }
        if let c = rt.def.controls.first(where: { $0.name.caseInsensitiveCompare(p[2]) == .orderedSame }) {
            if c.field.hasPrefix("=") { return rt.evaluate(c.field) }
            return all[c.field] ?? ""
        }
        return all[p[2]]
    }
    /// Forms!Form!Control = value from code: edits the bound field (or the unbound control) of the open form.
    static func assign(form: String, control: String, value: String) {
        live.removeAll { $0.rt == nil }
        guard let rt = live.compactMap(\.rt).last(where: { $0.name.caseInsensitiveCompare(form) == .orderedSame }),
              let c = rt.def.controls.first(where: { $0.name.caseInsensitiveCompare(control) == .orderedSame }) else { return }
        DispatchQueue.main.async { rt.commit(c.field.hasPrefix("=") ? c.name : c.field, value, control: c) }
    }
    init(project: Project, name: String, def: FormDef, app: AppState?) {
        self.project = project; self.def = def; self.name = name; self.app = app
        bindSource()
        FormRuntime.live.append(WeakRuntime(self))
        AccessSQL.formValueResolver = { FormRuntime.lookup($0) }
    }
    var fields: [FieldDef] { td?.def.fields ?? (readOnlyRows?.columns.map { FieldDef(name: $0, type: .shortText) } ?? []) }
    var editable: Bool { td != nil && def.allowEdits }
    var count: Int { ids.count + (isNew ? 1 : 0) }
    var position: Int { isNew ? ids.count + 1 : (ids.isEmpty ? 0 : idx + 1) }

    func bindSource() {
        td = nil; readOnlyRows = nil
        guard !def.recordSource.isEmpty else { return }
        if (try? project.tableNames().contains(def.recordSource)) == true {
            td = try? TableData(project: project, table: def.recordSource)
        } else if let o = try? project.object(.query, def.recordSource) {
            readOnlyRows = try? QueryRunner(project: project).run(QueryDefBox.from(o.definition))
        }
        reload()
    }

    func reload(keep: Int64? = nil) {
        splitVersion += 1
        if let td = td {
            td.filter = [filter, def.filter].filter { !$0.isEmpty }.joined(separator: " AND ")
            td.sorts = def.orderBy.isEmpty ? [] : [SortSpec(field: def.orderBy)]
            ids = (try? td.fetch(offset: 0, limit: 5000).ids) ?? []
        } else if let r = readOnlyRows { ids = Array(0..<Int64(r.rows.count)) }
        if let k = keep, let i = ids.firstIndex(of: k) { idx = i } else { idx = min(idx, max(ids.count - 1, 0)) }
        if def.dataEntry, td != nil { ids = []; idx = 0; if !isNew { isNew = true; pending = [:]; values = [:]; syncHost() }; return }       // Data Entry: only a blank new record
        if !isNew { loadCurrent() }
    }

    func loadCurrent() {
        values = [:]
        guard ids.indices.contains(idx) else { return }
        if let td = td {
            let id = ids[idx]
            if let r = try? project.db.query("SELECT \(td.def.fields.map { quoteIdent($0.name) }.joined(separator: ",")) FROM \(quoteIdent(td.table)) WHERE rowid=?", [.int(id)]).rows.first {
                for (i, f) in td.def.fields.enumerated() {
                    if f.type == .boolean { values[f.name] = r[i].isNull ? "" : (r[i].intValue == 0 ? "No" : "Yes") }
                    else if case .blob = r[i] { values[f.name] = "" } else { values[f.name] = r[i].description }
                }
            }
        } else if let rs = readOnlyRows, rs.rows.indices.contains(idx) { for (i, c) in rs.columns.enumerated() { values[c] = rs.rows[idx][i].description } }
        syncHost()
        if !inCurrent { inCurrent = true; defer { inCurrent = false }; runEvent("OnCurrent") }
    }
    func syncHost() { app?.formValues = values.merging(pending) { $1 } }

    func blob(_ field: String) -> Data? {
        guard let td = td, ids.indices.contains(idx), !isNew else { return nil }
        if case .blob(let d)? = try? project.db.scalar("SELECT \(quoteIdent(field)) FROM \(quoteIdent(td.table)) WHERE rowid=?", [.int(ids[idx])]) { return d }
        return nil
    }
    func setBlob(_ field: String, _ d: Data) {
        guard let td = td, ids.indices.contains(idx) else { return }
        try? project.db.execute("UPDATE \(quoteIdent(td.table)) SET \(quoteIdent(field))=? WHERE rowid=?", [.blob(d), .int(ids[idx])]); objectWillChange.send()
    }

    // MARK: editing
    func current(_ field: String) -> String { isNew ? (pending[field] ?? "") : (values[field] ?? "") }

    /// Commit one field. Existing records are updated immediately (validated); new records buffer until saved.
    func commit(_ field: String, _ text: String, control: ControlDef? = nil) {
        guard editable else { return }
        if current(field) == text { return }
        if let c = control, !c.validationRule.isEmpty, !text.isEmpty {
            // Access-style rule: the field name may be omitted (">=0 And <=100", Like "A*") or written as [Field]
            let rule = AccessSQL.fieldRule(field: "__v", rule: c.validationRule.replacingOccurrences(of: "[\(field)]", with: "[__v]"))
            let ok = try? project.db.scalar("WITH t(__v) AS (SELECT ?) SELECT (\(rule)) FROM t", [Double(text) != nil ? DBValue.real(Double(text)!) : .text(text)])
            if (ok?.intValue ?? 1) == 0 { onError(DBError(c.validationText.isEmpty ? "Validation rule violated for \(c.name)." : c.validationText)); revision += 1; return }
        }
        if runEvent("BeforeUpdate") { revision += 1; return }       // the macro cancelled the update
        if isNew { pending[field] = text; syncHost(); runEvent("AfterUpdate"); if let c = control { runControlEvent(c, "AfterUpdate") }; return }
        do { try td?.update(rowid: ids[idx], field: field, text: text); splitVersion += 1; loadCurrent(); runEvent("AfterUpdate"); if let c = control { runControlEvent(c, "AfterUpdate") }; runEvent("OnChange") }
        catch { onError(error); revision += 1 }
    }
    /// Inserts a pending new record.
    @discardableResult func saveRecord() -> Bool {
        guard isNew, let td = td else { return true }
        if pending.isEmpty { isNew = false; reload(); return true }
        if runEvent("BeforeInsert") { return false }
        do { let id = try td.insert(pending); isNew = false; pending = [:]; reload(keep: id); runEvent("AfterInsert"); runEvent("AfterUpdate"); return true } catch { onError(error); return false }
    }
    func newRecord() { guard def.allowAdditions, td != nil else { return }; if isNew, !saveRecord() { return }; isNew = true; pending = [:]; values = [:]
        for c in def.controls where !c.defaultValue.isEmpty && !c.field.isEmpty && !c.field.hasPrefix("=") && fields.contains(where: { $0.name == c.field }) {
            let v = c.defaultValue.hasPrefix("=") ? evaluate(c.defaultValue) : c.defaultValue.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            pending[c.field] = v
        }
        syncHost() }
    func deleteRecord() {
        guard def.allowDeletions, let td = td else { return }
        if isNew { isNew = false; pending = [:]; reload(); return }
        guard ids.indices.contains(idx) else { return }
        if runEvent("OnDelete") { return }
        do { try td.delete(rowids: [ids[idx]]); reload(); runEvent("AfterDelete") } catch { onError(error) }
    }
    func go(_ i: Int) {
        if isNew { guard saveRecord() else { return } }
        guard !ids.isEmpty else { return }; idx = min(max(i, 0), ids.count - 1); loadCurrent()
    }
    func applyFilter(_ f: String) { filter = f; reload() }

    // MARK: events / actions
    /// Runs the macro/script bound to an event; returns true when the macro executed CancelEvent (the caller should abandon the action).
    /// Runs a control-level event (AfterUpdate, OnDblClick, OnGotFocus, OnLostFocus) bound on the control.
    @discardableResult func runControlEvent(_ c: ControlDef, _ ev: String) -> Bool { if let a = c.events[ev], !a.isEmpty { return perform(a) }; return false }
    private var formTimer: Timer?
    /// Starts the OnTimer event when the form has a Timer Interval.
    func startTimer() {
        formTimer?.invalidate(); formTimer = nil
        guard def.timerInterval > 0, def.events["OnTimer"]?.isEmpty == false else { return }
        formTimer = Timer.scheduledTimer(withTimeInterval: Double(def.timerInterval) / 1000, repeats: true) { [weak self] _ in self?.runEvent("OnTimer") }
    }
    func stopTimer() { formTimer?.invalidate(); formTimer = nil }
    @discardableResult func runEvent(_ ev: String) -> Bool { if let a = def.events[ev], !a.isEmpty { return perform(a) }; return false }
    @discardableResult func perform(_ action: String) -> Bool {
        guard let app = app else { return false }
        if action.hasPrefix("macro:") {
            let eng = MacroEngine(project: project, host: app)
            do { try eng.run(named: String(action.dropFirst(6))) } catch { onError(error) }
            return eng.cancelled
        }
        else if action.hasPrefix("script:") { do { try app.runScript(String(action.dropFirst(7))) } catch { onError(error) } }
        else {
            switch action { case "action:Save": saveRecord(); case "action:New": newRecord(); case "action:Delete": deleteRecord(); case "action:Next": go(idx + 1); case "action:Prev": go(idx - 1)
            case "action:Close": app.closeTabs { $0 == .form(name) }; default: break }
        }
        return false
    }

    /// Evaluates "=[Qty]*[Price]" style expressions through SQLite with bound values.
    func evaluate(_ expr: String) -> String {
        var e = expr; if e.hasPrefix("=") { e.removeFirst() }
        // Forms![Other]![Control] references are replaced by that form's current value
        if e.lowercased().contains("forms") , let re = try? NSRegularExpression(pattern: "\\[?Forms\\]?!\\[?([^!\\[\\]]+)\\]?!\\[?([A-Za-z0-9_ ]+?)\\]?(?=[^A-Za-z0-9_\\]]|$)", options: .caseInsensitive) {
            for m in re.matches(in: e, range: NSRange(e.startIndex..., in: e)).reversed() {
                guard let r = Range(m.range, in: e), let f = Range(m.range(at: 1), in: e), let c = Range(m.range(at: 2), in: e) else { continue }
                let v = FormRuntime.lookup("Forms!\(e[f])!\(e[c].trimmingCharacters(in: .whitespaces))") ?? ""
                e.replaceSubrange(r, with: Double(v) != nil ? v : "'" + v.replacingOccurrences(of: "'", with: "''") + "'")
            }
        }
        var sql = "", params: [DBValue] = [], i = e.startIndex
        let all = values.merging(pending) { $1 }
        while i < e.endIndex {
            if e[i] == "[", let end = e[i...].firstIndex(of: "]") { let k = String(e[e.index(after: i)..<end]); let v = all[k] ?? ""; sql += "?"; params.append(Double(v) != nil ? .real(Double(v)!) : (v.isEmpty ? .null : .text(v))); i = e.index(after: end) }
            else { sql.append(e[i]); i = e.index(after: i) }
        }
        return (try? project.db.scalar("SELECT \(AccessSQL.translate(sql, bracketsAreColumns: true).sql)", params).description) ?? "#Error"
    }
    func options(for c: ControlDef) -> [String] {
        let src = c.rowSource
        if src.contains(";") || !src.contains(".") { return src.split(separator: ";").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
        let p = src.split(separator: ".", maxSplits: 1).map(String.init)
        return ((try? project.db.query("SELECT DISTINCT \(quoteIdent(p[1])) FROM \(quoteIdent(p[0])) WHERE \(quoteIdent(p[1])) IS NOT NULL ORDER BY 1 LIMIT 500").rows) ?? []).map { $0[0].description }
    }
}
