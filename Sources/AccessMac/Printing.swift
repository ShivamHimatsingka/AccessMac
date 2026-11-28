import SwiftUI
import AppKit
import PDFKit
import AccessKit

/// File ▸ Print / Print Preview for the active object: tables, queries and forms print as a columnar report of their records; reports print as designed.
extension AppState {
    /// Builds a PDF of what the active document shows. Returns the file and a title.
    func printablePDF() throws -> (URL, String, landscape: Bool)? {
        guard let p = project, let d = activeDoc else { return nil }
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("print-\(UUID().uuidString.prefix(6)).pdf")
        func tableReport(_ name: String, filter: String = "") throws -> (ReportDef, String) {
            var r = ReportDef.generate(for: try p.loadTable(name)); r.title = name; r.recordSource = name
            if (try? p.tableNames().count) ?? 0 > 0, r.columns.count > 5 { r.landscape = true }
            return (r, filter)
        }
        switch d.kind {
        case .datasheet(let n), .tableDesign(let n):
            let (r, f) = try tableReport(n); try ReportEngine.renderPDF(project: p, report: r, filter: f, to: out); return (out, n, r.landscape)
        case .form(let n), .formDesign(let n):
            guard let o = try p.object(.form, n) else { return nil }
            let rs = FormDef.from(json: o.definition).recordSource
            guard (try? p.tableNames().contains(rs)) == true else { throw DBError("This form has no table record source to print.") }
            var (r, f) = try tableReport(rs); r.title = n; if r.columns.count > 5 { r.landscape = true }; try ReportEngine.renderPDF(project: p, report: r, filter: f, to: out); return (out, n, r.landscape)
        case .report(let n):
            guard let o = try p.object(.report, n) else { return nil }
            let r = ReportDef.from(json: o.definition); try ReportEngine.renderPDF(project: p, report: r, to: out); return (out, n, r.landscape)
        case .query(let n), .sql(let n):
            guard let o = try p.object(.query, n) else { return nil }
            let q = QueryDefBox.from(o.definition)
            guard q.parameters.isEmpty else { throw DBError("Print Preview of a parameter query isn't supported; export it first.") }
            let res = try QueryRunner(project: p).run(q)
            let view = "_print_" + ImportExport.sanitizeName(n)
            try p.db.execute("DROP VIEW IF EXISTS temp.\(quoteIdent(view))")
            let sql = (try q.generateSQL(knownColumns: p.knownColumnNames())).sql
            try p.db.execute("CREATE TEMP VIEW \(quoteIdent(view)) AS \(sql)")
            var r = ReportDef(); r.title = n; r.recordSource = view; r.landscape = res.columns.count > 5
            r.columns = res.columns.map { ReportColumn(field: $0, header: $0, width: max(70, min(160, Double($0.count) * 8 + 30))) }
            try ReportEngine.renderPDF(project: p, report: r, to: out); try? p.db.execute("DROP VIEW IF EXISTS temp.\(quoteIdent(view))"); return (out, n, r.landscape)
        default: return nil
        }
    }
    /// Export the active report as a standalone HTML page.
    func exportReportHTML() {
        guard let p = project, case .report(let n)? = activeDoc?.kind, let o = try? p.object(.report, n) else { info("Open a report first.", title: "Export HTML"); return }
        let s = NSSavePanel(); s.title = "Export Report as HTML"; s.nameFieldStringValue = n + ".html"
        guard s.runModal() == .OK, let u = s.url else { return }
        do { try ReportEngine.exportHTML(project: p, report: ReportDef.from(json: o.definition), to: u); statusText = "Exported \(n) to \(u.lastPathComponent)." } catch { showError(error) }
    }
    func printActive(preview: Bool) {
        do {
            guard let (url, title, landscape) = try printablePDF() else { info("Open a table, query, form or report first, then use File ▸ Print.", title: "Print"); return }
            if preview { NSWorkspace.shared.open(url); statusText = "Opened a preview of \(title)."; return }
            guard let doc = PDFDocument(url: url) else { return }
            let info = NSPrintInfo.shared.copy() as! NSPrintInfo; info.orientation = landscape ? .landscape : .portrait
            doc.printOperation(for: info, scalingMode: .pageScaleDownToFit, autoRotate: true)?.run()
        } catch { showError(error) }
    }
}
