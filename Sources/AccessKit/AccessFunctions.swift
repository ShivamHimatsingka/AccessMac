import Foundation
import SQLite3

/// Date helpers shared by the Access function library (dates are stored as ISO text: `yyyy-MM-dd` or `yyyy-MM-dd HH:mm:ss`).
public enum AccessDates {
    static let cal: Calendar = { var c = Calendar(identifier: .gregorian); c.firstWeekday = 1; return c }()
    static func formatter(_ f: String) -> DateFormatter { let d = DateFormatter(); d.locale = Locale(identifier: "en_US_POSIX"); d.dateFormat = f; return d }
    static let patterns = ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd", "M/d/yyyy h:mm:ss a", "M/d/yyyy h:mm a", "M/d/yyyy H:mm:ss", "M/d/yyyy H:mm", "M/d/yyyy", "M-d-yyyy", "HH:mm:ss", "H:mm", "h:mm a", "d MMM yyyy", "MMM d, yyyy", "MMMM d, yyyy"]
    static let formatters: [DateFormatter] = patterns.map { formatter($0) }

    public static func parse(_ s: String) -> Date? {
        let t = s.trimmingCharacters(in: .whitespaces)
        for (i, f) in formatters.enumerated() { if let d = f.date(from: t) { if i >= 10 && i <= 12 { // time-only: today's date
            let c = cal.dateComponents([.hour, .minute, .second], from: d); return cal.date(bySettingHour: c.hour ?? 0, minute: c.minute ?? 0, second: c.second ?? 0, of: Date()) }; return d } }
        return nil
    }
    public static func iso(_ d: Date, includeTime: Bool) -> String { formatter(includeTime ? "yyyy-MM-dd HH:mm:ss" : "yyyy-MM-dd").string(from: d) }
}

/// State of one aggregate evaluation (First, Last, StDev, …).
class AggState { func step(_ v: DBValue) {}; func final() -> DBValue { .null } }
private final class AggFactory { let make: () -> AggState; init(_ m: @escaping () -> AggState) { make = m } }
private struct AggSlot { var obj: UnsafeMutableRawPointer? }

private final class FnBox { let fn: ([DBValue]) -> DBValue; init(_ f: @escaping ([DBValue]) -> DBValue) { fn = f } }

extension SQLiteDB {
    /// Registers a scalar SQL function (case-insensitive name; args -1 = variadic).
    func createFunction(_ name: String, args: Int32, deterministic: Bool = true, _ fn: @escaping ([DBValue]) -> DBValue) {
        guard let h = rawHandle else { return }
        let box = Unmanaged.passRetained(FnBox(fn)).toOpaque()
        sqlite3_create_function_v2(h, name, args, SQLITE_UTF8 | (deterministic ? SQLITE_DETERMINISTIC : 0), box, { ctx, argc, argv in
            guard let ctx = ctx, let p = sqlite3_user_data(ctx) else { return }
            let box = Unmanaged<FnBox>.fromOpaque(p).takeUnretainedValue()
            var vals: [DBValue] = []
            for k in 0..<Int(argc) {
                guard let v = argv?[k] else { vals.append(.null); continue }
                switch sqlite3_value_type(v) {
                case SQLITE_INTEGER: vals.append(.int(sqlite3_value_int64(v)))
                case SQLITE_FLOAT: vals.append(.real(sqlite3_value_double(v)))
                case SQLITE_TEXT: vals.append(.text(String(cString: sqlite3_value_text(v))))
                case SQLITE_BLOB: vals.append(.blob(Data(bytes: sqlite3_value_blob(v), count: Int(sqlite3_value_bytes(v)))))
                default: vals.append(.null)
                }
            }
            switch box.fn(vals) {
            case .null: sqlite3_result_null(ctx)
            case .int(let i): sqlite3_result_int64(ctx, i)
            case .real(let d): sqlite3_result_double(ctx, d)
            case .text(let s): sqlite3_result_text(ctx, s, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            case .blob(let d): d.withUnsafeBytes { sqlite3_result_blob(ctx, $0.baseAddress, Int32(d.count), unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
            }
        }, nil, nil, { p in if let p = p { Unmanaged<FnBox>.fromOpaque(p).release() } })
    }
}

extension SQLiteDB {
    /// Registers a one-argument aggregate function.
    func createAggregate(_ name: String, _ make: @escaping () -> AggState) {
        guard let h = rawHandle else { return }
        let factory = Unmanaged.passRetained(AggFactory(make)).toOpaque()
        func value(_ v: OpaquePointer?) -> DBValue {
            guard let v = v else { return .null }
            switch sqlite3_value_type(v) {
            case SQLITE_INTEGER: return .int(sqlite3_value_int64(v)); case SQLITE_FLOAT: return .real(sqlite3_value_double(v))
            case SQLITE_TEXT: return .text(String(cString: sqlite3_value_text(v))); default: return .null }
        }
        _ = value
        sqlite3_create_function_v2(h, name, 1, SQLITE_UTF8, factory, nil, { ctx, _, argv in
            guard let ctx = ctx, let fp = sqlite3_user_data(ctx) else { return }
            let slot = sqlite3_aggregate_context(ctx, Int32(MemoryLayout<AggSlot>.size))!.assumingMemoryBound(to: AggSlot.self)
            if slot.pointee.obj == nil { slot.pointee.obj = Unmanaged.passRetained(Unmanaged<AggFactory>.fromOpaque(fp).takeUnretainedValue().make()).toOpaque() }
            let st = Unmanaged<AggState>.fromOpaque(slot.pointee.obj!).takeUnretainedValue()
            guard let v = argv?[0] else { st.step(.null); return }
            switch sqlite3_value_type(v) {
            case SQLITE_INTEGER: st.step(.int(sqlite3_value_int64(v))); case SQLITE_FLOAT: st.step(.real(sqlite3_value_double(v)))
            case SQLITE_TEXT: st.step(.text(String(cString: sqlite3_value_text(v)))); default: st.step(.null) }
        }, { ctx in
            guard let ctx = ctx, let fp = sqlite3_user_data(ctx) else { return }
            let slot = sqlite3_aggregate_context(ctx, 0)?.assumingMemoryBound(to: AggSlot.self)
            var result = DBValue.null
            if let o = slot?.pointee.obj { let u = Unmanaged<AggState>.fromOpaque(o); result = u.takeUnretainedValue().final(); u.release() }
            _ = fp
            switch result {
            case .null: sqlite3_result_null(ctx); case .int(let i): sqlite3_result_int64(ctx, i); case .real(let d): sqlite3_result_double(ctx, d)
            case .text(let t): sqlite3_result_text(ctx, t, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)); case .blob: sqlite3_result_null(ctx)
            }
        }, { p in if let p = p { Unmanaged<AggFactory>.fromOpaque(p).release() } })
    }
}

final class FirstAgg: AggState { var v: DBValue? ; override func step(_ x: DBValue) { if v == nil { v = x } }; override func final() -> DBValue { v ?? .null } }
final class LastAgg: AggState { var v: DBValue = .null; override func step(_ x: DBValue) { v = x }; override func final() -> DBValue { v } }
final class VarAgg: AggState {
    let sample: Bool, root: Bool; var n = 0.0, mean = 0.0, m2 = 0.0
    init(sample: Bool, root: Bool) { self.sample = sample; self.root = root }
    override func step(_ x: DBValue) { guard let d = AccessFunctions.num(x) else { return }; n += 1; let dl = d - mean; mean += dl / n; m2 += dl * (d - mean) }
    override func final() -> DBValue {
        let denom = sample ? n - 1 : n; guard denom > 0 else { return .null }
        let v = m2 / denom; return .real(root ? v.squareRoot() : v)
    }
}

/// The Access/VBA function library available inside queries, filters, validation rules and calculated controls.
public enum AccessFunctions {
    static func str(_ v: DBValue) -> String { v.isNull ? "" : v.description }
    static func num(_ v: DBValue) -> Double? { if case .text(let s) = v { return Double(s.trimmingCharacters(in: .whitespaces)) }; return v.doubleValue }
    static func date(_ v: DBValue) -> Date? { v.isNull ? nil : AccessDates.parse(v.description) }
    static func truthy(_ v: DBValue) -> Bool {
        switch v { case .null: return false; case .int(let i): return i != 0; case .real(let d): return d != 0; case .text(let s): return !s.isEmpty && s != "0" && s.lowercased() != "false"; case .blob: return true }
    }
    static func number(_ d: Double) -> DBValue { d == d.rounded() && abs(d) < 9e15 ? .int(Int64(d)) : .real(d) }

    public static func register(on db: SQLiteDB) {
        func f(_ name: String, _ n: Int32, deterministic: Bool = true, _ fn: @escaping ([DBValue]) -> DBValue) { db.createFunction(name, args: n, deterministic: deterministic, fn) }
        registerFinancial(on: db)
        // --- logic / conversion
        f("IIf", 3) { a in truthy(a[0]) ? a[1] : a[2] }
        f("Nz", 1) { a in a[0].isNull ? .text("") : a[0] }
        f("Nz", 2) { a in a[0].isNull ? a[1] : a[0] }
        f("AccStr", 1) { a in
            switch a[0] { case .null: return .text(""); case .real(let d): return .text(d == d.rounded() && abs(d) < 1e15 ? String(Int64(d)) : String(d)); default: return .text(a[0].description) } }
        f("IsNull", 1) { a in .int(a[0].isNull ? 1 : 0) }
        f("AccIsNull", 1) { a in .int(a[0].isNull ? 1 : 0) }
        f("IsNumeric", 1) { a in .int(num(a[0]) != nil ? 1 : 0) }
        f("IsDate", 1) { a in .int(date(a[0]) != nil ? 1 : 0) }
        f("Choose", -1) { a in
            guard a.count >= 2, let i = num(a[0]).map({ Int($0) }), i >= 1, i < a.count else { return .null }; return a[i] }
        f("Switch", -1) { a in
            var k = 0; while k + 1 < a.count { if truthy(a[k]) { return a[k + 1] }; k += 2 }; return .null }
        f("CStr", 1) { a in a[0].isNull ? .null : .text(a[0].description) }
        f("CInt", 1) { a in num(a[0]).map { .int(Int64(($0).rounded(.toNearestOrEven))) } ?? .null }
        f("CLng", 1) { a in num(a[0]).map { .int(Int64(($0).rounded(.toNearestOrEven))) } ?? .null }
        f("CDbl", 1) { a in num(a[0]).map { .real($0) } ?? .null }
        f("CSng", 1) { a in num(a[0]).map { .real($0) } ?? .null }
        f("CCur", 1) { a in num(a[0]).map { .real(($0 * 10000).rounded() / 10000) } ?? .null }
        f("CBool", 1) { a in .int(truthy(a[0]) ? 1 : 0) }
        f("CDate", 1) { a in date(a[0]).map { .text(AccessDates.iso($0, includeTime: a[0].description.contains(":"))) } ?? .null }
        f("Val", 1) { a in
            let s = str(a[0]).trimmingCharacters(in: .whitespaces); var t = ""
            for ch in s { if ch.isNumber || ch == "." || (t.isEmpty && (ch == "-" || ch == "+")) { t.append(ch) } else if ch == " " { continue } else { break } }
            return number(Double(t) ?? 0) }
        // --- numeric
        f("Int", 1) { a in num(a[0]).map { number($0.rounded(.down)) } ?? .null }
        f("Fix", 1) { a in num(a[0]).map { number($0.rounded(.towardZero)) } ?? .null }
        f("Sgn", 1) { a in num(a[0]).map { .int($0 > 0 ? 1 : ($0 < 0 ? -1 : 0)) } ?? .null }
        f("Sqr", 1) { a in num(a[0]).map { .real($0.squareRoot()) } ?? .null }
        f("Rnd", 0, deterministic: false) { _ in .real(Double.random(in: 0..<1)) }
        f("Hex", 1) { a in num(a[0]).map { .text(String(Int64($0), radix: 16).uppercased()) } ?? .null }
        // --- text
        f("Len", 1) { a in a[0].isNull ? .null : .int(Int64(str(a[0]).count)) }
        f("Left", 2) { a in a[0].isNull ? .null : .text(String(str(a[0]).prefix(max(0, Int(num(a[1]) ?? 0))))) }
        f("Right", 2) { a in a[0].isNull ? .null : .text(String(str(a[0]).suffix(max(0, Int(num(a[1]) ?? 0))))) }
        f("Mid", 2) { a in mid(a[0], a[1], nil) }
        f("Mid", 3) { a in mid(a[0], a[1], a[2]) }
        f("UCase", 1) { a in a[0].isNull ? .null : .text(str(a[0]).uppercased()) }
        f("LCase", 1) { a in a[0].isNull ? .null : .text(str(a[0]).lowercased()) }
        f("StrReverse", 1) { a in .text(String(str(a[0]).reversed())) }
        f("Space", 1) { a in .text(String(repeating: " ", count: max(0, Int(num(a[0]) ?? 0)))) }
        f("String", 2) { a in .text(String(repeating: String(str(a[1]).prefix(1)), count: max(0, Int(num(a[0]) ?? 0)))) }
        f("Chr", 1) { a in num(a[0]).flatMap { UnicodeScalar(UInt32($0)) }.map { .text(String(Character($0))) } ?? .null }
        f("Asc", 1) { a in str(a[0]).unicodeScalars.first.map { .int(Int64($0.value)) } ?? .null }
        f("StrComp", 2) { a in let x = str(a[0]).lowercased(), y = str(a[1]).lowercased(); return .int(x == y ? 0 : (x < y ? -1 : 1)) }
        f("InStr", 2) { a in instr(1, a[0], a[1]) }
        f("InStr", 3) { a in instr(Int(num(a[0]) ?? 1), a[1], a[2]) }
        f("InStrRev", 2) { a in
            let s = str(a[0]), t = str(a[1]); guard let r = s.range(of: t, options: .backwards) else { return .int(0) }; return .int(Int64(s.distance(from: s.startIndex, to: r.lowerBound) + 1)) }
        f("Format", 2) { a in a[0].isNull ? .null : .text(AccessFormat.format(a[0], str(a[1]))) }
        f("Format", 1) { a in a[0].isNull ? .null : .text(a[0].description) }
        f("FormatCurrency", 1) { a in a[0].isNull ? .null : .text(AccessFormat.format(a[0], "Currency")) }
        f("FormatPercent", 1) { a in a[0].isNull ? .null : .text(AccessFormat.format(a[0], "Percent")) }
        f("FormatNumber", 1) { a in a[0].isNull ? .null : .text(AccessFormat.format(a[0], "Standard")) }
        // --- date/time
        f("Now", 0, deterministic: false) { _ in .text(AccessDates.iso(Date(), includeTime: true)) }
        f("Time", 0, deterministic: false) { _ in .text(AccessDates.formatter("HH:mm:ss").string(from: Date())) }
        f("DateValue", 1) { a in date(a[0]).map { .text(AccessDates.iso($0, includeTime: false)) } ?? .null }
        f("DateSerial", 3) { a in
            guard let y = num(a[0]), let m = num(a[1]), let d = num(a[2]) else { return .null }
            var c = DateComponents(); c.year = Int(y); c.month = 1; c.day = 1
            guard var dt = AccessDates.cal.date(from: c) else { return .null }
            dt = AccessDates.cal.date(byAdding: .month, value: Int(m) - 1, to: dt) ?? dt
            dt = AccessDates.cal.date(byAdding: .day, value: Int(d) - 1, to: dt) ?? dt
            return .text(AccessDates.iso(dt, includeTime: false)) }
        f("TimeSerial", 3) { a in .text(String(format: "%02d:%02d:%02d", Int(num(a[0]) ?? 0), Int(num(a[1]) ?? 0), Int(num(a[2]) ?? 0))) }
        for (name, comp) in [("Year", Calendar.Component.year), ("Month", .month), ("Day", .day), ("Hour", .hour), ("Minute", .minute), ("Second", .second)] {
            f(name, 1) { a in date(a[0]).map { .int(Int64(AccessDates.cal.component(comp, from: $0))) } ?? .null }
        }
        f("Weekday", 1) { a in date(a[0]).map { .int(Int64(AccessDates.cal.component(.weekday, from: $0))) } ?? .null }
        f("MonthName", 1) { a in num(a[0]).map { .text(AccessDates.cal.monthSymbols[max(0, min(11, Int($0) - 1))]) } ?? .null }
        f("MonthName", 2) { a in num(a[0]).map { .text((truthy(a[1]) ? AccessDates.cal.shortMonthSymbols : AccessDates.cal.monthSymbols)[max(0, min(11, Int($0) - 1))]) } ?? .null }
        f("WeekdayName", 1) { a in num(a[0]).map { .text(AccessDates.cal.weekdaySymbols[max(0, min(6, Int($0) - 1))]) } ?? .null }
        f("DateAdd", 3) { a in dateAdd(str(a[0]), a[1], a[2]) }
        f("DateDiff", 3) { a in dateDiff(str(a[0]), a[1], a[2]) }
        f("DatePart", 2) { a in datePart(str(a[0]), a[1]) }

        db.createAggregate("First") { FirstAgg() }
        db.createAggregate("Last") { LastAgg() }
        db.createAggregate("StDev") { VarAgg(sample: true, root: true) }
        db.createAggregate("StDevP") { VarAgg(sample: false, root: true) }
        db.createAggregate("Var") { VarAgg(sample: true, root: false) }
        db.createAggregate("VarP") { VarAgg(sample: false, root: false) }
        f("Partition", 4) { a in
            guard let n = num(a[0]), let lo = num(a[1]), let hi = num(a[2]), let iv = num(a[3]), iv > 0 else { return .null }
            let width = String(Int(hi)).count
            func pad(_ x: Double) -> String { String(repeating: " ", count: max(0, width - String(Int(x)).count)) + String(Int(x)) }
            let blank = String(repeating: " ", count: width)
            if n < lo { return .text(blank + ":" + pad(lo - 1)) }
            if n > hi { return .text(pad(hi + 1) + ":" + blank) }
            let start = lo + ((n - lo) / iv).rounded(.down) * iv; let end = min(hi, start + iv - 1)
            return .text(pad(start) + ":" + pad(end)) }
        // --- domain aggregates
        weak var wdb = db
        func domain(_ agg: String, _ a: [DBValue]) -> DBValue {
            guard let db = wdb else { return .null }
            let expr = str(a[0]), dom = str(a[1]); let crit = a.count > 2 ? str(a[2]) : ""
            let table = dom.contains("[") || dom.contains("\"") ? dom : "\"" + dom + "\""
            let e = expr == "*" ? "*" : AccessSQL.translate(expr, knownColumns: Set<String>()).sql.replacingOccurrences(of: "?", with: "NULL")
            var sql = "SELECT \(agg)(\(e)) FROM \(AccessSQL.translate(table).sql)"
            if !crit.isEmpty { sql += " WHERE " + AccessSQL.translate(crit, knownColumns: nil).sql }
            if agg == "FIRSTROW" { sql = "SELECT \(e) FROM \(AccessSQL.translate(table).sql)" + (crit.isEmpty ? "" : " WHERE " + AccessSQL.translate(crit).sql) + " LIMIT 1" }
            if agg == "LASTROW" { sql = "SELECT \(e) FROM \(AccessSQL.translate(table).sql)" + (crit.isEmpty ? "" : " WHERE " + AccessSQL.translate(crit).sql) + " ORDER BY rowid DESC LIMIT 1" }
            guard let r = try? db.query(sql), let v = r.rows.first?.first else { return .null }
            return v
        }
        for (name, agg) in [("DLookup", "FIRSTROW"), ("DFirst", "FIRSTROW"), ("DLast", "LASTROW"), ("DCount", "COUNT"), ("DSum", "SUM"), ("DAvg", "AVG"), ("DMax", "MAX"), ("DMin", "MIN")] {
            f(name, 2, deterministic: false) { a in domain(agg, a) }
            f(name, 3, deterministic: false) { a in domain(agg, a) }
        }
    }

    // MARK: helpers
    static func mid(_ s: DBValue, _ start: DBValue, _ len: DBValue?) -> DBValue {
        if s.isNull { return .null }
        let t = Array(str(s)); let st = max(1, Int(num(start) ?? 1)) - 1
        guard st < t.count else { return .text("") }
        let n = len.flatMap { num($0) }.map { max(0, Int($0)) } ?? (t.count - st)
        return .text(String(t[st..<min(t.count, st + n)]))
    }
    static func instr(_ start: Int, _ s: DBValue, _ t: DBValue) -> DBValue {
        let hay = str(s), needle = str(t); if s.isNull || t.isNull { return .null }
        let from = max(1, start) - 1; guard from <= hay.count else { return .int(0) }
        if needle.isEmpty { return .int(Int64(start)) }
        let sub = String(hay.dropFirst(from))
        guard let r = sub.range(of: needle, options: .caseInsensitive) else { return .int(0) }
        return .int(Int64(sub.distance(from: sub.startIndex, to: r.lowerBound) + from + 1))
    }
    static func comp(_ interval: String) -> (Calendar.Component, Int)? {
        switch interval.lowercased() {
        case "yyyy": return (.year, 1); case "q": return (.month, 3); case "m": return (.month, 1); case "y", "d": return (.day, 1)
        case "w": return (.day, 1); case "ww": return (.day, 7); case "h": return (.hour, 1); case "n": return (.minute, 1); case "s": return (.second, 1)
        default: return nil }
    }
    static func dateAdd(_ interval: String, _ n: DBValue, _ d: DBValue) -> DBValue {
        guard let (c, mult) = comp(interval), let amount = num(n), let dt = date(d), let r = AccessDates.cal.date(byAdding: c, value: Int(amount) * mult, to: dt) else { return .null }
        let timey = d.description.contains(":") || ["h", "n", "s"].contains(interval.lowercased())
        return .text(AccessDates.iso(r, includeTime: timey))
    }
    static func dateDiff(_ interval: String, _ a: DBValue, _ b: DBValue) -> DBValue {
        guard let d1 = date(a), let d2 = date(b) else { return .null }
        let cal = AccessDates.cal; let iv = interval.lowercased()
        func comps(_ d: Date) -> DateComponents { cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: d) }
        let c1 = comps(d1), c2 = comps(d2)
        switch iv {
        case "yyyy": return .int(Int64((c2.year ?? 0) - (c1.year ?? 0)))
        case "m": return .int(Int64(((c2.year ?? 0) * 12 + (c2.month ?? 0)) - ((c1.year ?? 0) * 12 + (c1.month ?? 0))))
        case "q": return .int(Int64((((c2.year ?? 0) * 12 + (c2.month ?? 0) - 1) / 3) - (((c1.year ?? 0) * 12 + (c1.month ?? 0) - 1) / 3)))
        case "d", "y": return .int(Int64(cal.dateComponents([.day], from: cal.startOfDay(for: d1), to: cal.startOfDay(for: d2)).day ?? 0))
        case "w", "ww":
            let days = cal.dateComponents([.day], from: cal.startOfDay(for: d1), to: cal.startOfDay(for: d2)).day ?? 0
            return .int(Int64(days / 7))
        case "h": return .int(Int64((cal.dateComponents([.hour], from: cal.date(from: DateComponents(year: c1.year, month: c1.month, day: c1.day, hour: c1.hour))!, to: cal.date(from: DateComponents(year: c2.year, month: c2.month, day: c2.day, hour: c2.hour))!).hour ?? 0)))
        case "n": return .int(Int64(((d2.timeIntervalSince1970 / 60).rounded(.down) - (d1.timeIntervalSince1970 / 60).rounded(.down))))
        case "s": return .int(Int64(d2.timeIntervalSince(d1).rounded()))
        default: return .null }
    }
    static func datePart(_ interval: String, _ d: DBValue) -> DBValue {
        guard let dt = date(d) else { return .null }; let cal = AccessDates.cal
        switch interval.lowercased() {
        case "yyyy": return .int(Int64(cal.component(.year, from: dt))); case "m": return .int(Int64(cal.component(.month, from: dt)))
        case "q": return .int(Int64((cal.component(.month, from: dt) - 1) / 3 + 1)); case "d": return .int(Int64(cal.component(.day, from: dt)))
        case "y": return .int(Int64(cal.ordinality(of: .day, in: .year, for: dt) ?? 0)); case "w": return .int(Int64(cal.component(.weekday, from: dt)))
        case "ww": return .int(Int64(cal.component(.weekOfYear, from: dt))); case "h": return .int(Int64(cal.component(.hour, from: dt)))
        case "n": return .int(Int64(cal.component(.minute, from: dt))); case "s": return .int(Int64(cal.component(.second, from: dt)))
        default: return .null }
    }
}

/// The Access `Format()` function: named formats, numeric picture strings and date/time pictures.
public enum AccessFormat {
    public static func format(_ v: DBValue, _ fmt: String) -> String {
        let f = fmt.trimmingCharacters(in: .whitespaces); let l = f.lowercased()
        switch l {
        case "currency", "euro", "fixed", "standard", "percent", "scientific", "general number":
            if let d = v.doubleValue ?? Double(v.description) { return NumberFormat.apply(String(d), format: f.prefix(1).uppercased() + f.dropFirst().lowercased() == "General number" ? "General Number" : f.prefix(1).uppercased() + f.dropFirst().lowercased()) }
            return v.description
        case "yes/no": return AccessFunctions.truthy(v) ? "Yes" : "No"
        case "true/false": return AccessFunctions.truthy(v) ? "True" : "False"
        case "on/off": return AccessFunctions.truthy(v) ? "On" : "Off"
        case "short date": return dateString(v, "M/d/yyyy") ?? v.description
        case "medium date": return dateString(v, "dd-MMM-yy") ?? v.description
        case "long date": return dateString(v, "EEEE, MMMM d, yyyy") ?? v.description
        case "short time": return dateString(v, "HH:mm") ?? v.description
        case "medium time": return dateString(v, "hh:mm a") ?? v.description
        case "long time": return dateString(v, "h:mm:ss a") ?? v.description
        case "general date": return dateString(v, v.description.contains(":") ? "M/d/yyyy h:mm:ss a" : "M/d/yyyy") ?? v.description
        default: break
        }
        // date/time picture?
        let dateTokens = ["yyyy", "yy", "mmmm", "mmm", "dddd", "ddd", "dd", "hh", "nn", "ss", "ww"]
        if dateTokens.contains(where: { l.contains($0) }) || ["d", "m", "q", "w", "y"].contains(l), let s = dateFromValue(v) {
            return datePicture(s, f)
        }
        // text picture: > upper-case, < lower-case, @ one character (padded with spaces on the left), & one optional character
        if !f.contains("0") && !f.contains("#"), f.contains(where: { "@&<>".contains($0) }) {
            var text = v.isNull ? "" : (v.doubleValue.map { $0 == $0.rounded() && abs($0) < 1e15 ? String(Int64($0)) : String($0) } ?? v.description)
            if f.contains(">") { text = text.uppercased() } else if f.contains("<") { text = text.lowercased() }
            let slots = f.filter { $0 == "@" || $0 == "&" }.count
            if f.contains("@") && text.count < slots { text = String(repeating: " ", count: slots - text.count) + text }
            return text
        }
        // numeric picture
        if let d = v.doubleValue ?? Double(v.description.trimmingCharacters(in: .whitespaces)) { return numberPicture(d, f) }
        return v.description
    }

    static func dateFromValue(_ v: DBValue) -> Date? { if case .text(let s) = v { return AccessDates.parse(s) }; return nil }
    static func dateString(_ v: DBValue, _ pattern: String) -> String? { dateFromValue(v).map { AccessDates.formatter(pattern).string(from: $0) } }

    static func datePicture(_ d: Date, _ f: String) -> String {
        let chars = Array(f); var out = ""; var i = 0; var lastWasHour = false
        func run(_ ch: Character) -> Int { var n = 0; while i + n < chars.count, chars[i + n].lowercased() == ch.lowercased() { n += 1 }; return n }
        let cal = AccessDates.cal
        while i < chars.count {
            let c = chars[i]; let lc = Character(c.lowercased())
            switch lc {
            case "q": out += String((cal.component(.month, from: d) - 1) / 3 + 1); i += 1; lastWasHour = false
            case "w": let n = run("w"); out += n >= 2 ? String(cal.component(.weekOfYear, from: d)) : String(cal.component(.weekday, from: d)); i += n; lastWasHour = false
            case "y" where run("y") == 1: out += String(cal.ordinality(of: .day, in: .year, for: d) ?? 1); i += 1; lastWasHour = false
            case "y": let n = run("y"); out += n >= 4 ? String(cal.component(.year, from: d)) : String(format: "%02d", cal.component(.year, from: d) % 100); i += n; lastWasHour = false
            case "m":
                let n = run("m")
                let nextIsSeconds = i + n + 1 < chars.count && (chars[i + n] == ":" && chars[i + n + 1].lowercased() == "s")
                if lastWasHour || nextIsSeconds { out += n >= 2 ? String(format: "%02d", cal.component(.minute, from: d)) : String(cal.component(.minute, from: d)) }
                else if n >= 4 { out += AccessDates.formatter("MMMM").string(from: d) } else if n == 3 { out += AccessDates.formatter("MMM").string(from: d) }
                else if n == 2 { out += String(format: "%02d", cal.component(.month, from: d)) } else { out += String(cal.component(.month, from: d)) }
                i += n; lastWasHour = false
            case "d": let n = run("d"); out += n >= 4 ? AccessDates.formatter("EEEE").string(from: d) : (n == 3 ? AccessDates.formatter("EEE").string(from: d) : (n == 2 ? String(format: "%02d", cal.component(.day, from: d)) : String(cal.component(.day, from: d)))); i += n; lastWasHour = false
            case "h": let n = run("h"); var h = cal.component(.hour, from: d); if f.lowercased().contains("am/pm") || f.lowercased().contains("a/p") { h = h % 12 == 0 ? 12 : h % 12 }
                out += n >= 2 ? String(format: "%02d", h) : String(h); i += n; lastWasHour = true
            case "n": let n = run("n"); out += n >= 2 ? String(format: "%02d", cal.component(.minute, from: d)) : String(cal.component(.minute, from: d)); i += n; lastWasHour = false
            case "s": let n = run("s"); out += n >= 2 ? String(format: "%02d", cal.component(.second, from: d)) : String(cal.component(.second, from: d)); i += n; lastWasHour = false
            case "a" where f.lowercased()[f.lowercased().index(f.lowercased().startIndex, offsetBy: i)...].hasPrefix("am/pm"):
                out += cal.component(.hour, from: d) < 12 ? "AM" : "PM"; i += 5
            case "\"": i += 1; while i < chars.count, chars[i] != "\"" { out.append(chars[i]); i += 1 }; i += 1
            default: out.append(c); i += 1
            }
        }
        return out
    }

    /// Numeric picture strings such as `0.00`, `#,##0.0`, `0%`, `$#,##0.00`.
    static func numberPicture(_ value: Double, _ f: String) -> String {
        // sections: positive;negative;zero  (a negative section is shown without a minus sign unless it adds one itself)
        var sections: [String] = []; var cur = ""; var inQ = false
        for ch in f { if ch == "\"" { inQ.toggle() }; if ch == ";" && !inQ { sections.append(cur); cur = "" } else { cur.append(ch) } }
        sections.append(cur)
        if sections.count > 1 {
            if value < 0 { return numberPicture(-value, sections[1].isEmpty ? sections[0] : sections[1]) }
            if value == 0, sections.count > 2, !sections[2].isEmpty { return numberPicture(0, sections[2]) }
            return numberPicture(value, sections[0])
        }
        var v = value; var picture = f
        let percent = picture.contains("%"); if percent { v *= 100 }
        let parts = picture.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        let intPart = parts[0]; let fracPart = parts.count > 1 ? parts[1] : ""
        let decimals = fracPart.filter { $0 == "0" || $0 == "#" }.count
        let minDecimals = fracPart.filter { $0 == "0" }.count
        let grouping = intPart.contains(",")
        let minInt = intPart.filter { $0 == "0" }.count
        let nf = NumberFormatter(); nf.locale = Locale(identifier: "en_US"); nf.numberStyle = .decimal; nf.roundingMode = .halfUp
        nf.usesGroupingSeparator = grouping; nf.minimumIntegerDigits = max(minInt, 1); nf.maximumFractionDigits = decimals; nf.minimumFractionDigits = minDecimals
        var body = nf.string(from: NSNumber(value: abs(v))) ?? String(v)
        if minInt == 0 && abs(v) < 1 && body.hasPrefix("0.") { body.removeFirst() }
        // literal prefix/suffix = characters outside the picture symbols
        let symbols = Set("0#,.%")
        let prefix = String(intPart.prefix { !symbols.contains($0) })
        var suffix = String(fracPart.reversed().prefix { !symbols.contains($0) }.reversed())
        if fracPart.isEmpty { suffix = String(intPart.reversed().prefix { !symbols.contains($0) }.reversed()) }
        picture = ""
        return (v < 0 ? "-" : "") + prefix.replacingOccurrences(of: "\"", with: "") + body + (percent ? "%" : "") + suffix.replacingOccurrences(of: "%", with: "").replacingOccurrences(of: "\"", with: "")
    }
}
