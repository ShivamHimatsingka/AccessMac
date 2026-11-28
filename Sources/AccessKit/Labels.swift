import Foundation
#if canImport(AppKit)
import AppKit
#endif

/// Mailing-label sheets (Create ▸ Reports ▸ Labels): a text template with [Field] placeholders repeated across a standard label sheet.
public struct LabelSheet: Equatable {
    public var name: String
    public var pageWidth: Double, pageHeight: Double          // points
    public var columns: Int, rows: Int
    public var labelWidth: Double, labelHeight: Double
    public var leftMargin: Double, topMargin: Double
    public var hGap: Double, vGap: Double
    static let inch = 72.0
    public static let all: [LabelSheet] = [
        LabelSheet(name: "Avery 5160 — 30 per sheet (1\" × 2⅝\")", pageWidth: 8.5 * inch, pageHeight: 11 * inch, columns: 3, rows: 10, labelWidth: 2.625 * inch, labelHeight: 1 * inch, leftMargin: 0.1875 * inch, topMargin: 0.5 * inch, hGap: 0.125 * inch, vGap: 0),
        LabelSheet(name: "Avery 5161 — 20 per sheet (1\" × 4\")", pageWidth: 8.5 * inch, pageHeight: 11 * inch, columns: 2, rows: 10, labelWidth: 4 * inch, labelHeight: 1 * inch, leftMargin: 0.15625 * inch, topMargin: 0.5 * inch, hGap: 0.1875 * inch, vGap: 0),
        LabelSheet(name: "Avery 5163 — 10 per sheet (2\" × 4\")", pageWidth: 8.5 * inch, pageHeight: 11 * inch, columns: 2, rows: 5, labelWidth: 4 * inch, labelHeight: 2 * inch, leftMargin: 0.15625 * inch, topMargin: 0.5 * inch, hGap: 0.1875 * inch, vGap: 0),
        LabelSheet(name: "Avery 5167 — 80 per sheet (½\" × 1¾\")", pageWidth: 8.5 * inch, pageHeight: 11 * inch, columns: 4, rows: 20, labelWidth: 1.75 * inch, labelHeight: 0.5 * inch, leftMargin: 0.3 * inch, topMargin: 0.5 * inch, hGap: 0.3 * inch, vGap: 0),
        LabelSheet(name: "A4 L7160 — 21 per sheet (38.1 × 63.5 mm)", pageWidth: 595.3, pageHeight: 841.9, columns: 3, rows: 7, labelWidth: 63.5 * 72 / 25.4, labelHeight: 38.1 * 72 / 25.4, leftMargin: 7.2 * 72 / 25.4, topMargin: 15.1 * 72 / 25.4, hGap: 2.5 * 72 / 25.4, vGap: 0),
    ]
    public var perPage: Int { columns * rows }
}

public enum LabelEngine {
    /// The text of one label: [Field] replaced with the record's value; lines that end up empty are dropped (like Access).
    public static func text(template: String, columns: [String], row: [DBValue]) -> [String] {
        var out: [String] = []
        for raw in template.components(separatedBy: "\n") {
            var line = ""; var i = raw.startIndex
            while i < raw.endIndex {
                if raw[i] == "[", let e = raw[i...].firstIndex(of: "]") {
                    let n = String(raw[raw.index(after: i)..<e])
                    if let ci = columns.firstIndex(where: { $0.caseInsensitiveCompare(n) == .orderedSame }) { line += row[ci].description } else { line += "[\(n)]" }
                    i = raw.index(after: e)
                } else { line.append(raw[i]); i = raw.index(after: i) }
            }
            if !line.trimmingCharacters(in: .whitespaces).isEmpty { out.append(line) }
        }
        return out
    }
    /// Number of label sheets needed.
    public static func pageCount(records: Int, sheet: LabelSheet, skip: Int = 0) -> Int { max(1, (records + skip + sheet.perPage - 1) / sheet.perPage) }

    #if canImport(AppKit)
    /// Writes the label sheets as a PDF. `skip` leaves that many labels blank at the start (partly used sheets). Returns the page count.
    @discardableResult
    public static func renderPDF(project: Project, table: String, template: String, sheet: LabelSheet, filter: String = "", skip: Int = 0, fontSize: Double = 10, to url: URL) throws -> Int {
        let r = try project.db.query("SELECT * FROM \(quoteIdent(table))" + (filter.isEmpty ? "" : " WHERE \(AccessSQL.translate(filter, bracketsAreColumns: true).sql)"))
        let labels = r.rows.map { text(template: template, columns: r.columns, row: $0) }
        var box = CGRect(x: 0, y: 0, width: sheet.pageWidth, height: sheet.pageHeight)
        guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else { throw DBError("Could not create PDF at \(url.path)") }
        let pages = pageCount(records: labels.count, sheet: sheet, skip: skip)
        let ps = NSMutableParagraphStyle(); ps.lineBreakMode = .byTruncatingTail
        for p in 0..<pages {
            ctx.beginPDFPage(nil)
            for slot in 0..<sheet.perPage {
                let idx = p * sheet.perPage + slot - skip
                guard idx >= 0, idx < labels.count else { continue }
                let col = slot % sheet.columns, row = slot / sheet.columns
                let x = sheet.leftMargin + Double(col) * (sheet.labelWidth + sheet.hGap) + 6
                var y = sheet.pageHeight - sheet.topMargin - Double(row) * (sheet.labelHeight + sheet.vGap) - fontSize - 6
                let ns = NSGraphicsContext(cgContext: ctx, flipped: false); NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = ns
                for line in labels[idx] {
                    guard y > sheet.pageHeight - sheet.topMargin - Double(row + 1) * (sheet.labelHeight + sheet.vGap) + 2 else { break }
                    NSAttributedString(string: line, attributes: [.font: NSFont.systemFont(ofSize: fontSize), .foregroundColor: NSColor.black, .paragraphStyle: ps]).draw(in: CGRect(x: x, y: y, width: sheet.labelWidth - 12, height: fontSize + 4))
                    y -= fontSize + 2
                }
                NSGraphicsContext.restoreGraphicsState()
            }
            ctx.endPDFPage()
        }
        ctx.closePDF(); return pages
    }
    #endif
}

/// Query-wizard SQL: Access's "Find Duplicates" and "Find Unmatched" query wizards.
public enum QueryWizards {
    /// All fields of `table`'s records whose value in `fields` appears more than once.
    public static func duplicatesSQL(table: String, fields: [String]) -> String {
        let t = quoteIdent(table); let f = fields.map(quoteIdent).joined(separator: ", ")
        let join = fields.map { "d.\(quoteIdent($0)) IS \(t).\(quoteIdent($0))" }.joined(separator: " AND ")
        return "SELECT \(t).*, d.\"NumberOfDups\" FROM \(t) INNER JOIN (SELECT \(f), COUNT(*) AS \"NumberOfDups\" FROM \(t) GROUP BY \(f) HAVING COUNT(*) > 1) AS d ON \(join) ORDER BY \(f)"
    }
    /// Records of `table` that have no matching record in `other` (compared on `field` = `otherField`).
    public static func unmatchedSQL(table: String, field: String, other: String, otherField: String) -> String {
        "SELECT \(quoteIdent(table)).* FROM \(quoteIdent(table)) LEFT JOIN \(quoteIdent(other)) ON \(quoteIdent(table)).\(quoteIdent(field)) = \(quoteIdent(other)).\(quoteIdent(otherField)) WHERE \(quoteIdent(other)).\(quoteIdent(otherField)) IS NULL"
    }
}

/// Report page-margin presets (points), like Print Preview ▸ Margins.
public enum ReportMargins: String, CaseIterable, Sendable {
    case narrow = "Narrow", normal = "Normal", wide = "Wide"
    public var points: Double { switch self { case .narrow: return 20; case .normal: return 40; case .wide: return 72 } }
    public static func preset(for points: Double) -> ReportMargins? { allCases.first { $0.points == points } }
}

public extension ReportEngine {
    /// Exports a laid-out report as a standalone HTML page (group headers, detail rows, subtotals, grand total).
    static func exportHTML(project: Project, report: ReportDef, filter: String = "", to url: URL) throws {
        func esc(_ s: String) -> String { s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;") }
        let lines = try layout(project: project, report: report, filter: filter)
        var h = "<!DOCTYPE html>\n<html><head><meta charset=\"utf-8\"><title>\(esc(report.title))</title><style>body{font-family:Calibri,Helvetica,sans-serif;margin:\(Int(report.margin))px}table{border-collapse:collapse;width:100%}th,td{padding:2px 8px;text-align:left}th{border-bottom:2px solid #333}tr.group td{font-weight:bold;background:#eee}tr.total td{font-weight:bold;border-top:1px solid #333}</style></head><body>\n<h1>\(esc(report.title))</h1>\n<table>\n<tr>" + report.columns.map { "<th>\(esc($0.header.isEmpty ? $0.field : $0.header))</th>" }.joined() + "</tr>\n"
        for l in lines {
            let cls: String; switch l.kind { case .groupHeader: cls = "group"; case .detail: cls = "detail"; case .groupFooter, .grandTotal: cls = "total"; case .pageBreak: continue }
            h += "<tr class=\"\(cls)\">" + l.cells.map { "<td>\(esc($0))</td>" }.joined() + "</tr>\n"
        }
        h += "</table>\n</body></html>\n"
        try h.write(to: url, atomically: true, encoding: .utf8)
    }
}
