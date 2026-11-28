import Foundation
import JavaScriptCore

public struct ScriptPermissions: OptionSet, Codable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let readData = ScriptPermissions(rawValue: 1)
    public static let writeData = ScriptPermissions(rawValue: 2)
    public static let ui = ScriptPermissions(rawValue: 4)
    public var names: [String] { [contains(.readData) ? "Read records and run SELECT queries" : nil, contains(.writeData) ? "Insert, update and delete records / change schema" : nil, contains(.ui) ? "Show messages and open forms/reports" : nil].compactMap { $0 } }
}

/// Embedded JavaScript (JavaScriptCore). Scripts see only the `db`, `app` and `console` objects below:
/// no file system, network or process APIs exist in the context, and every capability is permission-gated.
/// Execution requires a consent decision from the user via `consent` (never run silently).
public final class ScriptEngine {
    public let project: Project
    public var output: [String] = []
    public weak var host: MacroHost?
    /// Called before running. Return true if the user approved the requested permissions.
    public var consent: (_ scriptName: String, _ requested: ScriptPermissions) -> Bool = { _, _ in false }
    public init(project: Project, host: MacroHost? = nil) { self.project = project; self.host = host }

    /// Parses `// @permissions read, write, ui` from the first lines.
    public static func requestedPermissions(_ src: String) -> ScriptPermissions {
        var p: ScriptPermissions = []
        for line in src.split(separator: "\n").prefix(10) where line.contains("@permissions") {
            let l = line.lowercased()
            if l.contains("read") { p.insert(.readData) }; if l.contains("write") { p.insert(.writeData) }; if l.contains("ui") { p.insert(.ui) }
        }
        return p
    }
    static func isReadOnly(_ sql: String) -> Bool {
        let s = sql.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return (s.hasPrefix("select") || s.hasPrefix("with") || s.hasPrefix("explain")) && !s.contains(";")
    }

    /// First line of a class module's source.
    public static let classMarker = "' @classmodule"
    @discardableResult
    public func run(name: String, source: String) throws -> String {
        let req = ScriptEngine.requestedPermissions(source)
        guard consent(name, req) else { throw DBError("Script '\(name)' was not approved to run.") }
        output = []
        guard let ctx = JSContext() else { throw DBError("Could not create script context.") }
        var failure: String?
        ctx.exceptionHandler = { _, e in failure = e?.toString() ?? "Script error" }
        let log: @convention(block) (JSValue) -> Void = { [weak self] v in self?.output.append(v.toString() ?? "") }
        let console = JSValue(newObjectIn: ctx)!; console.setObject(log, forKeyedSubscript: "log" as NSString)
        ctx.setObject(console, forKeyedSubscript: "console" as NSString)

        let db = JSValue(newObjectIn: ctx)!
        let p = project
        func toDB(_ a: Any?) -> DBValue {
            switch a { case nil, is NSNull: return .null
            case let n as NSNumber: if CFGetTypeID(n) == CFBooleanGetTypeID() { return .int(n.boolValue ? 1 : 0) }
                return n.doubleValue == n.doubleValue.rounded() && abs(n.doubleValue) < 9e15 ? .int(n.int64Value) : .real(n.doubleValue)
            case let s as String: return .text(s)
            default: return .text("\(a!)") }
        }
        func fail(_ msg: String) { ctx.exception = JSValue(newErrorFromMessage: msg, in: ctx) }
        let query: @convention(block) (String, JSValue?) -> Any? = { sql, params in
            guard req.contains(.readData), ScriptEngine.isReadOnly(sql) || req.contains(.writeData) else { fail("Permission denied: db.query requires 'read' permission and a single SELECT statement."); return nil }
            do {
                let ps = (params?.toArray() ?? []).map { toDB($0) }
                let r = try QueryRunner(project: p).execute(sql: sql, params: ps, recordHistory: false)
                return r.rows.map { row -> [String: Any] in
                    var o: [String: Any] = [:]
                    for (i, c) in r.columns.enumerated() { switch row[i] { case .null: o[c] = NSNull(); case .int(let v): o[c] = v; case .real(let v): o[c] = v; case .text(let s): o[c] = s; case .blob(let d): o[c] = d.base64EncodedString() } }
                    return o }
            } catch { fail((error as? DBError)?.message ?? "\(error)"); return nil }
        }
        let exec: @convention(block) (String, JSValue?) -> Any? = { sql, params in
            guard req.contains(.writeData) else { fail("Permission denied: db.execute requires 'write' permission."); return nil }
            let l = sql.lowercased(); if l.contains("attach ") || l.contains("load_extension") { fail("Statement not allowed in scripts."); return nil }
            do { return try QueryRunner(project: p).execute(sql: sql, params: (params?.toArray() ?? []).map { toDB($0) }, recordHistory: false).rowsAffected } catch { fail((error as? DBError)?.message ?? "\(error)"); return nil }
        }
        let tables: @convention(block) () -> [String] = { (try? p.tableNames()) ?? [] }
        db.setObject(query, forKeyedSubscript: "query" as NSString)
        db.setObject(exec, forKeyedSubscript: "execute" as NSString)
        db.setObject(tables, forKeyedSubscript: "tables" as NSString)
        ctx.setObject(db, forKeyedSubscript: "db" as NSString)

        let app = JSValue(newObjectIn: ctx)!
        let msg: @convention(block) (String) -> Void = { [weak self] m in
            guard req.contains(.ui) else { fail("Permission denied: app.message requires 'ui' permission."); return }
            self?.host?.message(m, title: name) }
        let openForm: @convention(block) (String) -> Void = { [weak self] f in
            guard req.contains(.ui) else { fail("Permission denied: app.openForm requires 'ui' permission."); return }
            self?.host?.openForm(f, filter: "") }
        let openReport: @convention(block) (String) -> Void = { [weak self] f in
            guard req.contains(.ui) else { fail("Permission denied: app.openReport requires 'ui' permission."); return }
            self?.host?.openReport(f, filter: "") }
        app.setObject(msg, forKeyedSubscript: "message" as NSString)
        app.setObject(openForm, forKeyedSubscript: "openForm" as NSString)
        app.setObject(openReport, forKeyedSubscript: "openReport" as NSString)
        ctx.setObject(app, forKeyedSubscript: "app" as NSString)

        func uiBlock(_ what: String, _ f: @escaping (MacroHost) -> Void) -> @convention(block) () -> Void {
            { [weak self] in guard req.contains(.ui) else { fail("Permission denied: app.\(what) requires 'ui' permission."); return }; if let h = self?.host { f(h) } }
        }
        let openTable: @convention(block) (String) -> Void = { [weak self] t in guard req.contains(.ui) else { fail("Permission denied: app.openTable requires 'ui' permission."); return }; self?.host?.openTable(t) }
        let runCommand: @convention(block) (String) -> Void = { [weak self] t in guard req.contains(.ui) else { fail("Permission denied: app.runCommand requires 'ui' permission."); return }; self?.host?.runMenuCommand(t) }
        let closeWin: @convention(block) (String, String) -> Void = { [weak self] t, n in guard req.contains(.ui) else { fail("Permission denied: app.closeWindow requires 'ui' permission."); return }; self?.host?.closeWindow(type: t, name: n) }
        let getForm: @convention(block) (String, String) -> Any? = { [weak self] f, c in guard req.contains(.ui) else { fail("Permission denied: Forms!… requires 'ui' permission."); return nil }; guard let v = self?.host?.formControl(form: f, control: c) else { fail("The form '\(f)' is not open, or has no control '\(c)'."); return nil }; return Double(v) ?? v }
        let setForm: @convention(block) (String, String, String) -> Void = { [weak self] f, c, v in guard req.contains(.ui) else { fail("Permission denied: Forms!… requires 'ui' permission."); return }; self?.host?.setFormControl(form: f, control: c, value: v) }
        app.setObject(getForm, forKeyedSubscript: "getForm" as NSString); app.setObject(setForm, forKeyedSubscript: "setForm" as NSString)
        app.setObject(openTable, forKeyedSubscript: "openTable" as NSString); app.setObject(runCommand, forKeyedSubscript: "runCommand" as NSString); app.setObject(closeWin, forKeyedSubscript: "closeWindow" as NSString)
        app.setObject(uiBlock("beep") { $0.beep() }, forKeyedSubscript: "beep" as NSString)
        app.setObject(uiBlock("requery") { $0.requery() }, forKeyedSubscript: "requery" as NSString)
        app.setObject(uiBlock("quit") { $0.quitApplication() }, forKeyedSubscript: "quit" as NSString)

        var program = source
        if VBA.looksLikeVBA(source) {
            // other modules in the database share their public procedures; class modules supply classes
            var libJS = ""; var names: [String] = [], classes: [String] = []
            var libs: [(String, String)] = []
            for o in (try? project.objects(.module)) ?? [] where o.name != name && VBA.looksLikeVBA(o.definition) {
                let isClass = o.definition.hasPrefix(ScriptEngine.classMarker)
                let src = isClass ? "Class \(o.name)\n\(o.definition)\nEnd Class" : o.definition
                let d = VBA.declaredNames(src); names += d.procs; classes += d.classes; libs.append((o.name, src))
            }
            for (_, src) in libs { if let t = try? VBA.transpile(src, externalClasses: classes, externalNames: names) { libJS += t.js + "\n" } }
            let t = try VBA.transpile(source.hasPrefix(ScriptEngine.classMarker) ? "Class \(name)\n\(source)\nEnd Class" : source, externalClasses: classes, externalNames: names)
            program = VBA.runtime + "\n" + libJS + t.js + "\n" + (source.hasPrefix(ScriptEngine.classMarker) ? "" : (t.entry.map { "\($0)();" } ?? ""))
        }
        let result = ctx.evaluateScript(program)
        if let f = failure { throw DBError(f) }
        if let r = result, !r.isUndefined, !r.isNull { output.append(r.toString() ?? "") }
        return output.joined(separator: "\n")
    }
}
