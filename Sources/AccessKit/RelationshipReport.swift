import Foundation
import CoreGraphics
import CoreText
import AppKit

/// Relationships report (Relationship Tools ▸ Relationship Report): a one-page PDF diagram of the tables and the relationships between them.
public enum RelationshipReport {
    public static func render(project p: Project, to url: URL) throws {
        let tables = try p.tableNames().filter { !$0.hasPrefix("_mx_") }
        let rels = try p.relationships()
        let boxW = 170.0, lineH = 13.0, gap = 50.0, cols = max(1, min(4, Int(ceil(sqrt(Double(max(tables.count, 1)))))))
        let defs = try tables.map { try p.loadTable($0) }
        var pos: [String: CGRect] = [:]; var x = 40.0, y = 90.0, rowH = 0.0, col = 0
        for d in defs {
            let h = 24 + Double(d.fields.count) * lineH
            pos[d.name] = CGRect(x: x, y: y, width: boxW, height: h); rowH = max(rowH, h); col += 1; x += boxW + gap
            if col == cols { col = 0; x = 40; y += rowH + gap; rowH = 0 }
        }
        let pageW = 40 + Double(cols) * (boxW + gap), pageH = max(y + rowH + 100 + Double(rels.count) * 14, 400)
        var box = CGRect(x: 0, y: 0, width: pageW, height: pageH)
        guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else { throw DBError("Could not create the PDF file.") }
        ctx.beginPDFPage(nil)
        func text(_ s: String, _ px: Double, _ py: Double, size: CGFloat = 9, bold: Bool = false) {      // py measured from the top
            let f = NSFont.systemFont(ofSize: size, weight: bold ? .bold : .regular)
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: NSColor.black]))
            ctx.textPosition = CGPoint(x: px, y: pageH - py); CTLineDraw(line, ctx)
        }
        text("Relationships", 40, 40, size: 18, bold: true)
        text("\(tables.count) table(s), \(rels.count) relationship(s)", 40, 58, size: 10)
        func flip(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: pageH - r.maxY, width: r.width, height: r.height) }
        ctx.setLineWidth(1); ctx.setStrokeColor(CGColor(gray: 0.35, alpha: 1))
        for r in rels {
            guard let a = pos[r.parentTable], let b = pos[r.childTable] else { continue }
            let pa = CGPoint(x: a.maxX < b.minX ? a.maxX : (a.minX > b.maxX ? a.minX : a.midX), y: a.midY), pb = CGPoint(x: b.maxX < a.minX ? b.maxX : (b.minX > a.maxX ? b.minX : b.midX), y: b.midY)
            ctx.move(to: CGPoint(x: pa.x, y: pageH - pa.y)); ctx.addLine(to: CGPoint(x: pb.x, y: pageH - pb.y)); ctx.strokePath()
            text("1", pa.x + (pb.x >= pa.x ? 4 : -10), pa.y - 3); text(r.kind == .oneToOne ? "1" : "∞", pb.x + (pa.x >= pb.x ? 4 : -12), pb.y - 3)
        }
        for d in defs {
            guard let r = pos[d.name] else { continue }
            ctx.setFillColor(CGColor(gray: 1, alpha: 1)); ctx.fill(flip(r)); ctx.setStrokeColor(CGColor(gray: 0.2, alpha: 1)); ctx.stroke(flip(r))
            ctx.setFillColor(CGColor(red: 0.85, green: 0.88, blue: 0.95, alpha: 1)); ctx.fill(flip(CGRect(x: r.minX, y: r.minY, width: r.width, height: 20)))
            text(d.name, r.minX + 6, r.minY + 14, size: 10, bold: true)
            for (i, f) in d.fields.enumerated() { text((f.isPrimaryKey ? "🔑 " : "") + f.name, r.minX + 8, r.minY + 24 + Double(i) * lineH + 9, size: 8.5) }
        }
        var ty = pageH - 60 - Double(rels.count) * 14; ty = max(ty, y + rowH + 40)
        text("Relationship details", 40, ty, size: 11, bold: true)
        for (i, r) in rels.enumerated() {
            let opts = [r.enforceIntegrity ? "enforce integrity" : nil, r.cascadeUpdate ? "cascade update" : nil, r.cascadeDelete ? "cascade delete" : nil].compactMap { $0 }.joined(separator: ", ")
            text("\(r.parentTable).\(r.parentField)  —  \(r.childTable).\(r.childField)   (\(r.kind == .oneToOne ? "one-to-one" : "one-to-many")\(opts.isEmpty ? "" : "; " + opts))", 50, ty + 16 + Double(i) * 13, size: 9)
        }
        ctx.endPDFPage(); ctx.closePDF()
    }
}
