import SwiftUI
import PDFKit
import AccessKit

struct PDFPreview: NSViewRepresentable {
    let url: URL?; var version: Int
    func makeNSView(context: Context) -> PDFView { let v = PDFView(); v.autoScales = true; v.displayMode = .singlePageContinuous; v.backgroundColor = NSColor(white: 0.85, alpha: 1); return v }
    func updateNSView(_ v: PDFView, context: Context) { if let u = url { v.document = PDFDocument(url: u) } else { v.document = nil } }
}

struct ReportDocView: View {
    @EnvironmentObject var app: AppState
    let name: String; let controller: DocController
    @State private var def = ReportDef()
    @State private var mode = Int(ProcessInfo.processInfo.environment["ACCESSMAC_REPORTMODE"] ?? "") ?? 0     // 0 Layout View, 1 Print Preview, 2 Design View
    @State private var pdfURL: URL?
    @State private var pdfVersion = 0
    @State private var pages = 0
    @State private var loaded = false
    @State private var fields: [FieldDef] = []
    @State private var selCol: UUID?
    @State private var condField = ""

    var tables: [String] { (try? app.project?.tableNames()) ?? [] }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    ForEach([("Layout View", 0), ("Print Preview", 1), ("Design View", 2)], id: \.1) { t, v in
                        Text(t).font(.system(size: 12)).foregroundColor(Theme.text).padding(.horizontal, 12).frame(height: 24)
                            .background(mode == v ? Color.white : Color.clear).overlay(alignment: .bottom) { if mode == v { Rectangle().fill(Theme.accent).frame(height: 2) } }
                            .contentShape(Rectangle()).onTapGesture { mode = v }
                    }
                    Spacer(); if mode == 1 { Text("\(pages) page(s)").font(.system(size: 11)).foregroundColor(Theme.groupLabel).padding(.trailing, 8) }
                }.frame(height: 26).background(Theme.docBg)
                switch mode { case 1: PDFPreview(url: pdfURL, version: pdfVersion); case 2: designSchematic; default: layoutView }
            }
            props.frame(width: 300)
        }
        .onAppear { load() }.undoTracking($def, controller)
        .onChange(of: mode) { if $0 == 1 { render() } }
    }

    /// Access-style Report Layout view: grey-blue header band (icon, title, date/time), plain column headers, bordered detail cells.
    func numField(_ label: String, _ b: Binding<Double>) -> some View {
        HStack(spacing: 2) { Text(label).font(.system(size: 10)); TextField("", value: b, formatter: NumberFormatter()).textFieldStyle(.roundedBorder).frame(width: 46) }
    }
    /// Free-form header/footer controls as they will print (page 1 values).
    func freeBand(_ band: String, width: CGFloat, scale: CGFloat, lines: [ReportEngine.Line]) -> some View {
        let h = CGFloat(ReportEngine.bandHeight(def, band: band)) * scale
        let records = lines.filter { $0.kind == .detail }.count
        return ZStack(alignment: .topLeading) {
            Color.white
            ForEach(def.controls.indices.filter { def.controls[$0].band == band }, id: \.self) { i in
                let c = def.controls[i]
                let x = CGFloat(c.x) * scale + 12, y = CGFloat(c.y) * scale, w = CGFloat(c.w) * scale, ch = CGFloat(c.h) * scale
                let selected = selCtl == c.id
                ZStack(alignment: .topLeading) {
                    switch c.kind {
                    case "line": Path { p in p.move(to: CGPoint(x: 0, y: 0)); p.addLine(to: CGPoint(x: w, y: ch)) }.stroke(Color(hexString: c.color), lineWidth: 1).frame(width: max(w, 8), height: max(ch, 8), alignment: .topLeading)
                    case "rect": Rectangle().stroke(Color(hexString: c.color), lineWidth: 1).frame(width: max(w, 8), height: max(ch, 8))
                    default: Text(ReportEngine.controlText(c, project: app.project!, page: 1, pages: 1, records: records)).font(.system(size: CGFloat(c.size) * scale * 0.85, weight: c.bold ? .bold : .regular)).foregroundColor(Color(hexString: c.color))
                        .frame(width: max(w, 8), height: max(ch, 8), alignment: c.align == "right" ? .topTrailing : (c.align == "center" ? .top : .topLeading))
                    }
                    if selected { Rectangle().stroke(Theme.accent, style: StrokeStyle(lineWidth: 1, dash: [3, 2])).frame(width: max(w, 8), height: max(ch, 8))
                        Circle().fill(Theme.accent).frame(width: 8, height: 8).offset(x: max(w, 8) - 4, y: max(ch, 8) - 4)
                            .gesture(DragGesture(minimumDistance: 1).onChanged { v in
                                if ctlStart[c.id] == nil { ctlStart[c.id] = (c.w, c.h) }
                                let st = ctlStart[c.id]!; def.controls[i].w = max(8, (st.0 + Double(v.translation.width / scale)).rounded()); def.controls[i].h = max(c.kind == "line" ? 0 : 8, (st.1 + Double(v.translation.height / scale)).rounded())
                            }.onEnded { _ in ctlStart[c.id] = nil }) }
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 2).onChanged { v in
                    selCtl = c.id
                    if ctlStart[c.id] == nil { ctlStart[c.id] = (c.x, c.y) }
                    let st = ctlStart[c.id]!; def.controls[i].x = max(0, (st.0 + Double(v.translation.width / scale)).rounded()); def.controls[i].y = max(0, (st.1 + Double(v.translation.height / scale)).rounded())
                }.onEnded { _ in ctlStart[c.id] = nil })
                .onTapGesture { selCtl = c.id }
                .contextMenu { Button("Delete Control") { def.controls.remove(at: i); selCtl = nil } }
                .offset(x: x, y: y)
            }
        }.frame(width: width, height: max(h, 1), alignment: .topLeading).clipped()
    }

    var layoutView: some View {
        let scale: CGFloat = 1.7
        let lines = (try? ReportEngine.layout(project: app.project!, report: def)) ?? []
        let totalW = def.columns.reduce(CGFloat(0)) { $0 + CGFloat($1.width) * scale } + 24
        let df = DateFormatter(); df.dateFormat = "EEEE, MMMM d, yyyy"; let tf = DateFormatter(); tf.dateFormat = "h:mm:ss a"
        return ScrollView([.vertical, .horizontal]) {
            LazyVStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 14) {
                    AccessIcon(name: "chart.bar.doc.horizontal", size: 16).foregroundColor(Color(hex: 0x3A8F4F)).frame(width: 36, height: 26).background(RoundedRectangle(cornerRadius: 2).fill(Color.white.opacity(0.75)))
                    Text(def.title).font(.system(size: 22, weight: .light)).foregroundColor(Color(hexString: def.titleColor))
                    Spacer()
                    if def.showDate { VStack(alignment: .trailing, spacing: 2) { Text(df.string(from: Date())).font(.system(size: 12)); Text(tf.string(from: Date())).font(.system(size: 12)) }.foregroundColor(Color(hexString: def.titleColor)) }
                }.padding(.horizontal, 16).frame(width: totalW, height: 56).background(Color(hexString: def.bandColor))
                HStack(spacing: 0) { ForEach(def.columns) { c in Text(c.header).font(.system(size: 12)).foregroundColor(Color(hex: 0x595959)).padding(.horizontal, 5).frame(width: CGFloat(c.width) * scale, alignment: c.align == "right" ? .trailing : .leading) } }
                    .padding(.horizontal, 12).frame(height: 28)
                if def.controls.contains(where: { $0.band == "header" }) { freeBand("header", width: totalW, scale: scale, lines: lines) }
                Rectangle().fill(Color(white: 0.75)).frame(width: totalW, height: 1)
                ForEach(Array(lines.enumerated()), id: \.offset) { i, l in
                    switch l.kind {
                    case .groupHeader: Text(l.cells.first ?? "").font(.system(size: l.level == 0 ? 13 : 12, weight: .semibold)).foregroundColor(Color(hex: 0x3E5A80)).padding(.leading, 16 + CGFloat(l.level) * 18).padding(.trailing, 16).frame(width: totalW, height: 30, alignment: .leading)
                    case .detail:
                        HStack(spacing: 0) { ForEach(Array(def.columns.enumerated()), id: \.offset) { ci, c in
                            Text(l.cells[ci]).font(.system(size: 12)).foregroundColor(l.colors.indices.contains(ci) ? (l.colors[ci].map { Color(hexString: $0) } ?? Theme.text) : Theme.text)
                                .padding(.horizontal, 5).padding(.top, 4).frame(width: CGFloat(c.width) * scale, height: 30, alignment: c.align == "right" ? .topTrailing : .topLeading)
                                .background(i % 2 == 0 ? Color.white : Color(hex: 0xF2F2F2)).overlay(Rectangle().stroke(Color(white: 0.82), lineWidth: 1)) } }.padding(.horizontal, 12)
                    case .pageBreak: Rectangle().fill(Color(white: 0.8)).frame(width: totalW, height: 8).overlay(Text("page break").font(.system(size: 8)).foregroundColor(.secondary))
                    case .groupFooter, .grandTotal:
                        HStack(spacing: 0) { ForEach(Array(def.columns.enumerated()), id: \.offset) { ci, c in Text(l.cells[ci]).font(.system(size: 12, weight: .semibold)).padding(.horizontal, 5).frame(width: CGFloat(c.width) * scale, height: 28, alignment: c.align == "right" ? .trailing : .leading) } }
                            .padding(.horizontal, 12).overlay(alignment: .top) { Rectangle().fill(Color(white: 0.6)).frame(height: 1).padding(.horizontal, 12) }
                    }
                }
                if def.controls.contains(where: { $0.band == "footer" }) { freeBand("footer", width: totalW, scale: scale, lines: lines) }
            }.padding(.bottom, 20).scaleEffect(CGFloat(app.zoom), anchor: .topLeading)
        }.defaultScrollAnchor(.topLeading).background(Color.white)
    }

    // band schematic like Access's report Design view
    // MARK: interactive band designer (Report Design view)
    @State private var resizeStart: [UUID: Double] = [:]
    @State private var selCtl: UUID?
    @State private var ctlStart: [UUID: (Double, Double)] = [:]
    static let orange = Color(hex: 0xF59E36)

    func bandBar(_ name: String, width: CGFloat) -> some View {
        HStack(spacing: 5) { AccessIcon(name: "arrowtriangle.right.fill", size: 9); Text(name).font(.system(size: 11)) }
            .foregroundColor(Theme.text).padding(.leading, 6).frame(width: width, height: 18, alignment: .leading).background(Color(hex: 0xE4E4E4))
            .overlay(alignment: .bottom) { Rectangle().fill(Color(white: 0.7)).frame(height: 1) }
    }

    /// One design-time control, aligned to its column. Select by clicking; drag the orange handle to resize; drag sideways to reorder.
    func colBox(_ c: ReportColumn, _ text: String, bold: Bool = false, color: Color = Theme.text, scale: CGFloat) -> some View {
        let sel = selCol == c.id; let w = CGFloat(c.width) * scale
        return Text(text).font(.system(size: 11, weight: bold ? .semibold : .regular)).foregroundColor(color).lineLimit(1).padding(.horizontal, 4)
            .frame(width: w, height: 24, alignment: c.align == "right" ? .trailing : (c.align == "center" ? .center : .leading)).background(Color.white)
            .overlay(Rectangle().stroke(sel ? Self.orange : Color(white: 0.72), style: StrokeStyle(lineWidth: sel ? 2 : 1, dash: sel ? [] : [2, 2])))
            .overlay(alignment: .trailing) { if sel { Rectangle().fill(Self.orange).frame(width: 7, height: 7).gesture(DragGesture(minimumDistance: 1).onChanged { v in
                    let start = resizeStart[c.id] ?? c.width; resizeStart[c.id] = start
                    if let i = def.columns.firstIndex(where: { $0.id == c.id }) { def.columns[i].width = max(24, (start + Double(v.translation.width / scale)).rounded()) }
                }.onEnded { _ in resizeStart[c.id] = nil }) } }
            .contentShape(Rectangle()).onTapGesture { selCol = c.id }
            .gesture(DragGesture(minimumDistance: 8).onEnded { v in
                guard let i = def.columns.firstIndex(where: { $0.id == c.id }) else { return }
                let steps = Int((v.translation.width / max(w, 40)).rounded()); let j = min(max(i + steps, 0), def.columns.count - 1)
                if j != i { let m = def.columns.remove(at: i); def.columns.insert(m, at: j) }
            })
    }

    var designSchematic: some View {
        let scale: CGFloat = 1.7 * CGFloat(app.zoom)
        let total = max(def.columns.reduce(CGFloat(0)) { $0 + CGFloat($1.width) * scale }, 360) + 16
        func row<C: View>(_ h: CGFloat, @ViewBuilder _ c: () -> C) -> some View { HStack(spacing: 0) { c() }.padding(.horizontal, 8).frame(width: total, height: h, alignment: .leading).background(Color.white).overlay(GridDots().opacity(0.25)) }
        let hasAgg = def.columns.contains { !$0.aggregate.isEmpty }
        return ScrollView([.horizontal, .vertical]) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 0) { Color(hex: 0xF0F0F0).frame(width: 16, height: 16); DesignRuler(horizontal: true, length: total + 60) }
                HStack(alignment: .top, spacing: 0) {
                    DesignRuler(horizontal: false, length: 640)
                    VStack(alignment: .leading, spacing: 0) {
                        bandBar("Report Header", width: total)
                        row(46) { Text("").frame(width: 0); TextField("Report title", text: $def.title).textFieldStyle(.plain).font(.system(size: 18, weight: .light)).foregroundColor(Color(hex: 0x3E5A80)).frame(width: 360).padding(.horizontal, 4).overlay(Rectangle().stroke(Color(white: 0.72), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))) }
                            .background(Color(hex: 0xD5DBE6))
                        bandBar("Page Header", width: total)
                        row(34) { ForEach(def.columns) { c in colBox(c, c.header, bold: true, color: Color(hex: 0x595959), scale: scale) } }
                        if !def.groupBy.isEmpty {
                            bandBar("\(def.groupBy) Header", width: total)
                            row(30) { Text("=[\(def.groupBy)]").font(.system(size: 12, weight: .semibold)).foregroundColor(Color(hex: 0x3E5A80)).padding(.horizontal, 4).frame(height: 24).overlay(Rectangle().stroke(Color(white: 0.72), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))) }
                        }
                        bandBar("Detail", width: total)
                        row(36) { ForEach(def.columns) { c in colBox(c, "=[\(c.field)]", color: Color(white: 0.4), scale: scale) } }
                        if !def.groupBy.isEmpty && hasAgg {
                            bandBar("\(def.groupBy) Footer", width: total)
                            row(34) { ForEach(def.columns) { c in colBox(c, c.aggregate.isEmpty ? "" : "=\(c.aggregate.capitalized)([\(c.field)])", bold: true, scale: scale) } }
                        }
                        bandBar("Page Footer", width: total)
                        row(34) { if def.showDate { Text("=Now()").font(.system(size: 11)).padding(.horizontal, 4).frame(height: 24).overlay(Rectangle().stroke(Color(white: 0.72), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))) }; Spacer()
                            if def.showPageNumbers { Text("=\"Page \" & [Page] & \" of \" & [Pages]").font(.system(size: 11)).padding(.horizontal, 4).frame(height: 24).overlay(Rectangle().stroke(Color(white: 0.72), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))) } }
                        if def.grandTotals && hasAgg {
                            bandBar("Report Footer", width: total)
                            row(34) { ForEach(def.columns) { c in colBox(c, c.aggregate.isEmpty ? "" : "=\(c.aggregate.capitalized)([\(c.field)])", bold: true, scale: scale) } }
                        }
                    }.overlay(Rectangle().stroke(Color(white: 0.8), lineWidth: 1))
                }
            }
        }.defaultScrollAnchor(.topLeading).background(Color(hex: 0xE9EBEE))
    }

    var props: some View {
        ScrollView { VStack(alignment: .leading, spacing: 6) {
            HStack { Text("Property Sheet").font(.system(size: 15)).foregroundColor(Theme.text); Spacer() }.frame(height: 30)
            HStack(spacing: 4) { Text("Selection type:").font(.system(size: 11)).foregroundColor(Theme.groupLabel); Text("Report").font(.system(size: 11, weight: .semibold)) }.padding(.bottom, 4)
            row("Title") { TextField("", text: $def.title).textFieldStyle(.roundedBorder) }
            row("Record Source") { AccessPicker(selection: Binding(get: { def.recordSource }, set: { n in
                guard n != def.recordSource else { return }
                def.recordSource = n; loadFields(); def.columns = ReportDef.generate(for: (try? app.project?.loadTable(n)) ?? TableDef(name: "", fields: [])).columns; def.groupBy = ""; def.sortBy = ""; def.conditional = [] }), options: tables.map { ($0, $0) }) }
            row("Group On") { AccessPicker(selection: $def.groupInterval, options: [("Each Value", ""), ("First Letter", "firstLetter"), ("Year", "year"), ("Quarter", "quarter"), ("Month", "month"), ("Day", "day")]) }
            row("Sort Descending") { Toggle("", isOn: $def.sortDescending).labelsHidden() }
            row("Page Break After Group") { Toggle("", isOn: $def.pageBreakAfterGroup).labelsHidden() }
            row("Hide Details") { Toggle("", isOn: $def.hideDetails).labelsHidden() }
            row("Then Group By") { AccessPicker(selection: $def.groupBy2, options: [("(none)", "")] + fields.filter { $0.name != def.groupBy }.map { ($0.name, $0.name) }) }
            row("Group By") { AccessPicker(selection: $def.groupBy, options: [("(none)", "")] + fields.map { ($0.name, $0.name) }) }
            row("Sort By") { AccessPicker(selection: $def.sortBy, options: [("(none)", "")] + fields.map { ($0.name, $0.name) }) }
            row("Orientation") { Picker("", selection: $def.landscape) { Text("Portrait").tag(false); Text("Landscape").tag(true) }.pickerStyle(.segmented).labelsHidden() }
            row("Paper") { AccessPicker(selection: Binding(get: { def.pageWidth == 595 ? "A4" : (def.pageHeight == 1008 ? "Legal" : "Letter") }, set: { switch $0 { case "A4": def.pageWidth = 595; def.pageHeight = 842; case "Legal": def.pageWidth = 612; def.pageHeight = 1008; default: def.pageWidth = 612; def.pageHeight = 792 } }), options: [("Letter", "Letter"), ("A4", "A4"), ("Legal", "Legal")]) }
            row("Page Break Every (rows)") { TextField("0", value: $def.pageBreakEvery, formatter: NumberFormatter()).textFieldStyle(.roundedBorder) }
            row("Margins") { Picker("", selection: Binding(get: { ReportMargins.preset(for: def.margin)?.rawValue ?? "Custom" }, set: { if let m = ReportMargins(rawValue: $0) { def.margin = m.points } })) { ForEach(ReportMargins.allCases, id: \.rawValue) { Text($0.rawValue).tag($0.rawValue) }; Text("Custom").tag("Custom") }.labelsHidden() }
            row("Margin (pt)") { TextField("", value: $def.margin, formatter: NumberFormatter()).textFieldStyle(.roundedBorder) }
            row("Page Header") { TextField("e.g. Confidential — [Date]", text: $def.pageHeaderText).textFieldStyle(.roundedBorder) }
            row("Page Footer") { TextField("Page [Page] of [Pages]", text: $def.pageFooterText).textFieldStyle(.roundedBorder) }
            Toggle("Page numbers", isOn: $def.showPageNumbers); Toggle("Date and time", isOn: $def.showDate); Toggle("Grand totals", isOn: $def.grandTotals)
            Divider(); Text("Free-form controls").font(.system(size: 12, weight: .semibold))
            Text("Labels, text boxes (=expressions, [Page], [Pages]), lines and rectangles in the page header or footer. Positions are points from the band's top-left.").font(.system(size: 10)).foregroundColor(Theme.groupLabel)
            ForEach($def.controls) { $c in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        AccessPicker(selection: $c.kind, options: [("Label", "label"), ("Text Box", "text"), ("Line", "line"), ("Rectangle", "rect")], width: 92)
                        AccessPicker(selection: $c.band, options: [("Header", "header"), ("Footer", "footer")], width: 78)
                        Spacer(minLength: 0); Button { def.controls.removeAll { $0.id == c.id } } label: { AccessIcon(name: "xmark", size: 12) }.buttonStyle(.plain)
                    }
                    if c.kind == "label" || c.kind == "text" { TextField(c.kind == "text" ? "=expression, e.g. =\"Page \" & [Page] & \" of \" & [Pages]" : "Text", text: $c.text).textFieldStyle(.roundedBorder) }
                    HStack(spacing: 3) {
                        numField("X", $c.x); numField("Y", $c.y); numField("W", $c.w); numField("H", $c.h)
                        if c.kind == "label" || c.kind == "text" { Toggle("B", isOn: $c.bold).toggleStyle(.checkbox); TextField("", value: $c.size, formatter: NumberFormatter()).textFieldStyle(.roundedBorder).frame(width: 34) }
                        ColorPicker("", selection: Binding(get: { Color(hexString: c.color) }, set: { c.color = $0.hexString() })).labelsHidden()
                    }
                }.padding(4).background(Color(white: 0.97)).overlay(Rectangle().stroke(Color(white: 0.85)))
            }
            HStack { Menu("Add Control") { Button("Label") { def.controls.append(ReportControl(kind: "label", text: "Label")) }; Button("Text Box") { def.controls.append(ReportControl(kind: "text", text: "=[Page]")) }
                Button("Line") { var c = ReportControl(kind: "line"); c.h = 0; c.w = 200; def.controls.append(c) }; Button("Rectangle") { var c = ReportControl(kind: "rect"); c.h = 24; def.controls.append(c) } }.frame(width: 120); Spacer() }
            Divider(); Text("Columns").font(.system(size: 12, weight: .semibold))
            ForEach($def.columns) { $c in
                VStack(alignment: .leading, spacing: 2) {
                    HStack { AccessPicker(selection: Binding(get: { c.field }, set: { c.field = $0; c.header = $0 }), options: fields.map { ($0.name, $0.name) })
                        Image(systemName: "xmark.circle").onTapGesture { def.columns.removeAll { $0.id == c.id } } }
                    HStack(spacing: 4) { TextField("Header", text: $c.header).textFieldStyle(.roundedBorder); TextField("W", value: $c.width, formatter: NumberFormatter()).textFieldStyle(.roundedBorder).frame(width: 46) }
                    HStack(spacing: 4) { AccessPicker(selection: $c.align, options: [("Left", "left"), ("Center", "center"), ("Right", "right")], width: 80)
                        AccessPicker(selection: $c.aggregate, options: [("No total", "")] + ["sum", "avg", "count", "min", "max"].map { ($0, $0) })
                        AccessPicker(selection: $c.runningSum, options: [("No running sum", ""), ("Running sum over group", "group"), ("Running sum over all", "all")])
                        AccessPicker(selection: $c.format, options: [("General", ""), ("Currency", "currency")], width: 90)
                        Toggle("Hide dup.", isOn: $c.hideDuplicates).toggleStyle(.checkbox).font(.system(size: 11))
                        Toggle("% of total", isOn: $c.percentOfTotal).toggleStyle(.checkbox).font(.system(size: 11)) }
                }.padding(5).background(Color.white).overlay(Rectangle().stroke(Theme.ribbonBorder))
            }
            Button { addColumn() } label: { Label("Add Column", systemImage: "plus") }
            Divider(); Text("Conditional Formatting").font(.system(size: 12, weight: .semibold))
            ForEach($def.conditional) { $c in
                HStack(spacing: 3) { AccessPicker(selection: $c.field, options: def.columns.map { ($0.field, $0.field) }, width: 80)
                    AccessPicker(selection: $c.op, options: [">", "<", ">=", "<=", "=", "<>", "contains"].map { ($0, $0) }, width: 62)
                    TextField("", text: $c.value).textFieldStyle(.roundedBorder).frame(width: 50)
                    ColorPicker("", selection: Binding(get: { Color(hexString: c.color) }, set: { c.color = $0.hexString() })).labelsHidden()
                    Image(systemName: "xmark.circle").onTapGesture { def.conditional.removeAll { $0.id == c.id } } }
            }
            Button { if let f = def.columns.first { def.conditional.append(ConditionalFormat(field: f.field, op: ">", value: "0", color: "#D00000")) } } label: { Label("Add Rule", systemImage: "plus") }
            HStack { Button("Refresh Preview") { render(); mode = 1 }; Button("Export PDF…") { exportPDF() }; Button("Print…") { printIt() } }.padding(.top, 8)
        }.padding(10) }.background(Theme.ribbonBody).overlay(alignment: .leading) { Rectangle().fill(Theme.ribbonBorder).frame(width: 1) }
    }
    func row<C: View>(_ l: String, @ViewBuilder _ c: () -> C) -> some View { HStack { Text(l).font(.system(size: 11)).frame(width: 90, alignment: .leading); c().font(.system(size: 11)) } }

    func load() {
        guard !loaded, let p = app.project else { return }; loaded = true
        if let o = try? p.object(.report, name) { def = ReportDef.from(json: o.definition) }
        loadFields()
        controller.save = { save() }
        controller.refresh = { loadFields(); render() }
        controller.perform = { cmd in DispatchQueue.main.async {
            switch cmd {
            case "report.preview": render(); mode = 1
            case "report.layout": mode = 0
            case let t where t.hasPrefix("theme:"): if let th = DesignTheme.named(String(t.dropFirst(6))) { def.apply(theme: th); if mode == 1 { render() } }
            case "report.hidedetails": def.hideDetails.toggle(); if mode == 1 { render() }
            case "report.design": mode = 2
            case "report.group": mode = 2
            case "report.addcol": addColumn()
            case "report.delcol": _ = def.columns.popLast()
            case "report.cond": if let f = def.columns.first { def.conditional.append(ConditionalFormat(field: f.field, op: ">", value: "0", color: "#D00000")) }
            case "report.orient": def.landscape.toggle()
            case "report.pagenum": def.showPageNumbers.toggle()
            case "report.date": def.showDate.toggle()
            case "report.print": printIt()
            case "export.pdf": exportPDF()
            default: break }
        } }
        render()
    }
    func loadFields() { fields = (try? app.project?.loadTable(def.recordSource).fields) ?? [] }
    func addColumn() { if let f = fields.first(where: { f in !def.columns.contains { $0.field == f.name } }) ?? fields.first { def.columns.append(ReportColumn(field: f.name, width: 90, align: f.type.isNumeric ? "right" : "left")) } }
    func save() { try? app.project?.saveObject(.report, name: name, definition: def.json()); app.statusText = "Report '\(name)' saved."; app.navVersion += 1 }
    func render() {
        guard let p = app.project else { return }
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("report-\(name.filter { $0.isLetter || $0.isNumber })-\(UUID().uuidString.prefix(6)).pdf")
        do { pages = try ReportEngine.renderPDF(project: p, report: def, to: u); pdfURL = u; pdfVersion += 1 } catch { app.showError(error, title: "Report error"); pdfURL = nil }
    }
    func exportPDF() {
        guard let p = app.project else { return }
        let s = NSSavePanel(); s.nameFieldStringValue = "\(name).pdf"; s.allowedContentTypes = [.pdf]
        guard s.runModal() == .OK, let u = s.url else { return }
        do { let n = try ReportEngine.renderPDF(project: p, report: def, to: u); app.info("Exported \(n) page(s) to \(u.lastPathComponent).", title: "Export PDF") } catch { app.showError(error) }
    }
    func printIt() {
        render(); guard let u = pdfURL, let doc = PDFDocument(url: u) else { return }
        let v = PDFView(frame: NSRect(x: 0, y: 0, width: 612, height: 792)); v.document = doc
        let info = NSPrintInfo.shared; info.orientation = def.landscape ? .landscape : .portrait
        doc.printOperation(for: info, scalingMode: .pageScaleDownToFit, autoRotate: true)?.run()
    }
}
