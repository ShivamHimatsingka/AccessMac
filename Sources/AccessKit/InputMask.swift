import Foundation

/// Access input masks: `0` required digit, `9` optional digit, `#` digit/space/sign, `L` required letter, `?` optional letter,
/// `A` required letter or digit, `a` optional letter or digit, `&` any character, `C` optional any character, `\x` literal, `>` `<` case, `!` right-to-left.
/// Anything else is a literal. A trailing `;0;_` section (stored literals, placeholder) is ignored.
public enum InputMask {
    enum Tok { case literal(Character); case slot(Character) }   // slot kinds: 0 9 # L ? A a & C
    static func tokens(_ mask: String) -> (toks: [Tok], upper: Bool, lower: Bool) {
        var out: [Tok] = []; var upper = false, lower = false; var esc = false
        var m = mask; if let semi = indexOfUnescapedSemicolon(m) { m = String(m[..<semi]) }
        for c in m {
            if esc { out.append(.literal(c)); esc = false; continue }
            switch c {
            case "\\": esc = true
            case ">": upper = true; lower = false
            case "<": lower = true; upper = false
            case "!": break
            case "0", "9", "#", "L", "?", "A", "a", "&", "C": out.append(.slot(c))
            default: out.append(.literal(c))
            }
        }
        return (out, upper, lower)
    }
    static func indexOfUnescapedSemicolon(_ s: String) -> String.Index? {
        var prevBackslash = false
        for i in s.indices { if s[i] == "\\" && !prevBackslash { prevBackslash = true; continue }; if s[i] == ";" && !prevBackslash { return i }; prevBackslash = false }
        return nil
    }
    static func accepts(_ slot: Character, _ ch: Character) -> Bool {
        switch slot {
        case "0", "9": return ch.isASCII && ch.isNumber
        case "#": return (ch.isASCII && ch.isNumber) || ch == " " || ch == "+" || ch == "-"
        case "L", "?": return ch.isLetter
        case "A", "a": return ch.isLetter || ch.isNumber
        default: return true
        }
    }
    static func required(_ slot: Character) -> Bool { "0LA&".contains(slot) }

    /// Returns the text formatted by the mask (literals inserted), or nil when it does not satisfy the mask.
    public static func apply(_ text: String, mask: String) -> String? {
        guard !mask.isEmpty else { return text }
        let (toks, upper, lower) = tokens(mask)
        let chars = Array(text); var i = 0; var out = ""; var lastConsumedOut = 0
        for t in toks {
            switch t {
            case .literal(let l):
                out.append(l); if i < chars.count, chars[i] == l { i += 1; lastConsumedOut = out.count }
            case .slot(let s):
                if i < chars.count {
                    let c = chars[i]
                    if accepts(s, c) { out.append(upper ? Character(c.uppercased()) : (lower ? Character(c.lowercased()) : c)); i += 1; lastConsumedOut = out.count }
                    else if !required(s) { continue }
                    else { return nil }
                } else if required(s) { return nil }
            }
        }
        guard i == chars.count else { return nil }
        return String(out.prefix(lastConsumedOut))
    }
}
