import SwiftUI
import AppKit
import AccessKit

enum CodeLanguage { case sql, javascript }

/// NSTextView-based editor: syntax highlighting, autocomplete, error underline.
struct CodeEditor: NSViewRepresentable {
    @Binding var text: String
    var language: CodeLanguage
    var completions: [String] = []
    var errorToken: String? = nil
    var onRun: (() -> Void)? = nil
    var onChange: (() -> Void)? = nil

    func makeCoordinator() -> Coord { Coord(self) }
    func makeNSView(context: Context) -> NSScrollView {
        let sv = NSTextView.scrollableTextView(); let tv = sv.documentView as! NSTextView
        tv.font = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular); tv.isAutomaticQuoteSubstitutionEnabled = false; tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false; tv.isAutomaticSpellingCorrectionEnabled = false; tv.allowsUndo = true; tv.isRichText = false
        tv.delegate = context.coordinator; tv.string = text; tv.textContainerInset = NSSize(width: 6, height: 6)
        context.coordinator.tv = tv; context.coordinator.highlight(); return sv
    }
    func updateNSView(_ sv: NSScrollView, context: Context) {
        context.coordinator.parent = self
        let tv = context.coordinator.tv!
        if tv.string != text { tv.string = text }
        context.coordinator.highlight()
    }

    final class Coord: NSObject, NSTextViewDelegate {
        var parent: CodeEditor; weak var tv: NSTextView?
        init(_ p: CodeEditor) { parent = p }
        static let sqlKeywords = ["SELECT", "FROM", "WHERE", "GROUP BY", "ORDER BY", "HAVING", "INSERT INTO", "VALUES", "UPDATE", "SET", "DELETE FROM", "CREATE TABLE", "DROP TABLE", "ALTER TABLE", "JOIN", "INNER JOIN", "LEFT JOIN", "CROSS JOIN", "ON", "AS", "AND", "OR", "NOT", "NULL", "IS", "IN", "LIKE", "BETWEEN", "DISTINCT", "LIMIT", "OFFSET", "UNION", "ALL", "CASE", "WHEN", "THEN", "ELSE", "END", "COUNT", "SUM", "AVG", "MIN", "MAX", "ASC", "DESC", "EXISTS", "WITH", "PRIMARY KEY", "FOREIGN KEY", "REFERENCES", "INDEX", "UNIQUE", "DEFAULT", "CAST", "COALESCE", "IFNULL", "LENGTH", "SUBSTR", "UPPER", "LOWER", "ROUND", "DATE", "DATETIME", "STRFTIME", "REPLACE", "TRIM", "PRAGMA", "EXPLAIN"]
        static let jsKeywords = ["function", "var", "let", "const", "if", "else", "for", "while", "return", "true", "false", "null", "undefined", "new", "try", "catch", "throw", "of", "in", "break", "continue", "switch", "case", "default", "console.log", "db.query", "db.execute", "db.tables", "app.message", "app.openForm", "app.openReport", "JSON.stringify", "Math"]
        var kw: [String] { parent.language == .sql ? Coord.sqlKeywords : Coord.jsKeywords }

        func textDidChange(_ n: Notification) {
            guard let tv = tv else { return }
            parent.text = tv.string; highlight(); parent.onChange?()
            // autocomplete while typing word characters
            if let e = NSApp.currentEvent, e.type == .keyDown, let c = e.characters, c.rangeOfCharacter(from: .alphanumerics) != nil, tv.selectedRange().location > 1 { tv.complete(nil) }
        }
        func textView(_ tv: NSTextView, completions words: [String], forPartialWordRange r: NSRange, indexOfSelectedItem i: UnsafeMutablePointer<Int>?) -> [String] {
            let s = (tv.string as NSString).substring(with: r).lowercased(); guard s.count >= 1 else { return [] }
            return (parent.completions + kw).filter { $0.lowercased().hasPrefix(s) && $0.lowercased() != s }.sorted().prefix(15).map { $0 }
        }
        func textView(_ tv: NSTextView, doCommandBy sel: Selector) -> Bool { false }

        func highlight() {
            guard let tv = tv, let ts = tv.textStorage else { return }
            let full = NSRange(location: 0, length: ts.length); let str = ts.string
            ts.beginEditing()
            ts.setAttributes([.font: NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular), .foregroundColor: NSColor.textColor], range: full)
            func apply(_ pattern: String, _ color: NSColor, opts: NSRegularExpression.Options = []) {
                guard let re = try? NSRegularExpression(pattern: pattern, options: opts) else { return }
                for m in re.matches(in: str, range: full) { ts.addAttribute(.foregroundColor, value: color, range: m.range) }
            }
            let words = kw.filter { !$0.contains(".") }.map { NSRegularExpression.escapedPattern(for: $0).replacingOccurrences(of: " ", with: "\\s+") }.joined(separator: "|")
            apply("\\b(\(words))\\b", NSColor.systemPink, opts: parent.language == .sql ? [.caseInsensitive] : [])
            apply("\\b\\d+(\\.\\d+)?\\b", NSColor.systemOrange)
            apply("'(?:[^']|'')*'|\"(?:[^\"\\\\]|\\\\.)*\"", NSColor.systemGreen)
            apply(parent.language == .sql ? "--[^\n]*|/\\*[\\s\\S]*?\\*/" : "//[^\n]*|/\\*[\\s\\S]*?\\*/", NSColor.systemGray)
            if let t = parent.errorToken, !t.isEmpty {
                var search = full
                while let r = (str as NSString).range(of: t, options: [.caseInsensitive], range: search) as NSRange?, r.location != NSNotFound {
                    ts.addAttributes([.underlineStyle: NSUnderlineStyle.patternDot.union(.single).rawValue, .underlineColor: NSColor.systemRed, .backgroundColor: NSColor.systemRed.withAlphaComponent(0.12)], range: r)
                    let next = r.location + max(r.length, 1); if next >= full.length { break }; search = NSRange(location: next, length: full.length - next); if r.length > 0 { break }
                }
            }
            ts.endEditing()
        }
    }
}

struct SQLToolsHelper {
    static func completions(project: Project) -> [String] {
        var out: [String] = []
        for t in (try? project.tableNames()) ?? [] { out.append(t); out += ((try? project.loadTable(t))?.fields.map(\.name)) ?? [] }
        for o in (try? project.objects(.query)) ?? [] { out.append(o.name) }
        return Array(Set(out))
    }
    /// Extracts the offending token from a SQLite error (e.g. near "SELEC": syntax error / no such column: x).
    static func errorToken(_ msg: String) -> String? {
        if let r = msg.range(of: "near \""), let e = msg[r.upperBound...].firstIndex(of: "\"") { return String(msg[r.upperBound..<e]) }
        if let r = msg.range(of: "no such column: ") { return String(msg[r.upperBound...]).components(separatedBy: ".").last }
        if let r = msg.range(of: "no such table: ") { return String(msg[r.upperBound...]) }
        return nil
    }
}
