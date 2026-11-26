import SwiftUI

/// In-house line-art icon set (original artwork, drawn here as vector paths on a 24-unit grid).
/// Style: thin dark-grey outlines with a small accent fill, like the Office-style chrome the app mimics.
/// Names are the SF-Symbol names used throughout the UI; anything not drawn here falls back to the SF Symbol.
struct AccessIcon: View {
    var name: String
    var size: CGFloat = 16
    var color: Color? = nil          // overrides the ink colour (e.g. white on the red rail)

    var body: some View {
        if let layers = IconArt.layers(for: name) {
            Canvas { ctx, sz in
                let k = sz.width / 24
                let lw = max(0.9, 1.35 * k)
                for l in layers {
                    let p = l.path.applying(CGAffineTransform(scaleX: k, y: k))
                    if let f = l.fill { ctx.fill(p, with: .color(f)) }
                    if l.stroke { ctx.stroke(p, with: .color(color ?? IconArt.ink), style: StrokeStyle(lineWidth: l.heavy ? lw * 1.5 : lw, lineCap: .round, lineJoin: .round)) }
                }
            }.frame(width: size, height: size)
        } else {
            Image(systemName: name).font(.system(size: size * 0.85, weight: .light)).frame(width: size, height: size)
        }
    }
}

struct IconLayer { var path: Path; var fill: Color? = nil; var stroke = true; var heavy = false }

enum IconArt {
    static let ink = Color(red: 0.26, green: 0.26, blue: 0.28)
    static let blue = Color(red: 0.62, green: 0.76, blue: 0.92)
    static let blueDk = Color(red: 0.24, green: 0.45, blue: 0.75)
    static let red = Color(red: 0.69, green: 0.13, blue: 0.19)
    static let redLt = Color(red: 0.96, green: 0.80, blue: 0.82)
    static let green = Color(red: 0.55, green: 0.75, blue: 0.55)
    static let gold = Color(red: 0.98, green: 0.84, blue: 0.40)
    static let paper = Color.white

    static let alias: [String: String] = [
        "tablecells": "table", "tablecells.badge.ellipsis": "table", "table": "table", "square.grid.2x2": "layout",
        "ruler": "design", "rectangle.and.pencil.and.ellipsis": "form", "rectangle.grid.1x2": "form", "doc.richtext": "report", "doc.text": "report", "doc.plaintext": "report", "doc": "report",
        "doc.text.below.ecg": "report", "doc.text.magnifyingglass": "query", "rectangle.and.text.magnifyingglass": "query", "text.magnifyingglass": "find", "magnifyingglass": "find",
        "line.3.horizontal.decrease": "filter", "line.3.horizontal.decrease.circle": "filter", "scissors": "cut", "doc.on.clipboard": "paste", "doc.on.doc": "copy", "square.on.square": "copy",
        "arrow.clockwise": "refresh", "arrow.triangle.2.circlepath": "refresh", "folder": "folder", "folder.fill": "folder", "square.and.arrow.down": "save", "square.and.arrow.down.on.square": "save",
        "arrow.up": "up", "arrow.down": "down", "arrow.left": "left", "arrow.right": "right", "pencil": "pencil", "pencil.line": "pencil", "link": "link", "eye": "eye", "eye.slash": "eyeslash",
        "house": "home", "xmark": "close", "plus": "plus", "plus.circle": "plus", "plus.square.on.square": "newrec", "plus.rectangle": "newrec", "trash": "trash", "key": "key", "sum": "sum", "function": "sum",
        "printer": "print", "gearshape": "gear", "gearshape.2": "gear", "checkmark.square": "check", "checkmark.rectangle": "check", "chevron.down": "chevdown", "chart.bar": "chart",
        "list.bullet": "list", "list.number": "list", "text.alignleft": "alignl", "text.aligncenter": "alignc", "text.alignright": "alignr", "arrow.up.right.square": "export", "arrow.left.and.right": "width",
        "rectangle.split.3x1": "columns", "rectangle.split.2x1": "columns", "wand.and.stars": "wand", "curlybraces": "braces", "brackets": "braces", "chevron.left.forwardslash.chevron.right": "braces",
        "externaldrive": "drive", "externaldrive.badge.plus": "drive", "externaldrive.badge.checkmark": "drive", "cylinder": "db", "cylinder.fill": "db", "cylinder.split.1x2": "db",
        "checkmark.shield": "shield", "lock.shield": "shield", "list.bullet.rectangle": "list", "list.bullet.indent": "list", "arrowtriangle.right.fill": "run", "arrowtriangle.right": "run", "arrowtriangle.left": "runback",
        "key.fill": "key", "grid": "table", "ellipsis": "dots", "point.3.connected.trianglepath.dotted": "nodes", "point.topleft.down.curvedto.point.bottomright.up": "nodes", "number": "hash", "calendar": "calendar", "calendar.badge.clock": "calendar", "clock": "clock",
        "equal": "equal", "notequal": "notequal", "plus.rectangle.on.rectangle": "newrec", "arrow.left.circle": "backc", "chevron.down.circle": "chevdown", "chevron.left.2": "dblleft", "chevron.right.2": "dblright",
        "xmark.circle.fill": "close", "xmark.rectangle": "delrec", "slider.horizontal.3": "sliders", "slider.horizontal.below.rectangle": "sliders", "textformat.abc": "font", "a.circle": "font", "arrow.left.arrow.right": "swap",
        "backward.end": "first", "forward.end": "last", "rectangle": "rect", "rectangle.on.rectangle": "copy", "speedometer": "gauge", "text.bubble": "bubble", "dollarsign.circle": "dollar", "paperclip": "clip", "photo": "photo",
        "paintpalette": "palette", "paintbucket": "bucket", "rectangle.landscape.rotate": "rotate", "arrow.right.to.line": "right", "square.dashed": "dashed",
        "align.horizontal.left": "alignl", "align.horizontal.right": "alignr", "align.horizontal.center": "alignc", "align.vertical.top": "valigntop", "align.vertical.bottom": "valignbot", "align.vertical.center": "valignmid",
        "arrow.up.and.down": "height", "square.2.layers.3d.top.filled": "layers", "square.2.layers.3d.bottom.filled": "layers", "pencil.and.list.clipboard": "paste", "rectangle.3.group": "layout", "arrow.triangle.merge": "merge",
        "checkmark": "tick", "chart.bar.doc.horizontal": "chart", "chevron.right": "chevright", "chevron.up": "chevup",
        "play.fill": "run", "xmark.circle": "close", "bold": "bold", "textformat": "font", "textformat.size": "font", "minus.rectangle": "delrec",
    ]

    static func layers(for name: String) -> [IconLayer]? {
        guard let g = alias[name] else { return nil }
        return glyph(g)
    }

    // helpers
    static func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: CGFloat = 1.2) -> Path { Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: c) }
    static func poly(_ pts: [(CGFloat, CGFloat)], close: Bool = false) -> Path {
        var p = Path(); guard let f = pts.first else { return p }
        p.move(to: CGPoint(x: f.0, y: f.1)); for q in pts.dropFirst() { p.addLine(to: CGPoint(x: q.0, y: q.1)) }
        if close { p.closeSubpath() }; return p
    }
    static func circ(_ x: CGFloat, _ y: CGFloat, _ rad: CGFloat) -> Path { Path(ellipseIn: CGRect(x: x - rad, y: y - rad, width: rad * 2, height: rad * 2)) }
    static func arc(_ x: CGFloat, _ y: CGFloat, _ rad: CGFloat, _ a0: Double, _ a1: Double) -> Path {
        var p = Path(); p.addArc(center: CGPoint(x: x, y: y), radius: rad, startAngle: .degrees(a0), endAngle: .degrees(a1), clockwise: false); return p
    }
    static func join(_ ps: [Path]) -> Path { var o = Path(); for p in ps { o.addPath(p) }; return o }

    static func glyph(_ g: String) -> [IconLayer]? {
        switch g {
        case "columns": return [IconLayer(path: r(3, 5, 18, 14, 1.5), fill: paper), IconLayer(path: join([poly([(9, 5), (9, 19)]), poly([(15, 5), (15, 19)])]))]
        case "wand": return [IconLayer(path: poly([(4, 20), (15, 9)]), heavy: true), IconLayer(path: poly([(17, 3), (17.8, 5.2), (20, 6), (17.8, 6.8), (17, 9), (16.2, 6.8), (14, 6), (16.2, 5.2)], close: true), fill: gold)]
        case "braces": return [IconLayer(path: join([poly([(9, 4), (6.5, 5), (6.5, 10), (4, 12), (6.5, 14), (6.5, 19), (9, 20)]), poly([(15, 4), (17.5, 5), (17.5, 10), (20, 12), (17.5, 14), (17.5, 19), (15, 20)])]))]
        case "drive": return [IconLayer(path: r(3, 8, 18, 9, 2), fill: paper), IconLayer(path: circ(17.5, 12.5, 1), fill: green), IconLayer(path: poly([(6, 12.5), (12, 12.5)]))]
        case "db": return [IconLayer(path: join([arc(12, 6, 7, 0, 360), poly([(5, 6), (5, 18)]), poly([(19, 6), (19, 18)]), arc(12, 18, 7, 0, 180), arc(12, 12, 7, 0, 180)]), fill: blue)]
        case "shield": return [IconLayer(path: poly([(12, 3), (20, 6), (20, 12), (12, 21), (4, 12), (4, 6)], close: true), fill: blue), IconLayer(path: poly([(8.5, 12), (11, 14.5), (15.5, 9)]))]
        case "dots": return [IconLayer(path: join([circ(5, 12, 1.3), circ(12, 12, 1.3), circ(19, 12, 1.3)]), fill: ink)]
        case "nodes": return [IconLayer(path: join([poly([(6, 6), (18, 6)]), poly([(6, 6), (12, 18)]), poly([(18, 6), (12, 18)])])), IconLayer(path: join([r(3.5, 3.5, 5, 5, 1), r(15.5, 3.5, 5, 5, 1), r(9.5, 15.5, 5, 5, 1)]), fill: blue)]
        case "hash": return [IconLayer(path: join([poly([(9, 4), (7, 20)]), poly([(17, 4), (15, 20)]), poly([(4, 9), (20, 9)]), poly([(4, 15), (20, 15)])]))]
        case "calendar": return [IconLayer(path: r(3.5, 5, 17, 15.5, 1.5), fill: paper), IconLayer(path: r(3.5, 5, 17, 4.5, 1.5), fill: redLt), IconLayer(path: join([poly([(8, 3), (8, 7)]), poly([(16, 3), (16, 7)]), poly([(8, 13), (9, 13)]), poly([(12, 13), (13, 13)]), poly([(15, 13), (16, 13)]), poly([(8, 17), (9, 17)]), poly([(12, 17), (13, 17)])]))]
        case "clock": return [IconLayer(path: circ(12, 12, 8.5), fill: paper), IconLayer(path: poly([(12, 7), (12, 12), (15.5, 14)]))]
        case "equal": return [IconLayer(path: join([poly([(5, 9), (19, 9)]), poly([(5, 15), (19, 15)])]), heavy: true)]
        case "notequal": return [IconLayer(path: join([poly([(5, 9), (19, 9)]), poly([(5, 15), (19, 15)]), poly([(15, 4), (9, 20)])]), heavy: true)]
        case "backc": return [IconLayer(path: circ(12, 12, 8.5), fill: paper), IconLayer(path: join([poly([(17, 12), (8, 12)]), poly([(12, 8), (8, 12), (12, 16)])]))]
        case "dblleft": return [IconLayer(path: join([poly([(12, 6), (6, 12), (12, 18)]), poly([(18, 6), (12, 12), (18, 18)])]))]
        case "dblright": return [IconLayer(path: join([poly([(6, 6), (12, 12), (6, 18)]), poly([(12, 6), (18, 12), (12, 18)])]))]
        case "chevright": return [IconLayer(path: poly([(9, 6), (15, 12), (9, 18)]))]
        case "chevup": return [IconLayer(path: poly([(6, 15), (12, 9), (18, 15)]))]
        case "sliders": return [IconLayer(path: join([poly([(4, 7), (20, 7)]), poly([(4, 12), (20, 12)]), poly([(4, 17), (20, 17)])])), IconLayer(path: join([circ(9, 7, 2), circ(15, 12, 2), circ(8, 17, 2)]), fill: blue)]
        case "swap": return [IconLayer(path: join([poly([(4, 8), (20, 8)]), poly([(16, 4), (20, 8), (16, 12)]), poly([(20, 16), (4, 16)]), poly([(8, 12), (4, 16), (8, 20)])]))]
        case "first": return [IconLayer(path: join([poly([(6, 5), (6, 19)]), poly([(18, 5), (9, 12), (18, 19)], close: true)]))]
        case "last": return [IconLayer(path: join([poly([(18, 5), (18, 19)]), poly([(6, 5), (15, 12), (6, 19)], close: true)]))]
        case "runback": return [IconLayer(path: poly([(17, 4.5), (5, 12), (17, 19.5)], close: true), fill: green)]
        case "rect": return [IconLayer(path: r(4, 6, 16, 12, 1.5), fill: paper)]
        case "dashed": return [IconLayer(path: r(4, 6, 16, 12, 1.5))]
        case "gauge": return [IconLayer(path: arc(12, 15, 8, 180, 360)), IconLayer(path: poly([(12, 15), (16, 9)]), heavy: true)]
        case "bubble": return [IconLayer(path: poly([(4, 5), (20, 5), (20, 16), (11, 16), (7, 20), (7, 16), (4, 16)], close: true), fill: paper)]
        case "dollar": return [IconLayer(path: circ(12, 12, 8.5), fill: gold), IconLayer(path: join([poly([(12, 6), (12, 18)]), poly([(15, 9), (10, 9), (9, 11), (10, 12), (14, 12.5), (15, 14), (14, 15.5), (9, 15.5)])]))]
        case "clip": return [IconLayer(path: poly([(16, 8), (9, 15), (7.5, 13.5), (15.5, 5.5), (19, 9), (10, 18.5), (5, 14)]))]
        case "photo": return [IconLayer(path: r(3, 5, 18, 14, 1.5), fill: paper), IconLayer(path: poly([(3.5, 17), (9, 11), (13, 15), (16, 12), (20.5, 17)]), fill: green), IconLayer(path: circ(16.5, 9, 1.6), fill: gold)]
        case "palette": return [IconLayer(path: circ(12, 12, 8.5), fill: paper), IconLayer(path: join([circ(8.5, 10.5, 1.3), circ(12, 7.5, 1.3), circ(16, 10.5, 1.3)]), fill: redLt)]
        case "bucket": return [IconLayer(path: poly([(5, 11), (12, 4), (19, 11), (12, 18)], close: true), fill: blue), IconLayer(path: poly([(20, 14), (21.5, 17), (20, 19), (18.5, 17)], close: true), fill: gold)]
        case "rotate": return [IconLayer(path: r(3.5, 8, 17, 8, 1.2), fill: paper), IconLayer(path: arc(12, 12, 9.5, 200, 340))]
        case "valigntop": return [IconLayer(path: join([poly([(4, 4), (20, 4)]), r(6, 7, 4, 11, 0.6), r(14, 7, 4, 7, 0.6)]), fill: nil)]
        case "valignbot": return [IconLayer(path: join([poly([(4, 20), (20, 20)]), r(6, 6, 4, 11, 0.6), r(14, 10, 4, 7, 0.6)]))]
        case "valignmid": return [IconLayer(path: join([poly([(4, 12), (20, 12)]), r(6, 5, 4, 14, 0.6), r(14, 8, 4, 8, 0.6)]))]
        case "height": return [IconLayer(path: join([poly([(12, 3), (12, 21)]), poly([(8, 7), (12, 3), (16, 7)]), poly([(8, 17), (12, 21), (16, 17)])]))]
        case "layers": return [IconLayer(path: r(3.5, 3.5, 12, 12, 1), fill: paper), IconLayer(path: r(8.5, 8.5, 12, 12, 1), fill: blue)]
        case "merge": return [IconLayer(path: join([poly([(5, 5), (12, 12)]), poly([(19, 5), (12, 12)]), poly([(12, 12), (12, 20)]), poly([(9, 17), (12, 20), (15, 17)])]))]
        case "tick": return [IconLayer(path: poly([(5, 12.5), (10, 17.5), (19, 7)]), heavy: true)]
        case "table":
            return [IconLayer(path: r(3, 5, 18, 14, 1.5), fill: paper), IconLayer(path: r(3, 5, 18, 4, 1.5), fill: blue),
                    IconLayer(path: join([poly([(9, 5), (9, 19)]), poly([(15, 5), (15, 19)]), poly([(3, 9), (21, 9)]), poly([(3, 14), (21, 14)])]))]
        case "design":
            return [IconLayer(path: r(3, 4, 14, 16, 1.5), fill: paper), IconLayer(path: join([poly([(3, 8), (17, 8)]), poly([(8, 8), (8, 20)])])),
                    IconLayer(path: poly([(21, 6), (22.5, 7.5), (12, 18), (10, 18.5), (10.5, 16.5)], close: true), fill: gold)]
        case "form":
            return [IconLayer(path: r(3, 4, 18, 16, 1.5), fill: paper), IconLayer(path: r(3, 4, 18, 3.5, 1.5), fill: redLt),
                    IconLayer(path: join([poly([(5.5, 11), (9, 11)]), poly([(5.5, 16), (9, 16)])])), IconLayer(path: join([r(11, 9.5, 7.5, 3, 0.6), r(11, 14.5, 7.5, 3, 0.6)]), fill: paper)]
        case "report":
            return [IconLayer(path: poly([(5.5, 3), (14.5, 3), (19, 7.5), (19, 21), (5.5, 21)], close: true), fill: paper), IconLayer(path: poly([(14.5, 3), (14.5, 7.5), (19, 7.5)])),
                    IconLayer(path: join([poly([(8, 11), (16.5, 11)]), poly([(8, 14), (16.5, 14)]), poly([(8, 17), (13, 17)])]))]
        case "query":
            return [IconLayer(path: r(3, 4, 15, 12, 1.2), fill: paper), IconLayer(path: r(3, 4, 15, 3.5, 1.2), fill: green), IconLayer(path: join([poly([(8, 4), (8, 16)]), poly([(13, 4), (13, 16)]), poly([(3, 11.5), (18, 11.5)])])),
                    IconLayer(path: circ(15.5, 15.5, 4), fill: paper.opacity(0.9)), IconLayer(path: poly([(18.5, 18.5), (22, 22)]), heavy: true)]
        case "find":
            return [IconLayer(path: circ(10, 10, 6), fill: paper), IconLayer(path: poly([(14.5, 14.5), (21, 21)]), heavy: true)]
        case "filter":
            return [IconLayer(path: poly([(3, 4), (21, 4), (14, 12.5), (14, 20), (10, 22), (10, 12.5)], close: true), fill: blue)]
        case "cut":
            return [IconLayer(path: join([circ(7, 17.5, 3), circ(17, 17.5, 3)]), fill: paper), IconLayer(path: join([poly([(8.8, 15), (16.5, 3)]), poly([(15.2, 15), (7.5, 3)])]))]
        case "paste":
            return [IconLayer(path: r(4, 5, 14, 16, 1.5), fill: gold.opacity(0.6)), IconLayer(path: r(8, 3, 6, 4, 1), fill: paper), IconLayer(path: r(10, 10, 11, 12, 1), fill: paper), IconLayer(path: join([poly([(12, 14), (19, 14)]), poly([(12, 17), (19, 17)])]))]
        case "copy":
            return [IconLayer(path: r(3.5, 3.5, 11, 14, 1.2), fill: paper), IconLayer(path: r(9.5, 7.5, 11, 14, 1.2), fill: paper), IconLayer(path: join([poly([(12, 12), (18, 12)]), poly([(12, 15), (18, 15)])]))]
        case "refresh":
            return [IconLayer(path: arc(12, 12, 8, -40, 250), fill: nil), IconLayer(path: poly([(19, 3), (19.5, 9), (13.5, 8.2)], close: false), heavy: false)]
        case "folder":
            return [IconLayer(path: poly([(2.5, 6), (9, 6), (11, 8.5), (21.5, 8.5), (21.5, 19.5), (2.5, 19.5)], close: true), fill: gold)]
        case "save":
            return [IconLayer(path: poly([(4, 3.5), (17.5, 3.5), (20.5, 6.5), (20.5, 20.5), (4, 20.5)], close: true), fill: blue), IconLayer(path: r(7, 3.5, 9, 6, 0.5), fill: paper), IconLayer(path: r(7, 13.5, 10, 7), fill: paper)]
        case "up": return [IconLayer(path: join([poly([(12, 20), (12, 5)]), poly([(6, 11), (12, 5), (18, 11)])]))]
        case "down": return [IconLayer(path: join([poly([(12, 4), (12, 19)]), poly([(6, 13), (12, 19), (18, 13)])]))]
        case "left": return [IconLayer(path: join([poly([(20, 12), (5, 12)]), poly([(11, 6), (5, 12), (11, 18)])]))]
        case "right": return [IconLayer(path: join([poly([(4, 12), (19, 12)]), poly([(13, 6), (19, 12), (13, 18)])]))]
        case "pencil":
            return [IconLayer(path: poly([(17, 3.5), (20.5, 7), (8, 19.5), (3.5, 20.5), (4.5, 16)], close: true), fill: gold), IconLayer(path: poly([(14.5, 6), (18, 9.5)]))]
        case "link":
            return [IconLayer(path: join([r(2.5, 9, 11, 6, 3), r(10.5, 9, 11, 6, 3)]))]
        case "eye":
            return [IconLayer(path: join([arc(12, 17, 9.5, 235, 305), arc(12, 7, 9.5, 55, 125)])), IconLayer(path: circ(12, 12, 3), fill: blue)]
        case "eyeslash":
            return [IconLayer(path: join([arc(12, 17, 9.5, 235, 305), arc(12, 7, 9.5, 55, 125)])), IconLayer(path: poly([(4, 20), (20, 4)]))]
        case "home":
            return [IconLayer(path: poly([(3, 12), (12, 4), (21, 12), (18.5, 12), (18.5, 20), (5.5, 20), (5.5, 12)], close: true), fill: paper), IconLayer(path: r(10, 14, 4, 6, 0.5), fill: blue)]
        case "close": return [IconLayer(path: join([poly([(6, 6), (18, 18)]), poly([(18, 6), (6, 18)])]))]
        case "plus": return [IconLayer(path: join([poly([(12, 5), (12, 19)]), poly([(5, 12), (19, 12)])]), heavy: false)]
        case "newrec":
            return [IconLayer(path: r(3, 6, 15, 13, 1.2), fill: paper), IconLayer(path: join([poly([(18, 3), (18, 11)]), poly([(14, 7), (22, 7)])]), fill: nil, heavy: true)]
        case "delrec":
            return [IconLayer(path: r(3, 6, 15, 13, 1.2), fill: paper), IconLayer(path: join([poly([(15, 3), (22, 10)]), poly([(22, 3), (15, 10)])]))]
        case "trash":
            return [IconLayer(path: poly([(5.5, 7), (18.5, 7), (17.5, 21), (6.5, 21)], close: true), fill: paper), IconLayer(path: join([poly([(3.5, 7), (20.5, 7)]), poly([(9, 7), (9, 4), (15, 4), (15, 7)]), poly([(10, 10.5), (10, 17.5)]), poly([(14, 10.5), (14, 17.5)])]))]
        case "key":
            return [IconLayer(path: circ(8, 12, 4.5), fill: gold), IconLayer(path: join([poly([(12.5, 12), (21, 12)]), poly([(18, 12), (18, 16)]), poly([(21, 12), (21, 15)])]))]
        case "sum":
            return [IconLayer(path: poly([(18, 5), (6, 5), (12, 12), (6, 19), (18, 19)]), heavy: true)]
        case "print":
            return [IconLayer(path: r(3, 9, 18, 8, 1.5), fill: blue), IconLayer(path: r(7, 3.5, 10, 6), fill: paper), IconLayer(path: r(7, 14, 10, 6.5), fill: paper)]
        case "gear":
            var teeth = Path(); for i in 0..<8 { let a = Double(i) * .pi / 4; teeth.move(to: CGPoint(x: 12 + 7 * cos(a), y: 12 + 7 * sin(a))); teeth.addLine(to: CGPoint(x: 12 + 10 * cos(a), y: 12 + 10 * sin(a))) }
            return [IconLayer(path: circ(12, 12, 7), fill: paper), IconLayer(path: circ(12, 12, 2.6)), IconLayer(path: teeth, heavy: true)]
        case "check": return [IconLayer(path: r(3.5, 3.5, 17, 17, 2), fill: paper), IconLayer(path: poly([(7.5, 12.5), (11, 16), (17, 8.5)]), heavy: true)]
        case "chevdown": return [IconLayer(path: poly([(6, 9), (12, 15), (18, 9)]))]
        case "chart":
            return [IconLayer(path: join([r(4, 12, 4, 8, 0.4), r(10, 5, 4, 15, 0.4), r(16, 9, 4, 11, 0.4)]), fill: blue), IconLayer(path: poly([(3, 21), (21, 21)]))]
        case "list":
            return [IconLayer(path: join([poly([(9, 7), (20, 7)]), poly([(9, 12), (20, 12)]), poly([(9, 17), (20, 17)])])), IconLayer(path: join([circ(5, 7, 1), circ(5, 12, 1), circ(5, 17, 1)]), fill: ink)]
        case "alignl": return [IconLayer(path: join([poly([(4, 6), (20, 6)]), poly([(4, 10), (14, 10)]), poly([(4, 14), (20, 14)]), poly([(4, 18), (14, 18)])]))]
        case "alignc": return [IconLayer(path: join([poly([(4, 6), (20, 6)]), poly([(7, 10), (17, 10)]), poly([(4, 14), (20, 14)]), poly([(7, 18), (17, 18)])]))]
        case "alignr": return [IconLayer(path: join([poly([(4, 6), (20, 6)]), poly([(10, 10), (20, 10)]), poly([(4, 14), (20, 14)]), poly([(10, 18), (20, 18)])]))]
        case "export": return [IconLayer(path: r(3.5, 8, 13, 13, 1.5), fill: paper), IconLayer(path: join([poly([(11, 13), (20.5, 3.5)]), poly([(14.5, 3.5), (20.5, 3.5), (20.5, 9.5)])]))]
        case "width": return [IconLayer(path: join([poly([(3, 12), (21, 12)]), poly([(7, 8), (3, 12), (7, 16)]), poly([(17, 8), (21, 12), (17, 16)])]))]
        case "run": return [IconLayer(path: poly([(7, 4.5), (19, 12), (7, 19.5)], close: true), fill: green)]
        case "bold": return [IconLayer(path: join([poly([(8, 5), (8, 19)]), poly([(8, 5), (13, 5), (15.5, 7), (15.5, 9.5), (13, 11.5), (8, 11.5)]), poly([(13, 11.5), (16, 13.5), (16, 17), (13.5, 19), (8, 19)])]), heavy: true)]
        case "font": return [IconLayer(path: join([poly([(5, 19), (12, 5), (19, 19)]), poly([(7.8, 14), (16.2, 14)])]))]
        case "layout": return [IconLayer(path: r(3, 3, 18, 18, 1.5), fill: paper), IconLayer(path: join([poly([(3, 9), (21, 9)]), poly([(10, 9), (10, 21)])])), IconLayer(path: r(3, 3, 18, 6, 1.5), fill: blue)]
        default: return nil
        }
    }
}
