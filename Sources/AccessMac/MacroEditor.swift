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
                    AccessMenuButton(entries: { MacroActionType.allCases.map { a in MenuEntry(title: a.rawValue, action: { def.steps.append(MacroStep(a)) }) } }) { Label("Add New Action", systemImage: "plus").font(.system(size: 12)).foregroundColor(Theme.text) }.padding(.top, 6)
                }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
            }.background(Color.white)
            if !output.isEmpty { Divider(); ScrollView { Text(output).font(.system(.caption, design: .monospaced)).frame(maxWidth: .infinity, alignment: .leading).padding(6) }.frame(height: 80).background(Theme.statusBg) }
        }.onAppear { load() }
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
    static let argKeys: [MacroActionType: [(String, String)]] = [
        .openForm: [("form", "Form Name"), ("filter", "Where Condition")], .closeForm: [("form", "Form Name")], .openReport: [("report", "Report Name"), ("filter", "Where Condition")],
        .runQuery: [("query", "Query Name")], .setValue: [("item", "Item"), ("expression", "Expression")], .messageBox: [("message", "Message"), ("title", "Title")],
        .applyFilter: [("filter", "Where Condition")], .goToRecord: [("record", "Record (First/Last/Next/Previous/New)")], .exportData: [("table", "Table"), ("format", "Format (csv/json/xlsx)"), ("path", "File Path")],
        .importData: [("table", "Table"), ("path", "File Path")], .runSQL: [("sql", "SQL Statement"), ("into", "Store first value in variable")], .runScript: [("script", "Script Name")],
        .ifBlock: [("condition", "Condition")], .loop: [("count", "Repeat Count"), ("var", "Counter variable"), ("while", "While condition (optional)")], .onError: [],
        .comment: [("text", "Comment")], .setVariable: [("name", "Name"), ("value", "Value")], .stop: [], .runMacro: [("macro", "Macro Name")]]
    var body: some View {
        ForEach($steps) { $s in
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .top, spacing: 8) {
                    Text(s.action == .onError ? "On Error" : s.action.rawValue).font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.hex(0x1F4E79)).frame(width: 130, alignment: .leading)
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(StepList.argKeys[s.action] ?? [], id: \.0) { k, label in
                            HStack(spacing: 6) { Text(label).font(.system(size: 10)).foregroundColor(.secondary).frame(width: 150, alignment: .trailing)
                                TextField("", text: Binding(get: { s.args[k] ?? "" }, set: { s.args[k] = $0 })).textFieldStyle(.roundedBorder).font(.system(size: 11)).frame(maxWidth: 420) }
                        }
                    }
                    Spacer()
                }.padding(6).background(sel == s.id ? Theme.selectionBlue : Theme.ribbonBody).overlay(Rectangle().stroke(Theme.ribbonBorder)).contentShape(Rectangle()).onTapGesture { sel = s.id }
                if s.action.hasChildren {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(s.action == .ifBlock ? "Then" : (s.action == .loop ? "Repeat" : "Try")).font(.system(size: 10)).foregroundColor(.secondary)
                        StepList(steps: $s.children, sel: $sel, level: level + 1, app: app)
                        addMenu { s.children.append(MacroStep($0)) }
                        if s.action != .loop {
                            Text(s.action == .ifBlock ? "Else" : "If an error occurs").font(.system(size: 10)).foregroundColor(.secondary).padding(.top, 4)
                            StepList(steps: $s.elseChildren, sel: $sel, level: level + 1, app: app)
                            addMenu { s.elseChildren.append(MacroStep($0)) }
                        }
                    }.padding(.leading, 24)
                }
            }
        }
    }
    func addMenu(_ add: @escaping (MacroActionType) -> Void) -> some View {
        AccessMenuButton(entries: { MacroActionType.allCases.map { a in MenuEntry(title: a.rawValue, action: { add(a) }) } }) { Label("Add action", systemImage: "plus.circle").font(.system(size: 11)).foregroundColor(Theme.text) }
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
                Text("Sandboxed JavaScript. Declare capabilities in the header, e.g.  // @permissions read, write, ui  — you will be asked to approve each run.").font(.system(size: 11)).foregroundColor(.secondary); Spacer()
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
