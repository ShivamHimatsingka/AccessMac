import SwiftUI
import AccessKit

struct TableDesignView: View {
    @EnvironmentObject var app: AppState
    let table: String; let controller: DocController
    struct Row: Identifiable { var id = UUID(); var f: FieldDef; var orig: String? }
    @State private var rows: [Row] = []
    @State private var sel: UUID?
    @State private var tableDesc = ""
    @State private var loaded = false
    @State private var dirty = false

    var selIndex: Int? { rows.firstIndex { $0.id == sel } }

    var body: some View {
        VStack(spacing: 0) {
            // field grid
            HStack(spacing: 0) {
                hdr("", 26); hdr("Field Name", 220); hdr("Data Type", 150); hdr("Description (Optional)", nil)
            }.frame(height: 22).background(Theme.headerBg).overlay(alignment: .bottom) { Rectangle().fill(Theme.gridLine).frame(height: 1) }
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach($rows) { $r in
                        HStack(spacing: 0) {
                            ZStack { Rectangle().fill(sel == r.id ? Theme.selectionBlue : Theme.headerBg); if r.f.isPrimaryKey { Image(systemName: "key.fill").font(.system(size: 9)).foregroundColor(.orange) } else if sel == r.id { Text("▶").font(.system(size: 8)) } }.frame(width: 26)
                            TextField("", text: $r.f.name, onEditingChanged: { if $0 { sel = r.id } }).textFieldStyle(.plain).padding(.horizontal, 4).frame(width: 220).onChange(of: r.f.name) { _ in dirty = true }
                            Divider()
                            Picker("", selection: $r.f.type) { ForEach(FieldType.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.labelsHidden().frame(width: 150).onChange(of: r.f.type) { _ in dirty = true; sel = r.id }
                            Divider()
                            TextField("", text: $r.f.description, onEditingChanged: { if $0 { sel = r.id } }).textFieldStyle(.plain).padding(.horizontal, 4).onChange(of: r.f.description) { _ in dirty = true }
                        }.frame(height: 22).background(sel == r.id ? Theme.selectionBlue.opacity(0.35) : Color.white).overlay(alignment: .bottom) { Rectangle().fill(Theme.gridLine).frame(height: 1) }
                        .contentShape(Rectangle()).onTapGesture { sel = r.id }
                    }
                    Color.white.frame(height: 200).contentShape(Rectangle()).onTapGesture(count: 2) { insertRow(at: rows.count) }
                }
            }.background(Color.white).frame(minHeight: 150)
            Divider()
            // property sheet
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Field Properties").font(.system(size: 11, weight: .semibold)).padding(4)
                    if let i = selIndex { propertySheet(i) } else { Text("Select a field to edit its properties.").font(.caption).foregroundColor(.secondary).padding() }
                    Spacer()
                }.frame(maxWidth: .infinity, alignment: .topLeading)
                Divider()
                VStack(alignment: .leading) {
                    Text("Table description").font(.system(size: 11, weight: .semibold))
                    TextField("", text: $tableDesc).textFieldStyle(.roundedBorder).onChange(of: tableDesc) { _ in dirty = true }
                    Text("Field names can be up to 64 characters. Primary key fields are required and unique. Validation rules are SQL expressions that reference the field, e.g.  Total >= 0 . Changes are applied when you press Save.").font(.system(size: 11)).foregroundColor(.secondary).padding(.top, 6)
                }.frame(width: 300).padding(8)
            }.frame(height: 270).background(Theme.ribbonBody)
        }
        .onAppear { load(); wire() }
    }

    func hdr(_ t: String, _ w: CGFloat?) -> some View {
        Text(t).font(.system(size: 12)).padding(.horizontal, 6).frame(width: w, alignment: .leading).frame(maxWidth: w == nil ? .infinity : nil, alignment: .leading)
            .overlay(alignment: .trailing) { Rectangle().fill(Theme.gridLine).frame(width: 1) }
    }

    @ViewBuilder func propertySheet(_ i: Int) -> some View {
        let f = Binding(get: { rows[i].f }, set: { rows[i].f = $0; dirty = true })
        let t = f.wrappedValue.type
        VStack(spacing: 0) {
            if t == .shortText { prop("Field Size") { TextField("255", value: f.maxLength, formatter: NumberFormatter()).textFieldStyle(.plain) } }
            if [.decimal, .single, .double].contains(t) { prop("Format") { Picker("", selection: f.format) { ForEach(["", "Fixed", "Standard", "Percent", "Scientific"], id: \.self) { Text($0.isEmpty ? "General Number" : $0).tag($0) } }.labelsHidden() } }
            if t == .dateTime { prop("Format") { Picker("", selection: f.format) { ForEach(["", "Short Date", "Medium Date", "Long Date"], id: \.self) { Text($0.isEmpty ? "General Date" : $0).tag($0) } }.labelsHidden() } }
            if t == .shortText || t == .longText { prop("Format") { Picker("", selection: f.format) { Text("(none)").tag(""); Text("> (UPPERCASE)").tag(">"); Text("< (lowercase)").tag("<") }.labelsHidden() } }
            if t == .calculated { prop("Expression") { TextField("e.g. Price * Qty", text: f.calculation).textFieldStyle(.plain) } }
            else {
                prop("Default Value") { TextField("SQL expr, e.g. 'US' or 0", text: f.defaultValue).textFieldStyle(.plain) }
                prop("Validation Rule") { TextField("e.g. \(f.wrappedValue.name) > 0", text: f.validationRule).textFieldStyle(.plain) }
                prop("Validation Text") { TextField("Message shown on violation", text: f.validationText).textFieldStyle(.plain) }
                prop("Required") { Picker("", selection: f.required) { Text("No").tag(false); Text("Yes").tag(true) }.labelsHidden().pickerStyle(.segmented).frame(width: 110) }
                prop("Indexed") { Picker("", selection: Binding(get: { f.wrappedValue.unique ? 2 : (f.wrappedValue.indexed ? 1 : 0) }, set: { v in var x = f.wrappedValue; x.unique = v == 2; x.indexed = v == 1; f.wrappedValue = x })) {
                    Text("No").tag(0); Text("Yes (Duplicates OK)").tag(1); Text("Yes (No Duplicates)").tag(2) }.labelsHidden() }
            }
        }.padding(.horizontal, 4)
    }
    func prop<C: View>(_ label: String, @ViewBuilder _ c: () -> C) -> some View {
        HStack { Text(label).font(.system(size: 11)).frame(width: 110, alignment: .leading); c().font(.system(size: 11)).frame(maxWidth: 280, alignment: .leading); Spacer() }.padding(.vertical, 1.5)
    }

    func load() {
        guard !loaded, let p = app.project else { return }
        do { let d = try p.loadTable(table); rows = d.fields.map { Row(f: $0, orig: $0.name) }; tableDesc = d.description; sel = rows.first?.id; loaded = true; dirty = false } catch { app.showError(error) }
    }

    func insertRow(at i: Int) {
        var n = 1; while rows.contains(where: { $0.f.name == "Field\(n)" }) { n += 1 }
        let r = Row(f: FieldDef(name: "Field\(n)", type: .shortText), orig: nil); rows.insert(r, at: min(i, rows.count)); sel = r.id; dirty = true
    }

    func save() {
        guard let p = app.project else { return }
        guard !rows.isEmpty else { app.info("A table must have at least one field."); return }
        let pks = rows.filter { $0.f.isPrimaryKey }
        if pks.isEmpty { app.confirm("Microsoft Access Alternative", "There is no primary key defined.\n\nAlthough a primary key isn't required, it's highly recommended. Save without a primary key?", ok: "Save") { doSave(p) } }
        else { doSave(p) }
    }
    func doSave(_ p: Project) {
        var def = TableDef(name: table, fields: rows.map(\.f), description: tableDesc)
        for i in def.fields.indices { if def.fields[i].type == .autoNumber && !def.fields[i].isPrimaryKey { def.fields[i].type = .bigInteger } }
        var renames: [String: String] = [:]
        for r in rows { if let o = r.orig, o != r.f.name { renames[o] = r.f.name } }
        do {
            try p.alterTable(table, to: def, renames: renames)
            rows = rows.map { Row(id: $0.id, f: $0.f, orig: $0.f.name) }; dirty = false; app.navVersion += 1
            app.openDocRefresh(table); app.statusText = "Table '\(table)' saved."
        } catch { app.showError(error, title: "Cannot save table") }
    }

    func wire() {
        controller.save = { save() }
        controller.perform = { cmd in
            DispatchQueue.main.async {
                switch cmd {
                case "design.pk":
                    guard let i = selIndex else { return }
                    let was = rows[i].f.isPrimaryKey; rows[i].f.isPrimaryKey = !was; if !was { rows[i].f.required = true }; dirty = true
                case "design.insert": insertRow(at: selIndex ?? rows.count)
                case "design.delete":
                    guard let i = selIndex else { return }
                    let removed = rows[i]
                    func doIt() { rows.remove(at: i); sel = rows.indices.contains(i) ? rows[i].id : rows.last?.id; dirty = true }
                    if removed.orig != nil { app.confirm("Microsoft Access Alternative", "Deleting the field '\(removed.f.name)' will permanently delete its data when the table is saved. Continue?", ok: "Delete") { doIt() } } else { doIt() }
                case "design.up": if let i = selIndex, i > 0 { rows.swapAt(i, i - 1); dirty = true }
                case "design.down": if let i = selIndex, i < rows.count - 1 { rows.swapAt(i, i + 1); dirty = true }
                case "design.indexes": app.sheet = .indexes(table)
                default: break
                }
            }
        }
    }
}

extension AppState {
    /// After a design change, reload any open datasheet for the table.
    func openDocRefresh(_ table: String) {
        for t in tabs where t.kind == .datasheet(table) { controllers[t.id]?.refresh?() }
    }
}
