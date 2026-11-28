import SwiftUI
import AppKit
import AccessKit

enum ValueFormat {
    static func display(_ v: DBValue, _ f: FieldDef) -> String {
        if v.isNull { return "" }
        switch f.type {
        case .boolean: return v.intValue == 0 ? "☐" : "☑"
        case .currency:
            guard let d = v.doubleValue else { return v.description }
            if let t = f.displayNumber(v) { return t }
            let nf = NumberFormatter(); nf.numberStyle = .currency; nf.currencySymbol = "$"; return nf.string(from: NSNumber(value: d)) ?? v.description
        case .decimal, .single, .double:
            guard let d = v.doubleValue else { return v.description }
            if let t = f.displayNumber(v) { return t }
            switch f.format.lowercased() {
            case "fixed": return String(format: "%.2f", d)
            case "standard": let nf = NumberFormatter(); nf.numberStyle = .decimal; nf.minimumFractionDigits = 2; nf.maximumFractionDigits = 2; return nf.string(from: NSNumber(value: d)) ?? v.description
            case "percent": return String(format: "%.2f%%", d * 100)
            case "scientific": return String(format: "%.2E", d)
            default: return v.description
            }
        case .dateTime:
            let s = v.description
            switch f.format.lowercased() {
            case "short date", "long date", "medium date":
                let i = DateFormatter(); i.locale = Locale(identifier: "en_US_POSIX"); i.dateFormat = s.count > 10 ? "yyyy-MM-dd HH:mm:ss" : "yyyy-MM-dd"
                guard let d = i.date(from: s) else { return s }
                let o = DateFormatter(); o.dateStyle = f.format.lowercased() == "long date" ? .long : (f.format.lowercased() == "medium date" ? .medium : .short); return o.string(from: d)
            default: return s
            }
        case .hyperlink: return Hyperlink.parse(v.description).display
        case .longText, .shortText: return f.format == ">" ? v.description.uppercased() : (f.format == "<" ? v.description.lowercased() : v.description)
        case .blob, .attachment: if case .blob(let d) = v { return AttachmentCodec.describe(d) }; return v.description
        default: return v.description
        }
    }
}

protocol GridModel: AnyObject {
    var columnTitles: [String] { get }
    var rowCount: Int { get }
    var editable: Bool { get }
    func cell(_ row: Int, _ col: Int) -> String
    func isBool(_ col: Int) -> Bool
    func isNumeric(_ col: Int) -> Bool
    func isLink(_ col: Int) -> Bool
    func rawText(_ row: Int, _ col: Int) -> String
    func set(row: Int, col: Int, text: String) throws
    func sortBy(col: Int, ascending: Bool?)
    func isNewRow(_ row: Int) -> Bool
    var hasSubdatasheet: Bool { get }
    /// Lookup fields: the list to choose from (and whether typing is limited to it).
    func lookup(_ col: Int) -> (options: [LookupOption], limit: Bool)?
    /// Conditional formatting for a cell (Home ▸ Conditional Formatting).
    func cellStyle(_ row: Int, _ col: Int) -> DatasheetRule?
    /// Attachment/OLE cells: current bytes and a way to replace them.
    func blobValue(_ row: Int, _ col: Int) -> Data?
    func setBlob(row: Int, col: Int, data: Data?) throws
    func isAttachment(_ col: Int) -> Bool
    func isDate(_ col: Int) -> Bool
}
extension GridModel { func isDate(_ col: Int) -> Bool { false }; func blobValue(_ row: Int, _ col: Int) -> Data? { nil }; func setBlob(row: Int, col: Int, data: Data?) throws {}; func isAttachment(_ col: Int) -> Bool { false }; func cellStyle(_ row: Int, _ col: Int) -> DatasheetRule? { nil };  var hasSubdatasheet: Bool { false }; func lookup(_ col: Int) -> (options: [LookupOption], limit: Bool)? { nil } }

/// Lazy, chunk-cached model over a table (handles 100k+ rows).
final class TableGridModel: GridModel {
    let td: TableData
    private let chunkSize = 400
    private var cache: [Int: (ids: [Int64], rows: [[DBValue]])] = [:]
    private(set) var count = 0
    var onEdit: ((Int64, String, String) -> Void)?   // for undo (rowid, field, old text)

    init(td: TableData) { self.td = td; reload() }
    func isAttachment(_ col: Int) -> Bool { [.attachment, .blob].contains(td.def.fields[col].type) }
    func isDate(_ col: Int) -> Bool { td.def.fields[col].type == .dateTime }
    func blobValue(_ row: Int, _ col: Int) -> Data? { if case .blob(let d) = value(row, col) { return d }; return nil }
    func setBlob(row: Int, col: Int, data: Data?) throws {
        guard let id = rowid(row) else { return }
        try td.updateBlob(rowid: id, field: td.def.fields[col].name, data: data); cache[row / chunkSize] = nil
    }
    var rules: [DatasheetRule] = []
    private var ruleHits: [Int64: [Bool]] = [:]
    func cellStyle(_ row: Int, _ col: Int) -> DatasheetRule? {
        guard !rules.isEmpty, let id = rowid(row), let hits = ruleHits[id] else { return nil }
        let name = td.def.fields[col].name
        for (i, r) in rules.enumerated() where hits.indices.contains(i) && hits[i] && (r.field.isEmpty || r.field.caseInsensitiveCompare(name) == .orderedSame) { return r }
        return nil
    }
    private var lookups: [Int: (options: [LookupOption], limit: Bool, map: [String: String])] = [:]
    func reload() {
        cache = [:]; count = (try? td.count()) ?? 0; ruleHits = [:]; rules = td.project.datasheetRules(td.table)
        lookups = [:]
        for (i, f) in td.def.fields.enumerated() where !f.lookupSource.isEmpty && f.type != .calculated {
            let o = td.project.lookupOptions(f); if o.isEmpty { continue }
            lookups[i] = (o, f.limitToList, Dictionary(o.map { ($0.value, $0.display) }, uniquingKeysWith: { a, _ in a }))
        }
    }
    func lookup(_ col: Int) -> (options: [LookupOption], limit: Bool)? { lookups[col].map { ($0.options, $0.limit) } }
    var columnTitles: [String] { td.def.fields.map { $0.caption.isEmpty ? $0.name : $0.caption } }
    var rowCount: Int { count + (editable ? 1 : 0) }
    var editable: Bool { td.linked == nil || td.linked?.writable == true }
    var children: [Relationship] { ((try? td.project.relationships()) ?? []).filter { $0.parentTable == td.table && $0.childTable != td.table } }
    var hasSubdatasheet: Bool { !children.isEmpty }
    func isNewRow(_ row: Int) -> Bool { row >= count }
    func chunk(_ i: Int) -> (ids: [Int64], rows: [[DBValue]]) {
        if let c = cache[i] { return c }
        let c = (try? td.fetch(offset: i * chunkSize, limit: chunkSize)) ?? ([], [])
        cache[i] = c; if cache.count > 40 { cache = cache.filter { abs($0.key - i) < 6 } }
        if !rules.isEmpty { for (k, v) in td.project.evaluateDatasheetRules(td.table, rules: rules, rowids: c.0) { ruleHits[k] = v } }
        return c
    }
    func rowid(_ row: Int) -> Int64? { guard row < count else { return nil }; let c = chunk(row / chunkSize); let i = row % chunkSize; return c.ids.indices.contains(i) ? c.ids[i] : nil }
    func value(_ row: Int, _ col: Int) -> DBValue { guard row < count else { return .null }; let c = chunk(row / chunkSize); let i = row % chunkSize; return c.rows.indices.contains(i) ? c.rows[i][col] : .null }
    func cell(_ row: Int, _ col: Int) -> String {
        guard row < count else { return "" }
        let v = value(row, col)
        if let l = lookups[col], !v.isNull { return l.map[v.description] ?? v.description }
        return ValueFormat.display(v, td.def.fields[col])
    }
    func rawText(_ row: Int, _ col: Int) -> String { let v = value(row, col); if td.def.fields[col].type == .boolean { return v.isNull ? "" : (v.intValue == 0 ? "No" : "Yes") }; return v.description }
    func isBool(_ col: Int) -> Bool { td.def.fields[col].type == .boolean }
    func isNumeric(_ col: Int) -> Bool { td.def.fields[col].type.isNumeric }
    func isLink(_ col: Int) -> Bool { td.def.fields[col].type == .hyperlink }
    func set(row: Int, col: Int, text: String) throws {
        let f = td.def.fields[col]
        if row >= count { _ = try td.insert([f.name: text]); reload(); return }
        guard let id = rowid(row) else { return }
        let old = rawText(row, col)
        try td.update(rowid: id, field: f.name, text: text)
        onEdit?(id, f.name, old)
        cache[row / chunkSize] = nil
    }
    func sortBy(col: Int, ascending: Bool?) {
        if let a = ascending { td.sorts = [SortSpec(field: td.def.fields[col].name, ascending: a)] } else { td.sorts = [] }
        reload()
    }
    func deleteRows(_ rows: [Int]) throws { try td.delete(rowids: rows.compactMap { rowid($0) }); reload() }
}

/// Read-only model over a query result.
final class ResultGridModel: GridModel {
    var result: QueryResult; var order: [Int]
    init(_ r: QueryResult) { result = r; order = Array(r.rows.indices) }
    var columnTitles: [String] { result.columns }
    var rowCount: Int { result.rows.count }
    var editable: Bool { false }
    func isNewRow(_ row: Int) -> Bool { false }
    func cell(_ row: Int, _ col: Int) -> String { result.rows[order[row]][col].description }
    func rawText(_ row: Int, _ col: Int) -> String { cell(row, col) }
    func isBool(_ col: Int) -> Bool { false }
    func isLink(_ col: Int) -> Bool { false }
    func isNumeric(_ col: Int) -> Bool { result.rows.prefix(50).contains { $0[col].doubleValue != nil && !($0[col].description.isEmpty) && { if case .text = $0[col] { return false }; return true }($0) } }
    func set(row: Int, col: Int, text: String) throws {}
    func sortBy(col: Int, ascending: Bool?) {
        guard let a = ascending else { order = Array(result.rows.indices); return }
        order.sort { l, r in
            let x = result.rows[l][col], y = result.rows[r][col]
            if let dx = x.doubleValue, let dy = y.doubleValue, !x.isNull, !y.isNull { return a ? dx < dy : dx > dy }
            return a ? x.description.localizedCaseInsensitiveCompare(y.description) == .orderedAscending : x.description.localizedCaseInsensitiveCompare(y.description) == .orderedDescending
        }
    }
}

/// Access-style column header: white, left-aligned text, ▾ arrow, yellow when it is the selected column.
/// NOTE: NSCell copies are raw ivar copies, so this class must hold only plain value types / unmanaged references
/// (a Swift closure or weak ref here is over-released when AppKit copies/destroys the cell).
final class AccessHeaderCell: NSTableHeaderCell {
    var coord: Unmanaged<GridCoordinator>?
    var colIndex = -1
    var showArrow = true
    var italic = false
    var isSelectedColumn: Bool { guard colIndex >= 0, let c = coord?.takeUnretainedValue() else { return false }; return c.currentCol == colIndex && c.model.editable }
    override func draw(withFrame f: NSRect, in v: NSView) {
        (isSelectedColumn ? Theme.ns(0xFFE367) : Theme.ns(0xDFE3E8)).setFill(); f.fill()
        Theme.ns(0xD4D4D4).setFill()
        NSRect(x: f.maxX - 1, y: f.minY, width: 1, height: f.height).fill(); NSRect(x: f.minX, y: f.maxY - 1, width: f.width, height: 1).fill()
        let font = italic ? NSFontManager.shared.convert(NSFont.systemFont(ofSize: 12), toHaveTrait: .italicFontMask) : NSFont.systemFont(ofSize: 12)
        let a: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: Theme.ns(0x242424)]
        let str = NSAttributedString(string: stringValue, attributes: a); let sz = str.size()
        let room = f.width - (showArrow ? 22 : 8); str.draw(at: NSPoint(x: f.minX + 4 + max(0, (room - sz.width) / 2), y: f.minY + (f.height - sz.height) / 2))
        if showArrow {
            let p = NSBezierPath(); let cx = f.maxX - 12, cy = f.midY
            p.move(to: NSPoint(x: cx - 3.5, y: cy - 1.5)); p.line(to: NSPoint(x: cx + 3.5, y: cy - 1.5)); p.line(to: NSPoint(x: cx, y: cy + 2.5)); p.close()
            Theme.ns(0x505050).setFill(); p.fill()
        }
    }
}

/// Alternating rows and the Access blue selection band.
final class AccessRowView: NSTableRowView {
    var alt = false
    var altHex = "#F4F4F4"
    override var isEmphasized: Bool { get { true } set {} }
    /// Stripes and the selection band stop at the last column; whatever is to the right stays plain white.
    var dataRect: (NSRect) -> NSRect { { r in guard let t = self.superview as? GridTableView else { return r }; return r.intersection(NSRect(x: 0, y: r.minY, width: t.dataWidth, height: r.height)) } }
    override func drawBackground(in r: NSRect) { NSColor.white.setFill(); r.fill(); (alt ? (NSColor(hexString: altHex) ?? Theme.ns(0xF4F4F4)) : NSColor.white).setFill(); dataRect(r).fill() }
    override func drawSelection(in r: NSRect) { Theme.ns(0xA5CFEF).setFill(); dataRect(r).fill() }
    override func drawSeparator(in r: NSRect) { super.drawSeparator(in: dataRect(r)) }
}

final class AccessHeaderView: NSTableHeaderView {
    var onRightClick: ((Int) -> Void)?
    override func rightMouseDown(with e: NSEvent) { onRightClick?(column(at: convert(e.locationInWindow, from: nil))) }
}

final class GridTableView: NSTableView {
    var onDelete: (() -> Void)?; var onCopy: (() -> Void)?; var onPaste: (() -> Void)?; var onCut: (() -> Void)?
    var menuProvider: ((Int, Int) -> [MenuEntry])?
    var dataWidth: CGFloat { tableColumns.reduce(0) { $0 + $1.width + intercellSpacing.width } }
    override func drawGrid(inClipRect r: NSRect) { super.drawGrid(inClipRect: r.intersection(NSRect(x: 0, y: r.minY, width: dataWidth, height: r.height))) }
    /// Access datasheet shortcuts (⌘ stands for Ctrl): ⌘; date, ⇧⌘; time, ⌘' copy from the record above, ⌘+ new record, ⌘- delete record, F2 edit cell.
    var onShortcut: ((String) -> Bool)?
    override func keyDown(with e: NSEvent) {
        let cmd = e.modifierFlags.contains(.command), shift = e.modifierFlags.contains(.shift), ch = e.charactersIgnoringModifiers ?? ""
        if currentEditor() == nil || e.keyCode == 120 {
            var tag: String? = nil
            if e.keyCode == 120 { tag = shift ? "zoom" : "f2" }
            else if cmd, ch == ";" { tag = shift ? "time" : "date" } else if cmd, ch == ":" { tag = "time" }
            else if cmd, ch == "'" { tag = "above" } else if cmd, ch == "+" || (cmd && shift && ch == "=") || (cmd && ch == "=") { tag = "new" } else if cmd, ch == "-" { tag = "delete" }
            if let t = tag, onShortcut?(t) == true { return }
        }
        if e.keyCode == 51 || e.keyCode == 117, selectedRowIndexes.count > 0, currentEditor() == nil { onDelete?(); return }
        super.keyDown(with: e)
    }
    @objc func copy(_ sender: Any?) { onCopy?() }
    @objc func cut(_ sender: Any?) { onCut?() }
    @objc func paste(_ sender: Any?) { onPaste?() }
    override func menu(for event: NSEvent) -> NSMenu? { nil }
    override func rightMouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil); let r = row(at: p), c = column(at: p)
        if r >= 0, !selectedRowIndexes.contains(r) { selectRowIndexes([r], byExtendingSelection: false) }
        if let items = menuProvider?(r, c), !items.isEmpty { AccessMenuController.shared.show(items, topLeft: NSEvent.mouseLocation) }
    }
}

struct GridRepresentable: NSViewRepresentable {
    let model: GridModel
    var version: Int
    var onSelect: (Int, Int) -> Void = { _, _ in }
    var onError: (Error) -> Void = { _ in }
    var hiddenColumns: Set<String> = []
    var fontSize: CGFloat = 12
    var bold = false
    var altRows = true
    var altColor = "#F4F4F4"
    var gridlines = true
    var addColumn = false
    var onClickToAdd: ((NSView) -> Void)? = nil
    var coordinatorHook: ((GridCoordinator) -> Void)? = nil
    var rowMarkers = true
    var rowHeight: CGFloat? = nil          // Records ▸ More ▸ Row Height
    var showVScroll = true, showHScroll = true      // frozen-columns split uses two tables
    var savedWidths: [String: Double] = [:]          // restored datasheet layout
    var savedHidden: Set<String> = []

    func makeCoordinator() -> GridCoordinator { GridCoordinator() }
    func makeNSView(context: Context) -> NSScrollView {
        let sv = NSScrollView(); sv.hasVerticalScroller = showVScroll; sv.hasHorizontalScroller = showHScroll; sv.borderType = .noBorder
        let tv = GridTableView(); tv.allowsMultipleSelection = true; tv.allowsColumnReordering = true; tv.allowsColumnResizing = true
        tv.rowHeight = 18; tv.intercellSpacing = NSSize(width: 1, height: 1); tv.gridStyleMask = [.solidVerticalGridLineMask, .solidHorizontalGridLineMask]
        tv.gridColor = Theme.ns(0xDADADA); tv.usesAlternatingRowBackgroundColors = false; tv.backgroundColor = .white
        tv.columnAutoresizingStyle = .noColumnAutoresizing; tv.allowsColumnSelection = false; tv.focusRingType = .none
        let hv = AccessHeaderView(frame: NSRect(x: 0, y: 0, width: 100, height: 24)); tv.headerView = hv
        tv.selectionHighlightStyle = .regular
        let c = context.coordinator; GridCoordinator.last = c; c.parent = self; c.table = tv; tv.dataSource = c; tv.delegate = c; tv.target = c; tv.action = #selector(GridCoordinator.clicked)
        tv.onShortcut = { [weak c] in c?.shortcut($0) ?? false }; tv.onDelete = { [weak c] in c?.deleteSelected() }; tv.onCopy = { [weak c] in c?.copySelection() }; tv.onPaste = { [weak c] in c?.paste() }; tv.onCut = { [weak c] in c?.copySelection(); c?.clearSelectedCells() }
        tv.menuProvider = { [weak c] r, col in c?.contextEntries(r, col) ?? [] }
        hv.onRightClick = { [weak c] col in c?.headerMenu(col) }
        sv.documentView = tv; c.parent = self; c.rebuildColumns(); coordinatorHook?(c)
        return sv
    }
    func updateNSView(_ sv: NSScrollView, context: Context) {
        let c = context.coordinator; c.parent = self
        if c.builtVersion != version { c.builtVersion = version; c.rebuildColumns() }
        c.applyStyle()
        if let t = c.table {
            let keep = t.selectedRowIndexes.filteredIndexSet { $0 < c.model.rowCount }      // reloadData() drops the selection
            t.reloadData()
            if !keep.isEmpty { c.restoring = true; t.selectRowIndexes(keep, byExtendingSelection: false); c.restoring = false }
        }
    }
}

final class GridCoordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    nonisolated(unsafe) static weak var last: GridCoordinator?      // automation hook target (--lookup-pick)
    /// Frozen columns: the two tables of a split datasheet stay aligned (vertical scroll and row selection).
    weak var peer: GridCoordinator?
    var syncing = false
    var restoring = false     // selection re-applied after reloadData: no UI feedback
    var onResize: (() -> Void)?
    private var scrollObserver: NSObjectProtocol?
    func linkScroll() {
        guard let clip = table?.enclosingScrollView?.contentView else { return }
        clip.postsBoundsChangedNotifications = true
        if let o = scrollObserver { NotificationCenter.default.removeObserver(o) }
        scrollObserver = NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: clip, queue: .main) { [weak self] _ in
            guard let self = self, !self.syncing, let pc = self.peer?.table?.enclosingScrollView?.contentView else { return }
            let y = clip.bounds.origin.y; if abs(pc.bounds.origin.y - y) > 0.5 {
                self.peer?.syncing = true; pc.scroll(to: NSPoint(x: pc.bounds.origin.x, y: y)); pc.enclosingScrollView?.reflectScrolledClipView(pc); self.peer?.syncing = false }
        }
    }
    var onLayoutChange: (() -> Void)?
    func tableViewColumnDidResize(_ n: Notification) { onResize?(); onLayoutChange?() }
    /// Automation: choose a Lookup list item for a cell exactly as the dropdown would.
    /// Datasheet keyboard shortcuts; returns true when handled.
    func shortcut(_ tag: String) -> Bool {
        guard let t = table, model.editable else { return false }
        let row = t.selectedRow, col = currentCol
        switch tag {
        case "date", "time":
            guard row >= 0, col < model.columnTitles.count else { return false }
            let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = tag == "date" ? "yyyy-MM-dd" : "HH:mm:ss"
            commit(row: row, col: col, text: f.string(from: Date())); return true
        case "above":
            guard row > 0, !model.isNewRow(row - 1) || true else { return false }
            commit(row: row, col: col, text: model.rawText(row - 1, col)); return true
        case "new": if model.rowCount > 0 { let r = model.rowCount - 1; t.selectRowIndexes([r], byExtendingSelection: false); t.scrollRowToVisible(r) }; return true
        case "delete": if row >= 0, !model.isNewRow(row) { onDeleteRows?([row]); return true }; return false
        case "zoom": guard row >= 0, !model.isNewRow(row), !model.isBool(col), !model.isAttachment(col) else { return false }; zoomBox(row, col); return true
        case "f2":
            guard row >= 0 else { return false }
            if let ci = (0..<t.tableColumns.count).first(where: { colIndex(t.tableColumns[$0]) == col }) { t.editColumn(ci, row: row, with: nil, select: true); return true }
            return false
        default: return false
        }
    }
    func pickLookup(row: Int, col: Int, value: String) {
        guard let l = model.lookup(col), let o = l.options.first(where: { $0.value == value || $0.display == value }) else { return }
        commit(row: row, col: col, text: o.value)
    }
    var parent: GridRepresentable!; weak var table: GridTableView?; var builtVersion = -1
    var currentCol = 0
    var model: GridModel { parent.model }
    var onDeleteRows: (([Int]) -> Void)?
    var onPasteRows: (([[String]]) -> Void)?
    var onSortChanged: (() -> Void)?
    var onFilterSelection: ((Int, Int, String) -> Void)?   // col, row, op
    var onMarkerClick: ((Int, NSRect, NSView) -> Void)?
    var onHeaderAction: ((String, Int) -> Void)?       // "rename"/"delete" with model column index
    private var lastStyle = ""
    var cellFont: NSFont { NSFont.systemFont(ofSize: parent.fontSize, weight: parent.bold ? .bold : .regular) }
    func applyStyle() {
        guard let t = table else { return }
        let key = "\(parent.fontSize)|\(parent.bold)|\(parent.altRows)|\(parent.gridlines)|\(parent.altColor)"; if key == lastStyle { return }; lastStyle = key
        t.rowHeight = parent.rowHeight.map { max(12, $0 - 1) } ?? (parent.fontSize * 1.5).rounded()
        t.gridStyleMask = parent.gridlines ? [.solidVerticalGridLineMask, .solidHorizontalGridLineMask] : []
    }

    func rebuildColumns() {
        guard let t = table else { return }
        for c in t.tableColumns { t.removeTableColumn(c) }
        if parent.rowMarkers {
            let m = NSTableColumn(identifier: .init("marker")); m.width = 22; m.minWidth = 22; m.maxWidth = 22; m.resizingMask = []
            let h = AccessHeaderCell(textCell: ""); h.showArrow = false; m.headerCell = h; t.addTableColumn(m)
        }
        for (i, title) in model.columnTitles.enumerated() {
            let c = NSTableColumn(identifier: .init("c\(i)")); c.width = max(96, CGFloat(title.count) * 6.6 + 26); c.minWidth = 40
            let h = AccessHeaderCell(textCell: title); h.coord = Unmanaged.passUnretained(self); h.colIndex = i
            c.headerCell = h; c.isHidden = parent.hiddenColumns.contains(title) || parent.savedHidden.contains(title)
            if let w = parent.savedWidths[title] { c.width = CGFloat(w) }
            c.sortDescriptorPrototype = NSSortDescriptor(key: "c\(i)", ascending: true); t.addTableColumn(c)
        }
        if parent.addColumn {
            let c = NSTableColumn(identifier: .init("add")); c.width = 96; c.minWidth = 80
            let h = AccessHeaderCell(textCell: "Click to Add"); h.showArrow = true; h.italic = true; c.headerCell = h; t.addTableColumn(c)
        }
        t.reloadData()
        if model.editable, t.numberOfRows > 1, t.selectedRow < 0 { t.selectRowIndexes([0], byExtendingSelection: false); parent.onSelect(0, 0) }   // Access selects the first record
    }
    func tableView(_ tv: NSTableView, didClick tc: NSTableColumn) {
        if tc.identifier.rawValue == "add", let h = tv.headerView { parent.onClickToAdd?(h) }
    }
    func tableView(_ tv: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let v = AccessRowView(); v.alt = parent.altRows && row % 2 == 1 && !model.isNewRow(row); v.altHex = parent.altColor; return v
    }
    func colIndex(_ tc: NSTableColumn?) -> Int? { guard let id = tc?.identifier.rawValue, id.hasPrefix("c") else { return nil }; return Int(id.dropFirst()) }

    func numberOfRows(in tableView: NSTableView) -> Int { model.rowCount }
    func tableView(_ tv: NSTableView, viewFor tc: NSTableColumn?, row: Int) -> NSView? {
        guard let tc = tc else { return nil }
        let id = NSUserInterfaceItemIdentifier("cell")
        func field() -> NSTextField {
            (tv.makeView(withIdentifier: id, owner: nil) as? NSTextField) ?? {
                let t = NSTextField(); t.identifier = id; t.isBordered = false; t.drawsBackground = false; t.font = self.cellFont; t.lineBreakMode = .byTruncatingTail; t.cell?.usesSingleLineMode = true; t.delegate = self; return t }()
        }
        if tc.identifier.rawValue == "marker" {
            let f = field(); f.isEditable = false; f.alignment = .center; f.textColor = .secondaryLabelColor
            f.drawsBackground = true; f.backgroundColor = Theme.ns(tv.selectedRow == row ? 0xFFDC61 : 0xDFE3E8)
            f.stringValue = model.isNewRow(row) ? "✱" : (model.hasSubdatasheet ? "⊞" : ""); f.font = NSFont.systemFont(ofSize: 11); return f
        }
        if tc.identifier.rawValue == "add" { let f = field(); f.isEditable = false; f.stringValue = ""; f.drawsBackground = false; return f }
        guard let ci = colIndex(tc) else { return nil }
        if model.isBool(ci) && !model.isNewRow(row) {
            let bid = NSUserInterfaceItemIdentifier("bool")
            let iv = (tv.makeView(withIdentifier: bid, owner: nil) as? NSImageView) ?? { let v = NSImageView(); v.identifier = bid; v.imageAlignment = .alignCenter; v.imageScaling = .scaleProportionallyDown; return v }()
            let on = model.rawText(row, ci).lowercased() == "yes"
            let cfg = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular).applying(NSImage.SymbolConfiguration(paletteColors: [on ? Theme.ns(0x005FB8) : Theme.ns(0x8A8A8A)]))      // palette colours survive the selected-row tint
            iv.image = NSImage(systemSymbolName: on ? "checkmark.square.fill" : "square", accessibilityDescription: nil)?.withSymbolConfiguration(cfg)
            iv.contentTintColor = on ? Theme.ns(0x005FB8) : Theme.ns(0x8A8A8A); return iv
        }
        let f = field(); f.drawsBackground = false; f.font = cellFont
        f.isEditable = model.editable && !(model.lookup(ci)?.limit ?? false)
        let text = model.cell(row, ci)
        if model.isLink(ci) && !text.isEmpty {
            f.attributedStringValue = NSAttributedString(string: text, attributes: [.font: cellFont, .foregroundColor: Theme.ns(0x0563C1), .underlineStyle: NSUnderlineStyle.single.rawValue])
        } else { f.stringValue = text }
        f.alignment = model.isBool(ci) ? .center : (model.isNumeric(ci) ? .right : .left)
        f.textColor = model.isNewRow(row) ? .tertiaryLabelColor : NSColor(srgbRed: 0x24/255, green: 0x24/255, blue: 0x24/255, alpha: 1)
        f.drawsBackground = false
        if let r = model.cellStyle(row, ci) {
            func ns(_ h: String) -> NSColor { var v: UInt64 = 0; Scanner(string: h.replacingOccurrences(of: "#", with: "")).scanHexInt64(&v); return NSColor(srgbRed: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1) }
            f.textColor = ns(r.foreColor); if !r.backColor.isEmpty { f.drawsBackground = true; f.backgroundColor = ns(r.backColor) }
            if r.bold { f.font = NSFont.boldSystemFont(ofSize: cellFont.pointSize) }
        }
        return f
    }
    func tableViewSelectionDidChange(_ n: Notification) {
        guard let t = table, !restoring else { return }
        if !syncing, let p = peer, let pt = p.table, pt.selectedRowIndexes != t.selectedRowIndexes { p.syncing = true; pt.selectRowIndexes(t.selectedRowIndexes, byExtendingSelection: false); p.syncing = false }
        parent.onSelect(t.selectedRow, currentCol)
        t.reloadData(forRowIndexes: IndexSet(integersIn: 0..<t.numberOfRows), columnIndexes: IndexSet(integer: 0)); t.headerView?.needsDisplay = true
    }
    func tableView(_ tv: NSTableView, sortDescriptorsDidChange old: [NSSortDescriptor]) {
        guard let d = tv.sortDescriptors.first, let k = d.key, k.hasPrefix("c"), let ci = Int(k.dropFirst()) else { return }
        model.sortBy(col: ci, ascending: d.ascending); tv.reloadData(); onSortChanged?()
    }
    @objc func clicked() {
        guard let t = table else { return }
        let col = t.clickedColumn, row = t.clickedRow
        if col == 0, row >= 0, parent.rowMarkers, model.hasSubdatasheet, !model.isNewRow(row) { onMarkerClick?(row, t.frameOfCell(atColumn: 0, row: row), t); return }
        if col >= 0, row >= 0, !t.selectedRowIndexes.contains(row), !NSEvent.modifierFlags.contains(.command), !NSEvent.modifierFlags.contains(.shift) { t.selectRowIndexes([row], byExtendingSelection: false) }
        if col >= 0, row >= 0, let ci = colIndex(t.tableColumns[col]) { currentCol = ci; t.headerView?.needsDisplay = true; parent.onSelect(row, ci)
            if model.editable, model.isBool(ci), !model.isNewRow(row) {
                let cur = model.rawText(row, ci).lowercased(); commit(row: row, col: ci, text: cur == "yes" ? "No" : "Yes") }
            else if model.isLink(ci), !model.isNewRow(row), NSApp.currentEvent?.modifierFlags.contains(.command) == true, let u = Hyperlink.url(model.rawText(row, ci)) { NSWorkspace.shared.open(u) }
            else if model.editable, model.isAttachment(ci), !model.isNewRow(row), t.clickedRow == row, NSApp.currentEvent?.clickCount == 2 { attachFile(row, ci) }
            else if model.editable, let l = model.lookup(ci), l.limit || t.clickedRow == row, !l.options.isEmpty {       // Lookup field: choose from the list
                let cur = model.rawText(row, ci)
                let items = l.options.prefix(300).map { o in var e = MenuEntry(title: o.display); e.checked = (o.value == cur); e.action = { [weak self] in self?.commit(row: row, col: ci, text: o.value) }; return e }
                AccessMenuController.shared.show(Array(items), topLeft: NSEvent.mouseLocation) } }
    }
    func controlTextDidEndEditing(_ obj: Notification) {
        guard let f = obj.object as? NSTextField, let t = table else { return }
        let row = t.row(for: f), col = t.column(for: f); guard row >= 0, col >= 0, let ci = colIndex(t.tableColumns[col]) else { return }
        let new = f.stringValue
        if new == model.cell(row, ci) { return }
        commit(row: row, col: ci, text: new)
    }
    func commit(row: Int, col: Int, text: String) {
        do { try model.set(row: row, col: col, text: text) } catch { parent.onError(error) }
        table?.reloadData()
        parent.onSelect(table?.selectedRow ?? -1, col)
    }
    func deleteSelected() { guard let t = table else { return }; onDeleteRows?(t.selectedRowIndexes.filter { !model.isNewRow($0) }) }
    func clearSelectedCells() { guard let t = table, model.editable else { return }; for r in t.selectedRowIndexes where !model.isNewRow(r) { commit(row: r, col: currentCol, text: "") } }
    func selectedText() -> String {
        guard let t = table else { return "" }
        return t.selectedRowIndexes.filter { !model.isNewRow($0) }.map { r in (0..<model.columnTitles.count).map { model.rawText(r, $0) }.joined(separator: "\t") }.joined(separator: "\n")
    }
    func copySelection() { let s = selectedText(); NSPasteboard.general.clearContents(); NSPasteboard.general.setString(s, forType: .string) }
    func paste() {
        guard model.editable, let s = NSPasteboard.general.string(forType: .string), !s.isEmpty else { return }
        onPasteRows?(s.split(whereSeparator: \.isNewline).map { $0.split(separator: "\t", omittingEmptySubsequences: false).map(String.init) })
    }
    /// Right-click on a column header: Access's field menu.
    func headerMenu(_ col: Int) {
        guard let t = table, col >= 0, col < t.tableColumns.count, let ci = colIndex(t.tableColumns[col]) else { return }
        let tc = t.tableColumns[col]
        var m: [MenuEntry] = [
            MenuEntry(title: "Sort A to Z", icon: "arrow.up", action: { [weak self] in self?.model.sortBy(col: ci, ascending: true); t.reloadData(); self?.onSortChanged?() }),
            MenuEntry(title: "Sort Z to A", icon: "arrow.down", action: { [weak self] in self?.model.sortBy(col: ci, ascending: false); t.reloadData(); self?.onSortChanged?() }), .divider,
            MenuEntry(title: "Copy", icon: "doc.on.doc", shortcut: "⌘C", action: { [weak self] in self?.copySelection() }), .divider,
            MenuEntry(title: "Field Width…", icon: "arrow.left.and.right", action: { if let v = promptText("Column Width", "Width in pixels:", initial: String(Int(tc.width))), let w = Double(v), w >= 10 { tc.width = CGFloat(w) } }),
            MenuEntry(title: "Hide Fields", icon: "eye.slash", action: { [weak self] in tc.isHidden = true; self?.onLayoutChange?() }),
            MenuEntry(title: "Freeze Fields", icon: "pin", action: { [weak self] in self?.onHeaderAction?("freeze", ci) }),
            MenuEntry(title: "Unfreeze All Fields", icon: "pin.slash", action: { [weak self] in self?.onHeaderAction?("unfreeze", ci) }),
        ]
        let hidden = t.tableColumns.filter { $0.isHidden && $0.identifier.rawValue.hasPrefix("c") }
        m.append(MenuEntry(title: "Unhide Fields…", icon: "eye", enabled: !hidden.isEmpty, action: { [weak self] in
            AccessMenuController.shared.show(hidden.map { h in MenuEntry(title: h.headerCell.stringValue, action: { h.isHidden = false; self?.table?.reloadData(); self?.onLayoutChange?() }) } + [.divider, MenuEntry(title: "Unhide All", action: { hidden.forEach { $0.isHidden = false } })], topLeft: NSEvent.mouseLocation, minWidth: 170) }))
        if model.editable { m += [.divider, MenuEntry(title: "Insert Field", icon: "plus", action: { [weak self] in self?.onHeaderAction?("insert", ci) }), MenuEntry(title: "Rename Field", icon: "pencil", action: { [weak self] in self?.onHeaderAction?("rename", ci) }), MenuEntry(title: "Delete Field", icon: "xmark", tint: Color(hex: 0xC0392B), action: { [weak self] in self?.onHeaderAction?("delete", ci) })] }
        AccessMenuController.shared.show(m, topLeft: NSEvent.mouseLocation, minWidth: 190)
    }

    func contextEntries(_ row: Int, _ col: Int) -> [MenuEntry] {
        var m: [MenuEntry] = []
        if row >= 0, col >= 0, let ci = colIndex(table?.tableColumns[col]) { currentCol = ci; ctxRow = row; ctxCol = ci
            let v = String(model.cell(row, ci).prefix(20))
            m += [MenuEntry(title: "Equals “\(v)”", icon: "equal", action: { [weak self] in self?.fEq() }), MenuEntry(title: "Does Not Equal “\(v)”", icon: "notequal", action: { [weak self] in self?.fNe() }),
                  MenuEntry(title: "Contains “\(v)”", icon: "text.magnifyingglass", action: { [weak self] in self?.fHas() }), .divider,
                  MenuEntry(title: "Sort A to Z", icon: "arrow.up", action: { [weak self] in self?.sAsc() }), MenuEntry(title: "Sort Z to A", icon: "arrow.down", action: { [weak self] in self?.sDesc() }), .divider]
        }
        if row >= 0, col >= 0, let ci = colIndex(table?.tableColumns[col]), model.isLink(ci), !model.isNewRow(row), let u = Hyperlink.url(model.rawText(row, ci)) {
            m += [.divider, MenuEntry(title: "Open Hyperlink", icon: "link", action: { NSWorkspace.shared.open(u) }), MenuEntry(title: "Copy Hyperlink Address", icon: "doc.on.doc", action: { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(u.absoluteString, forType: .string) }), .divider]
        }
        if row >= 0, col >= 0, let ci = colIndex(table?.tableColumns[col]), model.isAttachment(ci), !model.isNewRow(row) {
            m += [.divider, MenuEntry(title: "Attach File…", icon: "paperclip", enabled: model.editable, action: { [weak self] in self?.attachFile(row, ci) }),
                  MenuEntry(title: "Save Attachment As…", icon: "square.and.arrow.down", enabled: model.blobValue(row, ci) != nil, action: { [weak self] in self?.saveAttachment(row, ci) }),
                  MenuEntry(title: "Remove Attachment", icon: "xmark", enabled: model.editable && model.blobValue(row, ci) != nil, action: { [weak self] in self?.removeAttachment(row, ci) }), .divider]
        }
        if model.editable, row >= 0, col >= 0, let ci = colIndex(table?.tableColumns[col]), !model.isNewRow(row), !model.isBool(ci), !model.isAttachment(ci) {
            if model.isDate(ci) { m += [.divider, MenuEntry(title: "Pick Date…", icon: "calendar", action: { [weak self] in self?.pickDate(row, ci) })] }
            m += [.divider, MenuEntry(title: "Zoom…", icon: "text.magnifyingglass", shortcut: "⇧F2", action: { [weak self] in self?.zoomBox(row, ci) })]
        }
        if model.editable {
            m += [MenuEntry(title: "Cut", icon: "scissors", shortcut: "⌘X", action: { [weak self] in self?.doCut() }), MenuEntry(title: "Copy", icon: "doc.on.doc", shortcut: "⌘C", action: { [weak self] in self?.doCopy() }),
                  MenuEntry(title: "Paste", icon: "doc.on.clipboard", shortcut: "⌘V", action: { [weak self] in self?.doPaste() }), .divider,
                  MenuEntry(title: "Delete Record", icon: "xmark", action: { [weak self] in self?.doDelete() })]
        } else { m.append(MenuEntry(title: "Copy", icon: "doc.on.doc", shortcut: "⌘C", action: { [weak self] in self?.doCopy() })) }
        return m
    }
    var ctxRow = 0, ctxCol = 0
    func zoomBox(_ row: Int, _ ci: Int) {
        guard let t = promptZoom(model.columnTitles[ci], initial: model.rawText(row, ci)) else { return }
        commit(row: row, col: ci, text: t)
    }
    func pickDate(_ row: Int, _ ci: Int) {
        guard let d = promptDate(model.columnTitles[ci], initial: model.rawText(row, ci)) else { return }
        commit(row: row, col: ci, text: d)
    }
    func attachFile(_ row: Int, _ ci: Int) {
        let o = NSOpenPanel(); o.title = "Attach File"; o.canChooseFiles = true; o.canChooseDirectories = false
        guard o.runModal() == .OK, let u = o.url, let d = try? Data(contentsOf: u) else { return }
        if d.count > 64 * 1024 * 1024 { parent.onError(DBError("That file is larger than 64 MB.")); return }
        do { try model.setBlob(row: row, col: ci, data: AttachmentCodec.encode(name: u.lastPathComponent, data: d)); table?.reloadData() } catch { parent.onError(error) }
    }
    func saveAttachment(_ row: Int, _ ci: Int) {
        guard let blob = model.blobValue(row, ci) else { return }
        let a = AttachmentCodec.decode(blob); let sp = NSSavePanel(); sp.nameFieldStringValue = a?.name ?? "attachment"
        if sp.runModal() == .OK, let u = sp.url { try? (a?.data ?? blob).write(to: u) }
    }
    func removeAttachment(_ row: Int, _ ci: Int) { do { try model.setBlob(row: row, col: ci, data: nil); table?.reloadData() } catch { parent.onError(error) } }
    @objc func fEq() { onFilterSelection?(ctxCol, ctxRow, "=") }
    @objc func fNe() { onFilterSelection?(ctxCol, ctxRow, "<>") }
    @objc func fHas() { onFilterSelection?(ctxCol, ctxRow, "contains") }
    @objc func sAsc() { model.sortBy(col: ctxCol, ascending: true); table?.reloadData(); onSortChanged?() }
    @objc func sDesc() { model.sortBy(col: ctxCol, ascending: false); table?.reloadData(); onSortChanged?() }
    @objc func doCut() { copySelection(); clearSelectedCells() }
    @objc func doCopy() { copySelection() }
    @objc func doPaste() { paste() }
    @objc func doDelete() { deleteSelected() }
}


extension NSColor {
    /// "#RRGGBB" → color (nil when malformed).
    convenience init?(hexString: String) {
        var h = hexString.trimmingCharacters(in: .whitespaces); if h.hasPrefix("#") { h.removeFirst() }
        guard h.count == 6, let v = UInt32(h, radix: 16) else { return nil }
        self.init(srgbRed: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }
}
