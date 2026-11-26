import SwiftUI
import AppKit

enum Theme {
    static func hex(_ h: UInt32) -> Color { Color(red: Double((h >> 16) & 255) / 255, green: Double((h >> 8) & 255) / 255, blue: Double(h & 255) / 255) }
    static func ns(_ h: UInt32) -> NSColor { NSColor(red: CGFloat((h >> 16) & 255) / 255, green: CGFloat((h >> 8) & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: 1) }

    // Measured from a real Microsoft Access 365 window (see docs/ACCESS_UI_REFERENCE.md)
    static let accent = hex(0xAF2031)            // Access red: tab underline, contextual tab text, document borders
    static let accentDark = hex(0x8B1A28)
    static let chrome = hex(0xE9E8E0)            // title bar / tab strip / window surround
    static let text = hex(0x242424)
    static let textDisabled = hex(0xA19F9D)
    static let ribbonBody = Color.white          // the white rounded ribbon panel
    static let ribbonBorder = hex(0xD1D1D1)
    static let groupLabel = hex(0x505050)
    static let navBg = hex(0xF0F0F0)
    static let navHeader = hex(0xE6E6E6)
    static let navSelected = hex(0xFAFAFA)
    static let docBg = hex(0xF0F0F0)
    static let gridLine = hex(0xD4D4D4)
    static let headerBg = Color.white
    static let selectionBlue = hex(0xA5CFEF)     // selected datasheet row band
    static let statusBg = hex(0xF5F5F5)
    static let recordBar = hex(0xE7E8EB)
    static let hover = hex(0xEDEBE9)
    static let pressed = hex(0xD2D0CE)
    static let colHeaderSelected = hex(0xFFE367)
    static let rowSelector = hex(0xDFE3E8)
    static let rowSelectorCurrent = hex(0xFFDC61)
    static let altRow = hex(0xF4F4F4)
    static let link = hex(0x0563C1)
    static let checkBlue = hex(0x005FB8)
    static let designCanvas = hex(0xEBEFF2)
    static let tableSelected = hex(0xFFE063)
    static let fieldSelected = hex(0xFCC2C4)
    static let secWarning = hex(0xFFF4CE)

    static let ui = Font.system(size: 12)
    static let uiSmall = Font.system(size: 11)
    static let groupFont = Font.system(size: 10.5)
    static let nsFont = NSFont.systemFont(ofSize: 12)
    static let nsHeaderFont = NSFont.systemFont(ofSize: 12)
}

func objectIcon(_ k: ObjectKindUI) -> (String, Color) {
    switch k {
    case .table: return ("tablecells", Theme.hex(0x2E75B6))
    case .query: return ("rectangle.and.text.magnifyingglass", Theme.hex(0x7030A0))
    case .form: return ("rectangle.and.pencil.and.ellipsis", Theme.hex(0x548235))
    case .report: return ("doc.text.below.ecg", Theme.hex(0xC55A11))
    case .macro: return ("gearshape.2", Theme.hex(0x7F7F7F))
    case .module: return ("curlybraces", Theme.hex(0x1F4E79))
    }
}
import AccessKit
typealias ObjectKindUI = ObjectKind
