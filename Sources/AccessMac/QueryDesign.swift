import SwiftUI
import AppKit
import AccessKit

struct QueryDocView: View {
    @EnvironmentObject var app: AppState
    let name: String; let controller: DocController; let startInSQL: Bool
    @State private var q = QueryDef()
    @State private var mode = 0                // 0 design, 1 SQL, 2 datasheet
    @State private var sql = ""
    @State private var sqlError: String?
    @State private var result: ResultGridModel?
    @State private var resultVersion = 0
    @State private var status = ""
    @State private var loaded = false
    @State private var showHistory = false
    @State private var planText: String?
    @State private var selectedCol: UUID?
    @State private var positions: [String: CGPoint] = [:]
    @State private var showAddPane = true
    @State private var showParams = false
    @State private var showTableRow = true
    @State private var paneSearch = ""
    @State private var paneSel: Set<String> = []

    var project: Project { app.project! }
    var sqlOnly: Bool { q.rawSQL != nil }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                switch mode {
                case 0: designView
                case 1: sqlView
                default: resultView
                }
            }
            if mode == 0 && !sqlOnly && showAddPane { addTablesPane.frame(width: 250) }
        }
        .onAppear { load() }.undoTracking($q, controller)
        .sheet(isPresented: $showParams) { QueryParametersSheet(q: $q, names: currentParameterNames(), isPresented: $showParams) }
    }

    // MARK: design view
    var designView: some View {
        VStack(spacing: 0) {
            if sqlOnly {
                VStack(spacing: 8) { Text("This query was written in SQL view.").font(.headline); Text("It can't be displayed in Design view. Use SQL View to edit it.").foregroundColor(.secondary); Button("Open SQL View") { setMode(1) } }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.white)
            } else {
                // top: tables
                ScrollView([.horizontal, .vertical]) {
                    HStack(alignment: .top, spacing: 30) {
                        ForEach(q.tables, id: \.self) { t in tableBox(t) }
                        if q.tables.isEmpty { Text("Use “Show Table” on the ribbon to add tables to the query.").foregroundColor(.secondary).padding() }
                    }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
                }.frame(maxHeight: .infinity).background(Theme.designCanvas)
                if !q.joins.isEmpty { joinsBar }
                Rectangle().fill(Color(hex: 0xB9BBC4)).frame(height: 3)
                designGrid.frame(height: CGFloat(rowLabels.count) * 24 + 22)
            }
        }
    }

    func tableBox(_ t: String) -> some View {
        let fields = (try? project.loadTable(t).fields) ?? []
        return VStack(spacing: 0) {
            HStack { Text(t).font(.system(size: 11)).lineLimit(1); Spacer(); AccessIcon(name: "xmark", size: 11).onTapGesture { removeTable(t) } }
                .padding(.horizontal, 6).frame(height: 22).background(Color.white).overlay(alignment: .bottom) { Rectangle().fill(Theme.accent.opacity(0.5)).frame(height: 1) }
            ScrollView { VStack(alignment: .leading, spacing: 0) {
                Text("*").font(.system(size: 11)).padding(.horizontal, 6).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()).onTapGesture(count: 2) { addField(t, "*") }
                ForEach(fields) { f in
                    HStack(spacing: 3) { if f.isPrimaryKey { AccessIcon(name: "key.fill", size: 11, color: .orange) }; Text(f.name).font(.system(size: 11)) }
                        .padding(.horizontal, 6).frame(maxWidth: .infinity, alignment: .leading).frame(height: 17).contentShape(Rectangle())
                        .onTapGesture(count: 2) { addField(t, f.name) }
                        .onDrag { NSItemProvider(object: "\(t)|\(f.name)" as NSString) }
                        .onDrop(of: [.plainText], isTargeted: nil) { prov in
                            _ = prov.first?.loadObject(ofClass: NSString.self) { s, _ in
                                guard let str = s as? String else { return }; let p = str.components(separatedBy: "|")
                                if p.count == 2, p[0] != t { DispatchQueue.main.async { addJoin(p[0], p[1], t, f.name) } } }
                            return true }
                }
            } }
        }.frame(width: 150, height: 170).overlay(Rectangle().stroke(Theme.accent, lineWidth: 1.5)).background(Color.white)
    }

    var joinsBar: some View {
        ScrollView(.horizontal) { HStack(spacing: 8) {
            Text("Joins:").font(.system(size: 11, weight: .semibold))
            ForEach(Array(q.joins.enumerated()), id: \.offset) { i, j in
                HStack(spacing: 4) {
                    Text("\(j.leftTable).\(j.leftField) = \(j.rightTable).\(j.rightField)").font(.system(size: 11))
                    AccessPicker(selection: Binding(get: { q.joins[i].type }, set: { q.joins[i].type = $0 }), options: JoinType.allCases.map { ($0.label, $0) }, width: 100)
                    Image(systemName: "xmark.circle").onTapGesture { q.joins.remove(at: i) }
                }.padding(.horizontal, 6).padding(.vertical, 2).background(Theme.ribbonBody).cornerRadius(3)
            }
        }.padding(.horizontal, 8) }.frame(height: 26).background(Theme.statusBg)
    }

    var rowLabels: [String] {
        var r = ["Field:"] + (showTableRow ? ["Table:"] : [])
        if q.useGrouping { r.append("Total:") }
        if q.type == .update { r.append("Update To:") }
        if q.type == .crosstab { r.append("Crosstab:") }
        if q.type != .update && q.type != .delete { r += ["Sort:", "Show:"] }
        r += ["Criteria:", "or:", "", "", "", ""]
        return r
    }

    var designGrid: some View {
        ScrollView([.horizontal, .vertical]) {
            HStack(alignment: .top, spacing: 0) {
                VStack(spacing: 0) { ForEach(Array(rowLabels.enumerated()), id: \.offset) { _, l in Text(l).font(.system(size: 11)).foregroundColor(Theme.groupLabel).frame(width: 70, height: 17, alignment: .trailing).padding(.trailing, 4).background(Theme.navBg).overlay(alignment: .bottom) { Rectangle().fill(Theme.gridLine).frame(height: 1) } } }
                ForEach($q.fields) { $f in
                    let i = q.fields.firstIndex { $0.id == f.id } ?? 0
                    VStack(spacing: 0) {
                        cell { TextField("", text: $f.field).textFieldStyle(.plain) }
                        if showTableRow { cell { AccessPicker(selection: $f.table, options: [("(expression)", "")] + q.tables.map { ($0, $0) }, plain: true) } }
                        if q.useGrouping { cell { AccessPicker(selection: $f.aggregate, options: Aggregate.allCases.map { ($0.rawValue, $0) }, plain: true) } }
                        if q.type == .update { cell { TextField("", text: $f.updateTo).textFieldStyle(.plain) } }
                        if q.type == .crosstab { cell { AccessPicker(selection: $f.crosstab, options: [("(not shown)", ""), ("Row Heading", "Row Heading"), ("Column Heading", "Column Heading"), ("Value", "Value")]) } }
                        if q.type != .update && q.type != .delete {
                            cell { AccessPicker(selection: $f.sort, options: [("", ""), ("Ascending", "ASC"), ("Descending", "DESC")], plain: true) }
                            cell { showBox(f.show).frame(maxWidth: .infinity).contentShape(Rectangle()).onTapGesture { f.show.toggle() } }
                        }
                        cell { TextField("", text: $f.criteria).textFieldStyle(.plain) }
                        cell { TextField("", text: Binding(get: { f.or.indices.contains(0) ? f.or[0] : "" }, set: { setOr(&f, 0, $0) })).textFieldStyle(.plain) }
                        ForEach(1..<5, id: \.self) { k in cell { TextField("", text: Binding(get: { f.or.indices.contains(k) ? f.or[k] : "" }, set: { setOr(&f, k, $0) })).textFieldStyle(.plain) } }
                    }.frame(width: 115).background(selectedCol == f.id ? Theme.selectionBlue.opacity(0.4) : Color.clear)
                    .overlay(alignment: .top) { Rectangle().fill(Color.clear).frame(height: 0) }
                    .accessContextMenu { [MenuEntry(title: "Remove Column", icon: "xmark", action: { q.fields.remove(at: i) }), MenuEntry(title: "Move Left", icon: "arrow.left", action: { if i > 0 { q.fields.swapAt(i, i - 1) } }),
                                          MenuEntry(title: "Move Right", icon: "arrow.right", action: { if i < q.fields.count - 1 { q.fields.swapAt(i, i + 1) } }), MenuEntry(title: "Alias…", action: { if let a = promptText("Column alias", initial: f.alias) { q.fields[i].alias = a } })] }
                    .onTapGesture { selectedCol = f.id }
                    Rectangle().fill(Theme.gridLine).frame(width: 1)
                }
                // empty columns, as in Access: a Show box in each; click one to start a new column
                ForEach(0..<max(1, 8 - q.fields.count), id: \.self) { _ in
                    VStack(spacing: 0) {
                        ForEach(Array(rowLabels.enumerated()), id: \.offset) { _, l in cell { if l == "Show:" { showBox(false).frame(maxWidth: .infinity) } else { Color.clear } } }
                    }.frame(width: 115).contentShape(Rectangle()).onTapGesture { q.fields.append(QueryField(table: "", field: "")) }
                    Rectangle().fill(Theme.gridLine).frame(width: 1)
                }
            }.background(Color.white)
        }.background(Color.white).onDrop(of: [.plainText], isTargeted: nil) { prov in
            _ = prov.first?.loadObject(ofClass: NSString.self) { s, _ in
                guard let str = s as? String else { return }; let p = str.components(separatedBy: "|")
                if p.count == 2 { DispatchQueue.main.async { addField(p[0], p[1]) } } }
            return true }
    }
    func cell<C: View>(@ViewBuilder _ c: () -> C) -> some View { c().font(.system(size: 11)).padding(.horizontal, 3).frame(width: 115, height: 17, alignment: .leading).overlay(alignment: .bottom) { Rectangle().fill(Theme.gridLine).frame(height: 1) } }
    func showBox(_ on: Bool) -> some View {
        ZStack { RoundedRectangle(cornerRadius: 2).fill(Color.white); RoundedRectangle(cornerRadius: 2).stroke(Color(white: 0.55), lineWidth: 1)
            if on { Path { p in p.move(to: CGPoint(x: 2.5, y: 6)); p.addLine(to: CGPoint(x: 5, y: 8.5)); p.addLine(to: CGPoint(x: 9.5, y: 3)) }.stroke(Color(hex: 0x005FB8), lineWidth: 1.6) } }.frame(width: 12, height: 12)
    }
    func setOr(_ f: inout QueryField, _ i: Int, _ v: String) { while f.or.count <= i { f.or.append("") }; f.or[i] = v }

    var addTablesPane: some View {
        let names = ((try? project.tableNames()) ?? []).filter { paneSearch.isEmpty || $0.localizedCaseInsensitiveContains(paneSearch) }
        return VStack(alignment: .leading, spacing: 8) {
            HStack { Text("Add Tables").font(.system(size: 15)).foregroundColor(Theme.text); Spacer(); AccessIcon(name: "xmark", size: 14).onTapGesture { showAddPane = false } }
            HStack(spacing: 14) { Text("Tables").font(.system(size: 12, weight: .semibold)).overlay(alignment: .bottom) { Rectangle().fill(Theme.accent).frame(height: 2).offset(y: 4) } }.padding(.top, 4)
            TextField("Search", text: $paneSearch).textFieldStyle(.plain).font(.system(size: 12)).padding(.horizontal, 6).frame(height: 24).background(Color.white).overlay(Rectangle().stroke(Color(white: 0.75), lineWidth: 1))
            ScrollView { VStack(alignment: .leading, spacing: 0) { ForEach(names, id: \.self) { n in
                Text(n).font(.system(size: 12)).padding(.horizontal, 4).frame(maxWidth: .infinity, alignment: .leading).frame(height: 18)
                    .background(paneSel.contains(n) ? Theme.fieldSelected : Color.clear).contentShape(Rectangle())
                    .onTapGesture(count: 2) { addTable(n) }
                    .onTapGesture { if NSEvent.modifierFlags.contains(.command) { if paneSel.contains(n) { paneSel.remove(n) } else { paneSel.insert(n) } } else { paneSel = [n] } }
            } } }.background(Color.white).overlay(Rectangle().stroke(Color(white: 0.75), lineWidth: 1))
            Button { for n in paneSel.sorted() { addTable(n) }; paneSel = [] } label: { Text("Add Selected Tables").font(.system(size: 12)).frame(maxWidth: .infinity).frame(height: 26) }.buttonStyle(.bordered).disabled(paneSel.isEmpty)
        }.padding(12).background(Theme.navBg).overlay(alignment: .leading) { Rectangle().fill(Theme.ribbonBorder).frame(width: 1) }
    }

    // MARK: SQL view
    var sqlView: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button { run() } label: { Label("Run", systemImage: "play.fill") }.keyboardShortcut(.return, modifiers: .command)
                Menu("History") { ForEach(Array(((try? QueryRunner(project: project).history(limit: 25)) ?? []).enumerated()), id: \.offset) { _, h in Button(String(h.prefix(80)).replacingOccurrences(of: "\n", with: " ")) { sql = h; validate() } } }.fixedSize()
                Button("Explain Plan") { explain() }
                Spacer()
                if let e = sqlError { Label(e, systemImage: "exclamationmark.triangle.fill").foregroundColor(.red).font(.system(size: 11)).lineLimit(1) } else { Text("✓ SQL OK").foregroundColor(.green).font(.system(size: 11)) }
            }.padding(6).background(Theme.ribbonBody)
            CodeEditor(text: $sql, language: .sql, completions: SQLToolsHelper.completions(project: project), errorToken: sqlError.flatMap(SQLToolsHelper.errorToken), onChange: { validate() })
            if let p = planText { Divider(); ScrollView { Text(p).font(.system(.caption, design: .monospaced)).frame(maxWidth: .infinity, alignment: .leading).padding(6) }.frame(height: 90).background(Theme.statusBg) }
        }
    }

    // MARK: result view
    var resultView: some View {
        VStack(spacing: 0) {
            if let m = result { GridRepresentable(model: m, version: resultVersion, rowMarkers: true).id(resultVersion) } else { Color.white }
            HStack { Text(status).font(.system(size: 11)); Spacer() }.padding(.horizontal, 8).frame(height: 22).background(Theme.statusBg)
        }
    }

    // MARK: logic
    func load() {
        guard !loaded, let p = app.project else { return }
        loaded = true
        if let o = try? p.object(.query, name) { q = QueryDefBox.from(o.definition) }
        sql = q.rawSQL ?? ((try? q.generateSQL().sql) ?? "")
        mode = startInSQL || sqlOnly ? 1 : 0
        validate()
        controller.save = { save() }
        controller.run = { run() }
        controller.exportCSV = nil
        controller.perform = { cmd in DispatchQueue.main.async { handle(cmd) } }
    }
    func syncSQLFromDesign() { if !sqlOnly { sql = (try? q.generateSQL().sql) ?? "-- add tables and fields in Design view" } }
    func setMode(_ m: Int) {
        if m == 1 { syncSQLFromDesign(); validate() }
        mode = m
    }
    func validate() { sqlError = sql.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : QueryRunner(project: project).validate(sql) }
    func explain() { do { planText = try QueryRunner(project: project).explain(sql).joined(separator: "\n") } catch { planText = "\(error)" } }

    func handle(_ cmd: String) {
        switch cmd {
        case "query.design": if sqlOnly { app.info("This query can only be viewed in SQL view.") } else { mode = 0 }
        case "query.sql": setMode(1)
        case "query.datasheet": run(forceSelect: true)
        case "query.addtable": showAddPane.toggle()
        case "query.totals": q.useGrouping.toggle()
        case "query.inscol": q.fields.append(QueryField(table: "", field: ""))
        case "query.delcol": if let id = selectedCol { q.fields.removeAll { $0.id == id }; selectedCol = nil } else if !q.fields.isEmpty { q.fields.removeLast() }
        case "query.tablenames": showTableRow.toggle()
        case let t where t.hasPrefix("query.top:"): q.top = Int(t.dropFirst(10)) ?? 0; controller.queryTop = q.top; app.objectWillChange.send()
        case "query.union": sql = "SELECT * FROM \(quoteIdent(q.tables.first ?? ((try? project.tableNames())?.first ?? "Table1")))\nUNION\nSELECT * FROM \(quoteIdent((try? project.tableNames())?.dropFirst().first ?? ((try? project.tableNames())?.first ?? "Table1")));"; q.rawSQL = sql; mode = 1; validate()
        case "query.ddl": sql = "CREATE TABLE NewTable (\n  ID INTEGER PRIMARY KEY AUTOINCREMENT,\n  Name TEXT NOT NULL\n);"; q.rawSQL = sql; mode = 1; validate()
        case "query.distinct": q.distinct.toggle(); app.statusText = "Unique Values: \(q.distinct ? "Yes" : "No")"
        case "query.params": showParams = true
        case let s where s.hasPrefix("query.type:"):
            if let t = QueryType(rawValue: String(s.dropFirst(11))) {
                q.type = t; controller.queryType = t.rawValue; app.objectWillChange.send()
                if t == .makeTable { if let n = promptText("Make Table", "New table name:", initial: q.targetTable.isEmpty ? "NewTable" : q.targetTable) { q.targetTable = n } }
                if t == .append { let ts = (try? project.tableNames()) ?? []; if let n = app.pickTable(ts, "Append to table") { q.targetTable = n } }
                if t == .crosstab { app.info("Set one field to Row Heading, one to Column Heading and one to Value (with a Total) in the Crosstab row.") }
            }
        case "export.csv", "export.tsv", "export.xlsx", "export.json", "export.html", "export.xml", "export.txt", "export.rtf":
            guard let m = result ?? { run(forceSelect: true); return result }() else { return }
            let ext = String(cmd.dropFirst(7)); let sp = NSSavePanel(); sp.nameFieldStringValue = "\(name).\(ext)"
            guard sp.runModal() == .OK, let u = sp.url else { return }
            do { switch ext { case "txt": try ImportExport.exportFixedWidth(headers: m.result.columns, rows: m.result.rows, to: u); case "rtf": try ImportExport.exportRTF(headers: m.result.columns, rows: m.result.rows, title: name, to: u); case "json": try ImportExport.exportJSON(m.result, to: u); case "html": try ImportExport.exportHTML(headers: m.result.columns, rows: m.result.rows, title: name, to: u); case "xml": try ImportExport.exportXML(headers: m.result.columns, rows: m.result.rows, rowName: name, to: u); case "xlsx": try ImportExport.exportXLSX(headers: m.result.columns, rows: m.result.rows, to: u); case "tsv": try ImportExport.exportResult(m.result, to: u, delimiter: "\t"); default: try ImportExport.exportResult(m.result, to: u) }
                app.info("Exported \(m.result.rows.count) rows.") } catch { app.showError(error) }
        default: break
        }
    }

    func addTable(_ t: String) {
        guard !q.tables.contains(t) else { return }
        // auto-join using defined relationships
        for r in (try? project.relationships()) ?? [] {
            if r.childTable == t, q.tables.contains(r.parentTable) { q.joins.append(QueryJoin(leftTable: r.parentTable, leftField: r.parentField, rightTable: t, rightField: r.childField)) }
            else if r.parentTable == t, q.tables.contains(r.childTable) { q.joins.append(QueryJoin(leftTable: t, leftField: r.parentField, rightTable: r.childTable, rightField: r.childField)) }
        }
        q.tables.append(t)
    }
    func removeTable(_ t: String) { q.tables.removeAll { $0 == t }; q.joins.removeAll { $0.leftTable == t || $0.rightTable == t }; q.fields.removeAll { $0.table == t } }
    func addField(_ t: String, _ f: String) {
        if f == "*" { for fld in (try? project.loadTable(t).fields) ?? [] { q.fields.append(QueryField(table: t, field: fld.name)) }; return }
        q.fields.append(QueryField(table: t, field: f))
    }
    func addJoin(_ lt: String, _ lf: String, _ rt: String, _ rf: String) { q.joins.append(QueryJoin(leftTable: lt, leftField: lf, rightTable: rt, rightField: rf)) }

    func save() {
        var d = q
        if mode == 1 { d.rawSQL = sql }
        do { try project.saveObject(.query, name: name, definition: QueryDefBox(def: d).json()); q = d; app.statusText = "Query '\(name)' saved."; app.navVersion += 1 } catch { app.showError(error) }
    }

    func currentParameterNames() -> [String] {
        if let raw = (mode == 1 ? sql : q.rawSQL) { return AccessSQL.translate(raw, knownColumns: project.knownColumnNames()).parameters.filter { !$0.hasPrefix("Forms!") } }
        return q.parameters
    }
    func run(forceSelect: Bool = false) {
        var def = q
        if mode == 1 { def.rawSQL = sql; if sqlOnly == false { /* editing SQL turns it into an SQL query when changed */ if sql != ((try? q.generateSQL().sql) ?? "") { q.rawSQL = sql } else { def.rawSQL = nil } } }
        // prompt for parameters
        var params: [String: String] = [:]
        let names: [String]
        if let raw = def.rawSQL { names = AccessSQL.translate(raw, knownColumns: project.knownColumnNames()).parameters.filter { !($0.hasPrefix("Forms!") && AccessSQL.formValueResolver?($0) != nil) } } else { names = def.parameters }
        for n in names { guard let v = promptText("Enter Parameter Value", n) else { return }; params[n] = v }
        let isAction = def.rawSQL.map { !$0.trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("select") && !$0.lowercased().hasPrefix("with") && !$0.lowercased().hasPrefix("pragma") && !$0.lowercased().hasPrefix("explain") } ?? (def.type != .select && def.type != .crosstab)
        func exec() {
            do {
                let r = try QueryRunner(project: project).run(def, parameters: params)
                if isAction && !forceSelect { app.info("\(r.rowsAffected) row(s) affected.", title: "Query"); app.navVersion += 1; for t in app.tabs { app.controllers[t.id]?.refresh?() }; return }
                result = ResultGridModel(r); resultVersion += 1; status = "\(r.rows.count) record(s)  •  \(String(format: "%.1f", r.elapsed * 1000)) ms"; mode = 2
            } catch { app.showError(error, title: "Query error"); if mode == 1 { sqlError = (error as? DBError)?.message } }
        }
        if isAction && !forceSelect {
            let kind = def.rawSQL == nil ? def.type.rawValue.lowercased() : "action"
            app.confirm(unless: AppOptions.confirmActionQueries, "Microsoft Access Alternative", "You are about to run a \(kind) query that will modify data in your table(s).\n\nOnce you click Yes, you can't use the Undo command to reverse the changes. Are you sure you want to run this \(kind) query?") { exec() }
        } else { exec() }
    }
}


/// Query ▸ Parameters: declare the data type of each [parameter] so prompted values are validated (and dates are understood).
struct QueryParametersSheet: View {
    @Binding var q: QueryDef
    let names: [String]
    @Binding var isPresented: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Query Parameters").font(.headline)
            if names.isEmpty { Text("This query has no parameters. Put a name in square brackets in the Criteria row, e.g.  [Enter country].").font(.caption).foregroundColor(.secondary).frame(width: 420, alignment: .leading) }
            else {
                Text("Choose the data type of each parameter. Prompted values are checked against it.").font(.caption).foregroundColor(.secondary)
                ForEach(names, id: \.self) { n in
                    HStack { Text("[\(n)]").font(.system(size: 12, design: .monospaced)).frame(width: 220, alignment: .leading)
                        AccessPicker(selection: Binding(get: { q.parameterTypes[n] ?? "" }, set: { q.parameterTypes[n] = $0.isEmpty ? nil : $0 }), options: [("Any", ""), ("Text", "Text"), ("Number", "Number"), ("Date/Time", "Date/Time"), ("Yes/No", "Yes/No")], width: 140) }
                }
            }
            HStack { Spacer(); Button("Done") { isPresented = false }.keyboardShortcut(.defaultAction) }
        }.padding(16).frame(minWidth: 440)
    }
}
