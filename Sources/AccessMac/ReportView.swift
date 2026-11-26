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
    @State private var mode = 0     // 0 Layout View, 1 Print Preview, 2 Design View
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
        .onAppear { load() }
        .onChange(of: mode) { if $0 == 1 { render() } }
    }

    /// Access-style Report Layout view: grey-blue header band (icon, title, date/time), plain column headers, bordered detail cells.
    var layoutView: some View {
        let scale: CGFloat = 1.7
        let lines = (try? ReportEngine.layout(project: app.project!, report: def)) ?? []
        let totalW = def.columns.reduce(CGFloat(0)) { $0 + CGFloat($1.width) * scale } + 24
        let df = DateFormatter(); df.dateFormat = "EEEE, MMMM d, yyyy"; let tf = DateFormatter(); tf.dateFormat = "h:mm:ss a"
        return ScrollView([.vertical, .horizontal]) {
            LazyVStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 14) {
                    Image(systemName: "chart.bar.doc.horizontal").font(.system(size: 13)).foregroundColor(Color(hex: 0x3A8F4F)).frame(width: 36, height: 26).background(RoundedRectangle(cornerRadius: 2).fill(Color.white.opacity(0.75)))
                    Text(def.title).font(.system(size: 22, weight: .light)).foregroundColor(Color(hex: 0x3E5A80))
                    Spacer()
                    if def.showDate { VStack(alignment: .trailing, spacing: 2) { Text(df.string(from: Date())).font(.system(size: 12)); Text(tf.string(from: Date())).font(.system(size: 12)) }.foregroundColor(Color(hex: 0x3E5A80)) }
                }.padding(.horizontal, 16).frame(width: totalW, height: 56).background(Color(hex: 0xD5DBE6))
                HStack(spacing: 0) { ForEach(def.columns) { c in Text(c.header).font(.system(size: 12)).foregroundColor(Color(hex: 0x595959)).padding(.horizontal, 5).frame(width: CGFloat(c.width) * scale, alignment: c.align == "right" ? .trailing : .leading) } }
                    .padding(.horizontal, 12).frame(height: 28)
                Rectangle().fill(Color(white: 0.75)).frame(width: totalW, height: 1)
                ForEach(Array(lines.enumerated()), id: \.offset) { i, l in
                    switch l.kind {
                    case .groupHeader: Text(l.cells.first ?? "").font(.system(size: 13, weight: .semibold)).foregroundColor(Color(hex: 0x3E5A80)).padding(.horizontal, 16).frame(width: totalW, height: 30, alignment: .leading)
                    case .detail:
                        HStack(spacing: 0) { ForEach(Array(def.columns.enumerated()), id: \.offset) { ci, c in
                            Text(l.cells[ci]).font(.system(size: 12)).foregroundColor(l.colors.indices.contains(ci) ? (l.colors[ci].map { Color(hexString: $0) } ?? Theme.text) : Theme.text)
                                .padding(.horizontal, 5).padding(.top, 4).frame(width: CGFloat(c.width) * scale, height: 30, alignment: c.align == "right" ? .topTrailing : .topLeading)
                                .background(i % 2 == 0 ? Color.white : Color(hex: 0xF2F2F2)).overlay(Rectangle().stroke(Color(white: 0.82), lineWidth: 1)) } }.padding(.horizontal, 12)
                    case .groupFooter, .grandTotal:
                        HStack(spacing: 0) { ForEach(Array(def.columns.enumerated()), id: \.offset) { ci, c in Text(l.cells[ci]).font(.system(size: 12, weight: .semibold)).padding(.horizontal, 5).frame(width: CGFloat(c.width) * scale, height: 28, alignment: c.align == "right" ? .trailing : .leading) } }
                            .padding(.horizontal, 12).overlay(alignment: .top) { Rectangle().fill(Color(white: 0.6)).frame(height: 1).padding(.horizontal, 12) }
                    }
                }
            }.padding(.bottom, 20)
        }.defaultScrollAnchor(.topLeading).background(Color.white)
    }

    // band schematic like Access's report Design view
    var designSchematic: some View {
        ScrollView { VStack(alignment: .leading, spacing: 0) {
            band("Report Header") { Text(def.title).font(.system(size: 16, weight: .bold)).padding(6) }
            band("Page Header") { HStack(spacing: 0) { ForEach(def.columns) { c in Text(c.header).font(.system(size: 11, weight: .semibold)).frame(width: c.width, alignment: c.align == "right" ? .trailing : .leading).padding(.horizontal, 2) } }.padding(.vertical, 3) }
            if !def.groupBy.isEmpty { band("\(def.groupBy) Header") { Text("= \(def.groupBy)").font(.system(size: 11, weight: .bold)).foregroundColor(.blue).padding(4) } }
            band("Detail") { HStack(spacing: 0) { ForEach(def.columns) { c in Text("[\(c.field)]").font(.system(size: 11)).foregroundColor(.secondary).frame(width: c.width, alignment: c.align == "right" ? .trailing : .leading).padding(.horizontal, 2).overlay(Rectangle().stroke(Theme.gridLine, style: StrokeStyle(lineWidth: 1, dash: [2]))) } }.padding(.vertical, 3) }
            if !def.groupBy.isEmpty && def.columns.contains(where: { !$0.aggregate.isEmpty }) { band("\(def.groupBy) Footer") { HStack(spacing: 0) { ForEach(def.columns) { c in Text(c.aggregate.isEmpty ? "" : "\(c.aggregate)([\(c.field)])").font(.system(size: 11, weight: .semibold)).frame(width: c.width, alignment: .trailing) } }.padding(.vertical, 3) } }
            band("Page Footer") { HStack { if def.showDate { Text("=Date()").font(.system(size: 10)) }; Spacer(); if def.showPageNumbers { Text("Page [Page] of [Pages]").font(.system(size: 10)) } }.padding(6) }
            if def.grandTotals && def.columns.contains(where: { !$0.aggregate.isEmpty }) { band("Report Footer") { Text("Grand totals").font(.system(size: 11, weight: .semibold)).padding(6) } }
        }.padding(14) }.background(Color.white)
    }
    func band<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.system(size: 10)).padding(.horizontal, 6).frame(maxWidth: .infinity, alignment: .leading).background(Theme.hex(0xCCD6E4))
            c().frame(maxWidth: .infinity, alignment: .leading).background(Color.white)
        }.overlay(Rectangle().stroke(Theme.ribbonBorder))
    }

    var props: some View {
        ScrollView { VStack(alignment: .leading, spacing: 6) {
            Text("Report Properties").font(.system(size: 12, weight: .semibold))
            row("Title") { TextField("", text: $def.title).textFieldStyle(.roundedBorder) }
            row("Record Source") { AccessPicker(selection: Binding(get: { def.recordSource }, set: { n in
                guard n != def.recordSource else { return }
                def.recordSource = n; loadFields(); def.columns = ReportDef.generate(for: (try? app.project?.loadTable(n)) ?? TableDef(name: "", fields: [])).columns; def.groupBy = ""; def.sortBy = ""; def.conditional = [] }), options: tables.map { ($0, $0) }) }
            row("Group By") { AccessPicker(selection: $def.groupBy, options: [("(none)", "")] + fields.map { ($0.name, $0.name) }) }
            row("Sort By") { AccessPicker(selection: $def.sortBy, options: [("(none)", "")] + fields.map { ($0.name, $0.name) }) }
            row("Orientation") { Picker("", selection: $def.landscape) { Text("Portrait").tag(false); Text("Landscape").tag(true) }.pickerStyle(.segmented).labelsHidden() }
            row("Paper") { AccessPicker(selection: Binding(get: { def.pageWidth == 595 ? "A4" : (def.pageHeight == 1008 ? "Legal" : "Letter") }, set: { switch $0 { case "A4": def.pageWidth = 595; def.pageHeight = 842; case "Legal": def.pageWidth = 612; def.pageHeight = 1008; default: def.pageWidth = 612; def.pageHeight = 792 } }), options: [("Letter", "Letter"), ("A4", "A4"), ("Legal", "Legal")]) }
            row("Margin") { TextField("", value: $def.margin, formatter: NumberFormatter()).textFieldStyle(.roundedBorder) }
            Toggle("Page numbers", isOn: $def.showPageNumbers); Toggle("Date and time", isOn: $def.showDate); Toggle("Grand totals", isOn: $def.grandTotals)
            Divider(); Text("Columns").font(.system(size: 12, weight: .semibold))
            ForEach($def.columns) { $c in
                VStack(alignment: .leading, spacing: 2) {
                    HStack { AccessPicker(selection: Binding(get: { c.field }, set: { c.field = $0; c.header = $0 }), options: fields.map { ($0.name, $0.name) })
                        Image(systemName: "xmark.circle").onTapGesture { def.columns.removeAll { $0.id == c.id } } }
                    HStack(spacing: 4) { TextField("Header", text: $c.header).textFieldStyle(.roundedBorder); TextField("W", value: $c.width, formatter: NumberFormatter()).textFieldStyle(.roundedBorder).frame(width: 46) }
                    HStack(spacing: 4) { AccessPicker(selection: $c.align, options: [("Left", "left"), ("Center", "center"), ("Right", "right")], width: 80)
                        AccessPicker(selection: $c.aggregate, options: [("No total", "")] + ["sum", "avg", "count", "min", "max"].map { ($0, $0) })
                        AccessPicker(selection: $c.format, options: [("General", ""), ("Currency", "currency")], width: 90) }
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
