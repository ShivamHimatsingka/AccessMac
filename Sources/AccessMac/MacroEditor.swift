import SwiftUI
import AccessKit

struct MacroDocView: View {
    @EnvironmentObject var app: AppState
    let name: String; let controller: DocController
    @State private var def = MacroDef()
    @State private var sel: UUID?
    @State private var loaded = false
    @State private var output = ""

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    StepList(steps: $def.steps, sel: $sel, level: 0, app: app)
                    AccessMenuButton(entries: { MacroActionType.allCases.map { a in MenuEntry(title: a.rawValue, action: { def.steps.append(MacroStep(a)) }) } }) {
                        HStack(spacing: 6) { Text("Add New Action").font(.system(size: 12)).foregroundColor(Theme.groupLabel); Spacer(); AccessIcon(name: "chevron.down", size: 11, color: Theme.groupLabel) }
                            .padding(.horizontal, 6).frame(width: 260, height: 26).background(Color.white).overlay(Rectangle().stroke(Color(white: 0.72), lineWidth: 1))
                    }.padding(.top, 6)
                }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
            }.background(Color.white)
            if !output.isEmpty { Divider(); ScrollView { Text(output).font(.system(.caption, design: .monospaced)).frame(maxWidth: .infinity, alignment: .leading).padding(6) }.frame(height: 80).background(Theme.statusBg) }
        }.onAppear { load() }.undoTracking($def, controller)
    }

    func load() {
        guard !loaded, let p = app.project else { return }; loaded = true
        if let o = try? p.object(.macro, name) { def = MacroDef.from(json: o.definition) }
        controller.save = { try? p.saveObject(.macro, name: name, definition: def.json()); app.statusText = "Macro '\(name)' saved."; app.navVersion += 1 }
        controller.run = { run() }
        controller.perform = { cmd in DispatchQueue.main.async {
            if cmd.hasPrefix("macro.add:"), let a = MacroActionType(rawValue: String(cmd.dropFirst(10))) { insert(MacroStep(a)) }
            else if cmd == "macro.delete", let s = sel { remove(s, &def.steps) }
            else if cmd == "macro.up", let s = sel { move(s, -1, &def.steps) }
            else if cmd == "macro.down", let s = sel { move(s, 1, &def.steps) }
        } }
    }
    func insert(_ s: MacroStep) {
        if let id = sel, let i = def.steps.firstIndex(where: { $0.id == id }) { def.steps.insert(s, at: i + 1) } else { def.steps.append(s) }
        sel = s.id
    }
    func remove(_ id: UUID, _ steps: inout [MacroStep]) { steps.removeAll { $0.id == id }; for i in steps.indices { remove(id, &steps[i].children); remove(id, &steps[i].elseChildren) } }
    @discardableResult func move(_ id: UUID, _ d: Int, _ steps: inout [MacroStep]) -> Bool {
        if let i = steps.firstIndex(where: { $0.id == id }) { let j = i + d; if steps.indices.contains(j) { steps.swapAt(i, j) }; return true }
        for i in steps.indices { if move(id, d, &steps[i].children) || move(id, d, &steps[i].elseChildren) { return true } }
        return false
    }
    func run() {
        guard let p = app.project else { return }
        try? p.saveObject(.macro, name: name, definition: def.json())
        let eng = MacroEngine(project: p, host: app)
        do { try eng.run(def); output = "Macro completed: " + eng.log.joined(separator: " → "); app.navVersion += 1 } catch { output = "Error: \((error as? DBError)?.message ?? "\(error)")"; app.showError(error, title: "Macro '\(name)' failed") }
    }
}

struct StepList: View {
    @Binding var steps: [MacroStep]; @Binding var sel: UUID?; let level: Int; let app: AppState
    @State private var collapsed: Set<UUID> = []
    static let argKeys: [MacroActionType: [(String, String)]] = [
        .openForm: [("form", "Form Name"), ("filter", "Where Condition")], .closeForm: [("form", "Form Name")], .openReport: [("report", "Report Name"), ("filter", "Where Condition")],
        .runQuery: [("query", "Query Name")], .setValue: [("item", "Item"), ("expression", "Expression")], .messageBox: [("message", "Message"), ("title", "Title")],
        .applyFilter: [("filter", "Where Condition")], .goToRecord: [("record", "Record (First/Last/Next/Previous/New)")], .exportData: [("table", "Table"), ("format", "Format (csv/json/xlsx)"), ("path", "File Path")],
        .importData: [("table", "Table"), ("path", "File Path")], .runSQL: [("sql", "SQL Statement"), ("into", "Store first value in variable")], .runScript: [("script", "Script Name")],
        .ifBlock: [("condition", "Condition")], .loop: [("count", "Repeat Count"), ("var", "Counter variable"), ("while", "While condition (optional)")], .onError: [],
        .comment: [("text", "Comment")], .setVariable: [("name", "Name"), ("value", "Value")], .stop: [], .runMacro: [("macro", "Macro Name")],
        .setProperty: [("item", "Control Name"), ("property", "Property (Visible, Enabled, Caption, ForeColor, BackColor)"), ("value", "Value")], .goToControl: [("control", "Control Name")],
        .forEachRecord: [("table", "Table"), ("where", "Where condition"), ("order", "Order by field")],
        .createRecord: [("table", "Table"), ("values", "Values (Field=expr; Field2=expr)")], .editRecords: [("table", "Table"), ("where", "Where condition"), ("values", "Values (Field=expr; ...)")],
        .lookUpRecord: [("table", "Table"), ("where", "Where condition"), ("field", "Field to read"), ("into", "Store in variable")],
        .copyObject: [("type", "Object Type (Table, Query, Form, Report, Macro, Module)"), ("source", "Source Name"), ("destination", "New Name")], .deleteObject: [("type", "Object Type"), ("name", "Object Name")],
        .renameObject: [("type", "Object Type"), ("name", "Old Name"), ("newname", "New Name")], .delay: [("seconds", "Seconds (0-60)")], .setWarnings: [("on", "Warnings On (Yes/No)")], .hourglass: [("on", "Hourglass On (Yes/No)")], .echo: [("on", "Echo On (Yes/No)")],
        .openTable: [("table", "Table Name")], .setField: [("field", "Field Name"), ("value", "Value (expression)")], .raiseError: [("message", "Error Message")], .requery: [], .saveRecord: [], .deleteRecord: [], .cancelEvent: [], .beep: [], .quitAccess: [],
        .runMenuCommand: [("command", "Command (Save, Undo, Redo, Copy, Paste, Select All, Refresh, New Record, Delete Record)")], .closeWindow: [("type", "Object Type (optional)"), ("name", "Object Name (blank = this window)")]]

    func summary(_ s: MacroStep) -> String {
        let keys = (Self.argKeys[s.action] ?? []).map(\.0)
        return keys.compactMap { k in (s.args[k] ?? "").isEmpty ? nil : (s.action == .ifBlock ? s.args[k]! : "\(k): \(s.args[k]!)") }.joined(separator: ", ")
    }
    func title(_ s: MacroStep) -> String { s.action == .ifBlock ? "If" : (s.action == .onError ? "OnError" : (s.action == .comment ? "Comment" : s.action.rawValue)) }

    var body: some View {
        ForEach($steps) { $s in
            let id = s.id; let isOpen = !collapsed.contains(id)
            VStack(alignment: .leading, spacing: 0) {
                // block header
                HStack(spacing: 6) {
                    Image(systemName: isOpen ? "chevron.down" : "chevron.right").font(.system(size: 9, weight: .semibold)).frame(width: 12).onTapGesture { if isOpen { collapsed.insert(id) } else { collapsed.remove(id) } }
                    Text(title(s)).font(.system(size: 12.5, weight: .semibold)).foregroundColor(Theme.text)
                    if s.action == .ifBlock && !(s.args["condition"] ?? "").isEmpty { Text(s.args["condition"] ?? "").font(.system(size: 12)).foregroundColor(Theme.text); Text("Then").font(.system(size: 12.5, weight: .semibold)) }
                    else if !isOpen { Text(summary(s)).font(.system(size: 12)).foregroundColor(Theme.groupLabel).lineLimit(1) }
                    Spacer()
                    Group {
                        Image(systemName: "arrow.up").onTapGesture { if let i = steps.firstIndex(where: { $0.id == id }), i > 0 { steps.swapAt(i, i - 1) } }
                        Image(systemName: "arrow.down").onTapGesture { if let i = steps.firstIndex(where: { $0.id == id }), i < steps.count - 1 { steps.swapAt(i, i + 1) } }
                        Image(systemName: "xmark").foregroundColor(Color(hex: 0xC0392B)).onTapGesture { steps.removeAll { $0.id == id } }
                    }.font(.system(size: 11)).foregroundColor(Theme.groupLabel)
                }
                .padding(.horizontal, 8).frame(height: 28).background(sel == id ? Color(hex: 0xDCE6F4) : Color(hex: 0xEEEEEE)).contentShape(Rectangle()).onTapGesture { sel = id }
                if isOpen {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(StepList.argKeys[s.action] ?? [], id: \.0) { k, label in
                            if !(s.action == .ifBlock && k == "condition") || true {
                                HStack(spacing: 8) { Text(label).font(.system(size: 11)).foregroundColor(Theme.groupLabel).frame(width: 190, alignment: .trailing)
                                    TextField("", text: Binding(get: { s.args[k] ?? "" }, set: { s.args[k] = $0 })).textFieldStyle(.plain).font(.system(size: 12)).padding(.horizontal, 5).frame(height: 24).background(Color.white).overlay(Rectangle().stroke(Color(white: 0.72), lineWidth: 1)).frame(maxWidth: 460) }
                            }
                        }
                        if s.action.hasChildren {
                            Text(s.action == .ifBlock ? "Then" : (s.action == .loop ? "Repeat" : "Try")).font(.system(size: 11, weight: .semibold)).foregroundColor(Theme.groupLabel).padding(.top, 4)
                            StepList(steps: $s.children, sel: $sel, level: level + 1, app: app).padding(.leading, 14).overlay(alignment: .leading) { Rectangle().fill(Color(white: 0.8)).frame(width: 2) }
                            addMenu { s.children.append(MacroStep($0)) }.padding(.leading, 14)
                            if s.action != .loop {
                                Text(s.action == .ifBlock ? "Else" : "If an error occurs").font(.system(size: 11, weight: .semibold)).foregroundColor(Theme.groupLabel).padding(.top, 4)
                                StepList(steps: $s.elseChildren, sel: $sel, level: level + 1, app: app).padding(.leading, 14).overlay(alignment: .leading) { Rectangle().fill(Color(white: 0.8)).frame(width: 2) }
                                addMenu { s.elseChildren.append(MacroStep($0)) }.padding(.leading, 14)
                            }
                        }
                    }.padding(10).frame(maxWidth: .infinity, alignment: .leading).background(Color.white)
                }
            }.overlay(Rectangle().stroke(Color(white: 0.78), lineWidth: 1)).padding(.bottom, 6)
        }
    }

    func addMenu(_ add: @escaping (MacroActionType) -> Void) -> some View {
        AccessMenuButton(entries: { MacroActionType.allCases.map { a in MenuEntry(title: a.rawValue, action: { add(a) }) } }) {
            HStack(spacing: 6) { Text("Add New Action").font(.system(size: 12)).foregroundColor(Theme.groupLabel); Spacer(); AccessIcon(name: "chevron.down", size: 11, color: Theme.groupLabel) }
                .padding(.horizontal, 6).frame(width: 230, height: 24).background(Color.white).overlay(Rectangle().stroke(Color(white: 0.72), lineWidth: 1))
        }
    }
}

struct ModuleDocView: View {
    @EnvironmentObject var app: AppState
    let name: String; let controller: DocController
    @State private var src = ""
    @State private var output = ""
    @State private var loaded = false
    var body: some View {
        VStack(spacing: 0) {
            HStack { Image(systemName: "lock.shield").foregroundColor(.green)
                Text(VBA.looksLikeVBA(src) ? "Visual Basic (subset), sandboxed. Declare capabilities in the header, e.g.  ' @permissions read, write, ui  — you will be asked to approve each run." : "Sandboxed JavaScript. Declare capabilities in the header, e.g.  // @permissions read, write, ui  — you will be asked to approve each run.").font(.system(size: 11)).foregroundColor(.secondary); Spacer()
                Button { run() } label: { Label("Run…", systemImage: "play.fill") } }.padding(6).background(Theme.ribbonBody)
            CodeEditor(text: $src, language: .javascript, completions: SQLToolsHelper.completions(project: app.project!))
            Divider()
            ScrollView { Text(output.isEmpty ? "Output" : output).font(.system(.caption, design: .monospaced)).foregroundColor(output.isEmpty ? .secondary : .primary).frame(maxWidth: .infinity, alignment: .leading).padding(6) }.frame(height: 110).background(Theme.statusBg)
        }.onAppear {
            guard !loaded, let p = app.project else { return }; loaded = true
            src = (try? p.object(.module, name))?.definition ?? ""
            controller.save = { try? p.saveObject(.module, name: name, definition: src); app.statusText = "Script saved."; app.navVersion += 1 }
            controller.run = { run() }
        }
    }
    func run() {
        controller.save?()
        do { output = try app.runScriptWithConsent(name: name, source: src); if output.isEmpty { output = "(finished, no output)" }; app.navVersion += 1 } catch { output = "Error: \((error as? DBError)?.message ?? "\(error)")" }
    }
}


/// Table Design ▸ Create Data Macros: edits one table-event macro (BeforeChange, BeforeDelete, AfterInsert, AfterUpdate, AfterDelete).
struct DataMacroSheet: View {
    @EnvironmentObject var app: AppState
    let table: String; let event: String; @Binding var isPresented: Bool
    @State private var def = MacroDef()
    @State private var sel: UUID?
    var hint: String {
        switch event {
        case "BeforeChange": return "Runs before a record is added or changed. Use SetField to change values; [Field] is the new value, [Old.Field] the previous one. RaiseError cancels the change."
        case "BeforeDelete": return "Runs before a record is deleted. RaiseError cancels the delete; [Field] holds the record being deleted."
        default: return "Runs after the change in the same transaction. RaiseError undoes the whole change. Use RunSQL to update other tables."
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(table): \(event)").font(.headline)
            Text(hint).font(.caption).foregroundColor(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    StepList(steps: $def.steps, sel: $sel, level: 0, app: app)
                    AccessMenuButton(entries: { [MacroActionType.setField, .raiseError, .runSQL, .ifBlock, .onError, .setVariable, .loop, .comment, .stop].map { a in MenuEntry(title: a.rawValue, action: { def.steps.append(MacroStep(a)) }) } }) {
                        HStack(spacing: 6) { Text("Add New Action").font(.system(size: 12)).foregroundColor(Theme.groupLabel); Spacer(); AccessIcon(name: "chevron.down", size: 11, color: Theme.groupLabel) }
                            .padding(.horizontal, 6).frame(width: 260, height: 26).background(Color.white).overlay(Rectangle().stroke(Color(white: 0.72), lineWidth: 1))
                    }.padding(.top, 6)
                }.padding(8).frame(maxWidth: .infinity, alignment: .leading)
            }.background(Color.white).frame(width: 620, height: 320).overlay(Rectangle().stroke(Color(white: 0.8)))
            HStack {
                Button("Delete Macro") { try? app.project?.setDataMacro(table: table, event: event, nil); app.statusText = "Data macro deleted."; isPresented = false }
                Spacer(); Button("Cancel") { isPresented = false }
                Button("Save") { do { try app.project?.setDataMacro(table: table, event: event, def); app.statusText = "Data macro saved."; isPresented = false } catch { app.showError(error) } }.keyboardShortcut(.defaultAction)
            }
        }.padding(14).onAppear { def = app.project?.dataMacro(table: table, event: event) ?? MacroDef() }
    }
}
