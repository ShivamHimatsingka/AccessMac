import SwiftUI
import AppKit
import AccessKit

final class DatasheetVM: ObservableObject {
    let project: Project; let table: String
    var model: TableGridModel
    @Published var version = 0
    @Published var tick = 0
    var lastFound: (row: Int, col: Int)? = nil
    @Published var selRow = -1
    @Published var selCol = 0
    @Published var filterText = ""
    @Published var totalsOn = false
    @Published var fontSize: CGFloat = CGFloat(AppOptions.defaultFontSize)
    @Published var bold = false
    @Published var altRows = AppOptions.defaultStripes
    @Published var gridlines = AppOptions.defaultGridlines
    @Published var altColor = "#F4F4F4"
    @Published var rowHeight: CGFloat? = nil
    @Published var totalFn: [String: String] = [:]   // field -> SUM/AVG/COUNT/MIN/MAX
    @Published var search = ""
    var coord: GridCoordinator?
    @Published var frozen: [String] = []          // Freeze Fields: names of the columns that stay put while the rest scroll
    @Published var frozenWidth: CGFloat = 0
    weak var coordL: GridCoordinator?, coordR: GridCoordinator?
    func freeze(upTo ci: Int) { let t = model.columnTitles; guard ci >= 0, ci < t.count else { return }; frozen = Array(t[0...ci]); persistLayout(); frozenWidth = CGFloat(22) + frozen.reduce(0) { $0 + max(96, CGFloat($1.count) * 6.6 + 26) + 1 }; version += 1 }
    func unfreeze() { frozen = []; version += 1; persistLayout() }
    func updateFrozenWidth() { if let t = coordL?.table { let w = t.tableColumns.filter { !$0.isHidden }.reduce(CGFloat(0)) { $0 + $1.width + 1 }; if abs(w - frozenWidth) > 0.5 { DispatchQueue.main.async { self.frozenWidth = w } } } }
    var savedLayout = DatasheetLayout()
    private var layoutWork: DispatchWorkItem?
    /// Saves widths / hidden fields / freeze / row height / sort (debounced) into the database.
    func persistLayout() {
        layoutWork?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            var l = DatasheetLayout()
            let split = !self.frozen.isEmpty
            let tables: [(GridCoordinator, Bool)] = split ? [self.coordL, self.coordR].compactMap { $0 }.map { ($0, $0 === self.coordL) } : [self.coord].compactMap { $0 }.map { ($0, false) }
            for (c, isLeft) in tables {
                for tc in c.table?.tableColumns ?? [] where tc.identifier.rawValue.hasPrefix("c") {
                    let name = tc.headerCell.stringValue
                    if split && (self.frozen.contains(name) != isLeft) { continue }      // that column lives in the other table; it is only hidden here by the split
                    if tc.isHidden { if !l.hidden.contains(name) { l.hidden.append(name) } } else { l.widths[name] = Double(tc.width) }
                }
            }
            l.frozen = self.frozen; l.rowHeight = self.rowHeight.map { Double($0) }
            l.altRows = self.altRows; l.gridlines = self.gridlines; l.bold = self.bold; l.altColor = self.altColor; l.fontSize = Double(self.fontSize) == AppOptions.defaultFontSize ? nil : Double(self.fontSize)
            if let s = self.model.td.sorts.first { l.sortField = s.field; l.sortAscending = s.ascending }
            if l != self.savedLayout { self.savedLayout = l; self.project.setDatasheetLayout(self.table, l) }
        }
        layoutWork = w; DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: w)
    }
    var undoStack: [(Int64, String, String)] = []
    var redoStack: [(Int64, String, String)] = []

    init(project: Project, table: String) throws {
        self.project = project; self.table = table
        model = TableGridModel(td: try TableData(project: project, table: table))
        model.onEdit = { [weak self] id, f, old in self?.undoStack.append((id, f, old)); self?.redoStack = [] }
        if let l = project.datasheetLayout(table) {          // restore the saved layout
            altRows = l.altRows; gridlines = l.gridlines; bold = l.bold; altColor = l.altColor; if let fs = l.fontSize { fontSize = CGFloat(fs) }
            savedLayout = l; frozen = l.frozen.filter { model.columnTitles.contains($0) }; rowHeight = l.rowHeight.map { CGFloat($0) }
            if !frozen.isEmpty { frozenWidth = CGFloat(22) + frozen.reduce(0) { $0 + CGFloat(l.widths[$1] ?? Double(max(96, CGFloat($1.count) * 6.6 + 26))) + 1 } }
            if let sf = l.sortField, model.td.def.fields.contains(where: { $0.name == sf }) { model.td.sorts = [SortSpec(field: sf, ascending: l.sortAscending)]; model.reload() }
        }
        if ProcessInfo.processInfo.environment["ACCESSMAC_TOTALS"] != nil { totalsOn = true; if let n = model.td.def.fields.first(where: { $0.type.isNumeric && !$0.isPrimaryKey }) { totalFn[n.name] = "SUM" } }
    }
    func reload() { try? model.td.reloadDef(); model.reload(); version += 1; tick += 1 }
    func refreshOnly() { model.reload(); tick += 1 }
    var total: Int { model.count }

    func applyFilter(_ f: String) { model.td.filter = f.isEmpty ? f : AccessSQL.translate(f, bracketsAreColumns: true).sql; filterText = f; model.reload(); tick += 1 }
    func applySearch(_ s: String) { model.td.search = s; model.reload(); tick += 1 }
    func filterBySelection(col: Int, row: Int, op: String) {
        let f = model.td.def.fields[col]; let raw = model.rawText(row, col)
        let c = quoteIdent(f.name)
        let lit: String = f.type.isNumeric ? (raw.isEmpty ? "NULL" : raw) : (f.type == .boolean ? (raw.lowercased() == "yes" ? "1" : "0") : quoteLiteral(raw))
        let clause: String
        switch op { case "=": clause = raw.isEmpty ? "\(c) IS NULL" : "\(c) = \(lit)"; case "<>": clause = raw.isEmpty ? "\(c) IS NOT NULL" : "(\(c) <> \(lit) OR \(c) IS NULL)"; default: clause = "\(c) LIKE \(quoteLiteral("%" + raw + "%"))" }
        applyFilter(model.td.filter.isEmpty ? clause : "(\(model.td.filter)) AND \(clause)")
    }
    func undo() {
        guard let (id, f, old) = undoStack.popLast() else { return }
        let cur = (try? project.db.scalar("SELECT \(quoteIdent(f)) FROM \(quoteIdent(table)) WHERE rowid=?", [.int(id)]).description) ?? ""
        try? model.td.update(rowid: id, field: f, text: old); redoStack.append((id, f, cur)); model.reload(); tick += 1
    }
    func redo() {
        guard let (id, f, v) = redoStack.popLast() else { return }
        let cur = (try? project.db.scalar("SELECT \(quoteIdent(f)) FROM \(quoteIdent(table)) WHERE rowid=?", [.int(id)]).description) ?? ""
        try? model.td.update(rowid: id, field: f, text: v); undoStack.append((id, f, cur)); model.reload(); tick += 1
    }
}

struct DatasheetDoc: View {
    @EnvironmentObject var app: AppState
    let table: String; let controller: DocController
    @StateObject private var holder = VMHolder()
    final class VMHolder: ObservableObject { @Published var vm: DatasheetVM? }

    var body: some View {
        Group {
            if let vm = holder.vm { DatasheetBody(vm: vm, controller: controller) } else { Color.white }
        }.onAppear {
            guard holder.vm == nil, let p = app.project else { return }
            do { holder.vm = try DatasheetVM(project: p, table: table) } catch { app.showError(error) }
            guard let vm = holder.vm else { return }
            controller.refresh = { vm.reload() }
            controller.undo = { vm.undo() }; controller.redo = { vm.redo() }
            controller.save = { }   // datasheet edits commit immediately, as in Access
        }
    }
}

struct DatasheetBody: View {
    @EnvironmentObject var app: AppState
    @ObservedObject var vm: DatasheetVM
    let controller: DocController
    @State private var showFilter = false
    @State private var showFilterForm = false
    @State private var showRules = false
    @State private var findText = ""
    @State private var showFind = false

    var body: some View {
        VStack(spacing: 0) {
            if showFind { findBar }
            if vm.frozen.isEmpty { mainGrid } else { frozenGrid }
            if vm.totalsOn { totalsRow }
            navigator
        }
        .onChange(of: vm.tick) { _ in vm.coord?.table?.reloadData() }
        .onAppear { wire(); syncSelectedField() }
        .sheet(isPresented: $showFilter) { FilterSheet(vm: vm, isPresented: $showFilter) }
        .sheet(isPresented: $showFilterForm) { FilterByFormSheet(vm: vm, isPresented: $showFilterForm) }
        .sheet(isPresented: $showRules) { DatasheetRulesSheet(vm: vm, isPresented: $showRules) }
    }

    var mainGrid: some View {
            GridRepresentable(model: vm.model, version: vm.version + vm.tick * 0, onSelect: { r, c in vm.selRow = r; vm.selCol = c; syncSelectedField() }, onError: { app.showError($0, title: "Microsoft Access Alternative") },
                              fontSize: vm.fontSize * CGFloat(app.zoom), bold: vm.bold, altRows: vm.altRows, altColor: vm.altColor, gridlines: vm.gridlines, addColumn: true, onClickToAdd: { v in clickToAdd(v) },
                              coordinatorHook: { c in
                                vm.coord = c; c.onLayoutChange = { vm.persistLayout() }
                                c.onDeleteRows = { rows in confirmDelete(rows) }
                                c.onPasteRows = { rows in paste(rows) }
                                c.onFilterSelection = { col, row, op in vm.filterBySelection(col: col, row: row, op: op) }
                                c.onMarkerClick = { row, rect, view in showSubdatasheet(row, rect, view) }
                                c.onHeaderAction = { act, ci in vm.selCol = ci; switch act { case "rename": renameField(); case "insert": insertField(at: ci); case "freeze": vm.freeze(upTo: ci); case "unfreeze": vm.unfreeze(); default: deleteField() } }
                              }, rowHeight: vm.rowHeight, savedWidths: vm.savedLayout.widths, savedHidden: Set(vm.savedLayout.hidden))
                .id(vm.version)
    }

    /// Freeze Fields: the frozen columns sit in their own table on the left; the rest scroll horizontally beside it. Rows and selection stay in step.
    var frozenGrid: some View {
        let all = vm.model.columnTitles; let fz = Set(vm.frozen)
        return HStack(spacing: 0) {
            GridRepresentable(model: vm.model, version: vm.version, onSelect: { r, c in vm.selRow = r; vm.selCol = c; syncSelectedField() }, onError: { app.showError($0, title: "Microsoft Access Alternative") },
                              hiddenColumns: Set(all.filter { !fz.contains($0) }), fontSize: vm.fontSize * CGFloat(app.zoom), bold: vm.bold, altRows: vm.altRows, altColor: vm.altColor, gridlines: vm.gridlines, addColumn: false,
                              coordinatorHook: { c in vm.coord = c; vm.coordL = c; c.onLayoutChange = { vm.persistLayout() }; c.onResize = { vm.updateFrozenWidth() }; c.onDeleteRows = { rows in confirmDelete(rows) }; c.onPasteRows = { rows in paste(rows) }
                                c.onHeaderAction = { act, ci in vm.selCol = ci; switch act { case "rename": renameField(); case "insert": insertField(at: ci); case "freeze": vm.freeze(upTo: ci); case "unfreeze": vm.unfreeze(); default: deleteField() } }
                                c.peer = vm.coordR; vm.coordR?.peer = c; c.linkScroll(); vm.coordR?.linkScroll(); vm.updateFrozenWidth() },
                              rowMarkers: true, rowHeight: vm.rowHeight, showVScroll: false, showHScroll: false, savedWidths: vm.savedLayout.widths)
                .id(vm.version).frame(width: max(vm.frozenWidth, 60))
            Rectangle().fill(Color(white: 0.55)).frame(width: 2)
            GridRepresentable(model: vm.model, version: vm.version, onSelect: { r, c in vm.selRow = r; vm.selCol = c; syncSelectedField() }, onError: { app.showError($0, title: "Microsoft Access Alternative") },
                              hiddenColumns: fz, fontSize: vm.fontSize * CGFloat(app.zoom), bold: vm.bold, altRows: vm.altRows, altColor: vm.altColor, gridlines: vm.gridlines, addColumn: true, onClickToAdd: { v in clickToAdd(v) },
                              coordinatorHook: { c in vm.coordR = c; c.onLayoutChange = { vm.persistLayout() }; c.onDeleteRows = { rows in confirmDelete(rows) }; c.onPasteRows = { rows in paste(rows) }
                                c.onHeaderAction = { act, ci in vm.selCol = ci; switch act { case "rename": renameField(); case "insert": insertField(at: ci); case "freeze": vm.freeze(upTo: ci); case "unfreeze": vm.unfreeze(); default: deleteField() } }
                                c.peer = vm.coordL; vm.coordL?.peer = c; c.linkScroll(); vm.coordL?.linkScroll() },
                              rowMarkers: false, rowHeight: vm.rowHeight, savedWidths: vm.savedLayout.widths, savedHidden: Set(vm.savedLayout.hidden))
                .id(vm.version)
        }
    }

    /// Access's Totals row: one cell per column; click a cell to pick Sum / Average / Count / Minimum / Maximum.
    var totalsRow: some View {
        let cols: [(Int, CGFloat)] = (vm.coord?.table?.tableColumns ?? []).compactMap { c in
            guard !c.isHidden, c.identifier.rawValue.hasPrefix("c"), let i = Int(c.identifier.rawValue.dropFirst()) else { return nil }; return (i, c.width + 1) }
        let marker: CGFloat = 23
        let fns: [(String, String)] = [("None", ""), ("Sum", "SUM"), ("Average", "AVG"), ("Count", "COUNT"), ("Minimum", "MIN"), ("Maximum", "MAX")]
        return HStack(spacing: 0) {
            Text("Total").font(.system(size: 11, weight: .semibold)).foregroundColor(Theme.groupLabel).frame(width: marker + 4, height: 22, alignment: .leading).padding(.leading, 2)
            ForEach(cols, id: \.0) { (i, w) in
                let f = vm.model.td.def.fields[i]
                let fn = vm.totalFn[f.name] ?? ""
                let val: String = fn.isEmpty ? "" : ((try? vm.model.td.aggregate(fn, field: f.name)).map { ValueFormat.display($0, f.type == .boolean ? FieldDef(name: f.name, type: .double) : (fn == "COUNT" ? FieldDef(name: f.name, type: .integer) : f)) } ?? "")
                AccessMenuButton(entries: { fns.map { (t, k) in MenuEntry(title: t, checked: fn == k, action: { vm.totalFn[f.name] = k; vm.tick += 1 }) } }, minWidth: 130) {
                    HStack(spacing: 2) { Spacer(minLength: 0); Text(val).font(.system(size: 12)).foregroundColor(Theme.text).lineLimit(1) }.padding(.horizontal, 4).frame(width: w - 2, height: 22).contentShape(Rectangle())
                }.frame(width: w, height: 22).overlay(alignment: .trailing) { Rectangle().fill(Theme.gridLine).frame(width: 1) }
            }
            Spacer(minLength: 0)
        }.frame(height: 22).background(Color(hex: 0xEDEFF2)).overlay(alignment: .top) { Rectangle().fill(Color(white: 0.6)).frame(height: 1) }
    }

    var navigator: some View {
        HStack(spacing: 5) {
            Text("Record:").font(.system(size: 12)).foregroundColor(Theme.text)
            nbtn("backward.end.fill") { goto(0) }; nbtn("arrowtriangle.left.fill") { goto(max(vm.selRow - 1, 0)) }
            Text("\(max(vm.selRow, 0) + 1) of \(vm.total)").font(.system(size: 12)).frame(minWidth: 62, minHeight: 19).background(Color.white).overlay(Rectangle().stroke(Color(white: 0.7), lineWidth: 1))
            nbtn("arrowtriangle.right.fill") { goto(min(vm.selRow + 1, vm.total - 1)) }; nbtn("forward.end.fill") { goto(vm.total - 1) }
            nbtn("arrowtriangle.right.fill") { goto(vm.total) }.overlay(Text("✱").font(.system(size: 8)).offset(x: 7, y: -5))
            HStack(spacing: 4) {
                AccessIcon(name: "line.3.horizontal.decrease.circle", size: 14).foregroundColor(vm.filterText.isEmpty ? Theme.textDisabled : Theme.accent)
                Text(vm.filterText.isEmpty ? "No Filter" : "Filtered").font(.system(size: 12)).foregroundColor(vm.filterText.isEmpty ? Theme.textDisabled : Theme.text)
            }.padding(.horizontal, 6).frame(height: 19).background(Color.white).overlay(Rectangle().stroke(Color(white: 0.7), lineWidth: 1)).onTapGesture { if !vm.filterText.isEmpty { vm.applyFilter("") } }
            TextField("Search", text: $vm.search, onCommit: { vm.applySearch(vm.search) }).textFieldStyle(.plain).font(.system(size: 12)).frame(width: 150).padding(.horizontal, 4).frame(height: 19)
                .background(Color.white).overlay(Rectangle().stroke(Color(white: 0.7), lineWidth: 1))
            Spacer()
        }.padding(.horizontal, 8).frame(height: 26).background(Theme.recordBar)
    }
    func nbtn(_ i: String, _ a: @escaping () -> Void) -> some View { Button(action: a) { Image(systemName: i).font(.system(size: 9)).foregroundColor(Color(white: 0.3)).frame(width: 20, height: 18) }.buttonStyle(.plain) }
    /// Spelling: checks the table's text fields and reports misspelled words with suggestions.
    func spellCheck() {
        let checker = NSSpellChecker.shared
        let fields = vm.model.td.def.fields.filter { [.shortText, .longText].contains($0.type) }
        guard !fields.isEmpty else { app.info("This table has no text fields to check.", title: "Spelling"); return }
        var found: [String: (count: Int, field: String)] = [:]
        let cols = fields.map { quoteIdent($0.name) }.joined(separator: ", ")
        let rows = (try? vm.project.db.query("SELECT \(cols) FROM \(quoteIdent(vm.table)) LIMIT 5000").rows) ?? []
        for r in rows { for (i, v) in r.enumerated() { guard case .text(let t) = v else { continue }
            var loc = 0
            while loc < t.utf16.count {
                let range = checker.checkSpelling(of: t, startingAt: loc); if range.location == NSNotFound { break }
                let w = (t as NSString).substring(with: range); if w.rangeOfCharacter(from: .decimalDigits) == nil { found[w, default: (0, fields[i].name)].count += 1 }
                loc = range.location + max(range.length, 1)
            } } }
        if found.isEmpty { app.info("The spelling check is complete. No misspelled words were found.", title: "Spelling"); return }
        let lines = found.sorted { $0.value.count > $1.value.count }.prefix(12).map { w, v in
            let sug = checker.guesses(forWordRange: NSRange(location: 0, length: w.utf16.count), in: w, language: nil, inSpellDocumentWithTag: 0)?.prefix(3).joined(separator: ", ") ?? ""
            return "• \(w)  (\(v.field), ×\(v.count))" + (sug.isEmpty ? "" : "  →  \(sug)") }
        app.info("Possible misspellings found in \(found.count) word(s):\n\n" + lines.joined(separator: "\n"), title: "Spelling")
    }

    /// Access's sub-datasheet: expands the related rows of a child table for the clicked record.
    func showSubdatasheet(_ row: Int, _ rect: NSRect, _ anchor: NSView) {
        let rels = vm.model.children; guard !rels.isEmpty else { return }
        func open(_ r: Relationship) {
            guard let pi = vm.model.td.def.fields.firstIndex(where: { $0.name == r.parentField }), let ctd = try? TableData(project: vm.project, table: r.childTable) else { return }
            let v = vm.model.value(row, pi)
            ctd.filter = v.isNull ? "0" : "\(quoteIdent(r.childField)) = " + (v.doubleValue != nil && !{ if case .text = v { return true }; return false }() ? v.description : quoteLiteral(v.description))
            let model = TableGridModel(td: ctd)
            let grid = GridRepresentable(model: model, version: 0, hiddenColumns: [r.childField], rowMarkers: true).frame(width: 560, height: 190)
            let pop = NSPopover(); pop.behavior = .transient; pop.contentViewController = NSHostingController(rootView: grid); pop.contentSize = NSSize(width: 560, height: 190)
            pop.show(relativeTo: rect, of: anchor, preferredEdge: .maxX)
        }
        if rels.count == 1 { open(rels[0]) }
        else if let w = anchor.window { AccessMenuController.shared.show(rels.map { r in MenuEntry(title: r.childTable, icon: "tablecells", action: { open(r) }) }, topLeft: NSEvent.mouseLocation, minWidth: 160); _ = w }
    }
    /// "Click to Add": choose a data type to append a new field, like Access.
    func clickToAdd(_ anchor: NSView) {
        let types = [("Short Text", "textformat"), ("Long Text", "text.alignleft"), ("Number", "number"), ("Currency", "dollarsign"), ("Date & Time", "calendar"), ("Yes/No", "checkmark.square"), ("Hyperlink", "link"), ("Attachment", "paperclip")]
        var m: [MenuEntry] = [.header("Click to Add")]
        for (t, ic) in types { m.append(MenuEntry(title: t, icon: ic, action: { addField(t) })) }
        if let w = anchor.window { let r = w.convertToScreen(anchor.convert(anchor.bounds, to: nil)); AccessMenuController.shared.show(m, topLeft: NSPoint(x: NSEvent.mouseLocation.x - 20, y: r.minY), minWidth: 190) }
    }
    var findBar: some View {
        HStack { Text("Find:"); TextField("", text: $findText, onCommit: { vm.applySearch(findText) }).frame(width: 220); Button("Find") { vm.applySearch(findText) }
            Button("Clear") { findText = ""; vm.applySearch("") }; Button("Close") { showFind = false; vm.applySearch("") }; Spacer() }.padding(6).background(Theme.ribbonBody)
    }

    func goto(_ r: Int) {
        guard let t = vm.coord?.table, vm.model.rowCount > 0 else { return }
        let row = min(max(r, 0), vm.model.rowCount - 1); t.selectRowIndexes([row], byExtendingSelection: false); t.scrollRowToVisible(row)
        vm.selRow = row
    }
    func confirmDelete(_ rows: [Int]) {
        guard !rows.isEmpty else { return }
        app.confirm(unless: AppOptions.confirmRecordDeletions, "Microsoft Access Alternative", "You are about to delete \(rows.count) record(s).\n\nIf you click Yes, you won't be able to undo this Delete operation. Are you sure you want to delete these records?") {
            do { try vm.model.deleteRows(rows); vm.tick += 1 } catch { app.showError(error) }
        }
    }
    func paste(_ rows: [[String]]) {
        let fields = vm.model.td.def.fields.filter { $0.type != .autoNumber && $0.type != .calculated }
        do {
            try vm.project.db.transaction {
                for r in rows { var vals: [String: String] = [:]; for (i, f) in fields.enumerated() where r.indices.contains(i) && !r[i].isEmpty { vals[f.name] = r[i] }
                    try vm.model.td.insert(vals) }
            }
            vm.model.reload(); vm.tick += 1; app.statusText = "Pasted \(rows.count) record(s)"
        } catch { app.showError(error, title: "Paste failed") }
    }

    func syncSelectedField() {
        let fs = vm.model.td.def.fields
        let f = fs.indices.contains(vm.selCol) ? fs[vm.selCol] : nil
        if controller.selectedField != f { controller.selectedField = f; app.objectWillChange.send() }
    }
    /// Applies a change to the selected field's design (table is rebuilt, data preserved) and refreshes.
    func modifyField(_ change: (inout FieldDef) -> Void) {
        var def = vm.model.td.def; guard def.fields.indices.contains(vm.selCol) else { return }
        change(&def.fields[vm.selCol])
        do { try app.project?.alterTable(vm.table, to: def); vm.reload(); syncSelectedField() } catch { app.showError(error) }
    }

    func wire() {
        if let t = vm.coord?.table { NotificationCenter.default.addObserver(forName: NSTableView.columnDidResizeNotification, object: t, queue: .main) { _ in if vm.totalsOn { vm.tick += 1 } } }
        controller.findNext = { spec, fwd in
            let m = vm.model; guard m.count > 0 else { return nil }
            var from = vm.lastFound
            if from == nil, let r = vm.coord?.table?.selectedRow, r >= 0, r < m.count { from = (r, fwd ? -1 : m.td.def.fields.count) }
            guard let hit = FindEngine.next(rows: m.count, cols: m.td.def.fields.count, text: { r, c in let v = m.value(r, c); return v.isNull ? "" : v.description }, from: from, forward: fwd, spec: spec) else { return nil }
            vm.lastFound = hit; goto(hit.row); controller.selectedField = m.td.def.fields[hit.col]; app.objectWillChange.send()
            return "Found in record \(hit.row + 1), field \(m.td.def.fields[hit.col].name)."
        }
        controller.replaceCurrent = { spec, with in
            let m = vm.model; guard let f = vm.lastFound, f.row < m.count, let id = m.rowid(f.row) else { return false }
            let field = m.td.def.fields[f.col]; let v = m.value(f.row, f.col); let old = v.isNull ? "" : v.description
            guard spec.matches(old) else { return false }
            do { try m.td.update(rowid: id, field: field.name, text: spec.replaced(old, with: with)); m.reload(); vm.tick += 1; return true } catch { app.showError(error); return false }
        }
        controller.perform = { cmd in
            DispatchQueue.main.async {
                switch cmd {
                case "sort.asc": vm.model.sortBy(col: vm.selCol, ascending: true); vm.tick += 1
                case "sort.desc": vm.model.sortBy(col: vm.selCol, ascending: false); vm.tick += 1
                case "sort.clear": vm.model.sortBy(col: 0, ascending: nil); vm.tick += 1
                case "filter.selection": if vm.selRow >= 0, vm.selRow < vm.total { vm.filterBySelection(col: vm.selCol, row: vm.selRow, op: "=") } else { app.info("Select a cell first.") }
                case "filter.advanced": showFilter = true
                case "filter.byform": showFilterForm = true
                case "filter.toggle": vm.applyFilter("")
                case "record.new": goto(vm.total)
                case "record.delete": vm.coord?.deleteSelected()
                case "record.refresh": vm.reload()
                case "record.totals": vm.totalsOn.toggle(); vm.tick += 1
                case let f where f.hasPrefix("ds.freeze:"): vm.freeze(upTo: Int(f.dropFirst(10)) ?? 0)
                case "ds.unfreeze": vm.unfreeze()
                case "ds.condfmt": showRules = true
                case "ds.rowheight":
                    if let t = promptText("Row Height", "Row height in points (blank = standard):", initial: vm.rowHeight.map { String(Int($0)) } ?? ""), true { vm.rowHeight = Double(t).map { CGFloat(min(max($0, 14), 120)) }; vm.tick += 1; vm.persistLayout() }
                case "spell": spellCheck()
                case let t where t.hasPrefix("field.type:"): if let ft = FieldType(rawValue: String(t.dropFirst(11))) { modifyField { $0.type = ft; if ft == .calculated && $0.calculation.isEmpty { $0.calculation = "1" } } }
                case let t where t.hasPrefix("field.format:"): modifyField { f in let v = String(t.dropFirst(13)); if v == "Currency" { f.type = .currency; f.format = "" } else { f.format = v } }
                case "field.required": modifyField { $0.required.toggle() }
                case "field.unique": modifyField { $0.unique.toggle() }
                case "field.indexed": modifyField { $0.indexed.toggle() }
                case "field.rename": renameField()
                case "field.default": if let f = controller.selectedField, let v = promptText("Default Value", "SQL literal or expression, e.g. 'US' or 0 (empty = none):", initial: f.defaultValue) { modifyField { $0.defaultValue = v } }
                case "field.size": if let f = controller.selectedField, let v = promptText("Field Size", "Maximum characters (1–255):", initial: String(f.maxLength)), let n = Int(v), n > 0, n <= 255 { modifyField { $0.maxLength = n } }
                case "field.desc": if let f = controller.selectedField, let v = promptText("Description", "Description of '\(f.name)':", initial: f.description) { modifyField { $0.description = v } }
                case "field.expr": if let f = controller.selectedField, let v = promptText("Modify Expression", "SQL expression for the calculated field:", initial: f.calculation) { modifyField { $0.calculation = v } }
                case "field.rule": if let f = controller.selectedField, let v = promptText("Field Validation Rule", "Condition that must be true, e.g.  \(f.name) > 0  (empty = none):", initial: f.validationRule) { modifyField { $0.validationRule = v } }
                case "field.rulemsg": if let f = controller.selectedField, let v = promptText("Field Validation Message", "Message shown when the rule is violated:", initial: f.validationText) { modifyField { $0.validationText = v } }
                case "fmt.bold": vm.bold.toggle(); vm.tick += 1; vm.persistLayout()
                case "fmt.alt": vm.altRows.toggle(); vm.tick += 1; vm.persistLayout()
                case let c where c.hasPrefix("fmt.altcolor:"): vm.altColor = String(c.dropFirst(13)); vm.altRows = true; vm.tick += 1; vm.persistLayout()
                case "fmt.grid": vm.gridlines.toggle(); vm.tick += 1; vm.persistLayout()
                case let z where z.hasPrefix("fmt.size:"): vm.fontSize = CGFloat(Double(z.dropFirst(9)) ?? 12); vm.tick += 1; vm.persistLayout()
                case "select.all": vm.coord?.table?.selectAll(nil)
                case "copy": vm.coord?.copySelection()
                case "cut": vm.coord?.copySelection(); vm.coord?.clearSelectedCells()
                case "paste": vm.coord?.paste()
                case "find": showFind.toggle()
                case let s where s.hasPrefix("filter:"): vm.applyFilter(String(s.dropFirst(7)))
                case let s where s.hasPrefix("goto:"):
                    switch s.dropFirst(5) { case "First": goto(0); case "Last": goto(vm.total - 1); case "Next": goto(vm.selRow + 1); case "Previous": goto(vm.selRow - 1); case "New": goto(vm.total); default: break }
                case let s where s.hasPrefix("field.add:"): addField(String(s.dropFirst(10)))
                case "field.delete": deleteField()
                case "field.rename": renameField()
                default: break
                }
            }
        }
    }

    func addField(_ kind: String) {
        let map: [String: FieldType] = ["Short Text": .shortText, "Long Text": .longText, "Number": .double, "Currency": .currency, "Date & Time": .dateTime, "Yes/No": .boolean, "Hyperlink": .hyperlink, "Attachment": .attachment, "Calculated": .calculated]
        guard let t = map[kind], let name = promptText("Add \(kind) field", "Field name:", initial: "Field\(vm.model.td.def.fields.count + 1)"), !name.isEmpty else { return }
        var def = vm.model.td.def
        var nf = FieldDef(name: name, type: t)
        if t == .calculated { guard let e = promptText("Calculated Field", "SQL expression, e.g.  Quantity * 2 :", initial: ""), !e.isEmpty else { return }; nf.calculation = e }
        def.fields.append(nf)
        do { try app.project?.alterTable(vm.table, to: def); vm.reload() } catch { app.showError(error) }
    }
    /// Access's Insert Field: a new Short Text field placed before the selected one.
    func insertField(at ci: Int) {
        guard let p = app.project else { return }
        var def = vm.model.td.def; var n = 1; while def.fields.contains(where: { $0.name.caseInsensitiveCompare("Field\(n)") == .orderedSame }) { n += 1 }
        def.fields.insert(FieldDef(name: "Field\(n)", type: .shortText), at: max(0, min(ci, def.fields.count)))
        do { try p.alterTable(vm.table, to: def); vm.reload(); vm.version += 1 } catch { app.showError(error) }
    }
    func deleteField() {
        let fields = vm.model.td.def.fields; guard fields.indices.contains(vm.selCol), fields.count > 1 else { app.info("A table needs at least one field."); return }
        let f = fields[vm.selCol]
        app.confirm("Delete Field", "Delete field '\(f.name)' and all of its data? You can't undo this.", ok: "Delete") {
            var def = vm.model.td.def; def.fields.remove(at: vm.selCol)
            do { try app.project?.alterTable(vm.table, to: def); vm.reload() } catch { app.showError(error) }
        }
    }
    func renameField() {
        let fields = vm.model.td.def.fields; guard fields.indices.contains(vm.selCol) else { return }
        let old = fields[vm.selCol].name
        guard let n = promptText("Rename Field", initial: old), !n.isEmpty, n != old else { return }
        var def = vm.model.td.def; def.fields[vm.selCol].name = n
        do { try app.project?.alterTable(vm.table, to: def, renames: [old: n]); vm.reload() } catch { app.showError(error) }
    }
}

struct FilterSheet: View {
    @ObservedObject var vm: DatasheetVM
    @Binding var isPresented: Bool
    @State private var text = ""
    @State private var error = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Advanced Filter").font(.headline)
            Text("Enter a condition, e.g.  [Total] > 100 And [Country] = \"UK\"  or  Like \"A*\"  (Access or SQL syntax)").font(.caption).foregroundColor(.secondary)
            TextEditor(text: $text).font(.system(.body, design: .monospaced)).frame(width: 440, height: 90).border(Theme.ribbonBorder)
            Text("Fields: " + vm.model.td.def.fields.map(\.name).joined(separator: ", ")).font(.caption).foregroundColor(.secondary)
            if !error.isEmpty { Text(error).foregroundColor(.red).font(.caption) }
            HStack { Spacer(); Button("Cancel") { isPresented = false }
                Button("Apply Filter") {
                    vm.applyFilter(text)
                    if (try? vm.model.td.count()) == nil { error = "Invalid filter expression."; vm.applyFilter("") } else { isPresented = false }
                }.keyboardShortcut(.defaultAction) }
        }.padding(16).onAppear { text = vm.filterText }
    }
}



/// Filter by Form: type criteria under the fields; all filled-in cells must match (Access: `>5`, `Like "A*"`, `"UK" Or "US"`, Is Null …).
struct FilterByFormSheet: View {
    @ObservedObject var vm: DatasheetVM
    @Binding var isPresented: Bool
    @State private var values: [String: String] = [:]
    @State private var error = ""
    var fields: [FieldDef] { vm.model.td.def.fields.filter { $0.type != .blob && $0.type != .attachment } }
    func build() -> String {
        fields.compactMap { f in let t = (values[f.name] ?? "").trimmingCharacters(in: .whitespaces); return t.isEmpty ? nil : AccessSQL.criteria(field: f.name, text: t) }.joined(separator: " AND ")
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Filter by Form").font(.headline)
            Text("Type a value or criteria under any field. Examples: Canada   >100   Like \"A*\"   Between 1 And 5   Is Null").font(.caption).foregroundColor(.secondary)
            ScrollView { VStack(spacing: 4) {
                ForEach(fields, id: \.name) { f in
                    HStack { Text(f.name).font(.system(size: 12)).frame(width: 130, alignment: .trailing)
                        TextField("", text: Binding(get: { values[f.name] ?? "" }, set: { values[f.name] = $0 })).textFieldStyle(.roundedBorder) }
                }
            } }.frame(width: 420, height: 240)
            if !error.isEmpty { Text(error).foregroundColor(.red).font(.caption) }
            HStack { Button("Clear") { values = [:] }; Spacer(); Button("Cancel") { isPresented = false }
                Button("Apply Filter") {
                    vm.applyFilter(build())
                    if (try? vm.model.td.count()) == nil { error = "That criteria is not valid for these fields."; vm.applyFilter("") } else { isPresented = false }
                }.keyboardShortcut(.defaultAction) }
        }.padding(14)
    }
}


/// Home ▸ Conditional Formatting for a datasheet: rules are saved in the database and evaluated by SQLite with the table's own fields.
struct DatasheetRulesSheet: View {
    @ObservedObject var vm: DatasheetVM
    @Binding var isPresented: Bool
    @EnvironmentObject var app: AppState
    @State private var rules: [DatasheetRule] = []
    @State private var error = ""
    var table: String { vm.model.td.table }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Conditional Formatting Rules — \(table)").font(.headline)
            Text("The first rule that is true for a record applies. Expressions use field names, e.g.  [UnitPrice] > 50   or   IsNull([Email])   or   [Country] = \"UK\".").font(.caption).foregroundColor(.secondary)
            ScrollView { VStack(spacing: 6) {
                ForEach($rules) { $r in
                    HStack(spacing: 6) {
                        AccessPicker(selection: $r.field, options: [("(whole row)", "")] + vm.model.td.def.fields.map { ($0.name, $0.name) }, width: 130)
                        TextField("Expression", text: $r.expression).textFieldStyle(.roundedBorder).frame(width: 210)
                        ColorPicker("Text", selection: Binding(get: { Color(hexString: r.foreColor) }, set: { r.foreColor = $0.hexString() })).labelsHidden()
                        Toggle("Fill", isOn: Binding(get: { !r.backColor.isEmpty }, set: { r.backColor = $0 ? "#FFF2CC" : "" })).toggleStyle(.checkbox)
                        if !r.backColor.isEmpty { ColorPicker("Fill", selection: Binding(get: { Color(hexString: r.backColor) }, set: { r.backColor = $0.hexString() })).labelsHidden() }
                        Toggle("Bold", isOn: $r.bold).toggleStyle(.checkbox)
                        Button { rules.removeAll { $0.id == r.id } } label: { Image(systemName: "xmark.circle") }.buttonStyle(.plain)
                    }
                }
            } }.frame(width: 640, height: 200)
            if !error.isEmpty { Text(error).foregroundColor(.red).font(.caption) }
            HStack { Button("Add Rule") { rules.append(DatasheetRule()) }; Spacer(); Button("Cancel") { isPresented = false }
                Button("OK") {
                    do { try app.project?.setDatasheetRules(table, rules)
                        vm.model.reload(); vm.tick += 1; vm.version += 1; isPresented = false } catch { self.error = "\(error)" }
                }.keyboardShortcut(.defaultAction) }
        }.padding(14).onAppear { rules = app.project?.datasheetRules(table) ?? [] }
    }
}
