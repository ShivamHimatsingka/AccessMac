import SwiftUI
import AppKit

enum Theme {
    static func hex(_ h: UInt32) -> Color { Color(red: Double((h >> 16) & 255) / 255, green: Double((h >> 8) & 255) / 255, blue: Double(h & 255) / 255) }
    static func ns(_ h: UInt32) -> NSColor { NSColor(red: CGFloat((h >> 16) & 255) / 255, green: CGFloat((h >> 8) & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: 1) }

    // Access (Microsoft 365 "Colorful") palette approximations
    static let accent = hex(0xA4373A)            // Access maroon
    static let accentDark = hex(0x8B2E31)
    static let ribbonBody = hex(0xF3F3F3)
    static let ribbonBorder = hex(0xD2D0CE)
    static let groupLabel = hex(0x666666)
    static let navBg = hex(0xF5F5F5)
    static let navHeader = hex(0xE1E3E8)
    static let navSelected = hex(0xFDE7E9)
    static let docBg = hex(0xE6E6E6)
    static let gridLine = hex(0xD4D4D4)
    static let headerBg = hex(0xF3F3F3)
    static let selectionBlue = hex(0xCCE4F7)
    static let statusBg = hex(0xF0F0F0)
    static let hover = hex(0xE5E5E5)
    static let pressed = hex(0xC9C9C9)

    static let ui = Font.system(size: 12)
    static let uiSmall = Font.system(size: 11)
    static let groupFont = Font.system(size: 10.5)
    static let nsFont = NSFont.systemFont(ofSize: 12)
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
