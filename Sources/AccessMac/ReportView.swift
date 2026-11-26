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
    @State private var preview = true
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
                HStack { Picker("", selection: $preview) { Text("Design View").tag(false); Text("Print Preview").tag(true) }.pickerStyle(.segmented).frame(width: 240).labelsHidden()
                    Spacer(); if preview { Text("\(pages) page(s)").font(.system(size: 11)).foregroundColor(.secondary) } }.padding(6).background(Theme.ribbonBody)
                if preview { PDFPreview(url: pdfURL, version: pdfVersion) } else { designSchematic }
            }
            props.frame(width: 300)
        }
        .onAppear { load() }
        .onChange(of: preview) { if $0 { render() } }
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
            row("Record Source") { Picker("", selection: Binding(get: { def.recordSource }, set: { n in
                guard n != def.recordSource else { return }
                def.recordSource = n; loadFields(); def.columns = ReportDef.generate(for: (try? app.project?.loadTable(n)) ?? TableDef(name: "", fields: [])).columns; def.groupBy = ""; def.sortBy = ""; def.conditional = [] })) { ForEach(tables, id: \.self) { Text($0).tag($0) } }.labelsHidden() }
            row("Group By") { Picker("", selection: $def.groupBy) { Text("(none)").tag(""); ForEach(fields.map(\.name), id: \.self) { Text($0).tag($0) } }.labelsHidden() }
            row("Sort By") { Picker("", selection: $def.sortBy) { Text("(none)").tag(""); ForEach(fields.map(\.name), id: \.self) { Text($0).tag($0) } }.labelsHidden() }
            row("Orientation") { Picker("", selection: $def.landscape) { Text("Portrait").tag(false); Text("Landscape").tag(true) }.pickerStyle(.segmented).labelsHidden() }
            row("Paper") { Picker("", selection: Binding(get: { def.pageWidth == 595 ? "A4" : (def.pageHeight == 1008 ? "Legal" : "Letter") }, set: { switch $0 { case "A4": def.pageWidth = 595; def.pageHeight = 842; case "Legal": def.pageWidth = 612; def.pageHeight = 1008; default: def.pageWidth = 612; def.pageHeight = 792 } })) { ForEach(["Letter", "A4", "Legal"], id: \.self) { Text($0).tag($0) } }.labelsHidden() }
            row("Margin") { TextField("", value: $def.margin, formatter: NumberFormatter()).textFieldStyle(.roundedBorder) }
            Toggle("Page numbers", isOn: $def.showPageNumbers); Toggle("Date and time", isOn: $def.showDate); Toggle("Grand totals", isOn: $def.grandTotals)
            Divider(); Text("Columns").font(.system(size: 12, weight: .semibold))
            ForEach($def.columns) { $c in
                VStack(alignment: .leading, spacing: 2) {
                    HStack { Picker("", selection: $c.field) { ForEach(fields.map(\.name), id: \.self) { Text($0).tag($0) } }.labelsHidden().onChange(of: c.field) { c.header = $0 }
                        Image(systemName: "xmark.circle").onTapGesture { def.columns.removeAll { $0.id == c.id } } }
                    HStack(spacing: 4) { TextField("Header", text: $c.header).textFieldStyle(.roundedBorder); TextField("W", value: $c.width, formatter: NumberFormatter()).textFieldStyle(.roundedBorder).frame(width: 46) }
                    HStack(spacing: 4) { Picker("", selection: $c.align) { Text("Left").tag("left"); Text("Center").tag("center"); Text("Right").tag("right") }.labelsHidden().frame(width: 80)
                        Picker("", selection: $c.aggregate) { Text("No total").tag(""); ForEach(["sum", "avg", "count", "min", "max"], id: \.self) { Text($0).tag($0) } }.labelsHidden()
                        Picker("", selection: $c.format) { Text("General").tag(""); Text("Currency").tag("currency") }.labelsHidden().frame(width: 90) }
                }.padding(5).background(Color.white).overlay(Rectangle().stroke(Theme.ribbonBorder))
            }
            Button { addColumn() } label: { Label("Add Column", systemImage: "plus") }
            Divider(); Text("Conditional Formatting").font(.system(size: 12, weight: .semibold))
            ForEach($def.conditional) { $c in
                HStack(spacing: 3) { Picker("", selection: $c.field) { ForEach(def.columns.map(\.field), id: \.self) { Text($0).tag($0) } }.labelsHidden().frame(width: 80)
                    Picker("", selection: $c.op) { ForEach([">", "<", ">=", "<=", "=", "<>", "contains"], id: \.self) { Text($0).tag($0) } }.labelsHidden().frame(width: 62)
                    TextField("", text: $c.value).textFieldStyle(.roundedBorder).frame(width: 50)
                    ColorPicker("", selection: Binding(get: { Color(hexString: c.color) }, set: { c.color = $0.hexString() })).labelsHidden()
                    Image(systemName: "xmark.circle").onTapGesture { def.conditional.removeAll { $0.id == c.id } } }
            }
            Button { if let f = def.columns.first { def.conditional.append(ConditionalFormat(field: f.field, op: ">", value: "0", color: "#D00000")) } } label: { Label("Add Rule", systemImage: "plus") }
            HStack { Button("Refresh Preview") { render(); preview = true }; Button("Export PDF…") { exportPDF() }; Button("Print…") { printIt() } }.padding(.top, 8)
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
            case "report.preview": render(); preview = true
            case "report.group": preview = false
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
