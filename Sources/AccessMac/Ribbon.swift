import SwiftUI
import AccessKit

struct RItem: Identifiable {
    var id: String
    var title: String
    var icon: String
    var menu: [RItem]? = nil
    var enabled = true
    init(_ id: String, _ title: String, _ icon: String, menu: [RItem]? = nil, enabled: Bool = true) { self.id = id; self.title = title; self.icon = icon; self.menu = menu; self.enabled = enabled }
}
enum RCol { case large(RItem), smalls([RItem]) }
struct RGroup: Identifiable { var title: String; var cols: [RCol]; var id: String { title } }

struct RibbonView: View {
    @EnvironmentObject var app: AppState

    var allTabs: [(String, Bool)] {
        [("File", false), ("Home", false), ("Create", false), ("External Data", false), ("Database Tools", false)] + app.contextualTabs.map { ($0, true) }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Tab strip (maroon, like Access colorful theme)
            HStack(spacing: 0) {
                ForEach(allTabs, id: \.0) { (t, ctx) in
                    let selected = (t == "File" ? app.showBackstage : (!app.showBackstage && app.ribbonTab == t))
                    Text(t)
                        .font(.system(size: 12, weight: selected ? .semibold : .regular))
                        .foregroundColor(t == "File" ? .white : (selected ? Theme.accent : .white))
                        .padding(.horizontal, t == "File" ? 18 : 12).frame(height: 26)
                        .background(t == "File" ? Theme.accentDark : (selected ? Theme.ribbonBody : (ctx ? Color.white.opacity(0.18) : Color.clear)))
                        .overlay(alignment: .top) { if ctx { Rectangle().fill(Color.yellow.opacity(0.9)).frame(height: 2) } }
                        .contentShape(Rectangle())
                        .onTapGesture { if t == "File" { app.showBackstage.toggle() } else { app.showBackstage = false; app.ribbonTab = t } }
                        .accessibilityLabel(t)
                }
                Spacer()
                Text(app.document?.url.lastPathComponent ?? "Access Alternative").font(.system(size: 11)).foregroundColor(.white.opacity(0.85)).padding(.trailing, 10)
            }
            .padding(.leading, 6).background(Theme.accent)

            // Ribbon body
            HStack(alignment: .top, spacing: 0) {
                ForEach(groups(for: app.ribbonTab)) { g in
                    VStack(spacing: 0) {
                        HStack(alignment: .top, spacing: 2) {
                            ForEach(Array(g.cols.enumerated()), id: \.offset) { _, c in
                                switch c {
                                case .large(let i): RibbonButton(item: i, large: true)
                                case .smalls(let items): VStack(alignment: .leading, spacing: 0) { ForEach(items) { RibbonButton(item: $0, large: false) } }
                                }
                            }
                        }.padding(.horizontal, 4).padding(.top, 3)
                        Spacer(minLength: 0)
                        Text(g.title).font(Theme.groupFont).foregroundColor(Theme.groupLabel).padding(.bottom, 2)
                    }
                    .frame(maxHeight: .infinity)
                    Rectangle().fill(Theme.ribbonBorder).frame(width: 1).padding(.vertical, 4)
                }
                Spacer(minLength: 0)
            }
            .frame(height: 92).background(Theme.ribbonBody)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.ribbonBorder).frame(height: 1) }
            .disabled(app.project == nil && app.ribbonTab != "Home")
        }
    }

    // MARK: ribbon definitions
    func groups(for tab: String) -> [RGroup] {
        let kind = app.activeDoc?.kind
        switch tab {
        case "Home":
            var viewItems: [RItem] = [RItem("view.datasheet", "Datasheet View", "tablecells"), RItem("view.design", "Design View", "ruler")]
            if case .formDesign = kind { viewItems = [RItem("view.form", "Form View", "rectangle.and.pencil.and.ellipsis"), RItem("view.layout", "Layout View", "square.grid.2x2"), RItem("view.design", "Design View", "ruler")] }
            if case .form = kind { viewItems = [RItem("view.form", "Form View", "rectangle.and.pencil.and.ellipsis"), RItem("view.layout", "Layout View", "square.grid.2x2"), RItem("view.design", "Design View", "ruler")] }
            return [
                RGroup(title: "Views", cols: [.large(RItem("view.menu", "View", "rectangle.split.3x1", menu: viewItems))]),
                RGroup(title: "Clipboard", cols: [.large(RItem("paste", "Paste", "doc.on.clipboard")), .smalls([RItem("cut", "Cut", "scissors"), RItem("copy", "Copy", "doc.on.doc")])]),
                RGroup(title: "Sort & Filter", cols: [.smalls([RItem("sort.asc", "Ascending", "arrow.up"), RItem("sort.desc", "Descending", "arrow.down"), RItem("sort.clear", "Remove Sort", "xmark.circle")]),
                                                      .smalls([RItem("filter.selection", "Selection", "line.3.horizontal.decrease"), RItem("filter.advanced", "Advanced Filter", "slider.horizontal.3"), RItem("filter.toggle", "Clear Filter", "line.3.horizontal.decrease.circle")])]),
                RGroup(title: "Records", cols: [.large(RItem("record.refresh", "Refresh All", "arrow.clockwise")),
                                                .smalls([RItem("record.new", "New", "plus.rectangle"), RItem("save", "Save", "square.and.arrow.down"), RItem("record.delete", "Delete", "trash")])]),
                RGroup(title: "Find", cols: [.large(RItem("find", "Find", "magnifyingglass")), .smalls([RItem("replace", "Replace", "arrow.left.arrow.right")])]),
            ]
        case "Create":
            return [
                RGroup(title: "Templates", cols: [.large(RItem("new.formtemplate", "Form Templates", "square.grid.2x2", menu: FormDef.templates.map { RItem("new.formtpl:" + $0.name, $0.name, "rectangle.and.pencil.and.ellipsis") }))]),
                RGroup(title: "Tables", cols: [.large(RItem("new.table", "Table", "tablecells.badge.ellipsis")), .smalls([RItem("new.tabledesign", "Table Design", "ruler")])]),
                RGroup(title: "Queries", cols: [.large(RItem("new.query", "Query Design", "rectangle.and.text.magnifyingglass")), .smalls([RItem("new.sql", "SQL Query", "chevron.left.forwardslash.chevron.right")])]),
                RGroup(title: "Forms", cols: [.large(RItem("new.form", "Form", "rectangle.and.pencil.and.ellipsis")), .smalls([RItem("new.formdesign", "Form Design", "ruler"), RItem("new.blankform", "Blank Form", "rectangle")])]),
                RGroup(title: "Reports", cols: [.large(RItem("new.report", "Report", "doc.text.below.ecg")), .smalls([RItem("new.reportdesign", "Report Design", "ruler"), RItem("new.blankreport", "Blank Report", "doc")])]),
                RGroup(title: "Macros & Code", cols: [.large(RItem("new.macro", "Macro", "gearshape.2")), .smalls([RItem("new.module", "Script (JavaScript)", "curlybraces")])]),
            ]
        case "External Data":
            return [
                RGroup(title: "Import", cols: [.large(RItem("import.menu", "Import File", "square.and.arrow.down.on.square", menu: [
                    RItem("import.csv", "Text / CSV File", "doc.plaintext"), RItem("import.tsv", "Tab-Separated File", "doc.plaintext"), RItem("import.xlsx", "Excel Workbook", "tablecells"),
                    RItem("import.json", "JSON File", "curlybraces"), RItem("import.sqlite", "SQLite Database", "cylinder"), RItem("import.access", "Access Database (.mdb / .accdb)", "externaldrive")]))]),
                RGroup(title: "Export", cols: [.large(RItem("export.menu", "Export", "square.and.arrow.up.on.square", menu: [
                    RItem("export.csv", "Text / CSV File", "doc.plaintext"), RItem("export.tsv", "Tab-Separated File", "doc.plaintext"), RItem("export.xlsx", "Excel Workbook", "tablecells"),
                    RItem("export.json", "JSON File", "curlybraces"), RItem("export.accdb", "Access Database (.accdb)", "externaldrive"), RItem("export.mdb", "Access 2000 Database (.mdb)", "externaldrive"), RItem("export.pdf", "PDF (active report)", "doc.richtext"), RItem("export.sqlite", "SQLite Database", "cylinder")]))]),
            ]
        case "Database Tools":
            return [
                RGroup(title: "Tools", cols: [.large(RItem("tools.relationships", "Relationships", "point.3.connected.trianglepath.dotted")), .smalls([RItem("tools.dependencies", "Object Dependencies", "link"), RItem("tools.indexes", "Indexes", "list.number"), RItem("tools.duplicates", "Find Duplicates", "square.on.square")])]),
                RGroup(title: "Analyze", cols: [.large(RItem("tools.documenter", "Database Documenter", "doc.text")), .smalls([RItem("tools.planner", "Performance Analyzer", "speedometer"), RItem("tools.stats", "Database Statistics", "chart.bar")])]),
                RGroup(title: "Maintain", cols: [.large(RItem("tools.compact", "Compact & Repair", "arrow.triangle.2.circlepath")), .smalls([RItem("tools.integrity", "Integrity Check", "checkmark.shield"), RItem("tools.backup", "Back Up Database", "externaldrive.badge.plus"), RItem("tools.restore", "Restore Backup", "externaldrive.badge.checkmark")])]),
            ]
        case "Table Fields":
            let add = [("Short Text", "textformat"), ("Long Text", "text.alignleft"), ("Number", "number"), ("Currency", "dollarsign"), ("Date & Time", "calendar"), ("Yes/No", "checkmark.square"), ("Hyperlink", "link"), ("Attachment", "paperclip")]
            return [
                RGroup(title: "Views", cols: [.large(RItem("view.design", "Design View", "ruler"))]),
                RGroup(title: "Add & Delete", cols: [.smalls(add.prefix(4).map { RItem("field.add:" + $0.0, $0.0, $0.1) }), .smalls(add.suffix(4).map { RItem("field.add:" + $0.0, $0.0, $0.1) }), .smalls([RItem("field.delete", "Delete Field", "trash"), RItem("field.rename", "Rename Field", "pencil")])]),
            ]
        case "Table Design":
            return [
                RGroup(title: "Views", cols: [.large(RItem("view.datasheet", "Datasheet View", "tablecells"))]),
                RGroup(title: "Tools", cols: [.large(RItem("design.pk", "Primary Key", "key")), .smalls([RItem("design.insert", "Insert Rows", "plus.rectangle.on.rectangle"), RItem("design.delete", "Delete Rows", "minus.rectangle"), RItem("design.up", "Move Up", "arrow.up")]), .smalls([RItem("save", "Save", "square.and.arrow.down"), RItem("design.indexes", "Indexes", "list.number"), RItem("design.down", "Move Down", "arrow.down")])]),
            ]
        case "Query Design":
            let types: [(QueryType, String)] = [(.select, "magnifyingglass"), (.makeTable, "tablecells.badge.ellipsis"), (.append, "plus.rectangle.on.rectangle"), (.update, "pencil.line"), (.crosstab, "tablecells"), (.delete, "trash")]
            return [
                RGroup(title: "Results", cols: [.large(RItem("run", "Run", "play.fill")), .large(RItem("query.viewmenu", "View", "rectangle.split.3x1", menu: [RItem("query.design", "Design View", "ruler"), RItem("query.sql", "SQL View", "chevron.left.forwardslash.chevron.right"), RItem("query.datasheet", "Datasheet View", "tablecells")]))]),
                RGroup(title: "Query Type", cols: [.smalls(types.prefix(3).map { RItem("query.type:" + $0.0.rawValue, $0.0.rawValue, $0.1) }), .smalls(types.suffix(3).map { RItem("query.type:" + $0.0.rawValue, $0.0.rawValue, $0.1) })]),
                RGroup(title: "Query Setup", cols: [.large(RItem("query.addtable", "Show Table", "plus.square.on.square")), .smalls([RItem("query.totals", "Totals", "sum"), RItem("query.distinct", "Unique Values", "line.3.horizontal.decrease"), RItem("query.params", "Parameters", "brackets")])]),
                RGroup(title: "Save", cols: [.large(RItem("save", "Save", "square.and.arrow.down"))]),
            ]
        case "Form Design", "Report Design":
            let controls: [(String, String)] = [("Text Box", "textformat.abc"), ("Label", "character"), ("Button", "button.programmable"), ("Combo Box", "chevron.up.chevron.down"), ("Check Box", "checkmark.square"), ("Option Group", "circle.inset.filled"), ("Date Picker", "calendar"), ("Image", "photo"), ("Subform", "rectangle.split.2x1"), ("List Box", "list.bullet"), ("Tab Control", "rectangle.topthird.inset.filled"), ("Navigation", "arrow.left.arrow.right"), ("Calculated", "function")]
            if tab == "Report Design" {
                return [
                    RGroup(title: "Views", cols: [.large(RItem("report.preview", "Print Preview", "doc.text.magnifyingglass"))]),
                    RGroup(title: "Grouping & Totals", cols: [.large(RItem("report.group", "Group & Sort", "list.bullet.indent")), .smalls([RItem("report.addcol", "Add Column", "plus.rectangle"), RItem("report.delcol", "Remove Column", "minus.rectangle"), RItem("report.cond", "Conditional Format", "paintpalette")])]),
                    RGroup(title: "Page Setup", cols: [.large(RItem("report.orient", "Orientation", "rectangle.landscape.rotate")), .smalls([RItem("report.pagenum", "Page Numbers", "number"), RItem("report.date", "Date and Time", "clock")])]),
                    RGroup(title: "Output", cols: [.large(RItem("export.pdf", "Export PDF", "doc.richtext")), .large(RItem("report.print", "Print", "printer")), .large(RItem("save", "Save", "square.and.arrow.down"))]),
                ]
            }
            return [
                RGroup(title: "Views", cols: [.large(RItem("view.menu", "View", "rectangle.split.3x1", menu: [RItem("view.form", "Form View", "rectangle.and.pencil.and.ellipsis"), RItem("view.layout", "Layout View", "square.grid.2x2"), RItem("view.design", "Design View", "ruler")]))]),
                RGroup(title: "Controls", cols: [.smalls(controls.prefix(5).map { RItem("ctl.add:" + $0.0, $0.0, $0.1) }), .smalls(controls.dropFirst(5).prefix(5).map { RItem("ctl.add:" + $0.0, $0.0, $0.1) }), .smalls(controls.dropFirst(10).map { RItem("ctl.add:" + $0.0, $0.0, $0.1) })]),
                RGroup(title: "Tools", cols: [.large(RItem("form.fieldlist", "Add Existing Fields", "list.bullet.rectangle")), .smalls([RItem("form.props", "Property Sheet", "slider.horizontal.below.rectangle"), RItem("form.taborder", "Tab Order", "arrow.right.to.line"), RItem("save", "Save", "square.and.arrow.down")])]),
            ]
        case "Arrange":
            return [
                RGroup(title: "Align", cols: [.smalls([RItem("align.left", "Align Left", "align.horizontal.left"), RItem("align.right", "Align Right", "align.horizontal.right"), RItem("align.top", "Align Top", "align.vertical.top")]), .smalls([RItem("align.bottom", "Align Bottom", "align.vertical.bottom"), RItem("align.hcenter", "Center Horizontally", "align.horizontal.center"), RItem("align.vcenter", "Center Vertically", "align.vertical.center")])]),
                RGroup(title: "Size", cols: [.smalls([RItem("size.width", "Same Width", "arrow.left.and.right"), RItem("size.height", "Same Height", "arrow.up.and.down"), RItem("size.grid", "Snap to Grid", "grid")])]),
                RGroup(title: "Order", cols: [.smalls([RItem("order.front", "Bring to Front", "square.2.layers.3d.top.filled"), RItem("order.back", "Send to Back", "square.2.layers.3d.bottom.filled"), RItem("ctl.delete", "Delete Control", "trash")])]),
            ]
        case "Relationship Design":
            return [
                RGroup(title: "Tools", cols: [.large(RItem("rel.edit", "Edit Relationships", "pencil.and.list.clipboard")), .large(RItem("rel.clear", "Clear Layout", "xmark.rectangle")), .large(RItem("rel.add", "Add Tables", "plus.rectangle.on.rectangle"))]),
                RGroup(title: "Relationships", cols: [.large(RItem("rel.all", "All Relationships", "rectangle.3.group")), .large(RItem("rel.junction", "Many-to-Many Junction", "arrow.triangle.merge")), .large(RItem("save", "Save Layout", "square.and.arrow.down"))]),
            ]
        case "Macro Design":
            return [
                RGroup(title: "Tools", cols: [.large(RItem("run", "Run", "play.fill")), .large(RItem("save", "Save", "square.and.arrow.down"))]),
                RGroup(title: "Add Action", cols: [.smalls(MacroActionType.allCases.prefix(5).map { RItem("macro.add:" + $0.rawValue, $0.rawValue, "plus") }), .smalls(MacroActionType.allCases.dropFirst(5).prefix(5).map { RItem("macro.add:" + $0.rawValue, $0.rawValue, "plus") }), .smalls(MacroActionType.allCases.dropFirst(10).map { RItem("macro.add:" + $0.rawValue, $0.rawValue, "plus") })]),
                RGroup(title: "Edit", cols: [.smalls([RItem("macro.up", "Move Up", "arrow.up"), RItem("macro.down", "Move Down", "arrow.down"), RItem("macro.delete", "Delete", "trash")])]),
            ]
        case "Script":
            return [RGroup(title: "Script", cols: [.large(RItem("run", "Run Script…", "play.fill")), .large(RItem("save", "Save", "square.and.arrow.down"))])]
        default: return []
        }
    }
}

struct RibbonButton: View {
    @EnvironmentObject var app: AppState
    let item: RItem; let large: Bool
    @State private var hover = false

    var body: some View {
        let content = Group {
            if large {
                VStack(spacing: 2) {
                    Image(systemName: item.icon).font(.system(size: 24, weight: .light)).frame(height: 30)
                    Text(item.title).font(.system(size: 11)).multilineTextAlignment(.center).lineLimit(2).frame(width: 62)
                    if item.menu != nil { Image(systemName: "chevron.down").font(.system(size: 7)) }
                }.frame(minWidth: 58).padding(.vertical, 2).padding(.horizontal, 4)
            } else {
                HStack(spacing: 5) {
                    Image(systemName: item.icon).font(.system(size: 12)).frame(width: 16)
                    Text(item.title).font(.system(size: 11)).lineLimit(1)
                    Spacer(minLength: 0)
                    if item.menu != nil { Image(systemName: "chevron.down").font(.system(size: 7)) }
                }.frame(minWidth: 104, alignment: .leading).padding(.vertical, 1.5).padding(.horizontal, 4)
            }
        }
        Group {
            if let m = item.menu {
                Menu { ForEach(m) { s in Button { app.command(s.id) } label: { Label(s.title, systemImage: s.icon) } } } label: { content }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            } else {
                Button { app.command(item.id) } label: { content }.buttonStyle(.plain)
            }
        }
        .background(RoundedRectangle(cornerRadius: 2).fill(hover ? Theme.hover : Color.clear))
        .foregroundColor(Color(white: 0.15))
        .onHover { hover = $0 }
        .help(item.title)
        .accessibilityLabel(item.title)
    }
}
