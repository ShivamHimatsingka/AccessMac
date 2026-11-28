import Foundation

/// Form/report themes (Form Design ▸ Themes): a named set of band, title and field colours applied to a whole design.
public struct DesignTheme: Equatable {
    public var name: String; public var band: String; public var title: String; public var border: String; public var back: String
    public static let all: [DesignTheme] = [
        DesignTheme(name: "Office", band: "#D5DBE6", title: "#3E5A80", border: "#A6A6A6", back: "#FFFFFF"),
        DesignTheme(name: "Facet", band: "#D4E6D0", title: "#3B6B34", border: "#8BB37F", back: "#FFFFFF"),
        DesignTheme(name: "Ion", band: "#F2D4D6", title: "#8E1B25", border: "#C9858B", back: "#FFFFFF"),
        DesignTheme(name: "Retrospect", band: "#F8DFC8", title: "#A5501A", border: "#D8A67C", back: "#FFFBF6"),
        DesignTheme(name: "Slate", band: "#D9DDE2", title: "#2F3A46", border: "#7F8B97", back: "#F7F8F9"),
        DesignTheme(name: "Wisp", band: "#E6DCCB", title: "#5C4630", border: "#B49C7C", back: "#FFFDF8"),
    ]
    public static func named(_ n: String) -> DesignTheme? { all.first { $0.name.caseInsensitiveCompare(n) == .orderedSame } }
}

public extension FormDef {
    /// Applies a theme to the header band, form background and every control.
    mutating func apply(theme t: DesignTheme) {
        theme = t.name; bandColor = t.band; titleColor = t.title; backColor = t.back
        for i in controls.indices {
            switch controls[i].type {
            case .label: controls[i].foreColor = t.title
            case .textBox, .comboBox, .list, .calculated, .datePicker, .subform: controls[i].borderColor = t.border; controls[i].backColor = "#FFFFFF"
            default: break
            }
        }
    }
}
public extension ReportDef {
    mutating func apply(theme t: DesignTheme) { theme = t.name; bandColor = t.band; titleColor = t.title }
}
