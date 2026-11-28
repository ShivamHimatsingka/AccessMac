import Foundation
#if canImport(AppKit)
import AppKit
#endif

// MARK: Form model
public enum ControlType: String, Codable, CaseIterable {
    case label = "Label", textBox = "Text Box", button = "Button", comboBox = "Combo Box", checkBox = "Check Box"
    case optionGroup = "Option Group", datePicker = "Date Picker", image = "Image", subform = "Subform", list = "List Box", tab = "Tab Control"
    case navigation = "Navigation", calculated = "Calculated"
}

public struct ControlDef: Codable, Equatable, Identifiable {
    public var id = UUID()
    public var type: ControlType
    public var name: String
    public var x: Double = 20, y: Double = 20, w: Double = 150, h: Double = 24
    public var caption: String = ""          // label text / button caption
    public var field: String = ""            // control source: bound field (or "=expr" for calculated)
    public var rowSource: String = ""        // combo/list: "Table.field" or "a;b;c"
    public var options: String = ""          // option group: "A;B;C"
    public var subformName: String = ""      // subform: form object name
    public var linkChild: String = "", linkMaster: String = ""   // parent-child linking fields
    public var onClick: String = ""          // macro name ("macro:Name") or script ("script:Name")
    public var fontName = "Helvetica", fontSize: Double = 11
    public var bold = false, italic = false, underline = false
    public var foreColor = "#000000", backColor = "#FFFFFF", borderColor = "#A6A6A6"
    public var validationRule = "", validationText = ""
    public var tabIndex: Int = 0
    public var enabled = true, visible = true
    public var format = "", decimals: Int? = nil     // number format (see NumberFormat)
    public var rules: [ControlRule] = []            // conditional formatting
    public var textAlign: String? = nil      // nil/"left", "center", "right"
    public var locked = false                  // Locked: the value can be selected and copied but not edited
    public var controlTip = ""                // tooltip shown on hover
    public var defaultValue = ""               // Default Value for new records (literal or =expression)
    public var events: [String: String] = [:]   // control events: AfterUpdate, OnDblClick, OnGotFocus, OnLostFocus -> "macro:X" / "script:X"
    public var page: String = ""             // tab page this control belongs to (parent Tab Control)
    enum CodingKeys: String, CodingKey { case locked, controlTip, defaultValue, events, id, type, name, x, y, w, h, caption, field, rowSource, options, subformName, linkChild, linkMaster, onClick, fontName, fontSize, bold, italic, underline, foreColor, backColor, borderColor, validationRule, validationText, tabIndex, enabled, visible, page, textAlign, format, decimals, rules }
    /// Tolerant decoding: forms saved by older versions (missing newer keys) must still load.
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        type = try c.decodeIfPresent(ControlType.self, forKey: .type) ?? .label
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        x = try c.decodeIfPresent(Double.self, forKey: .x) ?? 20; y = try c.decodeIfPresent(Double.self, forKey: .y) ?? 20
        w = try c.decodeIfPresent(Double.self, forKey: .w) ?? 150; h = try c.decodeIfPresent(Double.self, forKey: .h) ?? 24
        caption = try c.decodeIfPresent(String.self, forKey: .caption) ?? ""; field = try c.decodeIfPresent(String.self, forKey: .field) ?? ""
        rowSource = try c.decodeIfPresent(String.self, forKey: .rowSource) ?? ""; options = try c.decodeIfPresent(String.self, forKey: .options) ?? ""
        subformName = try c.decodeIfPresent(String.self, forKey: .subformName) ?? ""; linkChild = try c.decodeIfPresent(String.self, forKey: .linkChild) ?? ""; linkMaster = try c.decodeIfPresent(String.self, forKey: .linkMaster) ?? ""
        onClick = try c.decodeIfPresent(String.self, forKey: .onClick) ?? ""
        fontName = try c.decodeIfPresent(String.self, forKey: .fontName) ?? "Helvetica"; fontSize = try c.decodeIfPresent(Double.self, forKey: .fontSize) ?? 11
        bold = try c.decodeIfPresent(Bool.self, forKey: .bold) ?? false
        italic = try c.decodeIfPresent(Bool.self, forKey: .italic) ?? false; underline = try c.decodeIfPresent(Bool.self, forKey: .underline) ?? false
        foreColor = try c.decodeIfPresent(String.self, forKey: .foreColor) ?? "#000000"; backColor = try c.decodeIfPresent(String.self, forKey: .backColor) ?? "#FFFFFF"; borderColor = try c.decodeIfPresent(String.self, forKey: .borderColor) ?? "#A6A6A6"
        validationRule = try c.decodeIfPresent(String.self, forKey: .validationRule) ?? ""; validationText = try c.decodeIfPresent(String.self, forKey: .validationText) ?? ""
        tabIndex = try c.decodeIfPresent(Int.self, forKey: .tabIndex) ?? 0
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true; visible = try c.decodeIfPresent(Bool.self, forKey: .visible) ?? true
        events = try c.decodeIfPresent([String: String].self, forKey: .events) ?? [:]
        locked = try c.decodeIfPresent(Bool.self, forKey: .locked) ?? false; controlTip = try c.decodeIfPresent(String.self, forKey: .controlTip) ?? ""; defaultValue = try c.decodeIfPresent(String.self, forKey: .defaultValue) ?? ""
        page = try c.decodeIfPresent(String.self, forKey: .page) ?? ""; textAlign = try c.decodeIfPresent(String.self, forKey: .textAlign)
        format = try c.decodeIfPresent(String.self, forKey: .format) ?? ""; decimals = try c.decodeIfPresent(Int.self, forKey: .decimals)
        rules = try c.decodeIfPresent([ControlRule].self, forKey: .rules) ?? []
    }
    public init(type: ControlType, name: String, x: Double = 20, y: Double = 20, w: Double = 150, h: Double = 24, caption: String = "", field: String = "") {
        self.type = type; self.name = name; self.x = x; self.y = y; self.w = w; self.h = h; self.caption = caption; self.field = field
    }
}

public struct FormDef: Codable, Equatable {
    public var recordSource: String = ""      // table or saved query name
    public var title: String = ""
    public var width: Double = 640, height: Double = 420
    public var controls: [ControlDef] = []
    public var allowEdits = true, allowAdditions = true, allowDeletions = true
    public var defaultView = "Single Form"    // Single Form / Continuous Forms / Datasheet
    public var backColor = "#FFFFFF"
    public var theme = "", bandColor = "#D5DBE6", titleColor = "#3E5A80"      // Themes
    public var dataEntry = false               // open on a blank new record; existing records are not shown
    public var filter = "", orderBy = ""
    public var timerInterval = 0               // milliseconds between OnTimer events (0 = off)
    public var events: [String: String] = [:] // OnOpen, OnLoad, OnClose, BeforeUpdate, AfterUpdate, OnChange -> "macro:X" / "script:X"
    /// Form Header section (Access's auto-generated forms have a titled header band).
    public var showHeader = false
    public var headerHeight: Double = 44
    public var recordSelectors = true
    public var navigationButtons = true
    public init() {}
    enum CodingKeys: String, CodingKey { case timerInterval, theme, bandColor, titleColor, dataEntry, recordSource, title, width, height, controls, allowEdits, allowAdditions, allowDeletions, defaultView, backColor, filter, orderBy, events, showHeader, headerHeight, recordSelectors, navigationButtons }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        recordSource = try c.decodeIfPresent(String.self, forKey: .recordSource) ?? ""
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        width = try c.decodeIfPresent(Double.self, forKey: .width) ?? 640
        height = try c.decodeIfPresent(Double.self, forKey: .height) ?? 420
        controls = try c.decodeIfPresent([ControlDef].self, forKey: .controls) ?? []
        allowEdits = try c.decodeIfPresent(Bool.self, forKey: .allowEdits) ?? true
        allowAdditions = try c.decodeIfPresent(Bool.self, forKey: .allowAdditions) ?? true
        allowDeletions = try c.decodeIfPresent(Bool.self, forKey: .allowDeletions) ?? true
        defaultView = try c.decodeIfPresent(String.self, forKey: .defaultView) ?? "Single Form"
        backColor = try c.decodeIfPresent(String.self, forKey: .backColor) ?? "#FFFFFF"
        filter = try c.decodeIfPresent(String.self, forKey: .filter) ?? ""
        orderBy = try c.decodeIfPresent(String.self, forKey: .orderBy) ?? ""
        timerInterval = try c.decodeIfPresent(Int.self, forKey: .timerInterval) ?? 0
        events = try c.decodeIfPresent([String: String].self, forKey: .events) ?? [:]
        theme = try c.decodeIfPresent(String.self, forKey: .theme) ?? ""; bandColor = try c.decodeIfPresent(String.self, forKey: .bandColor) ?? "#D5DBE6"; titleColor = try c.decodeIfPresent(String.self, forKey: .titleColor) ?? "#3E5A80"; dataEntry = try c.decodeIfPresent(Bool.self, forKey: .dataEntry) ?? false
        showHeader = try c.decodeIfPresent(Bool.self, forKey: .showHeader) ?? false
        headerHeight = try c.decodeIfPresent(Double.self, forKey: .headerHeight) ?? 44
        recordSelectors = try c.decodeIfPresent(Bool.self, forKey: .recordSelectors) ?? true
        navigationButtons = try c.decodeIfPresent(Bool.self, forKey: .navigationButtons) ?? true
    }
    public func json() -> String { String(data: (try? JSONEncoder().encode(self)) ?? Data(), encoding: .utf8) ?? "{}" }
    public static func from(json: String) -> FormDef { (try? JSONDecoder().decode(FormDef.self, from: Data(json.utf8))) ?? FormDef() }

    /// Auto-generated form like Access's Create ▸ Form: titled header, labels + boxes in two columns, record selector.
    public static func generate(for def: TableDef) -> FormDef {
        var f = FormDef(); f.recordSource = def.name; f.title = def.name
        f.showHeader = true; f.headerHeight = 44; f.width = 960
        let fields = def.fields.filter { $0.type != .blob && $0.type != .attachment }
        let leftCount = (fields.count + 1) / 2
        var yL = 20.0, yR = 20.0
        for (i, fld) in fields.enumerated() {
            let left = i < leftCount
            let x0 = left ? 20.0 : 520.0, bx = left ? 110.0 : 610.0, bw = left ? 380.0 : 330.0
            let tall = fld.type == .longText
            let h = tall ? 70.0 : 30.0
            let y = left ? yL : yR
            var lbl = ControlDef(type: .label, name: "lbl\(fld.name)", x: x0, y: y, w: 88, h: 30, caption: fld.name); lbl.fontSize = 12; lbl.foreColor = "#595959"
            var type: ControlType = .textBox
            if fld.type == .boolean { type = .checkBox } else if fld.type == .dateTime { type = .datePicker }
            var c = ControlDef(type: type, name: fld.name, x: bx, y: y, w: bw, h: h, field: fld.name); c.fontSize = 12; c.borderColor = "#BFBFBF"
            if fld.type == .hyperlink { c.foreColor = "#0563C1" }
            c.tabIndex = i
            f.controls.append(lbl); f.controls.append(c)
            if left { yL += h + 12 } else { yR += h + 12 }
        }
        f.height = max(yL, yR) + 20
        return f
    }
    public static let templates: [(name: String, build: (TableDef) -> FormDef)] = [
        ("Single record (columnar)", { FormDef.generate(for: $0) }),
        ("Datasheet", { var f = FormDef.generate(for: $0); f.defaultView = "Datasheet"; return f }),
        ("Continuous list", { var f = FormDef.generate(for: $0); f.defaultView = "Continuous Forms"; return f }),
    ]
}

// MARK: Report model + renderer
public struct ReportColumn: Codable, Equatable, Identifiable {
    public var id = UUID(); public var field: String; public var header: String; public var width: Double = 100
    public var align = "left"; public var aggregate = ""   // "", sum, avg, count, min, max
    public var format = ""                                   // "currency", "number", ""
    public var percentOfTotal = false                       // detail rows show each value as a share of the column total
    public var hideDuplicates = false                       // Hide Duplicates: a value equal to the one above is not repeated
    public var runningSum = ""                               // "", "group" (restarts in each group) or "all": detail rows show the cumulative total
    enum CodingKeys: String, CodingKey { case id, field, header, width, align, aggregate, format, runningSum, hideDuplicates, percentOfTotal }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID(); field = try c.decodeIfPresent(String.self, forKey: .field) ?? ""
        header = try c.decodeIfPresent(String.self, forKey: .header) ?? field; width = try c.decodeIfPresent(Double.self, forKey: .width) ?? 100
        hideDuplicates = try c.decodeIfPresent(Bool.self, forKey: .hideDuplicates) ?? false; percentOfTotal = try c.decodeIfPresent(Bool.self, forKey: .percentOfTotal) ?? false
        align = try c.decodeIfPresent(String.self, forKey: .align) ?? "left"; aggregate = try c.decodeIfPresent(String.self, forKey: .aggregate) ?? ""; runningSum = try c.decodeIfPresent(String.self, forKey: .runningSum) ?? ""; format = try c.decodeIfPresent(String.self, forKey: .format) ?? ""
    }
    public init(field: String, header: String? = nil, width: Double = 100, align: String = "left", aggregate: String = "", format: String = "") {
        self.field = field; self.header = header ?? field; self.width = width; self.align = align; self.aggregate = aggregate; self.format = format }
}
/// Form conditional-formatting rule: when the Access expression is true for the current record, the colours apply.
public struct ControlRule: Codable, Equatable, Identifiable {
    public var id = UUID(); public var expression: String; public var foreColor: String; public var backColor: String; public var bold: Bool
    enum CodingKeys: String, CodingKey { case id, expression, foreColor, backColor, bold }
    public init(expression: String = "", foreColor: String = "#C00000", backColor: String = "", bold: Bool = false) { self.expression = expression; self.foreColor = foreColor; self.backColor = backColor; self.bold = bold }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID(); expression = try c.decodeIfPresent(String.self, forKey: .expression) ?? ""
        foreColor = try c.decodeIfPresent(String.self, forKey: .foreColor) ?? "#C00000"; backColor = try c.decodeIfPresent(String.self, forKey: .backColor) ?? ""; bold = try c.decodeIfPresent(Bool.self, forKey: .bold) ?? false
    }
}

public struct ConditionalFormat: Codable, Equatable, Identifiable {
    public var id = UUID(); public var field: String; public var op: String; public var value: String; public var color: String
    enum CodingKeys: String, CodingKey { case id, field, op, value, color }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID(); field = try c.decodeIfPresent(String.self, forKey: .field) ?? ""; op = try c.decodeIfPresent(String.self, forKey: .op) ?? "="
        value = try c.decodeIfPresent(String.self, forKey: .value) ?? ""; color = try c.decodeIfPresent(String.self, forKey: .color) ?? "#C00000"
    }
    public init(field: String, op: String, value: String, color: String) { self.field = field; self.op = op; self.value = value; self.color = color }
    func matches(_ v: DBValue) -> Bool {
        if let a = v.doubleValue, let b = Double(value) { switch op { case ">": return a > b; case "<": return a < b; case ">=": return a >= b; case "<=": return a <= b; case "=": return a == b; case "<>": return a != b; default: return false } }
        switch op { case "=": return v.description == value; case "<>": return v.description != value; case "contains": return v.description.localizedCaseInsensitiveContains(value); default: return false }
    }
}
/// A free-form control placed in a report's page header or page footer (positions in points from the band's top-left corner).
public struct ReportControl: Codable, Equatable, Identifiable {
    public var id = UUID()
    public var kind = "label"            // label, text, line, rect
    public var band = "header"           // header, footer
    public var x: Double = 0, y: Double = 0, w: Double = 120, h: Double = 18
    public var text = ""                 // label text, or for "text" an expression: =[Page] & " of " & [Pages], =DSum("Amt","Sales")
    public var size: Double = 10, bold = false, align = "left", color = "#000000"
    public init(kind: String = "label", band: String = "header", text: String = "") { self.kind = kind; self.band = band; self.text = text }
    enum CodingKeys: String, CodingKey { case id, kind, band, x, y, w, h, text, size, bold, align, color }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID(); kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? "label"; band = try c.decodeIfPresent(String.self, forKey: .band) ?? "header"
        x = try c.decodeIfPresent(Double.self, forKey: .x) ?? 0; y = try c.decodeIfPresent(Double.self, forKey: .y) ?? 0; w = try c.decodeIfPresent(Double.self, forKey: .w) ?? 120; h = try c.decodeIfPresent(Double.self, forKey: .h) ?? 18
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""; size = try c.decodeIfPresent(Double.self, forKey: .size) ?? 10; bold = try c.decodeIfPresent(Bool.self, forKey: .bold) ?? false
        align = try c.decodeIfPresent(String.self, forKey: .align) ?? "left"; color = try c.decodeIfPresent(String.self, forKey: .color) ?? "#000000"
    }
}

public struct ReportDef: Codable, Equatable {
    public var recordSource = ""; public var title = ""
    public var columns: [ReportColumn] = []
    public var groupBy = ""; public var sortBy = ""
    public var controls: [ReportControl] = []   // free-form header/footer controls
    public var theme = "", bandColor = "#D5DBE6", titleColor = "#3E5A80"
    public var groupBy2 = ""                    // second grouping level (inside the first)
    public var landscape = false
    public var pageWidth: Double = 612, pageHeight: Double = 792, margin: Double = 40
    public var showPageNumbers = true, showDate = true
    public var pageFooterText = "Page [Page] of [Pages]"   // tokens: [Page] [Pages] [Date] [Title]
    public var pageHeaderText = ""                          // optional second header line (same tokens)
    /// Expands the page header/footer tokens.
    public func expandPageText(_ t: String, page: Int, pages: Int, now: Date = Date()) -> String {
        let df = DateFormatter(); df.dateStyle = .medium
        return t.replacingOccurrences(of: "[Page]", with: String(page)).replacingOccurrences(of: "[Pages]", with: String(pages)).replacingOccurrences(of: "[Date]", with: df.string(from: now)).replacingOccurrences(of: "[Title]", with: title)
    }
    public var conditional: [ConditionalFormat] = []
    public var grandTotals = true
    public var hideDetails = false              // show only group headers/footers and totals
    public var groupInterval = ""              // "", firstLetter, year, quarter, month, day
    public var sortDescending = false
    public var pageBreakEvery = 0                // Insert Page Break: start a new page after this many detail rows (0 = off)
    public var pageBreakAfterGroup = false       // force a new page after each group
    public var chartField = ""     // optional: bar chart of the first aggregate column per group
    public init() {}
    enum CodingKeys: String, CodingKey { case recordSource, title, columns, groupBy, sortBy, landscape, pageWidth, pageHeight, margin, showPageNumbers, showDate, conditional, grandTotals, hideDetails, groupInterval, sortDescending, pageBreakEvery, pageBreakAfterGroup, groupBy2, controls, theme, bandColor, titleColor, chartField, pageFooterText, pageHeaderText }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        recordSource = try c.decodeIfPresent(String.self, forKey: .recordSource) ?? ""; title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        columns = try c.decodeIfPresent([ReportColumn].self, forKey: .columns) ?? []; groupBy = try c.decodeIfPresent(String.self, forKey: .groupBy) ?? ""; sortBy = try c.decodeIfPresent(String.self, forKey: .sortBy) ?? ""
        landscape = try c.decodeIfPresent(Bool.self, forKey: .landscape) ?? false; pageWidth = try c.decodeIfPresent(Double.self, forKey: .pageWidth) ?? 612; pageHeight = try c.decodeIfPresent(Double.self, forKey: .pageHeight) ?? 792
        margin = try c.decodeIfPresent(Double.self, forKey: .margin) ?? 40; showPageNumbers = try c.decodeIfPresent(Bool.self, forKey: .showPageNumbers) ?? true; showDate = try c.decodeIfPresent(Bool.self, forKey: .showDate) ?? true
        pageFooterText = try c.decodeIfPresent(String.self, forKey: .pageFooterText) ?? "Page [Page] of [Pages]"; pageHeaderText = try c.decodeIfPresent(String.self, forKey: .pageHeaderText) ?? ""
        conditional = try c.decodeIfPresent([ConditionalFormat].self, forKey: .conditional) ?? []; grandTotals = try c.decodeIfPresent(Bool.self, forKey: .grandTotals) ?? true; chartField = try c.decodeIfPresent(String.self, forKey: .chartField) ?? ""
        pageBreakEvery = try c.decodeIfPresent(Int.self, forKey: .pageBreakEvery) ?? 0
        hideDetails = try c.decodeIfPresent(Bool.self, forKey: .hideDetails) ?? false; groupInterval = try c.decodeIfPresent(String.self, forKey: .groupInterval) ?? ""; sortDescending = try c.decodeIfPresent(Bool.self, forKey: .sortDescending) ?? false; pageBreakAfterGroup = try c.decodeIfPresent(Bool.self, forKey: .pageBreakAfterGroup) ?? false; groupBy2 = try c.decodeIfPresent(String.self, forKey: .groupBy2) ?? ""; controls = try c.decodeIfPresent([ReportControl].self, forKey: .controls) ?? []; theme = try c.decodeIfPresent(String.self, forKey: .theme) ?? ""; bandColor = try c.decodeIfPresent(String.self, forKey: .bandColor) ?? "#D5DBE6"; titleColor = try c.decodeIfPresent(String.self, forKey: .titleColor) ?? "#3E5A80"
    }
    public func json() -> String { String(data: (try? JSONEncoder().encode(self)) ?? Data(), encoding: .utf8) ?? "{}" }
    public static func from(json: String) -> ReportDef { (try? JSONDecoder().decode(ReportDef.self, from: Data(json.utf8))) ?? ReportDef() }
    public static func generate(for def: TableDef) -> ReportDef {
        var r = ReportDef(); r.recordSource = def.name; r.title = def.name + " Report"
        let usable = def.fields.filter { $0.type != .blob && $0.type != .attachment && $0.type != .longText }.prefix(7)
        let w = 532.0 / Double(max(usable.count, 1))
        r.columns = usable.map { ReportColumn(field: $0.name, width: w, align: $0.type.isNumeric ? "right" : "left", format: $0.type == .currency ? "currency" : "") }
        return r
    }
}

public enum ReportEngine {
    public struct Line { public enum Kind { case groupHeader, detail, groupFooter, grandTotal, pageBreak }; public var kind: Kind; public var cells: [String]; public var colors: [String?]; public var level = 0
        public init(kind: Kind, cells: [String], colors: [String?], level: Int = 0) { self.kind = kind; self.cells = cells; self.colors = colors; self.level = level } }
    /// Builds the logical lines (grouping, sorting, aggregates, conditional formatting) for a report.
    public static func layout(project: Project, report: ReportDef, filter: String = "") throws -> [Line] {
        var order = [report.groupBy].filter { !$0.isEmpty }.map { quoteIdent($0) }
        if report.groupInterval == "firstLetter", !report.groupBy.isEmpty { order = ["UPPER(\(quoteIdent(report.groupBy)))"] }
        if !report.groupBy.isEmpty, !report.groupBy2.isEmpty { order.append(quoteIdent(report.groupBy2)) }
        if !report.sortBy.isEmpty { order.append(quoteIdent(report.sortBy) + (report.sortDescending ? " DESC" : "")) }
        let sql = "SELECT * FROM \(quoteIdent(report.recordSource))" + (filter.isEmpty ? "" : " WHERE \(filter)") + (order.isEmpty ? "" : " ORDER BY " + order.joined(separator: ", "))
        let r = try project.db.query(sql)
        func idx(_ f: String) -> Int? { r.columns.firstIndex(of: f) }
        func fmt(_ v: DBValue, _ c: ReportColumn) -> String {
            guard let d = v.doubleValue, !v.isNull else { return v.description }
            if c.format == "currency" { return String(format: "$%.2f", d) }
            if case .real = v { return String(format: "%.2f", d) }
            return v.description
        }
        func totals(_ rows: [[DBValue]]) -> [String] {
            report.columns.map { c in
                guard !c.aggregate.isEmpty, let i = idx(c.field) else { return "" }
                let nums = rows.compactMap { $0[i].doubleValue }
                switch c.aggregate { case "sum": return fmt(.real(nums.reduce(0, +)), c); case "avg": return nums.isEmpty ? "" : String(format: "%.2f", nums.reduce(0, +) / Double(nums.count))
                case "count": return String(rows.count); case "min": return nums.min().map { fmt(.real($0), c) } ?? ""; case "max": return nums.max().map { fmt(.real($0), c) } ?? ""; default: return "" }
            }
        }
        var lines: [Line] = []
        func groupKey(_ v: DBValue, interval: String) -> String {
            let t = v.description
            switch interval {
            case "firstLetter": return t.isEmpty ? "" : String(t.prefix(1)).uppercased()
            case "year": return String(t.prefix(4))
            case "quarter": if t.count >= 7, let m = Int(t.dropFirst(5).prefix(2)) { return "\(t.prefix(4)) Q\((m - 1) / 3 + 1)" }; return t
            case "month": return String(t.prefix(7))
            case "day": return String(t.prefix(10))
            default: return t
            }
        }
        func split(_ rows: [[DBValue]], field: String, interval: String) -> [(key: String, rows: [[DBValue]])] {
            guard let g = idx(field) else { return [("", rows)] }
            var out: [(key: String, rows: [[DBValue]])] = []
            for row in rows { let k = groupKey(row[g], interval: interval); if out.last?.key == k { out[out.count - 1].rows.append(row) } else { out.append((k, [row])) } }
            return out
        }
        let hasAgg = report.columns.contains(where: { !$0.aggregate.isEmpty })
        func footer(_ rows: [[DBValue]], level: Int) {
            guard hasAgg || report.hideDetails else { return }
            var f = totals(rows); if report.hideDetails, !hasAgg { f = report.columns.indices.map { $0 == 0 ? "\(rows.count) records" : "" } }
            lines.append(Line(kind: .groupFooter, cells: f, colors: [], level: level))
        }
        var runAll: [Int: Double] = [:], runGroup: [Int: Double] = [:]
        var colTotals: [Int: Double] = [:]
        for (ci, c) in report.columns.enumerated() where c.percentOfTotal { if let i = idx(c.field) { colTotals[ci] = r.rows.reduce(0) { $0 + ($1[i].doubleValue ?? 0) } } }
        var lastShown: [Int: String] = [:]
        func details(_ rows: [[DBValue]], level: Int) {
            lastShown = [:]
            for row in (report.hideDetails ? [] : rows) {
                var colors: [String?] = []
                let cells = report.columns.enumerated().map { (ci, c) -> String in
                    let i = idx(c.field); let v = i.map { row[$0] } ?? .null
                    colors.append(report.conditional.first { $0.field == c.field && $0.matches(v) }?.color)
                    if c.percentOfTotal, let d = v.doubleValue, let t = colTotals[ci], t != 0 { return String(format: "%.1f%%", d / t * 100) }
                    if !c.runningSum.isEmpty, let d = v.doubleValue {       // running sum: show the cumulative total
                        func shown(_ t: Double) -> DBValue { if case .int = v { return .int(Int64(t)) }; return .real(t) }     // integers stay integers
                        if c.runningSum == "all" { runAll[ci, default: 0] += d; return fmt(shown(runAll[ci]!), c) }
                        runGroup[ci, default: 0] += d; return fmt(shown(runGroup[ci]!), c)
                    }
                    let shown = fmt(v, c)
                    if c.hideDuplicates { if lastShown[ci] == shown { return "" }; lastShown[ci] = shown }
                    return shown }
                lines.append(Line(kind: .detail, cells: cells, colors: colors, level: level))
            }
        }
        if report.groupBy.isEmpty || idx(report.groupBy) == nil { details(r.rows, level: 0) }
        else {
            for (gi, g) in split(r.rows, field: report.groupBy, interval: report.groupInterval).enumerated() {
                if gi > 0, report.pageBreakAfterGroup { lines.append(Line(kind: .pageBreak, cells: [], colors: [])) }
                runGroup = [:]
                lines.append(Line(kind: .groupHeader, cells: ["\(report.groupBy): \(g.key)"], colors: [], level: 0))
                if !report.groupBy2.isEmpty, idx(report.groupBy2) != nil {
                    for g2 in split(g.rows, field: report.groupBy2, interval: "") {
                        lines.append(Line(kind: .groupHeader, cells: ["\(report.groupBy2): \(g2.key)"], colors: [], level: 1))
                        details(g2.rows, level: 1); footer(g2.rows, level: 1)
                    }
                } else { details(g.rows, level: 0) }
                footer(g.rows, level: 0)
            }
        }
        if report.grandTotals && report.columns.contains(where: { !$0.aggregate.isEmpty }) { lines.append(Line(kind: .grandTotal, cells: totals(r.rows), colors: [])) }
        if report.pageBreakEvery > 0 {
            var out: [Line] = []; var n = 0
            for l in lines { out.append(l); if l.kind == .detail { n += 1; if n % report.pageBreakEvery == 0 { out.append(Line(kind: .pageBreak, cells: [], colors: [])) } } }
            if let last = out.last, last.kind == .pageBreak { out.removeLast() }
            return out
        }
        return lines
    }

    /// Text of a free-form control: plain text, or `=expression` (Access dialect) with [Page], [Pages], [RecordCount] substituted.
    public static func controlText(_ c: ReportControl, project: Project, page: Int, pages: Int, records: Int) -> String {
        guard c.kind == "text" || c.text.hasPrefix("=") else { return c.text }
        var e = c.text; if e.hasPrefix("=") { e.removeFirst() }
        e = e.replacingOccurrences(of: "[Page]", with: String(page)).replacingOccurrences(of: "[Pages]", with: String(pages)).replacingOccurrences(of: "[RecordCount]", with: String(records))
        let sql = AccessSQL.translate(e, bracketsAreColumns: true).sql
        return (try? project.db.scalar("SELECT \(sql)").description) ?? "#Error"
    }
    public static func bandHeight(_ report: ReportDef, band: String) -> Double { report.controls.filter { $0.band == band }.map { $0.y + $0.h }.max() ?? 0 }

    #if canImport(AppKit)
    /// Renders a paginated PDF. Returns the number of pages.
    @discardableResult
    public static func renderPDF(project: Project, report: ReportDef, filter: String = "", to url: URL) throws -> Int {
        let lines = try layout(project: project, report: report, filter: filter)
        let pw = report.landscape ? report.pageHeight : report.pageWidth, ph = report.landscape ? report.pageWidth : report.pageHeight
        var box = CGRect(x: 0, y: 0, width: pw, height: ph)
        guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else { throw DBError("Could not create PDF at \(url.path)") }
        let m = report.margin, rowH = 16.0, headH = 56.0 + bandHeight(report, band: "header"), footH = 30.0 + bandHeight(report, band: "footer")
        let records = lines.filter { $0.kind == .detail }.count
        let usableH = ph - m * 2 - headH - footH
        let perPage = max(Int(usableH / rowH), 1)
        // paginate: a page ends when it is full or at a page break
        var pageSlices: [[Line]] = [[]]
        for l in lines {
            if l.kind == .pageBreak { if !pageSlices[pageSlices.count - 1].isEmpty { pageSlices.append([]) }; continue }
            if pageSlices[pageSlices.count - 1].count >= perPage { pageSlices.append([]) }
            pageSlices[pageSlices.count - 1].append(l)
        }
        let pages = max(pageSlices.count, 1)
        func draw(_ s: String, x: CGFloat, y: CGFloat, w: CGFloat, size: CGFloat = 9, bold: Bool = false, align: String = "left", color: NSColor = .black) {
            let ps = NSMutableParagraphStyle(); ps.alignment = align == "right" ? .right : (align == "center" ? .center : .left); ps.lineBreakMode = .byTruncatingTail
            let a = NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: size, weight: bold ? .bold : .regular), .foregroundColor: color, .paragraphStyle: ps])
            let ns = NSGraphicsContext(cgContext: ctx, flipped: false); NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = ns
            a.draw(in: CGRect(x: x, y: y, width: w, height: size + 4)); NSGraphicsContext.restoreGraphicsState()
        }
        func hex(_ h: String) -> NSColor { var v: UInt64 = 0; Scanner(string: h.replacingOccurrences(of: "#", with: "")).scanHexInt64(&v)
            return NSColor(red: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1) }
        let df = DateFormatter(); df.dateStyle = .medium
        for p in 0..<pages {
            ctx.beginPDFPage(nil)
            draw(report.title, x: m, y: ph - m - 20, w: pw - m * 2, size: 16, bold: true)
            if report.showDate { draw(df.string(from: Date()), x: m, y: ph - m - 20, w: pw - m * 2, size: 9, align: "right") }
            if !report.pageHeaderText.isEmpty { draw(report.expandPageText(report.pageHeaderText, page: p + 1, pages: pages), x: m, y: ph - m - 34, w: pw - m * 2, size: 9) }
            var x = m; let hy = ph - m - headH + 12
            ctx.setFillColor(NSColor(white: 0.9, alpha: 1).cgColor); ctx.fill(CGRect(x: m, y: hy - 3, width: pw - m * 2, height: rowH))
            for c in report.columns { draw(c.header, x: x + 2, y: hy, w: c.width - 4, bold: true, align: c.align); x += c.width }
            let slice = pageSlices.indices.contains(p) ? pageSlices[p] : []
            var y = hy - rowH
            for l in slice {
                x = m
                switch l.kind {
                case .pageBreak: break
                case .groupHeader: draw(l.cells.first ?? "", x: m + CGFloat(l.level) * 14, y: y, w: pw - m * 2, size: 10, bold: true, color: NSColor(red: 0.1, green: 0.3, blue: 0.6, alpha: 1))
                case .detail:
                    for (i, c) in report.columns.enumerated() { draw(l.cells[i], x: x + 2, y: y, w: c.width - 4, align: c.align, color: l.colors.indices.contains(i) ? (l.colors[i].map(hex) ?? .black) : .black); x += c.width }
                case .groupFooter, .grandTotal:
                    ctx.setStrokeColor(NSColor.gray.cgColor); ctx.move(to: CGPoint(x: m, y: y + rowH - 2)); ctx.addLine(to: CGPoint(x: pw - m, y: y + rowH - 2)); ctx.strokePath()
                    for (i, c) in report.columns.enumerated() { draw(l.cells[i], x: x + 2, y: y, w: c.width - 4, bold: true, align: c.align); x += c.width }
                }
                y -= rowH
            }
            for c in report.controls {
                let color = hex(c.color)
                if c.band == "header" {
                    let top = ph - m - 56.0 - c.y
                    switch c.kind {
                    case "line": ctx.setStrokeColor(color.cgColor); ctx.move(to: CGPoint(x: m + c.x, y: top)); ctx.addLine(to: CGPoint(x: m + c.x + c.w, y: top - c.h)); ctx.strokePath()
                    case "rect": ctx.setStrokeColor(color.cgColor); ctx.stroke(CGRect(x: m + c.x, y: top - c.h, width: c.w, height: c.h))
                    default: draw(controlText(c, project: project, page: p + 1, pages: pages, records: records), x: m + c.x, y: top - c.h + 3, w: c.w, size: c.size, bold: c.bold, align: c.align, color: color)
                    }
                } else {
                    let top = m + 22.0 + bandHeight(report, band: "footer") - c.y
                    switch c.kind {
                    case "line": ctx.setStrokeColor(color.cgColor); ctx.move(to: CGPoint(x: m + c.x, y: top)); ctx.addLine(to: CGPoint(x: m + c.x + c.w, y: top - c.h)); ctx.strokePath()
                    case "rect": ctx.setStrokeColor(color.cgColor); ctx.stroke(CGRect(x: m + c.x, y: top - c.h, width: c.w, height: c.h))
                    default: draw(controlText(c, project: project, page: p + 1, pages: pages, records: records), x: m + c.x, y: top - c.h + 3, w: c.w, size: c.size, bold: c.bold, align: c.align, color: color)
                    }
                }
            }
            if report.showPageNumbers { draw(report.expandPageText(report.pageFooterText, page: p + 1, pages: pages), x: m, y: m - 10, w: pw - m * 2, size: 9, align: "center") }
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return pages
    }
    #endif
}
