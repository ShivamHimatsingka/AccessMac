import Foundation

public enum MacroActionType: String, Codable, CaseIterable {
    case openForm = "OpenForm", closeForm = "CloseForm", openReport = "OpenReport", runQuery = "OpenQuery"
    case setValue = "SetValue", messageBox = "MessageBox", applyFilter = "ApplyFilter", goToRecord = "GoToRecord"
    case exportData = "ExportWithFormatting", importData = "ImportData", runSQL = "RunSQL", runScript = "RunScript"
    case ifBlock = "If", loop = "Loop", onError = "OnError", comment = "Comment", setVariable = "SetLocalVar", stop = "StopMacro", runMacro = "RunMacro"
    case openTable = "OpenTable", requery = "Requery", saveRecord = "SaveRecord", deleteRecord = "DeleteRecord", cancelEvent = "CancelEvent"
    case setProperty = "SetProperty", goToControl = "GoToControl"
    case setField = "SetField", raiseError = "RaiseError"       // data macros (table events)
    case runMenuCommand = "RunMenuCommand", beep = "Beep", quitAccess = "QuitAccess", closeWindow = "CloseWindow"
    case forEachRecord = "ForEachRecord", createRecord = "CreateRecord", editRecords = "EditRecords", lookUpRecord = "LookUpRecord"
    case copyObject = "CopyObject", deleteObject = "DeleteObject", renameObject = "Rename", delay = "Delay", setWarnings = "SetWarnings", hourglass = "Hourglass", echo = "Echo"
    public var hasChildren: Bool { self == .ifBlock || self == .loop || self == .onError || self == .forEachRecord }
}

public struct MacroStep: Codable, Equatable, Identifiable {
    public var id = UUID()
    public var action: MacroActionType
    public var args: [String: String] = [:]     // e.g. form, filter, sql, condition, count, name, value
    public var children: [MacroStep] = []       // If: then-branch / Loop: body / OnError: protected block
    public var elseChildren: [MacroStep] = []   // If: else / OnError: handler
    public init(_ action: MacroActionType, _ args: [String: String] = [:], children: [MacroStep] = [], else elseChildren: [MacroStep] = []) {
        self.action = action; self.args = args; self.children = children; self.elseChildren = elseChildren
    }
    enum CodingKeys: String, CodingKey { case action, args, children, elseChildren }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        action = try c.decode(MacroActionType.self, forKey: .action)
        args = try c.decodeIfPresent([String: String].self, forKey: .args) ?? [:]
        children = try c.decodeIfPresent([MacroStep].self, forKey: .children) ?? []
        elseChildren = try c.decodeIfPresent([MacroStep].self, forKey: .elseChildren) ?? []
    }
}

public struct MacroDef: Codable, Equatable {
    public var steps: [MacroStep] = []
    public init(steps: [MacroStep] = []) { self.steps = steps }
    public func json() -> String { String(data: (try? JSONEncoder().encode(self)) ?? Data(), encoding: .utf8) ?? "{}" }
    public static func from(json: String) -> MacroDef { (try? JSONDecoder().decode(MacroDef.self, from: Data(json.utf8))) ?? MacroDef() }
}

/// UI-facing hooks the macro engine calls. The app implements these; tests use a recording host.
public protocol MacroHost: AnyObject {
    func openForm(_ name: String, filter: String)
    func closeForm(_ name: String)
    func openReport(_ name: String, filter: String)
    func openQuery(_ name: String)
    func applyFilter(_ filter: String)
    func goToRecord(_ which: String)             // First, Last, Next, Previous, New
    func message(_ text: String, title: String)
    func controlValue(_ name: String) -> String?
    func setControlValue(_ name: String, _ value: String)
    func runScript(_ name: String) throws
    func openTable(_ name: String)
    func requery()
    func saveRecord()
    func deleteRecord()
    func runMenuCommand(_ name: String)
    func beep()
    func quitApplication()
    func closeWindow(type: String, name: String)
    func setProperty(item: String, property: String, value: String)
    func goToControl(_ name: String)
    func formControl(form: String, control: String) -> String?
    func setFormControl(form: String, control: String, value: String)
}
public extension MacroHost {
    func formControl(form: String, control: String) -> String? { nil }; func setFormControl(form: String, control: String, value: String) {}      // open-form control access (Forms!Form!Control)
    func setProperty(item: String, property: String, value: String) {}; func goToControl(_ name: String) {}       // optional hooks: hosts that don't care (tests) can ignore them
    func openTable(_ name: String) {}; func requery() {}; func saveRecord() {}; func deleteRecord() {}
    func runMenuCommand(_ name: String) {}; func beep() {}; func quitApplication() {}; func closeWindow(type: String, name: String) {}
}

public final class MacroEngine {
    static func objectKind(_ s: String) -> ObjectKind? {
        switch s.lowercased() { case "table": return .table; case "query": return .query; case "form": return .form; case "report": return .report; case "macro": return .macro; case "module": return .module; default: return nil }
    }
    static func copy(_ p: Project, _ k: ObjectKind, _ src: String, _ dst: String) throws { try p.copyObject(k, src, dst) }
    public let project: Project
    public weak var host: MacroHost?
    public var variables: [String: String] = [:]
    public private(set) var log: [String] = []
    /// Set by CancelEvent: the event that started the macro (BeforeUpdate, OnClick…) should be cancelled.
    public private(set) var cancelled = false
    /// Data macros: the record being changed (`Field`, and `Old.Field` for updates/deletes) and the SetField results.
    public var record: [String: String] = [:]
    public private(set) var fieldWrites: [String: String] = [:]
    private var stopped = false
    private var depth = 0
    public init(project: Project, host: MacroHost? = nil) { self.project = project; self.host = host }

    public func run(named name: String) throws {
        guard let o = try project.object(.macro, name) else { throw DBError("Macro '\(name)' not found.") }
        try run(MacroDef.from(json: o.definition))
    }
    public func run(_ m: MacroDef) throws { stopped = false; cancelled = false; fieldWrites = [:]; try exec(m.steps) }

    /// Substitute [Name] with control values / variables; returns text.
    /// "Field=expr; Field2=expr" -> field values (each expr goes through evalExpression: literals, [Variables] or =expressions).
    func fieldValues(_ spec: String) throws -> [String: String] {
        var out: [String: String] = [:]
        for part in spec.split(separator: ";") { let kv = part.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }; if kv.count == 2 { out[kv[0]] = try evalExpression(kv[1]) } }
        return out
    }
    func expand(_ s: String) -> String {
        var out = "", i = s.startIndex
        while i < s.endIndex {
            if s[i] == "[", let e = s[i...].firstIndex(of: "]") {
                let n = String(s[s.index(after: i)..<e])
                out += variables[n] ?? record[n] ?? host?.controlValue(n) ?? ""
                i = s.index(after: e)
            } else { out.append(s[i]); i = s.index(after: i) }
        }
        return out
    }
    func evalCondition(_ c: String) throws -> Bool {
        // Substitute as bound text literals to avoid SQL injection through values.
        var sql = "", params: [DBValue] = [], i = c.startIndex
        while i < c.endIndex {
            if c[i] == "[", let e = c[i...].firstIndex(of: "]") {
                let n = String(c[c.index(after: i)..<e]); let v = variables[n] ?? record[n] ?? host?.controlValue(n) ?? ""
                sql += "?"; params.append(Double(v) != nil ? .real(Double(v)!) : .text(v)); i = c.index(after: e)
            } else { sql.append(c[i]); i = c.index(after: i) }
        }
        sql = AccessSQL.translate(sql, bracketsAreColumns: true).sql
        return (try project.db.scalar("SELECT (\(sql)) IS NOT NULL AND (\(sql)) != 0", params + params).intValue ?? 0) != 0
    }
    /// Evaluates an Access expression (`=[Qty]*[Price]`, `=Nz([A],0)+1`, `="Hi " & [Name]`) with control/variable values bound.
    public func evalExpression(_ e: String) throws -> String {
        var text = e.trimmingCharacters(in: .whitespaces); guard text.hasPrefix("=") else { return expand(e) }
        text.removeFirst()
        var sql = "", params: [DBValue] = [], i = text.startIndex
        while i < text.endIndex {
            if text[i] == "[", let end = text[i...].firstIndex(of: "]") {
                let n = String(text[text.index(after: i)..<end]); let v = variables[n] ?? record[n] ?? host?.controlValue(n) ?? ""
                sql += "?"; params.append(Double(v) != nil ? .real(Double(v)!) : .text(v)); i = text.index(after: end)
            } else { sql.append(text[i]); i = text.index(after: i) }
        }
        return try project.db.scalar("SELECT \(AccessSQL.translate(sql, bracketsAreColumns: true).sql)", params).description
    }

    private func exec(_ steps: [MacroStep]) throws {
        for s in steps {
            if stopped { return }
            log.append(s.action.rawValue)
            switch s.action {
            case .comment: break
            case .openTable: host?.openTable(expand(s.args["table"] ?? ""))
            case .requery: host?.requery()
            case .setField: let n = s.args["field"] ?? ""; let v = try evalExpression(s.args["value"] ?? ""); fieldWrites[n] = v; record[n] = v
            case .raiseError: throw DBError(expand(s.args["message"] ?? "The operation was cancelled by a data macro."))
            case .setProperty: host?.setProperty(item: expand(s.args["item"] ?? ""), property: s.args["property"] ?? "", value: try evalExpression(s.args["value"] ?? ""))
            case .goToControl: host?.goToControl(expand(s.args["control"] ?? ""))
            case .saveRecord: host?.saveRecord()
            case .deleteRecord: host?.deleteRecord()
            case .cancelEvent: cancelled = true; stopped = true
            case .runMenuCommand: host?.runMenuCommand(expand(s.args["command"] ?? ""))
            case .createRecord:
                guard let t = s.args["table"], !t.isEmpty else { throw DBError("CreateRecord needs a table.") }
                _ = try TableData(project: project, table: expand(t)).insert(try fieldValues(s.args["values"] ?? ""))
            case .editRecords:
                guard let t = s.args["table"], !t.isEmpty else { throw DBError("EditRecords needs a table.") }
                let td = try TableData(project: project, table: expand(t)); let vals = try fieldValues(s.args["values"] ?? "")
                let w = AccessSQL.translate(expand(s.args["where"] ?? ""), bracketsAreColumns: true).sql
                let ids = try project.db.query("SELECT rowid FROM \(quoteIdent(td.table))" + (w.isEmpty ? "" : " WHERE \(w)")).rows.compactMap { $0[0].intValue }
                for id in ids { for (f, v) in vals { try td.update(rowid: id, field: f, text: v) } }
            case .lookUpRecord:
                guard let t = s.args["table"], let f = s.args["field"], !t.isEmpty, !f.isEmpty else { throw DBError("LookUpRecord needs a table and a field.") }
                let w = AccessSQL.translate(expand(s.args["where"] ?? ""), bracketsAreColumns: true).sql
                let v = try project.db.scalar("SELECT \(quoteIdent(f)) FROM \(quoteIdent(expand(t)))" + (w.isEmpty ? "" : " WHERE \(w)") + " LIMIT 1")
                variables[s.args["into"] ?? "Result"] = v.isNull ? "" : v.description
            case .copyObject:
                guard let k = Self.objectKind(s.args["type"] ?? ""), let src = s.args["source"], let dst = s.args["destination"] else { throw DBError("CopyObject needs type, source and destination.") }
                try Self.copy(project, k, expand(src), expand(dst))
            case .deleteObject:
                guard let k = Self.objectKind(s.args["type"] ?? ""), let n = s.args["name"] else { throw DBError("DeleteObject needs type and name.") }
                try project.deleteObject(k, expand(n))
            case .renameObject:
                guard let k = Self.objectKind(s.args["type"] ?? ""), let o = s.args["name"], let n = s.args["newname"] else { throw DBError("Rename needs type, name and newname.") }
                try project.renameObject(k, expand(o), expand(n))
            case .delay: Thread.sleep(forTimeInterval: min(60, max(0, Double(expand(s.args["seconds"] ?? "0")) ?? 0)))
            case .setWarnings: variables["_warnings"] = (s.args["on"] ?? "Yes").lowercased() == "no" ? "off" : "on"
            case .hourglass: variables["_hourglass"] = (s.args["on"] ?? "Yes").lowercased() == "no" ? "off" : "on"
            case .echo: variables["_echo"] = (s.args["on"] ?? "Yes").lowercased() == "no" ? "off" : "on"
            case .beep: host?.beep()
            case .quitAccess: host?.quitApplication(); stopped = true
            case .closeWindow: host?.closeWindow(type: s.args["type"] ?? "", name: expand(s.args["name"] ?? ""))
            case .stop: stopped = true
            case .openForm: host?.openForm(expand(s.args["form"] ?? ""), filter: expand(s.args["filter"] ?? ""))
            case .closeForm: host?.closeForm(expand(s.args["form"] ?? ""))
            case .openReport: host?.openReport(expand(s.args["report"] ?? ""), filter: expand(s.args["filter"] ?? ""))
            case .runQuery: host?.openQuery(expand(s.args["query"] ?? ""))
            case .applyFilter: host?.applyFilter(expand(s.args["filter"] ?? ""))
            case .goToRecord: host?.goToRecord(s.args["record"] ?? "Next")
            case .messageBox: host?.message(expand(s.args["message"] ?? ""), title: s.args["title"] ?? "Message")
            case .setValue: host?.setControlValue(s.args["item"] ?? "", try evalExpression(s.args["expression"] ?? ""))
            case .setVariable: variables[s.args["name"] ?? ""] = expand(s.args["value"] ?? "")
            case .runSQL:
                let sql = s.args["sql"] ?? ""
                // [Param] -> bound value
                var out = "", params: [DBValue] = [], i = sql.startIndex
                while i < sql.endIndex {
                    if sql[i] == "[", let e = sql[i...].firstIndex(of: "]") {
                        let n = String(sql[sql.index(after: i)..<e]); let v = variables[n] ?? record[n] ?? host?.controlValue(n) ?? ""
                        out += "?"; params.append(.text(v)); i = sql.index(after: e)
                    } else { out.append(sql[i]); i = sql.index(after: i) }
                }
                let r = try project.db.query(AccessSQL.translate(out, bracketsAreColumns: true).sql, params)
                if let t = s.args["into"], let v = r.rows.first?.first { variables[t] = v.description }
            case .exportData:
                guard let table = s.args["table"], let path = s.args["path"] else { throw DBError("ExportData needs table and path.") }
                let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
                switch (s.args["format"] ?? "csv").lowercased() {
                case "json": try ImportExport.exportJSON(project: project, table: table, to: url)
                case "xlsx": try ImportExport.exportXLSX(project: project, table: table, to: url)
                default: try ImportExport.exportDelimited(project: project, table: table, to: url)
                }
            case .importData:
                guard let table = s.args["table"], let path = s.args["path"] else { throw DBError("ImportData needs table and path.") }
                let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
                if url.pathExtension.lowercased() == "json" { _ = try ImportExport.importJSON(project: project, url: url, table: table) }
                else { _ = try ImportExport.importDelimited(project: project, url: url, delimiter: url.pathExtension.lowercased() == "tsv" ? "\t" : ",", table: table, createTable: !((try? project.tableNames().contains(table)) ?? false)) }
            case .runScript: try host?.runScript(s.args["script"] ?? "")
            case .runMacro:
                depth += 1; defer { depth -= 1 }
                guard depth < 16 else { throw DBError("Macro nesting too deep.") }
                guard let o = try project.object(.macro, s.args["macro"] ?? "") else { throw DBError("Macro '\(s.args["macro"] ?? "")' not found.") }
                try exec(MacroDef.from(json: o.definition).steps)
            case .ifBlock:
                if try evalCondition(s.args["condition"] ?? "0") { try exec(s.children) } else { try exec(s.elseChildren) }
            case .forEachRecord:      // runs the nested steps once per matching record; each field is available as [Field]
                guard let t = s.args["table"], !t.isEmpty else { throw DBError("ForEachRecord needs a table.") }
                let w = AccessSQL.translate(expand(s.args["where"] ?? ""), bracketsAreColumns: true).sql
                let order = (s.args["order"] ?? "").isEmpty ? "" : " ORDER BY " + quoteIdent(s.args["order"]!)
                let r = try project.db.query("SELECT * FROM \(quoteIdent(expand(t)))" + (w.isEmpty ? "" : " WHERE \(w)") + order)
                if r.rows.count > 100_000 { throw DBError("ForEachRecord is limited to 100000 records.") }
                for row in r.rows { for (i, c) in r.columns.enumerated() { variables[c] = row[i].isNull ? "" : row[i].description }; try exec(s.children); if stopped { break } }
            case .loop:
                if let cond = s.args["while"], !cond.isEmpty {
                    var guardN = 0
                    while try evalCondition(cond), !stopped { try exec(s.children); guardN += 1; if guardN > 100_000 { throw DBError("Loop exceeded 100000 iterations.") } }
                } else {
                    let n = min(Int(expand(s.args["count"] ?? "1")) ?? 1, 100_000)
                    for k in 0..<max(n, 0) { variables[s.args["var"] ?? "i"] = String(k + 1); try exec(s.children); if stopped { break } }
                }
            case .onError:
                do { try exec(s.children) }
                catch { variables["ErrorDescription"] = (error as? DBError)?.message ?? "\(error)"; try exec(s.elseChildren) }
            }
        }
    }
}


public extension Project {
    static let dataMacroEvents = ["BeforeChange", "BeforeDelete", "AfterInsert", "AfterUpdate", "AfterDelete"]
    /// A table's data macro (Access "Create Data Macros"): runs inside the same transaction as the change; RaiseError rolls it back.
    func dataMacro(table: String, event: String) -> MacroDef? {
        guard let j = try? db.scalar("SELECT json FROM _mx_layout WHERE key=?", [.text("datamacro:\(table):\(event)")]), !j.isNull else { return nil }
        let m = MacroDef.from(json: j.description); return m.steps.isEmpty ? nil : m
    }
    func setDataMacro(table: String, event: String, _ m: MacroDef?) throws {
        let key = "datamacro:\(table):\(event)"
        if let m = m, !m.steps.isEmpty { try db.execute("INSERT OR REPLACE INTO _mx_layout(key, json) VALUES(?,?)", [.text(key), .text(m.json())]) }
        else { try db.execute("DELETE FROM _mx_layout WHERE key=?", [.text(key)]) }
    }
}

public extension Project {
    /// File ▸ Options ▸ Current Database ▸ Display Form: the form opened when the database opens.
    var startupForm: String? {
        get { (try? db.scalar("SELECT json FROM _mx_layout WHERE key='startup:form'"))?.description.nilIfEmpty }
        set { if let v = newValue, !v.isEmpty { try? db.execute("INSERT OR REPLACE INTO _mx_layout(key,json) VALUES('startup:form',?)", [.text(v)]) } else { try? db.execute("DELETE FROM _mx_layout WHERE key='startup:form'") } }
    }
}
extension String { var nilIfEmpty: String? { isEmpty ? nil : self } }

public extension Project {
    /// Copies an object (table with its data, query, form, report, macro or module) under a new name.
    func copyObject(_ k: ObjectKind, _ src: String, _ dst: String) throws {
        let name = dst.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { throw DBError("Enter a name for the new object.") }
        if k == .table {
            guard try !tableNames().contains(where: { $0.lowercased() == name.lowercased() }) else { throw DBError("A table named '\(name)' already exists.") }
            var def = try loadTable(src); def.name = name; try createTable(def)
            let cols = def.fields.filter { $0.type != .calculated }.map { quoteIdent($0.name) }.joined(separator: ",")
            try db.execute("INSERT INTO \(quoteIdent(name))(\(cols)) SELECT \(cols) FROM \(quoteIdent(src))"); return
        }
        guard let o = try object(k, src) else { throw DBError("\(k.singular) '\(src)' was not found.") }
        guard try object(k, name) == nil else { throw DBError("A \(k.singular.lowercased()) named '\(name)' already exists.") }
        try saveObject(k, name: name, definition: o.definition, folder: o.folder)
    }
}
