import Foundation

/// Access hyperlink values: `displayText#address#subAddress#screenTip`, or just an address / e-mail address.
public enum Hyperlink {
    public struct Parts: Equatable { public var display: String; public var address: String; public var subAddress: String; public var tip: String }
    public static func parse(_ raw: String) -> Parts {
        guard raw.contains("#") else { return Parts(display: raw, address: raw, subAddress: "", tip: "") }
        let p = raw.components(separatedBy: "#")
        let display = p.first ?? "", address = p.count > 1 ? p[1] : "", sub = p.count > 2 ? p[2] : "", tip = p.count > 3 ? p[3] : ""
        return Parts(display: display.isEmpty ? (address.isEmpty ? sub : address) : display, address: address, subAddress: sub, tip: tip)
    }
    /// A URL that opens the link: web addresses, mailto: for e-mail, file paths; nil when there is nothing sensible to open.
    public static func url(_ raw: String) -> URL? {
        let p = parse(raw); var a = p.address.trimmingCharacters(in: .whitespaces)
        if a.isEmpty { return nil }
        if a.contains("://") || a.lowercased().hasPrefix("mailto:") || a.lowercased().hasPrefix("tel:") { return URL(string: a.replacingOccurrences(of: " ", with: "%20")) }
        if a.contains("@") && !a.contains("/") && !a.contains(" ") { return URL(string: "mailto:" + a) }
        if a.lowercased().hasPrefix("www.") || (a.contains(".") && !a.hasPrefix("/") && !a.hasPrefix("~") && !a.contains(" ") && a.range(of: "\\.[A-Za-z]{2,}(/|$)", options: .regularExpression) != nil) { a = "https://" + a; return URL(string: a) }
        if a.hasPrefix("/") || a.hasPrefix("~") { return URL(fileURLWithPath: (a as NSString).expandingTildeInPath) }
        return nil
    }
}
