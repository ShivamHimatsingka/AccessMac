import Foundation

/// Display formatting for numeric form/report values (Access "Format" property: Currency, Fixed, Standard, Percent, …).
/// Only the display changes; stored data is never rewritten.
public enum NumberFormat {
    public static let names = ["General Number", "Currency", "Euro", "Fixed", "Standard", "Percent", "Scientific", "Short Date", "Medium Date", "Long Date", "Short Time", "Long Time", "Yes/No", "True/False", "On/Off"]
    static let dateNames: Set<String> = ["Short Date", "Medium Date", "Long Date", "Short Time", "Long Time"]

    /// Default decimal places for a format when none is set explicitly.
    public static func defaultDecimals(_ format: String) -> Int { format == "General Number" || format.isEmpty ? 0 : 2 }

    public static func apply(_ raw: String, format: String, decimals: Int? = nil) -> String {
        guard !format.isEmpty, format != "General Number" else { return raw }
        if dateNames.contains(format) { return AccessDates.parse(raw) == nil ? raw : AccessFormat.format(.text(raw), format) }      // date/time display formats
        if ["Yes/No", "True/False", "On/Off"].contains(format) { return raw.isEmpty ? raw : AccessFormat.format(.text(raw), format) }
        // a custom picture such as "dd/mm/yyyy" or "0.0%" is also accepted
        if !names.contains(format) { return raw.isEmpty ? raw : AccessFormat.format(DBValue.from(text: raw).doubleValue.map { .real($0) } ?? .text(raw), format) }
        let cleaned = raw.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "$", with: "").replacingOccurrences(of: "€", with: "").replacingOccurrences(of: "%", with: "")
        guard let v = Double(cleaned) else { return raw }
        let d = max(0, min(10, decimals ?? defaultDecimals(format)))
        func grouped(_ x: Double) -> String {
            let f = NumberFormatter(); f.locale = Locale(identifier: "en_US"); f.numberStyle = .decimal; f.usesGroupingSeparator = true
            f.minimumFractionDigits = d; f.maximumFractionDigits = d; f.roundingMode = .halfUp
            return f.string(from: NSNumber(value: x)) ?? raw
        }
        func signed(_ prefix: String, _ x: Double) -> String { x < 0 ? "-" + prefix + grouped(-x) : prefix + grouped(x) }
        switch format {
        case "Currency": return signed("$", v)
        case "Euro": return signed("€", v)
        case "Fixed": return String(format: "%.\(d)f", v)
        case "Standard": return grouped(v)
        case "Percent": return grouped(v * 100) + "%"
        case "Scientific": return String(format: "%.\(d)E", v)
        default: return raw
        }
    }
}
