import SwiftUI
import AccessKit

struct RItem: Identifiable {
    var id: String
    var title: String
    var icon: String
    var menu: [RItem]? = nil
    var enabled = true
    var selected = false     // toggled-on look (e.g. the current Query Type)
    init(_ id: String, _ title: String, _ icon: String, menu: [RItem]? = nil, enabled: Bool = true) { self.id = id; self.title = title; self.icon = icon; self.menu = menu; self.enabled = enabled }
}
enum RCol { case large(RItem), smalls([RItem]), iconStack([RItem]), gallery([RItem]), custom(AnyView) }
struct RGroup: Identifiable { var title: String; var cols: [RCol]; var id: String { title } }

struct RibbonWidthKey: PreferenceKey { static let defaultValue: CGFloat = 0; static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) } }
struct RibbonGroupWidthsKey: PreferenceKey { static let defaultValue: [Int: CGFloat] = [:]; static func reduce(value: inout [Int: CGFloat], nextValue: () -> [Int: CGFloat]) { value.merge(nextValue()) { $1 } } }
struct RibbonViewKey: PreferenceKey { static let defaultValue: CGFloat = 0; static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) } }

struct RibbonView: View {
    @EnvironmentObject var app: AppState
    @State private var query = ""
    @State private var ribbonStart = 0
    @State private var ribbonContentWidth: CGFloat = 0
    @State private var ribbonViewWidth: CGFloat = 0
    @State private var groupWidths: [Int: CGFloat] = [:]
    /// First group of the next / previous page of groups (a page is as wide as the visible ribbon).
    func ribbonPage(from start: Int, forward: Bool, count: Int) -> Int {
        var i = start, used: CGFloat = 0
        if forward { while i < count - 1, used + (groupWidths[i] ?? 120) <= ribbonViewWidth - 30 || i == start { used += groupWidths[i] ?? 120; i += 1 }; return min(i, count - 1) }
        while i > 0, used + (groupWidths[i - 1] ?? 120) <= ribbonViewWidth - 30 { i -= 1; used += groupWidths[i] ?? 120 }; return i
    }
    @State private var showResults = false

    var allTabs: [(String, Bool)] {
        [("File", false), ("Home", false), ("Create", false), ("External Data", false), ("Database Tools", false), ("Help", false)] + app.contextualTabs.map { ($0, true) }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Tab strip (light chrome like Access 365; contextual tabs are accent-coloured text)
            HStack(spacing: 0) {
                ForEach(allTabs, id: \.0) { (t, ctx) in
                    let selected = (t == "File" ? app.showBackstage : (!app.showBackstage && app.ribbonTab == t))
                    Text(t)
                        .font(.system(size: 13, weight: selected ? .semibold : .regular))
                        .foregroundColor(ctx ? Theme.accent : Theme.text)
                        .padding(.horizontal, 11).frame(height: 30)
                        .overlay(alignment: .bottom) { if selected && t != "File" { Rectangle().fill(Theme.accent).frame(height: 2).padding(.horizontal, 10) } }
                        .contentShape(Rectangle())
                        .onTapGesture { if t == "File" { app.showBackstage.toggle() } else { app.showBackstage = false; app.ribbonTab = t } }
                        .accessibilityLabel(t)
                }
                // "Tell me what you want to do"
                HStack(spacing: 6) {
                    AccessIcon(name: "magnifyingglass", size: 14, color: Theme.groupLabel)
                    TextField("Tell me what you want to do", text: $query).textFieldStyle(.plain).font(.system(size: 13)).frame(width: 240)
                        .onChange(of: query) { showResults = !$0.isEmpty }
                }
                .padding(.leading, 18)
                .popover(isPresented: $showResults, arrowEdge: .bottom) { commandResults }
                Spacer()
            }
            .padding(.leading, 12).frame(height: 38)

            // Ribbon body: white rounded panel (scrolls horizontally when the window is narrow)
            ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) { HStack(alignment: .top, spacing: 0) {
                ForEach(Array(groups(for: app.ribbonTab).enumerated()), id: \.element.id) { idx, g in
                    VStack(spacing: 0) {
                        HStack(alignment: .top, spacing: 2) {
                            ForEach(Array(g.cols.enumerated()), id: \.offset) { _, c in
                                switch c {
                                case .large(let i): RibbonButton(item: i, large: true)
                                case .smalls(let items): VStack(alignment: .leading, spacing: 0) { ForEach(items) { RibbonButton(item: $0, large: false) } }
                                case .iconStack(let items): VStack(alignment: .leading, spacing: 0) { ForEach(items) { RibbonButton(item: $0, large: false, iconOnly: true) } }
                                case .custom(let v): v
                                case .gallery(let items):
                                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(30), spacing: 2), count: (items.count + 1) / 2), spacing: 2) { ForEach(items) { RibbonButton(item: $0, large: false, iconOnly: true) } }
                                        .padding(2).overlay(RoundedRectangle(cornerRadius: 3).stroke(Theme.ribbonBorder, lineWidth: 1)).frame(width: CGFloat((items.count + 1) / 2) * 32 + 6).padding(.top, 6)
                                }
                            }
                        }.padding(.horizontal, 4).padding(.top, 4)
                        Spacer(minLength: 0)
                        Text(g.title).font(.system(size: 11)).foregroundColor(Theme.groupLabel).padding(.bottom, 3)
                    }
                    .frame(minWidth: CGFloat(g.title.count) * 6.4 + 14, maxHeight: .infinity).background(GeometryReader { gg in Color.clear.preference(key: RibbonGroupWidthsKey.self, value: [idx: gg.size.width + 1]) }).id(idx)
                    Rectangle().fill(Theme.ribbonBorder).frame(width: 1).padding(.vertical, 6)
                }
                Spacer(minLength: 0)
            }.background(GeometryReader { g in Color.clear.preference(key: RibbonWidthKey.self, value: g.size.width) }) }
            .background(GeometryReader { g in Color.clear.preference(key: RibbonViewKey.self, value: g.size.width) })
            .onPreferenceChange(RibbonGroupWidthsKey.self) { groupWidths = $0 }.onPreferenceChange(RibbonWidthKey.self) { ribbonContentWidth = $0 }.onPreferenceChange(RibbonViewKey.self) { ribbonViewWidth = $0 }
            .onChange(of: app.ribbonTab) { _ in ribbonStart = 0; proxy.scrollTo(0, anchor: .leading) }
            .overlay(alignment: .trailing) { if ribbonContentWidth > ribbonViewWidth + 4 && ribbonStart < groups(for: app.ribbonTab).count - 1 {
                Button { ribbonStart = ribbonPage(from: ribbonStart, forward: true, count: groups(for: app.ribbonTab).count); withAnimation { proxy.scrollTo(ribbonStart, anchor: .leading) } } label: { Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).frame(width: 18, height: 80).background(Color.white.opacity(0.9)).overlay(Rectangle().stroke(Theme.ribbonBorder, lineWidth: 1)) }.buttonStyle(.plain).help("Show more commands") } }
            .overlay(alignment: .leading) { if ribbonStart > 0 {
                Button { ribbonStart = ribbonPage(from: ribbonStart, forward: false, count: groups(for: app.ribbonTab).count); withAnimation { proxy.scrollTo(ribbonStart, anchor: .leading) } } label: { Image(systemName: "chevron.left").font(.system(size: 11, weight: .bold)).frame(width: 18, height: 80).background(Color.white.opacity(0.9)).overlay(Rectangle().stroke(Theme.ribbonBorder, lineWidth: 1)) }.buttonStyle(.plain).help("Show previous commands") } }
            }
            .frame(height: 115)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.white))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.black.opacity(0.08), lineWidth: 1))
            .padding(.horizontal, 8).padding(.bottom, 7)
            .disabled(app.project == nil && app.ribbonTab != "Home")
        }
        .background(Theme.chrome)
    }

    // MARK: command search
    func flat(_ i: RItem) -> [RItem] { i.menu.map { $0.flatMap(flat) } ?? [i] }
    func allCommands() -> [RItem] {
        var out: [RItem] = []; var seen = Set<String>()
        for t in ["Home", "Create", "External Data", "Database Tools"] + app.contextualTabs {
            for g in groups(for: t) { for c in g.cols {
                switch c { case .large(let i): out += flat(i); case .smalls(let a), .gallery(let a), .iconStack(let a): for i in a { out += flat(i) }; case .custom: break } } }
        }
        return out.filter { seen.insert($0.id).inserted && $0.enabled }
    }
    var commandResults: some View {
        let q = query.lowercased()
        let hits = allCommands().filter { $0.title.lowercased().contains(q) }.prefix(10)
        return VStack(alignment: .leading, spacing: 0) {
            if hits.isEmpty { Text("No commands match “\(query)”").font(.system(size: 12)).foregroundColor(Theme.groupLabel).padding(10) }
            ForEach(Array(hits)) { h in
                Button { showResults = false; query = ""; app.command(h.id) } label: {
                    HStack(spacing: 8) { Image(systemName: h.icon).frame(width: 18); Text(h.title).font(.system(size: 12)); Spacer() }.padding(.horizontal, 10).frame(height: 26).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }.frame(width: 280).padding(.vertical, 4)
    }

    // MARK: ribbon definitions
    var openWindowItems: [RItem] { app.tabs.map { RItem("window.tab:\($0.id.uuidString)", $0.title, "square.on.square") } }
    func groups(for tab: String) -> [RGroup] {
        let kind = app.activeDoc?.kind
        switch tab {
        case "Home":
            var viewItems: [RItem] = [RItem("view.datasheet", "Datasheet View", "tablecells"), RItem("view.design", "Design View", "ruler")]
            if case .formDesign = kind { viewItems = [RItem("view.form", "Form View", "rectangle.and.pencil.and.ellipsis"), RItem("view.layout", "Layout View", "square.grid.2x2"), RItem("view.design", "Design View", "ruler")] }
            if case .form = kind { viewItems = [RItem("view.form", "Form View", "rectangle.and.pencil.and.ellipsis"), RItem("view.layout", "Layout View", "square.grid.2x2"), RItem("view.design", "Design View", "ruler")] }
            return [
                RGroup(title: "Views", cols: [.large(RItem("view.menu", "View", "rectangle.split.3x1", menu: viewItems))]),
                RGroup(title: "Clipboard", cols: [.large(RItem("paste", "Paste", "doc.on.clipboard", menu: [RItem("paste", "Paste", "doc.on.clipboard"), RItem("edit.pasteappend", "Paste Append", "plus.rectangle.on.rectangle")])), .smalls([RItem("cut", "Cut", "scissors"), RItem("copy", "Copy", "doc.on.doc")])]),
                RGroup(title: "Sort & Filter", cols: [.large(RItem("filter.menu", "Filter", "line.3.horizontal.decrease", menu: [RItem("filter.byform", "Filter by Form", "line.3.horizontal.decrease"), RItem("filter.advanced", "Advanced Filter/Sort…", "slider.horizontal.3")])),
                                                      .smalls([RItem("sort.asc", "Ascending", "arrow.up"), RItem("sort.desc", "Descending", "arrow.down"), RItem("sort.clear", "Remove Sort", "xmark.circle")]),
                                                      .smalls([RItem("filter.selection", "Selection", "line.3.horizontal.decrease"), RItem("filter.advanced", "Advanced", "slider.horizontal.3", menu: [RItem("filter.byform", "Filter by Form", "line.3.horizontal.decrease"), RItem("filter.advanced", "Advanced Filter/Sort…", "slider.horizontal.3")]), RItem("filter.toggle", "Toggle Filter", "line.3.horizontal.decrease.circle")])]),
                RGroup(title: "Records", cols: [.large(RItem("record.refresh", "Refresh All", "arrow.clockwise")),
                                                .smalls([RItem("record.new", "New", "plus.rectangle"), RItem("save", "Save", "square.and.arrow.down"), RItem("record.delete", "Delete", "trash")]),
                                                .smalls([RItem("record.totals", "Totals", "sum"), RItem("spell", "Spelling", "textformat.abc"), RItem("records.more", "More", "ellipsis", menu: [RItem("ds.rowheight", "Row Height…", "arrow.up.and.down")])])]),
                RGroup(title: "Find", cols: [.large(RItem("find", "Find", "magnifyingglass")), .iconStack([RItem("replace", "Replace", "arrow.left.arrow.right"),
                    RItem("goto.menu", "Go To", "arrow.right", menu: [RItem("goto:First", "First", "backward.end"), RItem("goto:Previous", "Previous", "arrowtriangle.left"), RItem("goto:Next", "Next", "arrowtriangle.right"), RItem("goto:Last", "Last", "forward.end"), RItem("goto:New", "New", "plus.rectangle")]),
                    RItem("select.all", "Select", "checkmark.rectangle")])]),
                RGroup(title: "Window", cols: [.large(RItem("window.fit", "Size to Fit Form", "arrow.up.left.and.arrow.down.right", enabled: { if case .form = kind { return true }; return false }())), .large(RItem("window.switch", "Switch Windows", "square.on.square", menu: openWindowItems))]),
                RGroup(title: "Text Formatting", cols: [.smalls([RItem("fmt.bold", "Bold", "bold"), RItem("fmt.sizemenu", "Font Size", "textformat.size", menu: [9, 10, 11, 12, 14, 16, 18, 20].map { RItem("fmt.size:\($0)", "\($0)", "textformat") })]),
                                                      .smalls([RItem("fmt.altmenu", "Alternate Row Color", "rectangle.grid.1x2", menu: [RItem("fmt.alt", "Toggle Stripes", "rectangle.grid.1x2")] + [("Light Gray", "#F4F4F4"), ("Light Blue", "#E8F1FA"), ("Light Yellow", "#FFF9E0"), ("Light Green", "#EAF4E4"), ("Light Rose", "#FBEAEA")].map { RItem("fmt.altcolor:" + $0.1, $0.0, "circle.fill") }), RItem("fmt.grid", "Gridlines", "grid"), RItem("ds.condfmt", "Conditional Formatting", "paintpalette")])]),
                RGroup(title: "Zoom", cols: [.large(RItem("zoom.menu", "Zoom", "magnifyingglass", menu: [50, 75, 100, 125, 150, 200].map { RItem("zoom:\($0)", "\($0)%", "magnifyingglass") }))]),
            ]
        case "Create":
            return [
                RGroup(title: "Templates", cols: [.large(RItem("new.formtemplate", "Application Parts", "square.grid.2x2", menu: FormDef.templates.map { RItem("new.formtpl:" + $0.name, $0.name, "rectangle.and.pencil.and.ellipsis") }))]),
                RGroup(title: "Tables", cols: [.large(RItem("new.table", "Table", "tablecells.badge.ellipsis")), .large(RItem("new.tabledesign", "Table Design", "ruler"))]),
                RGroup(title: "Queries", cols: [.large(RItem("new.querywizard", "Query Wizard", "wand.and.stars", menu: [RItem("new.dupquery", "Find Duplicates Query…", "square.on.square"), RItem("new.unmatchedquery", "Find Unmatched Query…", "rectangle.on.rectangle"), RItem("new.querywizard", "Simple Query Wizard…", "wand.and.stars"), RItem("new.passthrough", "Pass-Through Query", "terminal")])), .large(RItem("new.query", "Query Design", "rectangle.and.text.magnifyingglass")), .large(RItem("new.sql", "SQL Query", "chevron.left.forwardslash.chevron.right"))]),
                RGroup(title: "Forms", cols: [.large(RItem("new.form", "Form", "rectangle.and.pencil.and.ellipsis")), .large(RItem("new.formdesign", "Form Design", "ruler")), .large(RItem("new.blankform", "Blank Form", "rectangle")),
                    .smalls([RItem("new.formwizard", "Form Wizard", "wand.and.stars"), RItem("new.navform", "Navigation", "rectangle.split.3x1", menu: [RItem("new.navform", "Horizontal Tabs", "rectangle.split.3x1")]),
                             RItem("new.moreforms", "More Forms", "rectangle.grid.2x2", menu: [RItem("new.switchboard", "Switchboard", "square.grid.3x3")])])]),
                RGroup(title: "Reports", cols: [.large(RItem("new.report", "Report", "doc.text.below.ecg")), .large(RItem("new.reportdesign", "Report Design", "ruler")), .large(RItem("new.blankreport", "Blank Report", "doc")), .smalls([RItem("new.reportwizard", "Report Wizard", "wand.and.stars"), RItem("new.labels", "Labels", "rectangle.grid.2x2")])]),
                RGroup(title: "Macros & Code", cols: [.large(RItem("new.macro", "Macro", "gearshape.2")), .smalls([RItem("new.module", "Module", "curlybraces"), RItem("new.classmodule", "Class Module", "cube"), RItem("new.vba", "Visual Basic", "chevron.left.forwardslash.chevron.right")])]),
            ]
        case "External Data":
            return [
                RGroup(title: "Import & Link", cols: [.large(RItem("import.menu", "New Data Source", "square.and.arrow.down.on.square", menu: [
                    RItem("import.csv", "Text / CSV File", "doc.plaintext"), RItem("import.tsv", "Tab-Separated File", "doc.plaintext"), RItem("import.xlsx", "Excel Workbook", "tablecells"),
                    RItem("import.json", "JSON File", "curlybraces"), RItem("import.xml", "XML File", "chevron.left.forwardslash.chevron.right"), RItem("import.sqlite", "SQLite Database", "cylinder"), RItem("import.access", "Access Database", "externaldrive")])),
                    .smalls([RItem("spec.run", "Saved Imports", "square.and.arrow.down"), RItem("link.manager", "Linked Table Manager", "link")]),
                    .large(RItem("link.menu", "Link to Data Source", "link", menu: [
                    RItem("link.csv", "Text / CSV File", "doc.plaintext"), RItem("link.xlsx", "Excel Workbook", "tablecells"), RItem("link.xml", "XML File", "chevron.left.forwardslash.chevron.right"),
                    RItem("link.json", "JSON File", "curlybraces"), RItem("link.sqlite", "SQLite Table", "cylinder"), RItem("link.access", "Access Database", "externaldrive")])),
                    .smalls([RItem("link.refreshall", "Refresh All Links", "arrow.clockwise"), RItem("link.refresh", "Refresh Link…", "arrow.triangle.2.circlepath"), RItem("link.unlink", "Convert to Local Table…", "xmark")])]),
                RGroup(title: "Export", cols: [.large(RItem("spec.run", "Saved Exports", "square.and.arrow.up", menu: [RItem("spec.save", "Save Export…", "square.and.arrow.down"), RItem("spec.run", "Run Saved Export…", "play")])),
                    .large(RItem("export.xlsx", "Excel", "tablecells")), .large(RItem("export.csv", "Text File", "doc.plaintext")), .large(RItem("export.pdf", "PDF or XPS", "doc.richtext")),
                    .smalls([RItem("export.accdb", "Access", "externaldrive"), RItem("export.json", "JSON", "curlybraces"),
                             RItem("export.more", "More", "ellipsis", menu: [RItem("export.tsv", "Tab-Separated File", "doc.plaintext"), RItem("export.html", "HTML Document", "doc.richtext"), RItem("export.txt", "Fixed-Width Text", "doc.plaintext"), RItem("export.rtf", "Rich Text / Word", "doc.richtext"), RItem("export.xml", "XML File", "chevron.left.forwardslash.chevron.right"), RItem("export.sqlite", "SQLite Database", "cylinder")])])]),
            ]
        case "Database Tools":
            return [
                RGroup(title: "Tools", cols: [.large(RItem("tools.compact", "Compact and Repair Database", "arrow.triangle.2.circlepath")), .smalls([RItem("tools.startup", "Startup Options", "gearshape"), RItem("tools.password", "Encrypt with Password…", "key")])]),
                RGroup(title: "Macro", cols: [.large(RItem("new.vba", "Visual Basic", "chevron.left.forwardslash.chevron.right")), .large(RItem("macro.runany", "Run Macro", "play"))]),
                RGroup(title: "Relationships", cols: [.large(RItem("tools.relationships", "Relationships", "point.3.connected.trianglepath.dotted")), .large(RItem("tools.dependencies", "Object Dependencies", "link")), .large(RItem("tools.relreport", "Relationship Report", "doc.richtext"))]),
                RGroup(title: "Analyze", cols: [.smalls([RItem("tools.documenter", "Database Documenter", "doc.text"), RItem("tools.planner", "Analyze Performance", "speedometer"), RItem("tools.analyzetable", "Analyze Table", "rectangle.split.2x1")]), .smalls([RItem("tools.stats", "Database Statistics", "chart.bar"), RItem("tools.integrity", "Integrity Check", "checkmark.shield")])]),
                RGroup(title: "Move Data", cols: [.large(RItem("tools.split", "Access Database", "square.split.2x1"))]),
                RGroup(title: "Maintain", cols: [.smalls([RItem("tools.indexes", "Indexes", "list.number"), RItem("tools.duplicates", "Find Duplicates", "square.on.square")]),
                                                 .smalls([RItem("tools.backup", "Back Up Database", "externaldrive.badge.plus"), RItem("tools.restore", "Restore Backup", "externaldrive.badge.checkmark")])]),
            ]
        case "Table Fields":
            let f = app.activeController?.selectedField
            func cmd(_ id: String) { app.command(id) }
            let fmtOptions: [(String, String)] = {
                guard let f = f else { return [] }
                switch f.type {
                case .decimal, .single, .double, .integer, .bigInteger: return [("General Number", ""), ("Fixed", "Fixed"), ("Standard", "Standard"), ("Percent", "Percent"), ("Scientific", "Scientific")]
                case .dateTime: return [("General Date", ""), ("Short Date", "Short Date"), ("Medium Date", "Medium Date"), ("Long Date", "Long Date")]
                case .shortText, .longText: return [("(none)", ""), ("> (UPPERCASE)", ">"), ("< (lowercase)", "<")]
                default: return [] }
            }()
            let formatting = VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) { Text("Data Type:").font(.system(size: 12)).foregroundColor(Theme.text).frame(width: 66, alignment: .trailing)
                    AccessPicker(selection: Binding(get: { f?.type ?? .shortText }, set: { cmd("field.type:" + $0.rawValue) }), options: FieldType.allCases.map { ($0.rawValue, $0) }, width: 130).disabled(f == nil) }
                HStack(spacing: 6) { Text("Format:").font(.system(size: 12)).foregroundColor(fmtOptions.isEmpty ? Theme.textDisabled : Theme.text).frame(width: 66, alignment: .trailing)
                    AccessPicker(selection: Binding(get: { f?.format ?? "" }, set: { cmd("field.format:" + $0) }), options: fmtOptions.isEmpty ? [("Formatting", "")] : fmtOptions, width: 130).disabled(fmtOptions.isEmpty).opacity(fmtOptions.isEmpty ? 0.5 : 1) }
                HStack(spacing: 14) {
                    ForEach([("$", "field.format:Currency", "Currency"), ("%", "field.format:Percent", "Percent"), (",", "field.format:Standard", "Standard")], id: \.1) { t, c, h in
                        Text(t).font(.system(size: 16)).foregroundColor(f?.type.isNumeric == true ? Theme.text : Theme.textDisabled).frame(width: 26, height: 22).contentShape(Rectangle()).onTapGesture { if f?.type.isNumeric == true { cmd(c) } }.help(h) }
                }.padding(.leading, 72)
            }.padding(.horizontal, 6).padding(.top, 8)
            func chk(_ title: String, _ on: Bool, _ id: String, enabled: Bool = true) -> some View {
                HStack(spacing: 6) { Image(systemName: on ? "checkmark.square" : "square").font(.system(size: 14)); Text(title).font(.system(size: 12)) }
                    .foregroundColor(enabled && f != nil ? Theme.text : Theme.textDisabled).padding(.vertical, 3).contentShape(Rectangle()).onTapGesture { if enabled && f != nil { cmd(id) } }
            }
            let validation = HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) { chk("Required", f?.required ?? false, "field.required", enabled: !(f?.isPrimaryKey ?? false)); chk("Unique", (f?.unique ?? false) || (f?.isPrimaryKey ?? false), "field.unique", enabled: !(f?.isPrimaryKey ?? false)); chk("Indexed", (f?.indexed ?? false) || (f?.isPrimaryKey ?? false) || (f?.unique ?? false), "field.indexed", enabled: !((f?.isPrimaryKey ?? false) || (f?.unique ?? false))) }
                RibbonButton(item: RItem("field.validation", "Validation", "checkmark.rectangle", menu: [RItem("field.rule", "Field Validation Rule…", "checkmark.shield"), RItem("field.rulemsg", "Field Validation Message…", "text.bubble")]), large: true)
            }.padding(.horizontal, 8).padding(.top, 6)
            return [
                RGroup(title: "Views", cols: [.large(RItem("view.design", "Design View", "ruler"))]),
                RGroup(title: "Add & Delete", cols: [.large(RItem("field.add:Short Text", "Short Text", "textformat")), .large(RItem("field.add:Number", "Number", "number")), .large(RItem("field.add:Currency", "Currency", "dollarsign.circle")),
                    .smalls([RItem("field.add:Date & Time", "Date & Time", "calendar"), RItem("field.add:Yes/No", "Yes/No", "checkmark.square"),
                             RItem("field.more", "More Fields", "ellipsis", menu: [RItem("field.add:Long Text", "Long Text", "text.alignleft"), RItem("field.add:Hyperlink", "Hyperlink", "link"), RItem("field.add:Attachment", "Attachment", "paperclip"), RItem("field.add:Calculated", "Calculated Field", "function")])]),
                    .large(RItem("field.delete", "Delete", "xmark.rectangle"))]),
                RGroup(title: "Properties", cols: [.smalls([RItem("field.rename", "Name & Caption", "pencil", enabled: f != nil), RItem("field.default", "Default Value", "equal", enabled: f != nil && f?.type != .calculated), RItem("field.size", "Field Size", "arrow.left.and.right", enabled: f?.type == .shortText)]),
                                                   .smalls([RItem("field.desc", "Description", "text.alignleft", enabled: f != nil), RItem("field.expr", "Modify Expression", "function", enabled: f?.type == .calculated)])]),
                RGroup(title: "Formatting", cols: [.custom(AnyView(formatting))]),
                RGroup(title: "Field Validation", cols: [.custom(AnyView(validation))]),
            ]
        case "Help":
            return [RGroup(title: "Help", cols: [.large(RItem("help.docs", "Help", "questionmark.circle")), .smalls([RItem("help.shortcuts", "Keyboard Shortcuts", "keyboard"), RItem("help.about", "About", "info.circle")])])]
        case "Table Design":
            return [
                RGroup(title: "Views", cols: [.large(RItem("view.menu", "View", "tablecells", menu: [RItem("view.datasheet", "Datasheet View", "tablecells"), RItem("view.design", "Design View", "ruler")]))]),
                RGroup(title: "Tools", cols: [.large(RItem("design.pk", "Primary Key", "key")), .large(RItem("design.builder", "Builder", "wand.and.stars")), .large(RItem("design.test", "Test Validation Rules", "checkmark.shield")),
                                              .smalls([RItem("design.insert", "Insert Rows", "plus.rectangle.on.rectangle"), RItem("design.delete", "Delete Rows", "minus.rectangle"), RItem("design.up", "Move Up", "arrow.up")]),
                                              .smalls([RItem("save", "Save", "square.and.arrow.down"), RItem("design.down", "Move Down", "arrow.down")])]),
                RGroup(title: "Show/Hide", cols: [.large(RItem("design.props", "Property Sheet", "list.bullet.rectangle")), .large(RItem("design.indexes", "Indexes", "list.number"))]),
                RGroup(title: "Field, Record & Table Events", cols: [.large(RItem("design.dmmenu", "Create Data Macros", "gearshape.2", menu: Project.dataMacroEvents.map { RItem("design.dm:" + $0, $0.replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression), "gearshape") }))]),
                RGroup(title: "Relationships", cols: [.large(RItem("tools.relationships", "Relationships", "point.3.connected.trianglepath.dotted")), .large(RItem("tools.dependencies", "Object Dependencies", "link"))]),
            ]
        case "Query Design":
            func qt(_ t: QueryType, _ icon: String) -> RItem { var i = RItem("query.type:" + t.rawValue, t.rawValue, icon); i.selected = (app.activeController?.queryType ?? "Select") == t.rawValue; return i }
            let top = app.activeController?.queryTop ?? 0
            return [
                RGroup(title: "Results", cols: [.large(RItem("query.viewmenu", "View", "rectangle.split.3x1", menu: [RItem("query.design", "Design View", "ruler"), RItem("query.sql", "SQL View", "chevron.left.forwardslash.chevron.right"), RItem("query.datasheet", "Datasheet View", "tablecells")])), .large(RItem("run", "Run", "play.fill"))]),
                RGroup(title: "Query Type", cols: [.large(qt(.select, "magnifyingglass")), .large(qt(.makeTable, "tablecells.badge.ellipsis")), .large(qt(.append, "plus.rectangle.on.rectangle")), .large(qt(.update, "pencil.line")), .large(qt(.crosstab, "tablecells")), .large(qt(.delete, "trash")),
                                                   .smalls([RItem("query.union", "Union", "rectangle.on.rectangle"), RItem("query.ddl", "Data Definition", "doc.text")])]),
                RGroup(title: "Query Setup", cols: [.large(RItem("query.addtable", "Add Tables", "plus.square.on.square")),
                                                    .smalls([RItem("query.inscol", "Insert Columns", "plus.rectangle"), RItem("query.delcol", "Delete Columns", "minus.rectangle"),
                                                             RItem("query.return", "Return: \(top == 0 ? "All" : String(top))", "line.3.horizontal.decrease", menu: [0, 5, 25, 100].map { RItem("query.top:\($0)", $0 == 0 ? "All" : "\($0)", "number") })])]),
                RGroup(title: "Show/Hide", cols: [.large(RItem("query.totals", "Totals", "sum")), .large(RItem("query.params", "Parameters", "brackets")), .smalls([RItem("query.distinct", "Unique Values", "line.3.horizontal.decrease"), RItem("query.tablenames", "Table Names", "list.bullet.rectangle")])]),
            ]
        case "Form Design", "Report Design", "Page Setup":
            let controls: [(String, String)] = [("Text Box", "textformat.abc"), ("Label", "character"), ("Button", "button.programmable"), ("Combo Box", "chevron.up.chevron.down"), ("Check Box", "checkmark.square"), ("Option Group", "circle.inset.filled"), ("Date Picker", "calendar"), ("Image", "photo"), ("Subform", "rectangle.split.2x1"), ("List Box", "list.bullet"), ("Tab Control", "rectangle.topthird.inset.filled"), ("Navigation", "arrow.left.arrow.right"), ("Calculated", "function")]
            if tab == "Report Design" {
                return [
                    RGroup(title: "Views", cols: [.large(RItem("view.menu", "View", "rectangle.split.3x1", menu: [RItem("report.layout", "Layout View", "square.grid.2x2"), RItem("report.preview", "Print Preview", "doc.text.magnifyingglass"), RItem("report.design", "Design View", "ruler")]))]),
                    RGroup(title: "Grouping & Totals", cols: [.large(RItem("report.group", "Group & Sort", "list.bullet.indent")), .large(RItem("report.hidedetails", "Hide Details", "eye.slash"))]),
                    RGroup(title: "Themes", cols: [.large(RItem("theme.menu", "Themes", "paintpalette", menu: DesignTheme.all.map { RItem("theme:" + $0.name, $0.name, "paintpalette") }))]),
                RGroup(title: "Header / Footer", cols: [.large(RItem("report.pagenum", "Page Numbers", "number")), .smalls([RItem("report.date", "Date and Time", "clock")])]),
                    RGroup(title: "Tools", cols: [.large(RItem("report.addcol", "Add Existing Fields", "plus.rectangle")), .smalls([RItem("report.delcol", "Remove Column", "minus.rectangle"), RItem("report.cond", "Conditional Format", "paintpalette")])]),
                ]
            }
            if tab == "Page Setup" {
                return [
                    RGroup(title: "Page Layout", cols: [.large(RItem("report.orient", "Orientation", "rectangle.landscape.rotate"))]),
                    RGroup(title: "Output", cols: [.large(RItem("export.pdf", "Export PDF", "doc.richtext")), .large(RItem("report.html", "Export HTML", "globe")), .large(RItem("report.print", "Print", "printer")), .large(RItem("save", "Save", "square.and.arrow.down"))]),
                ]
            }
            return [
                RGroup(title: "Views", cols: [.large(RItem("view.menu", "View", "rectangle.split.3x1", menu: [RItem("view.form", "Form View", "rectangle.and.pencil.and.ellipsis"), RItem("view.layout", "Layout View", "square.grid.2x2"), RItem("view.design", "Design View", "ruler")]))]),
                RGroup(title: "Themes", cols: [.large(RItem("theme.menu", "Themes", "paintpalette", menu: DesignTheme.all.map { RItem("theme:" + $0.name, $0.name, "paintpalette") }))]),
                RGroup(title: "Controls", cols: [.gallery(controls.map { RItem("ctl.add:" + $0.0, $0.0, $0.1) })]),
                RGroup(title: "Header / Footer", cols: [.smalls([RItem("form.title", "Title", "doc.text"), RItem("form.datetime", "Date and Time", "calendar.badge.clock")])]),
                RGroup(title: "Tools", cols: [.large(RItem("form.fieldlist", "Add Existing Fields", "list.bullet.rectangle")), .large(RItem("form.props", "Property Sheet", "slider.horizontal.below.rectangle")), .large(RItem("form.taborder", "Tab Order", "arrow.right.to.line")), .smalls([RItem("save", "Save", "square.and.arrow.down")])]),
            ]
        case "Format":
            let swatches: [(String, String)] = [("Black", "#000000"), ("Dark Gray", "#595959"), ("Red", "#C00000"), ("Orange", "#ED7D31"), ("Green", "#548235"), ("Blue", "#2F5597"), ("Purple", "#7030A0"), ("White", "#FFFFFF"), ("Light Gray", "#F2F2F2"), ("Light Blue", "#DDEBF7"), ("Light Yellow", "#FFF2CC")]
            return [
                RGroup(title: "Selection", cols: [.large(RItem("fmt.ctl.selectall", "Select All", "checkmark.rectangle")), .large(RItem("fmt.ctl.painter", "Format Painter", "paintbrush"))]),
                RGroup(title: "Font", cols: [.smalls([RItem("fmt.ctl.fontmenu", "Font", "textformat", menu: ["Helvetica", "Helvetica Neue", "Arial", "Georgia", "Verdana", "Times New Roman", "Courier New", "Menlo"].map { RItem("fmt.ctl.font:" + $0, $0, "textformat") }),
                                                       RItem("fmt.ctl.sizemenu", "Font Size", "textformat.size", menu: [9, 10, 11, 12, 14, 16, 18, 22, 28].map { RItem("fmt.ctl.size:\($0)", "\($0)", "textformat") }),
                                                       RItem("fmt.ctl.bold", "Bold", "bold")]),
                                              .smalls([RItem("fmt.ctl.italic", "Italic", "textformat"), RItem("fmt.ctl.underline", "Underline", "textformat"),
                                                       RItem("fmt.ctl.foremenu", "Font Color", "a.circle", menu: swatches.map { RItem("fmt.ctl.fore:" + $0.1, $0.0, "circle.fill") })]),
                                              .smalls([RItem("fmt.ctl.alignl", "Align Left", "text.alignleft"), RItem("fmt.ctl.alignc", "Center", "text.aligncenter"), RItem("fmt.ctl.alignr", "Align Right", "text.alignright")])]),
                RGroup(title: "Number", cols: [.smalls([RItem("fmt.ctl.nfmenu", "Format", "number", menu: NumberFormat.names.map { RItem("fmt.ctl.nf:" + $0, $0, "number") }), RItem("fmt.ctl.nf:Currency", "Currency", "dollarsign.circle"), RItem("fmt.ctl.nf:Percent", "Percent", "number")]),
                                              .smalls([RItem("fmt.ctl.nf:Standard", "Comma", "number"), RItem("fmt.ctl.dec+", "Increase Decimal", "plus"), RItem("fmt.ctl.dec-", "Decrease Decimal", "minus.rectangle")])]),
                RGroup(title: "Control Formatting", cols: [.large(RItem("form.condfmt", "Conditional Formatting", "paintpalette")), .smalls([RItem("fmt.ctl.backmenu", "Background Color", "paintbucket", menu: swatches.map { RItem("fmt.ctl.back:" + $0.1, $0.0, "circle.fill") }),
                                                                  RItem("fmt.ctl.bordermenu", "Border Color", "square.dashed", menu: swatches.map { RItem("fmt.ctl.border:" + $0.1, $0.0, "circle.fill") })])]),
            ]
        case "Arrange":
            return [
                RGroup(title: "Sizing & Ordering", cols: [
                    .large(RItem("size.menu", "Size/Space", "arrow.left.and.right", menu: [RItem("size.width", "Same Width", "arrow.left.and.right"), RItem("size.height", "Same Height", "arrow.up.and.down"), RItem("size.grid", "Snap to Grid", "grid")])),
                    .large(RItem("align.menu", "Align", "align.horizontal.left", menu: [RItem("align.left", "Left", "align.horizontal.left"), RItem("align.right", "Right", "align.horizontal.right"), RItem("align.top", "Top", "align.vertical.top"), RItem("align.bottom", "Bottom", "align.vertical.bottom"), RItem("align.hcenter", "Center Horizontally", "align.horizontal.center"), RItem("align.vcenter", "Center Vertically", "align.vertical.center")])),
                    .large(RItem("order.front", "Bring to Front", "square.2.layers.3d.top.filled")), .large(RItem("order.back", "Send to Back", "square.2.layers.3d.bottom.filled"))]),
                RGroup(title: "Control", cols: [.large(RItem("ctl.delete", "Delete Control", "trash"))]),
            ]
        case "Relationships Design":
            return [
                RGroup(title: "Tools", cols: [.large(RItem("rel.edit", "Edit Relationships", "pencil.and.list.clipboard")), .smalls([RItem("rel.clear", "Clear Layout", "xmark"), RItem("rel.junction", "Many-to-Many Junction", "arrow.triangle.merge")])]),
                RGroup(title: "Relationships", cols: [.large(RItem("rel.add", "Add Tables", "plus.rectangle.on.rectangle")), .smalls([RItem("rel.hide", "Hide Table", "eye.slash"), RItem("rel.direct", "Direct Relationships", "point.topleft.down.curvedto.point.bottomright.up"), RItem("rel.all", "All Relationships", "rectangle.3.group")]),
                                                         .large(RItem("rel.close", "Close", "xmark.rectangle")), .smalls([RItem("save", "Save Layout", "square.and.arrow.down")])]),
            ]
        case "Macro Design":
            return [
                RGroup(title: "Tools", cols: [.large(RItem("run", "Run", "play.fill")), .large(RItem("save", "Save", "square.and.arrow.down"))]),
                RGroup(title: "Actions", cols: [.large(RItem("macro.addmenu", "Add New Action", "plus.rectangle", menu: MacroActionType.allCases.map { RItem("macro.add:" + $0.rawValue, $0.rawValue, "plus") }))]),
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
    var iconOnly = false
    @State private var hover = false
    var disabled: Bool { app.project == nil && !item.id.hasPrefix("new.db") }

    var body: some View {
        let content = Group {
            if iconOnly {
                AccessIcon(name: item.icon, size: 18).frame(width: 28, height: 28)
            } else if large {
                VStack(spacing: 3) {
                    AccessIcon(name: item.icon, size: 32).frame(height: 34)
                    Text(item.title).font(.system(size: 12)).multilineTextAlignment(.center).lineLimit(3).fixedSize(horizontal: !item.title.contains(" "), vertical: true).frame(minWidth: 64, maxWidth: item.title.contains(" ") ? 100 : nil)
                    if item.menu != nil { AccessIcon(name: "chevron.down", size: 10) }
                }.frame(minWidth: 62).padding(.vertical, 3).padding(.horizontal, 4)
            } else {
                HStack(spacing: 6) {
                    AccessIcon(name: item.icon, size: 16).frame(width: 18)
                    Text(item.title).font(.system(size: 12)).lineLimit(1).fixedSize()
                    Spacer(minLength: 0)
                    if item.menu != nil { AccessIcon(name: "chevron.down", size: 10) }
                }.padding(.vertical, 2.5).padding(.horizontal, 5).frame(minWidth: 112, alignment: .leading).fixedSize(horizontal: true, vertical: false)
            }
        }
        Group {
            if let m = item.menu {
                AccessMenuButton(entries: { m.map { s in MenuEntry(title: s.title, icon: s.icon, large: item.id.hasSuffix("viewmenu") || item.id == "view.menu", action: { app.command(s.id) }) } }) { content }
            } else {
                Button { app.command(item.id) } label: { content }.buttonStyle(.plain)
            }
        }
        .background(RoundedRectangle(cornerRadius: 3).fill(item.selected ? Color(white: 0.87) : (hover && !disabled ? Theme.hover : Color.clear)))
        .overlay(item.selected ? RoundedRectangle(cornerRadius: 3).stroke(Color(white: 0.45), lineWidth: 1) : nil)
        .foregroundColor(disabled ? Theme.textDisabled : Theme.text)
        .opacity(item.enabled ? 1 : 0.5)
        .onHover { hover = $0 }
        .help(item.title)
        .accessibilityLabel(item.title)
    }
}
