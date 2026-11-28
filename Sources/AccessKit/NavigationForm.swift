import Foundation

public extension FormDef {
    /// A Navigation Form: a tab strip with one page per form; each page hosts that form as a subform.
    static func navigation(title: String = "Navigation Form", forms: [String]) -> FormDef {
        var f = FormDef(); f.title = title; f.recordSource = ""; f.width = 960; f.showHeader = true; f.headerHeight = 44
        var head = ControlDef(type: .label, name: "lblTitle", x: 16, y: 8, w: 500, h: 28, caption: title); head.fontSize = 18; head.bold = true; f.controls.append(head)
        var tab = ControlDef(type: .tab, name: "NavigationTabs", x: 16, y: 16, w: 920, h: 520); tab.options = forms.joined(separator: ";")
        f.controls.append(tab)
        for (i, name) in forms.enumerated() {
            var sub = ControlDef(type: .subform, name: "Nav\(i + 1)", x: 26, y: 46, w: 900, h: 480); sub.subformName = name; sub.page = name
            f.controls.append(sub)
        }
        return f
    }
}

/// Format Painter: the copyable formatting of a control (font, colors, alignment, number format).
public struct ControlStyle: Equatable {
    public var fontName: String, fontSize: Double, bold: Bool, italic: Bool, underline: Bool
    public var foreColor: String, backColor: String, borderColor: String, textAlign: String?, format: String, decimals: Int?
    public init(_ c: ControlDef) {
        fontName = c.fontName; fontSize = c.fontSize; bold = c.bold; italic = c.italic; underline = c.underline
        foreColor = c.foreColor; backColor = c.backColor; borderColor = c.borderColor; textAlign = c.textAlign; format = c.format; decimals = c.decimals
    }
    public func apply(to c: inout ControlDef) {
        c.fontName = fontName; c.fontSize = fontSize; c.bold = bold; c.italic = italic; c.underline = underline
        c.foreColor = foreColor; c.backColor = backColor; c.borderColor = borderColor; c.textAlign = textAlign
        if c.type != .label && c.type != .button { c.format = format; c.decimals = decimals }
    }
}
