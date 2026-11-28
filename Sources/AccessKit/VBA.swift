import Foundation

/// A practical subset of VBA, translated to JavaScript and run by `ScriptEngine` (same sandbox and permissions as JavaScript modules).
///
/// Supported: Sub/Function (Public/Private, ByVal/ByRef/Optional), Dim/Const/ReDim, Set, If/ElseIf/Else (block and single-line), For/Next (Step),
/// For Each, Do/Loop (While/Until either end), While/Wend, Select Case (values, lists, `To` ranges, `Is` comparisons), With, Exit Sub/Function/For/Do,
/// Call, `On Error Resume Next`, `&`, And/Or/Not/Mod/^, Like, `rs!Field`, MsgBox, Debug.Print, DoCmd.*, CurrentDb.Execute / OpenRecordset
/// (EOF, MoveNext, Fields), Nz/IIf/Left/Right/Mid/InStr/Format/DateAdd/DLookup… Also: user-defined Types, ByRef parameters (statement calls), multi-dimensional arrays/ReDim Preserve, Collection, Scripting.Dictionary, Err, Split/Join/UBound, `\\` division, `$` function suffixes. Also: Class…End Class (properties, Class_Initialize, Me, New), general GoTo/labels, DAO/ADODB recordsets with AddNew/Edit/Update/Delete, division-by-zero error 11. Not supported: API declares, forms' object model, GoSub.
public enum VBA {
    public struct Result { public var js: String; public var entry: String? }

    public static func looksLikeVBA(_ src: String) -> Bool {
        let lines = src.split(separator: "\n", omittingEmptySubsequences: true).map { $0.trimmingCharacters(in: .whitespaces) }
        if let first = lines.first(where: { !$0.hasPrefix("'") && !$0.hasPrefix("//") }) { if first.hasPrefix("/*") || first.hasPrefix("var ") || first.hasPrefix("let ") || first.hasPrefix("const ") || first.hasPrefix("db.") || first.hasPrefix("console.") { return false } }
        return lines.contains { l in let u = l.lowercased(); return u.hasPrefix("end sub") || u.hasPrefix("end function") || u.hasPrefix("option explicit") || u.hasPrefix("dim ") || u.hasPrefix("attribute vb_") }
    }

    // MARK: runtime (JavaScript prelude)
    public static var runtime: String { runtimeBase + runtimeExtra }
    static let runtimeBase = #"""
    var vbCrLf="\r\n",vbNewLine="\n",vbTab="\t",vbCr="\r",vbLf="\n",vbOKOnly=0,vbOKCancel=1,vbYesNo=4,vbYes=6,vbNo=7,vbOK=1,vbCancel=2,vbCritical=16,vbQuestion=32,vbExclamation=48,vbInformation=64,vbNullString="";
    function MsgBox(p,b,t){ app.message(String(p)); return 1; }
    var Debug={_b:"",Print:function(){ console.log(this._b+Array.prototype.slice.call(arguments).join("\t")); this._b=""; },Append:function(){ this._b+=Array.prototype.slice.call(arguments).join(""); }};
    function Nz(v,d){ return (v===null||v===undefined)?(d===undefined?"":d):v; }
    function IIf(c,a,b){ return c?a:b; }
    function IsNull(v){ return v===null||v===undefined; }
    function IsNumeric(v){ return v!==null&&v!==""&&!isNaN(Number(v)); }
    function Len(s){ return String(Nz(s,"")).length; }
    function Left(s,n){ return String(s).substring(0,n); }
    function Right(s,n){ s=String(s); return n>=s.length?s:s.substring(s.length-n); }
    function Mid(s,st,n){ s=String(s); return n===undefined?s.substring(st-1):s.substring(st-1,st-1+n); }
    function UCase(s){ return String(s).toUpperCase(); }
    function LCase(s){ return String(s).toLowerCase(); }
    function Trim(s){ return String(s).trim(); }
    function LTrim(s){ return String(s).replace(/^\s+/,""); }
    function RTrim(s){ return String(s).replace(/\s+$/,""); }
    function InStr(a,b,c){ if(typeof a==="number"){ return String(b).toLowerCase().indexOf(String(c).toLowerCase(),a-1)+1; } return String(a).toLowerCase().indexOf(String(b).toLowerCase())+1; }
    function Replace(s,f,r){ return String(s).split(f).join(r); }
    function Space(n){ return new Array(n+1).join(" "); }
    function StrReverse(s){ return String(s).split("").reverse().join(""); }
    function Chr(n){ return String.fromCharCode(n); }
    function Asc(s){ return String(s).charCodeAt(0); }
    function CStr(v){ return v===null||v===undefined?"":String(v); }
    function CInt(v){ var x=Number(v),f=Math.floor(x),d=x-f; return d===0.5?(f%2===0?f:f+1):Math.round(x); }
    function CLng(v){ return CInt(v); }
    function CDbl(v){ return Number(v); }
    function CBool(v){ return !!v&&v!=="0"&&String(v).toLowerCase()!=="false"; }
    function Val(v){ var m=String(v).trim().match(/^[-+]?\d*\.?\d+(e[-+]?\d+)?/i); return m?Number(m[0]):0; }
    function Int(v){ return Math.floor(Number(v)); }
    function Fix(v){ return Math.trunc(Number(v)); }
    function Abs(v){ return Math.abs(v); }
    function Sqr(v){ return Math.sqrt(v); }
    function Sgn(v){ return v>0?1:(v<0?-1:0); }
    function Round(v,n){ var m=Math.pow(10,n||0); return Math.round(v*m)/m; }
    function Rnd(){ return Math.random(); }
    function _q(sql,p){ var r=db.query(sql,p||[]); return r&&r.length?r[0].v:null; }
    function Format(v,f){ return _q("SELECT Format(?,?) AS v",[v,f]); }
    function Now(){ return _q("SELECT Now() AS v"); }
    function Date_(){ return _q("SELECT date('now','localtime') AS v"); }
    function Year(d){ return _q("SELECT Year(?) AS v",[d]); }
    function Month(d){ return _q("SELECT Month(?) AS v",[d]); }
    function Day(d){ return _q("SELECT Day(?) AS v",[d]); }
    function DateAdd(i,n,d){ return _q("SELECT DateAdd(?,?,?) AS v",[i,n,d]); }
    function DateDiff(i,a,b){ return _q("SELECT DateDiff(?,?,?) AS v",[i,a,b]); }
    function DLookup(e,d,c){ return _q("SELECT DLookup(?,?,?) AS v",[e,d,c===undefined?"":c]); }
    function DCount(e,d,c){ return _q("SELECT DCount(?,?,?) AS v",[e,d,c===undefined?"":c]); }
    function DSum(e,d,c){ return _q("SELECT DSum(?,?,?) AS v",[e,d,c===undefined?"":c]); }
    function DAvg(e,d,c){ return _q("SELECT DAvg(?,?,?) AS v",[e,d,c===undefined?"":c]); }
    function DMax(e,d,c){ return _q("SELECT DMax(?,?,?) AS v",[e,d,c===undefined?"":c]); }
    function DMin(e,d,c){ return _q("SELECT DMin(?,?,?) AS v",[e,d,c===undefined?"":c]); }
    function VBA_like(s,p){ var re="^"+String(p).replace(/[.+^${}()|\\]/g,"\\$&").replace(/\*/g,".*").replace(/\?/g,".").replace(/#/g,"\\d")+"$"; return new RegExp(re,"i").test(String(s)); }
    function VBA_row(r){ var o={}; for(var k in r){ o[k]=r[k]; } Object.defineProperty(o,"F",{value:function(n){ for(var k in this){ if(k.toLowerCase()===String(n).toLowerCase()) return this[k]; } return null; }}); return o; }
    function VBA_iter(c){ return Array.isArray(c)?c:(c&&c.rows?c.rows.map(VBA_row):[]); }
    function VBA_in(v,list){ for(var i=0;i<list.length;i++){ if(list[i]===v||list[i]==v) return true; } return false; }
    var DoCmd={OpenForm:function(n){ app.openForm(String(n)); },OpenReport:function(n){ app.openReport(String(n)); },OpenTable:function(n){ app.openTable(String(n)); },
      RunSQL:function(sql){ db.execute(String(sql)); },Close:function(t,n){ app.closeWindow(t===undefined?"":String(t),n===undefined?"":String(n)); },
      Quit:function(){ app.quit(); },Beep:function(){ app.beep(); },Requery:function(){ app.requery(); },RunCommand:function(c){ app.runCommand(String(c)); },
      GoToRecord:function(){},SetWarnings:function(){}};
    """#

    // MARK: transpiler
    static let builtins = ["MsgBox", "Debug", "Nz", "IIf", "IsNull", "IsNumeric", "Len", "Left", "Right", "Mid", "UCase", "LCase", "Trim", "LTrim", "RTrim", "InStr", "Replace", "Space", "StrReverse", "Chr", "Asc", "CStr", "CInt", "CLng", "CDbl", "CBool", "Val", "Int", "Fix", "Abs", "Sqr", "Sgn", "Round", "Rnd", "Format", "Now", "Year", "Month", "Day", "DateAdd", "DateDiff", "DLookup", "DCount", "DSum", "DAvg", "DMax", "DMin", "CurrentDb", "DoCmd",
                           "EOF", "BOF", "RecordCount", "MoveNext", "MovePrevious", "MoveFirst", "MoveLast", "Close", "Fields", "Value", "Execute", "OpenRecordset", "Print", "OpenForm", "OpenReport", "OpenTable", "RunSQL", "Quit", "Beep", "Requery", "RunCommand", "GoToRecord", "SetWarnings",
                           "vbCrLf", "vbNewLine", "vbTab", "vbCr", "vbLf", "vbOKOnly", "vbOKCancel", "vbYesNo", "vbYes", "vbNo", "vbOK", "vbCancel", "vbCritical", "vbQuestion", "vbExclamation", "vbInformation", "vbNullString"]

    struct Block { enum Kind { case ifB, forB, doB, whileB, select(Int), with(Int), proc(String, Bool), cls }; var kind: Kind }

    /// Names of the procedures and classes a VBA source declares (used to share them between modules).
    public static func declaredNames(_ source: String) -> (procs: [String], classes: [String]) {
        var procs: [String] = [], classes: [String] = []
        for line in source.split(separator: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if let r = t.range(of: "^(?:public\\s+|private\\s+|friend\\s+|static\\s+)*(?:sub|function)\\s+(\\w+)", options: [.regularExpression, .caseInsensitive]) { if !t.lowercased().hasPrefix("private ") { procs.append(String(t[r]).split(separator: " ").last.map(String.init)?.components(separatedBy: "(")[0] ?? "") } }
            if let r = t.range(of: "^(?:public\\s+|private\\s+|friend\\s+)*property\\s+(?:get|let|set)\\s+(\\w+)", options: [.regularExpression, .caseInsensitive]) { procs.append(String(t[r]).split(separator: " ").last.map(String.init)?.components(separatedBy: "(")[0] ?? "") }
            if let r = t.range(of: "^public\\s+(?!sub|function|property|class|const|type)(\\w+)", options: [.regularExpression, .caseInsensitive]) { procs.append(String(t[r]).split(separator: " ").last.map(String.init) ?? "") }
            if let r = t.range(of: "^(?:public\\s+|private\\s+)?class\\s+(\\w+)", options: [.regularExpression, .caseInsensitive]) { classes.append(String(t[r]).split(separator: " ").last.map(String.init) ?? "") }
        }
        return (procs.filter { !$0.isEmpty }, classes.filter { !$0.isEmpty })
    }

    public static func transpile(_ source: String, externalClasses: [String] = [], externalNames: [String] = []) throws -> Result {
        // 1. line continuations, comments, strings
        var strings: [String] = []
        var logical: [String] = []; var carry = ""
        for raw in source.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false) {
            var line = String(raw)
            // protect string literals, drop comments
            var out = ""; var i = line.startIndex
            while i < line.endIndex {
                let c = line[i]
                if c == "\"" {
                    var lit = ""; i = line.index(after: i)
                    while i < line.endIndex { if line[i] == "\"" { let n = line.index(after: i); if n < line.endIndex, line[n] == "\"" { lit.append("\""); i = line.index(after: n); continue }; i = n; break }; lit.append(line[i]); i = line.index(after: i) }
                    strings.append(lit); out += "\u{1}\(strings.count - 1)\u{1}"; continue
                }
                if c == "'" { break }
                out.append(c); i = line.index(after: i)
            }
            line = out.trimmingCharacters(in: .whitespaces)
            if line.lowercased().hasPrefix("rem ") || line.lowercased() == "rem" { line = "" }
            if line.hasSuffix(" _") { carry += String(line.dropLast(2)) + " "; continue }
            logical.append(carry + line); carry = ""
        }
        if !carry.isEmpty { logical.append(carry) }

        logical = logical.map { $0.replacingOccurrences(of: "(?i)\\b(left|right|mid|trim|ltrim|rtrim|ucase|lcase|format|chr|space|string|hex|oct|environ|strconv|instr|str)\\$", with: "$1", options: .regularExpression) }
        var userTypes = Set<String>()
        for l in logical { if let r = l.range(of: "^\\s*(?:public\\s+|private\\s+)?type\\s+(\\w+)", options: [.regularExpression, .caseInsensitive]) { userTypes.insert(String(l[r]).split(separator: " ").last!.lowercased()) } }
        // ByRef parameters (VBA default): procedure name -> indexes of by-reference params
        var refProcs: [String: [Int]] = [:]
        if let sigRe = try? NSRegularExpression(pattern: "^\\s*(?:public\\s+|private\\s+|friend\\s+|static\\s+)?(?:sub|function)\\s+(\\w+)\\s*\\((.*)\\)", options: .caseInsensitive) {
            for l in logical {
                guard let m = sigRe.firstMatch(in: l, range: NSRange(l.startIndex..., in: l)), let nr = Range(m.range(at: 1), in: l), let pr = Range(m.range(at: 2), in: l) else { continue }
                var idx: [Int] = []
                for (i, part) in splitTop(String(l[pr]), ",").enumerated() { let lp = part.lowercased(); if !lp.contains("byval") && !lp.contains("paramarray") && !lp.contains("(") { idx.append(i) } }
                if !idx.isEmpty { refProcs[String(l[nr]).lowercased()] = idx }
            }
        }
        var curRefs: [String] = []
        var gosubCounter = 0
        var variantVars = Set<String>(); var staticSaved: [(String, String?)] = []; var procHeaderIndex = 0; var curProcName = ""
        var inEnum = false; var enumNext = 0
        // GoTo / labels: per procedure (in source order) the top-level labels, numbered for a switch-based state machine
        var gotoMaps: [[String: Int]] = []; var procCounter = 0; var curLabels: [String: Int] = [:]
        do {
            var labels: [String] = []; var hasGoto = false; var inProc = false
            for l in logical {
                let t = l.trimmingCharacters(in: .whitespaces).lowercased()
                if t.range(of: "^(public |private |friend |static )*(sub|function|property (get|let|set)) ", options: .regularExpression) != nil { inProc = true; labels = []; hasGoto = false; continue }
                if t.hasPrefix("end sub") || t.hasPrefix("end function") || t.hasPrefix("end property") { if inProc { gotoMaps.append(hasGoto ? Dictionary(uniqueKeysWithValues: labels.enumerated().map { ($0.element, $0.offset + 1) }) : [:]) }; inProc = false; continue }
                if t.range(of: "^[a-z_]\\w*:$", options: .regularExpression) != nil { labels.append(String(t.dropLast())) }
                if (t.contains("goto ") && !t.contains("on error goto")) || t.hasPrefix("gosub ") { hasGoto = true }
            }
        }
        var errLabel: String? = nil; var errOpen = false; var errInHandler = false
        // classes: names, member names
        var userClasses: [String: String] = [:]; var memberNames = Set<String>()
        for c in externalClasses { userClasses[c.lowercased()] = c }
        for n in externalNames { memberNames.insert(n.lowercased()) }
        do {
            var inCls = false
            let memRe = try NSRegularExpression(pattern: "^(?:public\\s+|private\\s+|friend\\s+|static\\s+)?(?:sub|function|property\\s+(?:get|let|set))\\s+([A-Za-z_]\\w*)", options: .caseInsensitive)
            for l in logical {
                let t = l.trimmingCharacters(in: .whitespaces)
                if let r = t.range(of: "^(?:public\\s+|private\\s+)?class\\s+(\\w+)", options: [.regularExpression, .caseInsensitive]) { let nm = String(t[r]).split(separator: " ").last.map(String.init) ?? ""; userClasses[nm.lowercased()] = nm; inCls = true; continue }
                if t.lowercased().hasPrefix("end class") { inCls = false; continue }
                if inCls {
                    if let m = memRe.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)), let r = Range(m.range(at: 1), in: t) { memberNames.insert(t[r].lowercased()) }
                    else if t.lowercased().hasPrefix("public "), let r = t.range(of: "^public\\s+(\\w+)", options: [.regularExpression, .caseInsensitive]) { memberNames.insert(String(t[r]).split(separator: " ").last!.lowercased()) }
                }
            }
        }
        var inClass = false; var classProps: [String: (get: Bool, set: String?)] = [:]; var classPublicVars: [String] = []
        // 2. declared names (for case-normalisation) and arrays
        var canon: [String: String] = [:]; var arrays = Set<String>()
        for n in builtins + extraBuiltins { canon[n.lowercased()] = n }
        canon["date"] = "Date_"; canon["time"] = "Time_"; canon["string"] = "String_"; canon["array"] = "Array_"; canon["dictionary"] = "Dictionary_"; canon["createobject"] = "CreateObject"; canon["me"] = "Me"
        for n in externalNames + externalClasses { canon[n.lowercased()] = n }
        do {   // parameters that are arrays / Variants, and Enum members (for case-insensitive names)
            let sig = try NSRegularExpression(pattern: "^\\s*(?:public\\s+|private\\s+|friend\\s+|static\\s+)*(?:sub|function)\\s+\\w+\\s*\\((.*)\\)", options: .caseInsensitive)
            var inE = false
            for l in logical {
                let t = l.trimmingCharacters(in: .whitespaces)
                if let m = sig.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)), let r = Range(m.range(at: 1), in: t) {
                    for part in splitTop(String(t[r]), ",") {
                        let pl = part.lowercased(); var nm = part.trimmingCharacters(in: .whitespaces)
                        for w in ["byval ", "byref ", "optional ", "paramarray "] { nm = nm.replacingOccurrences(of: w, with: "", options: .caseInsensitive) }
                        nm = String(nm.prefix { $0.isLetter || $0.isNumber || $0 == "_" }); guard !nm.isEmpty else { continue }
                        if pl.contains("paramarray") || pl.contains(nm.lowercased() + "(") { arrays.insert(nm.lowercased()) }
                        else if pl.contains(" as variant") { variantVars.insert(nm.lowercased()) }
                    }
                }
                let tl = t.lowercased()
                if tl.range(of: "^(public |private )?enum \\w+", options: .regularExpression) != nil { inE = true; continue }
                if tl.hasPrefix("end enum") { inE = false; continue }
                if inE, !t.isEmpty, !t.hasPrefix("'") { let n = String(t.split(separator: "=").first ?? "").trimmingCharacters(in: .whitespaces); if !n.isEmpty { canon[n.lowercased()] = n } }
            }
        }
        let identRe = try NSRegularExpression(pattern: "[A-Za-z_][A-Za-z0-9_]*")
        for l in logical {
            let low = l.lowercased()
            let declRe = try NSRegularExpression(pattern: "^(?:public\\s+|private\\s+|friend\\s+|static\\s+)?(?:sub|function|property\\s+(?:get|let|set))\\s+([A-Za-z_]\\w*)", options: .caseInsensitive)
            if let m = declRe.firstMatch(in: l, range: NSRange(l.startIndex..., in: l)), let r = Range(m.range(at: 1), in: l) { canon[l[r].lowercased()] = String(l[r]) }
            if low.hasPrefix("dim ") || low.hasPrefix("const ") || low.hasPrefix("redim ") || low.hasPrefix("public ") || low.hasPrefix("private ") || low.hasPrefix("static ") {
                for part in splitTop(String(l.drop(while: { $0 != " " }).dropFirst()), ",") {
                    let p = part.trimmingCharacters(in: .whitespaces)
                    if let m = identRe.firstMatch(in: p, range: NSRange(p.startIndex..., in: p)), let r = Range(m.range, in: p) {
                        let name = String(p[r]); if !["preserve", "as", "withevents"].contains(name.lowercased()) { canon[name.lowercased()] = name }
                        if p[r.upperBound...].trimmingCharacters(in: .whitespaces).hasPrefix("(") { arrays.insert(name.lowercased()) }
                    }
                }
            }
            // procedure parameters
            if let open = l.firstIndex(of: "("), low.contains("sub ") || low.contains("function "), let close = l.lastIndex(of: ")"), open < close {
                for part in splitTop(String(l[l.index(after: open)..<close]), ",") {
                    let p = part.replacingOccurrences(of: "ByVal ", with: "", options: .caseInsensitive).replacingOccurrences(of: "ByRef ", with: "", options: .caseInsensitive).replacingOccurrences(of: "Optional ", with: "", options: .caseInsensitive).trimmingCharacters(in: .whitespaces)
                    if let m = identRe.firstMatch(in: p, range: NSRange(p.startIndex..., in: p)), let r = Range(m.range, in: p) { canon[p[r].lowercased()] = String(p[r]) }
                }
            }
            // loop variables / For Each
            for pat in ["^for\\s+each\\s+([A-Za-z_]\\w*)", "^for\\s+([A-Za-z_]\\w*)\\s*="] {
                if let re = try? NSRegularExpression(pattern: pat, options: .caseInsensitive), let m = re.firstMatch(in: l, range: NSRange(l.startIndex..., in: l)), let r = Range(m.range(at: 1), in: l) { canon[l[r].lowercased()] = String(l[r]) }
            }
        }

        var js: [String] = []; var blocks: [Block] = []; var counter = 0; var entry: String? = nil
        var resumeNext = false; var currentFn: String? = nil; var declared: [String] = []

        func normalise(_ s: String) -> String {
            let ns = s as NSString; var out = ""; var last = 0
            for m in identRe.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
                let w = ns.substring(with: m.range)
                out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
                // identifiers preceded by '.' are members: only normalise known members
                let prevIsDot = m.range.location > 0 && ns.character(at: m.range.location - 1) == 46
                if let c = canon[w.lowercased()], !prevIsDot || builtins.contains(c) || memberNames.contains(w.lowercased()) { out += c } else { out += w }
                last = m.range.location + m.range.length
            }
            return out + ns.substring(from: last)
        }
        func ex(_ s0: String) -> String {
            var s = s0.trimmingCharacters(in: .whitespaces)
            func rep(_ p: String, _ t: String, ci: Bool = true) { if let re = try? NSRegularExpression(pattern: p, options: ci ? .caseInsensitive : []) { s = re.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: t) } }
            rep("\\bForms!(\\w+)!(\\w+)(?:\\.Value)?", "Forms_get(\"$1\",\"$2\")")
            rep("(\\S+)\\s+Like\\s+(\\S+)", "VBA_like($1,$2)")
            rep("([A-Za-z_]\\w*)!([A-Za-z_]\\w*)", "$1.F(\"$2\")")
            rep("\\s&\\s|&", " + \"\" + ")
            rep("\\bAnd\\b", "&&"); rep("\\bOr\\b", "||"); rep("\\bNot\\b", "!"); rep("\\bMod\\b", "%"); rep("\\bXor\\b", "!=")
            rep("<>", "!="); rep("(?<![<>=!])=(?!=)", "=="); rep("\\bTrue\\b", "true"); rep("\\bFalse\\b", "false")
            rep("\\bIs\\s+Not\\s+Nothing\\b", "!== null"); rep("\\bIs\\s+Nothing\\b", "=== null")
            rep("\\bNothing\\b|\\bNull\\b", "null"); rep("\\bEmpty\\b", "\"\""); rep("\\^", "**")
            rep("((?:[A-Za-z_][\\w\\.]*(?:\\([^()]*\\))?)|\\d+(?:\\.\\d+)?|\\([^()]*\\))\\s*\\\\\\s*((?:[A-Za-z_][\\w\\.]*(?:\\([^()]*\\))?)|\\d+(?:\\.\\d+)?|\\([^()]*\\))", "Math.trunc($1 / $2)")
            rep("\\\\", "/")
            s = VBA.checkedDivision(s)
            rep("#(\\d{1,4}[-/]\\d{1,2}[-/]\\d{1,4})#", "\"$1\"")
            s = normalise(s)
            rep("\\b(Date_|Time_|Now|Timer)\\b(?!\\s*\\()", "$1()", ci: false)
            // array indexing name(i) -> name[i]
            for a in arrays {
                if let re = try? NSRegularExpression(pattern: "\\b\(NSRegularExpression.escapedPattern(for: canon[a] ?? a))\\(([^()]*)\\)") { s = re.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "\(canon[a] ?? a)[$1]")
                    s = s.replacingOccurrences(of: "\\b\(NSRegularExpression.escapedPattern(for: canon[a] ?? a))\\[([^\\[\\]]*,[^\\[\\]]*)\\]", with: "X", options: .regularExpression) == s ? s : { var t = s; while let r = t.range(of: "\\b\(NSRegularExpression.escapedPattern(for: canon[a] ?? a))\\[([^\\[\\]()]*,[^\\[\\]()]*)\\]", options: .regularExpression) { let m = String(t[r]); let open = m.firstIndex(of: "[")!; t.replaceSubrange(r, with: String(m[..<open]) + "[" + m[m.index(after: open)..<m.index(before: m.endIndex)].split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "][") + "]") }; return t }() }
            }
            for v in variantVars {      // a Variant may hold an array or be called: name(i) -> VBA_idx(name, i)
                if let re = try? NSRegularExpression(pattern: "(?<![\\w.])\(NSRegularExpression.escapedPattern(for: canon[v] ?? v))\\(([^()]*)\\)") { s = re.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "VBA_idx(\(canon[v] ?? v), $1)") }
            }
            if let w = blocks.reversed().compactMap({ b -> Int? in if case .with(let id) = b.kind { return id }; return nil }).first {
                rep("(?<![\\w\\)\\]\"'])\\.(?=[A-Za-z_])", "_w\(w).", ci: false)
            }
            // restore strings
            while let r = s.range(of: "\u{1}") {
                guard let e = s[s.index(after: r.lowerBound)...].firstIndex(of: "\u{1}"), let idx = Int(s[s.index(after: r.lowerBound)..<e]) else { break }
                let lit = strings[idx].replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
                s.replaceSubrange(r.lowerBound...e, with: "\"" + lit + "\"")
            }
            return s
        }
        func emit(_ s: String) { js.append(resumeNext && !s.hasPrefix("}") && !s.hasSuffix("{") && !s.hasPrefix("function ") ? "try { \(s) } catch (_e) { Err.Number = _e.vbNumber || 5; Err.Description = String(_e.message || _e); }" : s) }
        func fnHead(_ name: String, _ prop: String?) -> String {
            guard inClass else { return "function \(name)" }
            if let k = prop {
                var e = classProps[name] ?? (get: false, set: nil)
                if k == "get" { e.get = true } else { e.set = "__\(k)_\(name)" }
                classProps[name] = e
                return "var __\(k)_\(name) = function"
            }
            return "var \(name) = Me.\(name) = function"
        }
        func closeBlock() {
            if let b = blocks.last, case .proc = b.kind { for (k, v) in staticSaved { canon[k] = v }; staticSaved = [] }
            if !blocks.isEmpty { blocks.removeLast() }
        }

        func statement(_ line0: String) throws {
            var line = line0.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { return }
            let low = line.lowercased()
            func starts(_ k: String) -> Bool { low == k || low.hasPrefix(k + " ") || low.hasPrefix(k + "(") }
            func after(_ k: String) -> String { String(line.dropFirst(k.count)).trimmingCharacters(in: .whitespaces) }

            if starts("option") || starts("attribute") || starts("imports") { return }
            // statement-level call of a procedure with by-reference parameters: copy the results back to plain variables
            if !refProcs.isEmpty, let cm = try? NSRegularExpression(pattern: "^(?:call\\s+)?(\\w+)\\s*(?:\\((.*)\\)|\\s(?!\\s*=)(.*))?$", options: .caseInsensitive).firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
               let nr = Range(cm.range(at: 1), in: line), let idx = refProcs[String(line[nr]).lowercased()] {
                let argText = Range(cm.range(at: 2), in: line).map { String(line[$0]) } ?? Range(cm.range(at: 3), in: line).map { String(line[$0]) } ?? ""
                let rawArgs = argText.trimmingCharacters(in: .whitespaces).isEmpty ? [] : splitTop(argText, ",").map { $0.trimmingCharacters(in: .whitespaces) }
                var out = "\(ex(String(line[nr])))(\(rawArgs.map { ex($0) }.joined(separator: ", ")));"
                for (k, i) in idx.enumerated() where rawArgs.indices.contains(i) && rawArgs[i].range(of: "^[A-Za-z_]\\w*$", options: .regularExpression) != nil && !arrays.contains(rawArgs[i].lowercased()) { out += " \(ex(rawArgs[i])) = VBA_refs[\(k)];" }
                emit(out); return
            }
            // procedures
            var rest = line; var restLow = low
            for m in ["public ", "private ", "friend ", "static "] where restLow.hasPrefix(m) { rest = String(rest.dropFirst(m.count)); restLow = rest.lowercased() }
            if restLow.hasPrefix("class ") {
                let nm = rest.dropFirst(6).trimmingCharacters(in: .whitespaces); inClass = true; classProps = [:]; classPublicVars = []
                js.append("function \(nm)() { var Me = this;"); blocks.append(Block(kind: .cls)); return
            }
            var propKind: String? = nil
            if restLow.hasPrefix("property ") { for k in ["get", "let", "set"] where restLow.dropFirst(9).hasPrefix(k + " ") { propKind = k } }
            if restLow.hasPrefix("sub ") || restLow.hasPrefix("function ") || propKind != nil {
                let isFn = restLow.hasPrefix("function ") || propKind == "get"
                let sig = String(rest.dropFirst(propKind != nil ? 13 : (isFn ? 9 : 4))); guard let open = sig.firstIndex(of: "(") else {
                    let name = sig.trimmingCharacters(in: .whitespaces); if !inClass, entry == nil || name.lowercased() == "main" { entry = name }
                    curLabels = procCounter < gotoMaps.count ? gotoMaps[procCounter] : [:]; procCounter += 1; curProcName = name; procHeaderIndex = js.count
                    js.append("\(fnHead(name, propKind))() {" + (isFn ? " var _r;" : "") + (curLabels.isEmpty ? "" : " var _pc = 0, _gs = []; _L: while (true) { switch (_pc) { case 0:")); blocks.append(Block(kind: .proc(name, isFn))); currentFn = isFn ? name : nil; return }
                let name = sig[..<open].trimmingCharacters(in: .whitespaces)
                let close = sig.lastIndex(of: ")") ?? sig.endIndex
                let params = splitTop(String(sig[sig.index(after: open)..<close]), ",").map { p -> String in
                    var q = p.trimmingCharacters(in: .whitespaces)
                    let isPA = q.lowercased().contains("paramarray")
                    for m in ["ByVal ", "ByRef ", "Optional ", "ParamArray "] { q = q.replacingOccurrences(of: m, with: "", options: .caseInsensitive) }
                    if isPA { q = String((q.split(separator: " ").first ?? "").prefix { $0 != "(" }); return q.isEmpty ? "" : "...\(q)" }
                    var def = ""; if let eq = q.firstIndex(of: "=") { def = ex(String(q[q.index(after: eq)...])); q = String(q[..<eq]) }
                    if let sp = q.range(of: " as ", options: .caseInsensitive) { q = String(q[..<sp.lowerBound]) }
                    q = q.trimmingCharacters(in: CharacterSet(charactersIn: "() "))
                    return def.isEmpty ? q : "\(q) = \(def)"
                }.filter { !$0.isEmpty }
                if !isFn, !inClass, entry == nil || name.lowercased() == "main", !restLow.hasPrefix("private ") { entry = name }
                curRefs = refProcs[name.lowercased()].map { idx in idx.compactMap { params.indices.contains($0) ? params[$0].components(separatedBy: " = ")[0] : nil } } ?? []
                curLabels = procCounter < gotoMaps.count ? gotoMaps[procCounter] : [:]; procCounter += 1; curProcName = name; procHeaderIndex = js.count
                js.append("\(fnHead(name, propKind))(\(params.joined(separator: ", "))) {" + (isFn ? " var _r;" : "") + (curRefs.isEmpty ? "" : " try {") + (curLabels.isEmpty ? "" : " var _pc = 0, _gs = []; _L: while (true) { switch (_pc) { case 0:")); blocks.append(Block(kind: .proc(name, isFn))); currentFn = isFn ? name : nil
                resumeNext = false; return
            }
            if starts("end") {
                let k = after("end").lowercased()
                switch k {
                case "sub": if errOpen { js.append(errInHandler ? "}" : "} catch (_e) {}"); errOpen = false; errInHandler = false; errLabel = nil }; if !curLabels.isEmpty { js.append("} break; }"); curLabels = [:] }; js.append(curRefs.isEmpty ? "}" : "} finally { VBA_refs = [\(curRefs.joined(separator: ", "))]; } }"); curRefs = []; closeBlock(); resumeNext = false
                case "function": if errOpen { js.append(errInHandler ? "}" : "} catch (_e) {}"); errOpen = false; errInHandler = false; errLabel = nil }; if !curLabels.isEmpty { js.append("} break; }"); curLabels = [:] }; js.append(curRefs.isEmpty ? "return _r; }" : "return _r; } finally { VBA_refs = [\(curRefs.joined(separator: ", "))]; } }"); curRefs = []; closeBlock(); currentFn = nil; resumeNext = false
                case "property": if errOpen { js.append(errInHandler ? "}" : "} catch (_e) {}"); errOpen = false; errInHandler = false; errLabel = nil }; if !curLabels.isEmpty { js.append("} break; }"); curLabels = [:] }; js.append(currentFn != nil ? (curRefs.isEmpty ? "return _r; }" : "return _r; } finally { VBA_refs = [\(curRefs.joined(separator: ", "))]; } }") : (curRefs.isEmpty ? "}" : "} finally { VBA_refs = [\(curRefs.joined(separator: ", "))]; } }")); curRefs = []; closeBlock(); currentFn = nil; resumeNext = false
                case "class":
                    for (n, e) in classProps { js.append("Object.defineProperty(Me, \"\(n)\", { enumerable: true, get: \(e.get ? "__get_\(n)" : "function(){ return undefined; }"), set: \(e.set ?? "function(){}") });") }
                    for v in classPublicVars { js.append("Object.defineProperty(Me, \"\(v)\", { enumerable: true, get: function(){ return \(v); }, set: function(x){ \(v) = x; } });") }
                    js.append("if (typeof Class_Initialize === \"function\") Class_Initialize(); }"); inClass = false; closeBlock()
                case "if": js.append("}"); closeBlock()
                case "select": js.append("} }"); closeBlock()
                case "with": js.append("}"); closeBlock()
                default: js.append("return;")
                }
                return
            }
            if starts("exit") {
                switch after("exit").lowercased() { case "sub": js.append("return;"); case "function", "property": js.append(currentFn != nil ? "return _r;" : "return;"); default: js.append("break;") }
                return
            }
            if let fm = try? NSRegularExpression(pattern: "^Forms!(\\w+)!(\\w+)(?:\\.Value)?\\s*=\\s*(.+)$", options: .caseInsensitive).firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
               let f1 = Range(fm.range(at: 1), in: line), let f2 = Range(fm.range(at: 2), in: line), let f3 = Range(fm.range(at: 3), in: line) {      // Forms!Form!Control = value
                emit("Forms_set(\"\(line[f1])\", \"\(line[f2])\", \(ex(String(line[f3]))));"); return
            }
            if let am = try? NSRegularExpression(pattern: "^([A-Za-z_][\\w\\.]*)!([A-Za-z_]\\w*)\\s*=\\s*(.+)$").firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
               let o = Range(am.range(at: 1), in: line), let f = Range(am.range(at: 2), in: line), let v = Range(am.range(at: 3), in: line) {      // rs!Field = value
                emit("\(ex(String(line[o]))).SetF(\"\(line[f])\", \(ex(String(line[v]))));"); return
            }
            if starts("gosub") {
                let lab = after("gosub").trimmingCharacters(in: .whitespaces).lowercased()
                guard let idx = curLabels[lab] else { throw DBError("VBA: label '\(lab)' not found in this procedure.") }
                guard blocks.count == 1, !errOpen else { throw DBError("VBA: GoSub must be a top-level statement of the procedure (not inside If/For/Do).") }
                gosubCounter += 1; let cont = 1000 + gosubCounter
                js.append("_gs.push(\(cont)); _pc = \(idx); continue _L; case \(cont):"); return
            }
            if starts("return") && curLabels.count > 0 { emit("{ _pc = _gs.pop(); continue _L; }"); return }
            if starts("declare") || starts("public declare") || starts("private declare") { return }      // API declares: ignored
            if starts("goto") {
                let lab = after("goto").trimmingCharacters(in: .whitespaces).lowercased()
                guard let idx = curLabels[lab] else { throw DBError("VBA: label '\(lab)' not found in this procedure.") }
                emit("{ _pc = \(idx); continue _L; }"); return
            }
            if starts("on") {
                let a = after("on").lowercased()
                if a.hasPrefix("error resume next") { resumeNext = true; js.append("Err.Clear();") }
                else if a.hasPrefix("error goto 0") || a.hasPrefix("error goto -1") { resumeNext = false }
                else if a.hasPrefix("error goto "), !errOpen { resumeNext = false; errLabel = String(after("on").dropFirst("error goto ".count)).trimmingCharacters(in: .whitespaces).lowercased(); errOpen = true; js.append("Err.Clear(); try {") }
                return
            }
            if starts("resume") { if errInHandler, line.lowercased().hasSuffix("next") || low == "resume" { js.append("/* resume */") }; return }
            if (starts("public") || starts("private") || starts("global")), restLow.hasPrefix("const ") { try statement(rest); return }
            if starts("erase") { let n = after("erase").trimmingCharacters(in: .whitespaces); emit("\(ex(n)) = VBA_erase(\(ex(n)));"); return }
            if let mm = try? NSRegularExpression(pattern: "^Mid\\$?\\(\\s*([A-Za-z_]\\w*)\\s*,\\s*([^,]+?)\\s*(?:,\\s*([^,]+?)\\s*)?\\)\\s*=\\s*(.+)$", options: .caseInsensitive).firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
               let g1 = Range(mm.range(at: 1), in: line), let g2 = Range(mm.range(at: 2), in: line), let g4 = Range(mm.range(at: 4), in: line) {      // Mid(s, start[, len]) = text
                let n = Range(mm.range(at: 3), in: line).map { ex(String(line[$0])) } ?? "undefined"; let v = ex(String(line[g1]))
                emit("\(v) = VBA_midset(\(v), \(ex(String(line[g2]))), \(n), \(ex(String(line[g4]))));"); return
            }
            if starts("static"), !curProcName.isEmpty {     // procedure-level static variables live at module level under a private name
                var decls: [String] = []
                for part in splitTop(after("static"), ",") {
                    var q = part.trimmingCharacters(in: .whitespaces); var initial = "0"
                    if let sp = q.range(of: " as ", options: .caseInsensitive) { let ty = q[sp.upperBound...].trimmingCharacters(in: .whitespaces).lowercased(); initial = ty.hasPrefix("string") ? "\"\"" : (ty.hasPrefix("boolean") ? "false" : (["integer", "long", "single", "double", "currency", "byte"].contains { ty.hasPrefix($0) } ? "0" : "null")); q = String(q[..<sp.lowerBound]) }
                    let nm = q.trimmingCharacters(in: .whitespaces); let uniq = "_st_\(curProcName)_\(nm)"
                    staticSaved.append((nm.lowercased(), canon[nm.lowercased()])); canon[nm.lowercased()] = uniq
                    decls.append("var \(uniq) = \(initial);")
                }
                js.insert(contentsOf: decls, at: procHeaderIndex); procHeaderIndex += decls.count; return
            }
            if starts("dim") || starts("static") || starts("redim") || (starts("private") || starts("public")) && !restLow.hasPrefix("sub") {
                let kw = line.split(separator: " ").first.map(String.init) ?? ""
                let isRedim = kw.lowercased() == "redim"
                let vars = splitTop(after(kw), ",").map { p -> String in
                    var q = p.trimmingCharacters(in: .whitespaces); var preserve = false
                    if q.lowercased().hasPrefix("preserve ") { q = String(q.dropFirst(9)); preserve = true }
                    let isArr = q.firstIndex(of: "(") != nil
                    var initial = ""
                    var elem = "null"
                    if let sp = q.range(of: " as ", options: .caseInsensitive) {
                        let ty = q[sp.upperBound...].trimmingCharacters(in: .whitespaces).lowercased()
                        if ["integer", "long", "single", "double", "currency", "byte", "longlong", "decimal"].contains(where: { ty.hasPrefix($0) }) { initial = "0"; elem = "0" }
                        else if ty.hasPrefix("string") { initial = "\"\""; elem = "\"\"" } else if ty.hasPrefix("boolean") { initial = "false"; elem = "false" }
                        if userTypes.contains(ty) && !isArr { initial = "{}" }
                        if ty.hasPrefix("variant") && !isArr { variantVars.insert(String(q[..<sp.lowerBound]).trimmingCharacters(in: .whitespaces).lowercased()) }
                        if ty.hasPrefix("new "), let cn = userClasses[String(ty.dropFirst(4)).trimmingCharacters(in: .whitespaces)] { initial = "new \(cn)()" }
                        else if ty.hasPrefix("new adodb.") { initial = "new ADODB_\(String(ty.dropFirst(10)).capitalized)()" }
                        else if ty.hasPrefix("new collection") { initial = "new Collection()" } else if ty.hasPrefix("new dictionary") || ty.hasPrefix("new scripting.dictionary") { initial = "new Dictionary_()" }
                        q = String(q[..<sp.lowerBound])
                    }
                    var dims: [String] = []
                    if let op = q.firstIndex(of: "("), let cl = q.lastIndex(of: ")"), op < cl {
                        dims = splitTop(String(q[q.index(after: op)..<cl]), ",").map { d in
                            let t = d.trimmingCharacters(in: .whitespaces); if let r = t.range(of: " to ", options: .caseInsensitive) { return ex(String(t[r.upperBound...])) }; return ex(t) }.filter { !$0.isEmpty }
                    }
                    if let op = q.firstIndex(of: "(") { q = String(q[..<op]) }
                    let name = q.trimmingCharacters(in: .whitespaces)
                    if isArr {
                        if dims.isEmpty { return "\(name) = []" }
                        return preserve ? "\(name) = VBA_redim(\(name), [\(dims.joined(separator: ", "))], \(elem))" : "\(name) = VBA_dim([\(dims.joined(separator: ", "))], \(elem))"
                    }
                    return initial.isEmpty ? name : "\(name) = \(initial)"
                }
                if inClass, kw.lowercased() == "public" { for v in vars { classPublicVars.append(String(v.split(separator: " ").first ?? "").trimmingCharacters(in: .whitespaces)) } }
                if isRedim { js.append(vars.map { $0.contains("=") ? $0 + ";" : $0 + " = [];" }.joined(separator: " ")) } else { js.append("var " + vars.joined(separator: ", ") + ";") }
                return
            }
            if starts("const") { let b = after("const"); if let eq = b.firstIndex(of: "=") { var n = String(b[..<eq]).trimmingCharacters(in: .whitespaces); if let sp = n.range(of: " as ", options: .caseInsensitive) { n = String(n[..<sp.lowerBound]) }; js.append("var \(n) = \(ex(String(b[b.index(after: eq)...])));") }; return }
            if starts("set") || starts("let") {
                var st = after(starts("set") ? "set" : "let")
                st = st.replacingOccurrences(of: "(?i)\\bNew\\s+Collection\\b", with: "new Collection()", options: .regularExpression).replacingOccurrences(of: "(?i)\\bNew\\s+(Scripting\\.)?Dictionary\\b", with: "new Dictionary_()", options: .regularExpression).replacingOccurrences(of: "(?i)\\bNew\\s+ADODB\\.(Connection|Recordset|Command)\\b", with: "new ADODB_$1()", options: .regularExpression)
                for (low, nm) in userClasses { st = st.replacingOccurrences(of: "(?i)\\bNew\\s+\(low)\\b", with: "new \(nm)()", options: .regularExpression) }
                try statement(st); return }
            if false { try statement(after(starts("set") ? "set" : "let")); return }
            if starts("call") { try statement(after("call")); return }
            // control flow
            if starts("if") {
                var body = after("if")
                guard let thenR = body.range(of: " then", options: [.caseInsensitive, .backwards]) ?? body.range(of: " then ", options: .caseInsensitive) else { throw DBError("VBA: 'If' without 'Then': \(line0)") }
                // single-line form: text after the first top-level " Then "
                let t = body.range(of: " then ", options: .caseInsensitive)
                if let t = t, body[t.upperBound...].trimmingCharacters(in: .whitespaces).isEmpty == false {
                    let cond = String(body[..<t.lowerBound]); var thenPart = String(body[t.upperBound...]); var elsePart: String? = nil
                    if let e = thenPart.range(of: " else ", options: .caseInsensitive) { elsePart = String(thenPart[e.upperBound...]); thenPart = String(thenPart[..<e.lowerBound]) }
                    js.append("if (\(ex(cond))) {"); blocks.append(Block(kind: .ifB)); for p in splitTop(thenPart, ":") { try statement(p) }
                    if let el = elsePart { js.append("} else {"); for p in splitTop(el, ":") { try statement(p) } }
                    js.append("}"); closeBlock(); return
                }
                body = String(body[..<thenR.lowerBound]); js.append("if (\(ex(body))) {"); blocks.append(Block(kind: .ifB)); return
            }
            if starts("elseif") { var b = after("elseif"); if let t = b.range(of: " then", options: [.caseInsensitive, .backwards]) { b = String(b[..<t.lowerBound]) }; js.append("} else if (\(ex(b))) {"); return }
            if low == "else" { js.append("} else {"); return }
            if starts("for") {
                if low.hasPrefix("for each ") {
                    let b = String(line.dropFirst(9)); guard let inR = b.range(of: " in ", options: .caseInsensitive) else { throw DBError("VBA: bad For Each") }
                    js.append("for (var \(ex(String(b[..<inR.lowerBound]))) of VBA_iter(\(ex(String(b[inR.upperBound...]))))) {"); blocks.append(Block(kind: .forB)); return
                }
                let b = after("for"); guard let eq = b.firstIndex(of: "="), let toR = b.range(of: " to ", options: .caseInsensitive) else { throw DBError("VBA: bad For: \(line0)") }
                let v = ex(String(b[..<eq])); let from = ex(String(b[b.index(after: eq)..<toR.lowerBound]))
                var upper = String(b[toR.upperBound...]); var step = "1"
                if let st = upper.range(of: " step ", options: .caseInsensitive) { step = ex(String(upper[st.upperBound...])); upper = String(upper[..<st.lowerBound]) }
                counter += 1; let id = "_e\(counter)"
                js.append("for (var \(v) = \(from), \(id) = \(ex(upper)), _s\(counter) = \(step); _s\(counter) >= 0 ? \(v) <= \(id) : \(v) >= \(id); \(v) += _s\(counter)) {"); blocks.append(Block(kind: .forB)); return
            }
            if starts("next") { js.append("}"); closeBlock(); return }
            if starts("do") {
                let b = after("do").lowercased()
                if b.hasPrefix("while ") { js.append("while (\(ex(String(after("do").dropFirst(6))))) {"); blocks.append(Block(kind: .whileB)) }
                else if b.hasPrefix("until ") { js.append("while (!(\(ex(String(after("do").dropFirst(6)))))) {"); blocks.append(Block(kind: .whileB)) }
                else { js.append("do {"); blocks.append(Block(kind: .doB)) }
                return
            }
            if starts("loop") {
                let b = after("loop"); let bl = b.lowercased(); let isDo: Bool = { if let l = blocks.last, case .doB = l.kind { return true }; return false }()
                if isDo { if bl.hasPrefix("while ") { js.append("} while (\(ex(String(b.dropFirst(6)))));") } else if bl.hasPrefix("until ") { js.append("} while (!(\(ex(String(b.dropFirst(6))))));") } else { js.append("} while (true);") } } else { js.append("}") }
                closeBlock(); return
            }
            if starts("while") { js.append("while (\(ex(after("while")))) {"); blocks.append(Block(kind: .whileB)); return }
            if starts("wend") { js.append("}"); closeBlock(); return }
            if starts("select") {
                counter += 1; let b = after("select").lowercased().hasPrefix("case ") ? String(after("select").dropFirst(5)) : after("select")
                js.append("{ var _sc\(counter) = \(ex(b)); if (false) {"); blocks.append(Block(kind: .select(counter))); return
            }
            if starts("case") {
                guard let sel = blocks.reversed().compactMap({ b -> Int? in if case .select(let id) = b.kind { return id }; return nil }).first else { throw DBError("VBA: 'Case' outside Select") }
                let b = after("case")
                if b.lowercased() == "else" { js.append("} else {"); return }
                let conds = splitTop(b, ",").map { c -> String in
                    let t = c.trimmingCharacters(in: .whitespaces)
                    if t.lowercased().hasPrefix("is ") { return "(_sc\(sel) \(ex(String(t.dropFirst(3))).trimmingCharacters(in: .whitespaces)))" }
                    if let r = t.range(of: " to ", options: .caseInsensitive) { return "(_sc\(sel) >= \(ex(String(t[..<r.lowerBound]))) && _sc\(sel) <= \(ex(String(t[r.upperBound...]))))" }
                    return "VBA_in(_sc\(sel), [\(ex(t))])"
                }
                js.append("} else if (\(conds.joined(separator: " || "))) {"); return
            }
            if starts("with") { counter += 1; js.append("{ var _w\(counter) = \(ex(after("with")));"); blocks.append(Block(kind: .with(counter))); return }
            if low.hasPrefix("debug.print") {
                var body = after("debug.print").trimmingCharacters(in: .whitespaces); let noNL = body.hasSuffix(";"); if noNL { body = String(body.dropLast()) }
                let args = body.isEmpty ? [] : splitTop(body, ",").flatMap { splitTop($0, ";") }.map { ex($0.trimmingCharacters(in: .whitespaces)) }
                emit("Debug.\(noNL ? "Append" : "Print")(\(args.joined(separator: ", ")));"); return }

            // assignment: target = expression
            if let eq = topLevelEquals(line) {
                var lhs = String(line[..<eq]).trimmingCharacters(in: .whitespaces); let rhs = String(line[line.index(after: eq)...])
                if let op = lhs.firstIndex(of: "("), arrays.contains(lhs[..<op].lowercased()), lhs.hasSuffix(")") { lhs = lhs[..<op] + "[" + lhs[lhs.index(after: op)..<lhs.index(before: lhs.endIndex)] + "]" }
                else if let op = lhs.firstIndex(of: "!") { lhs = String(lhs[..<op]) + ".F(\"" + String(lhs[lhs.index(after: op)...]) + "\")" }
                let target = (currentFn != nil && lhs.lowercased() == currentFn!.lowercased()) ? "_r" : ex(lhs)
                emit("\(target) = \(ex(rhs));"); return
            }
            // call without parentheses:  Name arg1, arg2
            if let sp = line.firstIndex(of: " "), !line[..<sp].contains("("), let first = line[..<sp].first, first.isLetter || first == "_" || (first == "." && !line[line.index(after: sp)...].trimmingCharacters(in: .whitespaces).hasPrefix("=")) {
                let name = String(line[..<sp]); let args = splitTop(String(line[line.index(after: sp)...]), ",").map { $0.trimmingCharacters(in: .whitespaces).isEmpty ? "undefined" : ex($0) }
                emit("\(ex(name))(\(args.joined(separator: ", ")));"); return
            }
            if line.range(of: "^\\.?[A-Za-z_][\\w\\.]*$", options: .regularExpression) != nil { emit("\(ex(line))();"); return }      // Name / obj.Method with no arguments
            emit(ex(line) + ";")
        }

        var inType = false
        for l in logical {
            let lt = l.lowercased().trimmingCharacters(in: .whitespaces)
            if inEnum {
                if lt.hasPrefix("end enum") { inEnum = false; continue }
                let t = l.trimmingCharacters(in: .whitespaces); if t.isEmpty || t.hasPrefix("'") { continue }
                let kv = t.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                if kv.count == 2, let n = Int(kv[1]) { enumNext = n }
                js.append("var \(canon[kv[0].lowercased()] ?? kv[0]) = \(enumNext);"); enumNext += 1; continue
            }
            if lt.range(of: "^(public |private )?enum \\w+", options: .regularExpression) != nil { inEnum = true; enumNext = 0; continue }
            if inType { if lt.hasPrefix("end type") { inType = false }; continue }
            if let el = errLabel, errOpen, !errInHandler, lt == el + ":" {          // the On Error GoTo handler label: everything below runs when an error is raised
                js.append("} catch (_e) { Err.Number = _e.vbNumber || 5; Err.Description = String(_e.message || _e);"); errInHandler = true; continue }
            if !curLabels.isEmpty, blocks.count == 1, !errOpen, lt.range(of: "^[a-z_]\\w*:$", options: .regularExpression) != nil, let idx = curLabels[String(lt.dropLast())] { js.append("case \(idx):"); continue }
            if lt.range(of: "^(public |private )?type \\w+", options: .regularExpression) != nil { inType = true; continue }
            if l.lowercased().hasPrefix("if ") { try statement(l); continue }       // single-line If keeps its own ':' separators
            for part in splitTop(l, ":") where !part.trimmingCharacters(in: .whitespaces).isEmpty { try statement(part) }
        }
        if !blocks.isEmpty { throw DBError("VBA: unclosed block (missing End \(blocks.last.map { b -> String in if case .proc(_, let f) = b.kind { return f ? "Function" : "Sub" }; return "If/For/Do/Select/With" } ?? "Sub"))") }
        return Result(js: js.joined(separator: "\n"), entry: entry)
    }

    /// Index of the first `=` that is an assignment (not inside brackets/strings and not part of a comparison).
    static func topLevelEquals(_ s: String) -> String.Index? {
        var depth = 0; var i = s.startIndex
        while i < s.endIndex {
            let c = s[i]
            if c == "(" { depth += 1 } else if c == ")" { depth -= 1 }
            else if c == "=" && depth == 0 {
                let prev = i > s.startIndex ? s[s.index(before: i)] : " "
                if "<>!=".contains(prev) { i = s.index(after: i); continue }
                let lhs = String(s[..<i]).trimmingCharacters(in: .whitespaces)
                if lhs.isEmpty { return nil }
                // the left side must look like an lvalue: name, a.b, name(args), a!b
                let okChars = lhs.allSatisfy { $0.isLetter || $0.isNumber || "_.!() ,\u{1}".contains($0) }
                if okChars, !lhs.contains(" ") || lhs.contains("(") { return i }
                return nil
            }
            i = s.index(after: i)
        }
        return nil
    }
    /// Rewrites every `a / b` as `VBA_div(a, b)` so that dividing by zero raises VBA error 11 instead of yielding Infinity.
    static func checkedDivision(_ src: String) -> String {
        var c = Array(src); var from = 0
        func isId(_ ch: Character) -> Bool { ch.isLetter || ch.isNumber || ch == "_" || ch == "." || ch == "$" || ch == "\u{1}" }
        func matchBack(_ close: Int) -> Int? { var d = 0; var j = close; while j >= 0 { if c[j] == ")" || c[j] == "]" { d += 1 } else if c[j] == "(" || c[j] == "[" { d -= 1; if d == 0 { return j } }; j -= 1 }; return nil }
        func matchFwd(_ open: Int) -> Int? { var d = 0; var j = open; while j < c.count { if c[j] == "(" || c[j] == "[" { d += 1 } else if c[j] == ")" || c[j] == "]" { d -= 1; if d == 0 { return j } }; j += 1 }; return nil }
        while from < c.count {
            guard let i = (from..<c.count).first(where: { c[$0] == "/" && !($0 + 1 < c.count && (c[$0 + 1] == "/" || c[$0 + 1] == "*")) && !($0 > 0 && (c[$0 - 1] == "/" || c[$0 - 1] == "*")) }) else { break }
            var l = i - 1; while l >= 0, c[l] == " " { l -= 1 }
            guard l >= 0 else { from = i + 1; continue }
            var ls = l
            if c[l] == ")" || c[l] == "]" { guard let o = matchBack(l) else { from = i + 1; continue }; ls = o; while ls > 0, isId(c[ls - 1]) { ls -= 1 } }
            else if isId(c[l]) { while ls > 0, isId(c[ls - 1]) { ls -= 1 } } else { from = i + 1; continue }
            var r = i + 1; while r < c.count, c[r] == " " { r += 1 }
            var re = r
            if re < c.count, c[re] == "-" || c[re] == "+" { re += 1 }
            guard re < c.count else { from = i + 1; continue }
            if c[re] == "(" { guard let e = matchFwd(re) else { from = i + 1; continue }; re = e + 1 }
            else if isId(c[re]) { while re < c.count, isId(c[re]) { re += 1 }; while re < c.count, c[re] == "(" || c[re] == "[" { guard let e = matchFwd(re) else { break }; re = e + 1; while re < c.count, isId(c[re]) { re += 1 } } }
            else { from = i + 1; continue }
            let left = String(c[ls...l]), right = String(c[r..<re])
            let rep = Array("VBA_div(\(left), \(right))")
            c.replaceSubrange(ls..<re, with: rep); from = ls + rep.count
        }
        return String(c)
    }
    static func splitTop(_ s: String, _ sep: Character) -> [String] {
        var out: [String] = []; var cur = ""; var depth = 0
        for c in s { if c == "(" { depth += 1 } else if c == ")" { depth -= 1 }
            if c == sep && depth == 0 { out.append(cur); cur = "" } else { cur.append(c) } }
        out.append(cur); return out
    }
}
