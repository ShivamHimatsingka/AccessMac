import SwiftUI
import AccessKit

struct TableDesignView: View {
    @EnvironmentObject var app: AppState
    let table: String; let controller: DocController
    struct Row: Identifiable { var id = UUID(); var f: FieldDef; var orig: String? }
    @State private var rows: [Row] = []
    @State private var sel: UUID?
    @State private var tableDesc = ""
    @State private var tprops = TableProperties()
    @State private var indexText = ""
    @State private var loaded = false
    @State private var dirty = false
    @State private var showProps = false
    @State private var dmEvent: String?
    @State private var showBuilder = false
    @State private var builderText = ""

    var selIndex: Int? { rows.firstIndex { $0.id == sel } }

    var body: some View {
        HStack(spacing: 0) {
        VStack(spacing: 0) {
            // field grid
            HStack(spacing: 0) {
                hdr("", 26, bg: Theme.rowSelector); hdr("Field Name", 220, bg: Theme.colHeaderSelected); hdr("Data Type", 150); hdr("Description (Optional)", nil)
            }.frame(height: 22).overlay(alignment: .bottom) { Rectangle().fill(Theme.gridLine).frame(height: 1) }
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach($rows) { $r in
                        HStack(spacing: 0) {
                            ZStack { Rectangle().fill(sel == r.id ? Theme.rowSelectorCurrent : Theme.rowSelector); if r.f.isPrimaryKey { AccessIcon(name: "key.fill", size: 12, color: .orange) } else if sel == r.id { Text("▶").font(.system(size: 8)) } }.frame(width: 26)
                            TextField("", text: $r.f.name, onEditingChanged: { if $0 { sel = r.id } }).textFieldStyle(.plain).padding(.horizontal, 4).frame(width: 220).onChange(of: r.f.name) { _ in dirty = true }
                            Divider()
                            AccessMenuButton(entries: { FieldType.allCases.map { t in MenuEntry(title: t.rawValue, checked: r.f.type == t, action: { r.f.type = t; dirty = true; sel = r.id }) } }, minWidth: 150) {
                                HStack(spacing: 0) { Text(r.f.type.rawValue).font(.system(size: 12)).foregroundColor(Theme.text); Spacer(minLength: 0); if sel == r.id { AccessIcon(name: "chevron.down", size: 11, color: Theme.groupLabel) } }.padding(.horizontal, 4).frame(maxHeight: .infinity).contentShape(Rectangle())
                            }.frame(width: 150)
                            Divider()
                            TextField("", text: $r.f.description, onEditingChanged: { if $0 { sel = r.id } }).textFieldStyle(.plain).padding(.horizontal, 4).onChange(of: r.f.description) { _ in dirty = true }
                        }.frame(height: 20).background(sel == r.id ? Color(hex: 0xF3F8FD) : Color.white).overlay(alignment: .bottom) { Rectangle().fill(Theme.gridLine).frame(height: 1) }
                        .contentShape(Rectangle()).onTapGesture { sel = r.id }
                    }
                    Color.white.frame(height: 200).contentShape(Rectangle()).onTapGesture(count: 2) { insertRow(at: rows.count) }
                }
            }.background(Color.white).frame(minHeight: 150)
            Divider()
            // property sheet
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Field Properties").font(.system(size: 11)).foregroundColor(Theme.groupLabel).frame(maxWidth: .infinity).padding(.vertical, 5)
                    HStack(spacing: 0) { Text("General").font(.system(size: 11)).padding(.horizontal, 9).padding(.vertical, 3).background(Color.white).overlay(Rectangle().stroke(Color(white: 0.75), lineWidth: 0.5)); Spacer() }.padding(.leading, 6)
                    if let i = selIndex { propertySheet(i) } else { Text("Select a field to edit its properties.").font(.caption).foregroundColor(.secondary).padding() }
                    Spacer()
                }.frame(maxWidth: .infinity, alignment: .topLeading)
                Divider()
                VStack(alignment: .leading) {
                    Text("A field name can be up to 64 characters long, including spaces. Primary key fields are required and unique. Validation rules are SQL expressions that reference the field, e.g.  Total >= 0 . Changes are applied when you press Save.").font(.system(size: 11)).foregroundColor(Theme.groupLabel)
                    Text("Table description").font(.system(size: 11)).foregroundColor(Theme.groupLabel).padding(.top, 8)
                    TextField("", text: $tableDesc).textFieldStyle(.roundedBorder).onChange(of: tableDesc) { _ in dirty = true }
                }.frame(width: 300).padding(8)
            }.frame(height: 270).background(Theme.navBg)
        }
            if showProps { Divider(); propertySheetPane }
        }
        .onAppear { load(); wire() }.onChange(of: dirty) { controller.dirty = $0 }
        .sheet(isPresented: $showBuilder) { builderSheet }
        .sheet(isPresented: Binding(get: { dmEvent != nil }, set: { if !$0 { dmEvent = nil } })) { DataMacroSheet(table: table, event: dmEvent ?? "AfterInsert", isPresented: Binding(get: { dmEvent != nil }, set: { if !$0 { dmEvent = nil } })).environmentObject(app) }
    }

    /// Table-level Property Sheet (Table Design ▸ Show/Hide ▸ Property Sheet).
    var propertySheetPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack { Text("Property Sheet").font(.system(size: 13, weight: .semibold)); Spacer()
                Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)).onTapGesture { showProps = false } }.padding(8).background(Theme.navHeader)
            Text("Selection type: Table Properties").font(.system(size: 11)).foregroundColor(Theme.groupLabel).padding(.horizontal, 8).padding(.vertical, 5)
            Divider()
            VStack(alignment: .leading, spacing: 4) {
                Text("Description").font(.system(size: 12)).foregroundColor(Theme.text)
                TextField("", text: $tableDesc).textFieldStyle(.roundedBorder).onChange(of: tableDesc) { _ in dirty = true }
                Text("Stored in the table's description in the database file.").font(.system(size: 11)).foregroundColor(Theme.groupLabel).padding(.top, 4)
                Text("Validation Rule").font(.system(size: 12)).foregroundColor(Theme.text).padding(.top, 6)
                TextField("e.g. [EndDate] >= [StartDate]", text: $tprops.validationRule).textFieldStyle(.roundedBorder).onChange(of: tprops.validationRule) { _ in dirty = true }
                Text("Validation Text").font(.system(size: 12)).foregroundColor(Theme.text)
                TextField("", text: $tprops.validationText).textFieldStyle(.roundedBorder).onChange(of: tprops.validationText) { _ in dirty = true }
                Text("Multi-field Indexes").font(.system(size: 12)).foregroundColor(Theme.text).padding(.top, 6)
                TextEditor(text: $indexText).font(.system(size: 12, design: .monospaced)).frame(height: 70).overlay(Rectangle().stroke(Color(white: 0.7))).onChange(of: indexText) { _ in dirty = true }
                Text("One per line: Name: Field1, Field2 (unique)").font(.system(size: 11)).foregroundColor(Theme.groupLabel)
            }.padding(8)
            Spacer()
        }.frame(width: 280).background(Color.white)
    }

    /// Expression Builder for the selected field's validation rule.
    var builderSheet: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Expression Builder").font(.system(size: 14, weight: .semibold))
            Text("Enter an expression to validate this field (SQL expression; use the field name).").font(.system(size: 12)).foregroundColor(Theme.groupLabel)
            TextEditor(text: $builderText).font(.system(size: 13, design: .monospaced)).frame(height: 90).overlay(Rectangle().stroke(Color(white: 0.7)))
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading) { Text("Fields").font(.system(size: 11, weight: .semibold))
                    ScrollView { VStack(alignment: .leading, spacing: 2) { ForEach(rows) { r in Text(r.f.name).font(.system(size: 12)).onTapGesture { builderText += quoteIdent(r.f.name) } } }.frame(maxWidth: .infinity, alignment: .leading) }.frame(height: 120).overlay(Rectangle().stroke(Color(white: 0.8))) }
                VStack(alignment: .leading) { Text("Operators").font(.system(size: 11, weight: .semibold))
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(52)), count: 3)) { ForEach(["=", "<>", "<", ">", "<=", ">=", "AND", "OR", "NOT", "IN ()", "LIKE", "IS NULL", "BETWEEN", "+", "-"], id: \.self) { o in Button(o) { builderText += " \(o) " }.buttonStyle(.bordered).font(.system(size: 11)) } } }
                VStack(alignment: .leading) { Text("Functions").font(.system(size: 11, weight: .semibold))
                    ScrollView { VStack(alignment: .leading, spacing: 2) { ForEach(["abs(x)", "length(x)", "upper(x)", "lower(x)", "round(x, 2)", "trim(x)", "substr(x, 1, 3)", "date('now')", "coalesce(x, 0)"], id: \.self) { fn in Text(fn).font(.system(size: 12, design: .monospaced)).onTapGesture { builderText += fn } } }.frame(maxWidth: .infinity, alignment: .leading) }.frame(height: 120).overlay(Rectangle().stroke(Color(white: 0.8))) }
            }
            HStack { Spacer(); Button("Cancel") { showBuilder = false }; Button("OK") { if let i = selIndex { rows[i].f.validationRule = builderText.trimmingCharacters(in: .whitespacesAndNewlines); dirty = true }; showBuilder = false }.keyboardShortcut(.defaultAction) }
        }.padding(16).frame(width: 560)
    }

    func hdr(_ t: String, _ w: CGFloat?, bg: Color = .white) -> some View {
        Text(t).font(.system(size: 12)).foregroundColor(Theme.text).padding(.horizontal, 6).frame(width: w, alignment: .center).frame(maxWidth: w == nil ? .infinity : nil, maxHeight: .infinity, alignment: .center)
            .background(bg).overlay(alignment: .trailing) { Rectangle().fill(Theme.gridLine).frame(width: 1) }
    }

    @ViewBuilder func propertySheet(_ i: Int) -> some View {
        let f = Binding(get: { rows[i].f }, set: { rows[i].f = $0; dirty = true })
        let t = f.wrappedValue.type
        VStack(spacing: 0) {
            if t == .integer { prop("Field Size") { AccessPicker(selection: f.numberSize, options: [("Byte", "Byte"), ("Integer", "Integer"), ("Long Integer", "Long Integer")]) } }
            if t == .shortText { prop("Field Size") { TextField("255", value: f.maxLength, formatter: NumberFormatter()).textFieldStyle(.plain) } }
            if [.decimal, .single, .double].contains(t) { prop("Format") { AccessPicker(selection: f.format, options: [("General Number", ""), ("Fixed", "Fixed"), ("Standard", "Standard"), ("Percent", "Percent"), ("Scientific", "Scientific")]) } }
            if [.decimal, .single, .double, .currency].contains(t) { prop("Custom Format") { TextField("e.g. #,##0.00;(#,##0.00)", text: f.format).textFieldStyle(.plain) } }
            if [.decimal, .single, .double, .currency].contains(t) { prop("Decimal Places") { AccessPicker(selection: Binding(get: { f.wrappedValue.decimalPlaces ?? -1 }, set: { f.wrappedValue.decimalPlaces = $0 < 0 ? nil : $0 }), options: [("Auto", -1)] + (0...6).map { (String($0), $0) }) } }
            if t == .dateTime { prop("Format") { AccessPicker(selection: f.format, options: [("General Date", ""), ("Short Date", "Short Date"), ("Medium Date", "Medium Date"), ("Long Date", "Long Date")]) } }
            if t == .shortText || t == .longText { prop("Format") { AccessPicker(selection: f.format, options: [("(none)", ""), ("> (UPPERCASE)", ">"), ("< (lowercase)", "<")]) } }
            if t == .calculated { prop("Expression") { TextField("e.g. Price * Qty", text: f.calculation).textFieldStyle(.plain) } }
            else {
                prop("Default Value") { TextField("SQL expr, e.g. 'US' or 0", text: f.defaultValue).textFieldStyle(.plain) }
                prop("Validation Rule") { TextField("e.g. \(f.wrappedValue.name) > 0", text: f.validationRule).textFieldStyle(.plain) }
                prop("Validation Text") { TextField("Message shown on violation", text: f.validationText).textFieldStyle(.plain) }
                prop("Required") { AccessPicker(selection: f.required, options: [("No", false), ("Yes", true)]) }
                prop("Indexed") { AccessPicker(selection: Binding(get: { f.wrappedValue.unique ? 2 : (f.wrappedValue.indexed ? 1 : 0) }, set: { v in var x = f.wrappedValue; x.unique = v == 2; x.indexed = v == 1; f.wrappedValue = x }), options: [("No", 0), ("Yes (Duplicates OK)", 1), ("Yes (No Duplicates)", 2)]) }
                prop("Caption") { TextField("Column heading (optional)", text: f.caption).textFieldStyle(.plain) }
                if t == .shortText || t == .longText || t == .hyperlink { prop("Allow Zero Length") { AccessPicker(selection: f.allowZeroLength, options: [("No", false), ("Yes", true)]) } }
                if t == .shortText || t == .hyperlink { prop("Input Mask") { TextField("e.g. (000) 000-0000  or  >LL00", text: f.inputMask).textFieldStyle(.plain) } }
                if [.shortText, .integer, .bigInteger, .decimal, .double, .single, .currency, .hyperlink].contains(t) {
                    prop("Row Source") { TextField("a;b;c  |  Table.Field  |  Table  |  SELECT …", text: f.lookupSource).textFieldStyle(.plain) }
                    if !f.wrappedValue.lookupSource.isEmpty { prop("Limit To List") { AccessPicker(selection: f.limitToList, options: [("Yes", true), ("No", false)]) } }
                }
            }
        }.padding(.horizontal, 4)
    }
    func prop<C: View>(_ label: String, @ViewBuilder _ c: () -> C) -> some View {
        HStack(spacing: 0) {
            Text(label).font(.system(size: 11)).foregroundColor(Theme.text).padding(.horizontal, 4).frame(width: 130, height: 19, alignment: .leading).background(Theme.navBg).overlay(Rectangle().stroke(Color(white: 0.68), lineWidth: 0.5))
            c().font(.system(size: 11)).padding(.horizontal, 3).frame(maxWidth: 420, minHeight: 19, alignment: .leading).background(Color.white).overlay(Rectangle().stroke(Color(white: 0.68), lineWidth: 0.5))
        }
    }

    func load() {
        guard !loaded, let p = app.project else { return }
        do { let d = try p.loadTable(table); rows = d.fields.map { Row(f: $0, orig: $0.name) }; tableDesc = d.description; tprops = p.tableProperties(table); indexText = tprops.indexText; sel = rows.first?.id; loaded = true; dirty = false } catch { app.showError(error) }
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
            var tp = tprops; tp.indexes = TableProperties.parseIndexes(indexText)
            for i in tp.indexes.indices { tp.indexes[i].fields = tp.indexes[i].fields.map { renames[$0] ?? $0 } }
            try p.setTableProperties(table, tp); tprops = tp; indexText = tp.indexText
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
                case "design.props": showProps.toggle()
                case let c where c.hasPrefix("design.dm:"): dmEvent = String(c.dropFirst(10))
                case "design.builder": if let i = selIndex { builderText = rows[i].f.validationRule; showBuilder = true }
                case "design.test":
                    guard let p = app.project else { return }
                    var lines: [String] = []
                    for r in rows where !r.f.validationRule.isEmpty && r.orig != nil && r.f.type != .calculated {
                        let n = (try? p.db.scalar("SELECT COUNT(*) FROM \(quoteIdent(table)) WHERE \(quoteIdent(r.f.name)) IS NOT NULL AND NOT (\(r.f.validationRule))").intValue) ?? -1
                        lines.append(n < 0 ? "• \(r.f.name): the rule \"\(r.f.validationRule)\" is not valid SQL" : (n == 0 ? "• \(r.f.name): all records satisfy \"\(r.f.validationRule)\"" : "• \(r.f.name): \(n) record(s) violate \"\(r.f.validationRule)\""))
                    }
                    app.info(lines.isEmpty ? "No field validation rules are defined in this table." : "Validation rule test results:\n\n" + lines.joined(separator: "\n"), title: "Test Validation Rules")
                default: break
                }
            }
        }
    }
}

extension Color { init(hex: UInt32) { self = Theme.hex(hex) } }

extension AppState {
    /// After a design change, reload any open datasheet for the table.
    func openDocRefresh(_ table: String) {
        for t in tabs where t.kind == .datasheet(table) { controllers[t.id]?.refresh?() }
    }
}
