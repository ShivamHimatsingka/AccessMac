import Foundation

/// VBA/Access financial and type-inspection functions (Pmt, FV, PV, NPer, Rate, SLN, SYD, DDB, StrConv, TypeName…).
public enum FinancialMath {
    // Access convention: pv/fv signs are cash-flow directions; type 0 = end of period, 1 = start.
    public static func pmt(rate r: Double, nper n: Double, pv: Double, fv: Double = 0, type t: Double = 0) -> Double {
        if r == 0 { return -(pv + fv) / n }
        let f = pow(1 + r, n)
        return -(pv * f + fv) * r / ((1 + r * t) * (f - 1))
    }
    public static func fv(rate r: Double, nper n: Double, pmt p: Double, pv: Double = 0, type t: Double = 0) -> Double {
        if r == 0 { return -(pv + p * n) }
        let f = pow(1 + r, n)
        return -(pv * f + p * (1 + r * t) * (f - 1) / r)
    }
    public static func pv(rate r: Double, nper n: Double, pmt p: Double, fv: Double = 0, type t: Double = 0) -> Double {
        if r == 0 { return -(fv + p * n) }
        let f = pow(1 + r, n)
        return -(fv + p * (1 + r * t) * (f - 1) / r) / f
    }
    public static func nper(rate r: Double, pmt p: Double, pv: Double, fv: Double = 0, type t: Double = 0) -> Double {
        if r == 0 { return -(pv + fv) / p }
        let a = p * (1 + r * t) / r
        return log((a - fv) / (a + pv)) / log(1 + r)
    }
    public static func ipmt(rate r: Double, per: Double, nper n: Double, pv: Double, fv: Double = 0, type t: Double = 0) -> Double {
        if t == 1 { return per <= 1 ? 0 : ipmt(rate: r, per: per - 1, nper: n, pv: pv, fv: fv, type: 0) / (1 + r) }
        let p = pmt(rate: r, nper: n, pv: pv, fv: fv, type: 0)
        return self.fv(rate: r, nper: per - 1, pmt: p, pv: pv, type: 0) * r
    }
    public static func rate(nper n: Double, pmt p: Double, pv: Double, fv: Double = 0, type t: Double = 0, guess: Double = 0.1) -> Double? {
        var r = guess
        for _ in 0..<100 {
            let f0 = self.fv(rate: r, nper: n, pmt: p, pv: pv, type: t) - fv
            let h = 1e-7
            let f1 = self.fv(rate: r + h, nper: n, pmt: p, pv: pv, type: t) - fv
            let d = (f1 - f0) / h
            if d == 0 || !d.isFinite { return nil }
            let nr = r - f0 / d
            if abs(nr - r) < 1e-10 { return nr }
            r = nr
        }
        return nil
    }
    public static func sln(cost: Double, salvage: Double, life: Double) -> Double { (cost - salvage) / life }
    public static func syd(cost: Double, salvage: Double, life: Double, period: Double) -> Double { (cost - salvage) * (life - period + 1) * 2 / (life * (life + 1)) }
    public static func ddb(cost: Double, salvage: Double, life: Double, period: Double, factor: Double = 2) -> Double {
        var book = cost, dep = 0.0
        for _ in 0..<Int(period) { dep = min(book * factor / life, max(0, book - salvage)); book -= dep }
        return dep
    }
}

extension AccessFunctions {
    static func registerFinancial(on db: SQLiteDB) {
        func f(_ name: String, _ n: Int32, _ fn: @escaping ([DBValue]) -> DBValue) { db.createFunction(name, args: n, deterministic: true, fn) }
        func d(_ v: DBValue, _ def: Double = 0) -> Double { num(v) ?? def }
        func real(_ x: Double?) -> DBValue { guard let x = x, x.isFinite else { return .null }; return .real(x) }
        for n in Int32(3)...5 { f("Pmt", n) { a in real(FinancialMath.pmt(rate: d(a[0]), nper: d(a[1]), pv: d(a[2]), fv: a.count > 3 ? d(a[3]) : 0, type: a.count > 4 ? d(a[4]) : 0)) } }
        for n in Int32(3)...5 { f("FV", n) { a in real(FinancialMath.fv(rate: d(a[0]), nper: d(a[1]), pmt: d(a[2]), pv: a.count > 3 ? d(a[3]) : 0, type: a.count > 4 ? d(a[4]) : 0)) } }
        for n in Int32(3)...5 { f("PV", n) { a in real(FinancialMath.pv(rate: d(a[0]), nper: d(a[1]), pmt: d(a[2]), fv: a.count > 3 ? d(a[3]) : 0, type: a.count > 4 ? d(a[4]) : 0)) } }
        for n in Int32(3)...5 { f("NPer", n) { a in real(FinancialMath.nper(rate: d(a[0]), pmt: d(a[1]), pv: d(a[2]), fv: a.count > 3 ? d(a[3]) : 0, type: a.count > 4 ? d(a[4]) : 0)) } }
        for n in Int32(4)...6 { f("IPmt", n) { a in real(FinancialMath.ipmt(rate: d(a[0]), per: d(a[1]), nper: d(a[2]), pv: d(a[3]), fv: a.count > 4 ? d(a[4]) : 0, type: a.count > 5 ? d(a[5]) : 0)) } }
        for n in Int32(4)...6 { f("PPmt", n) { a in
            let r = d(a[0]), per = d(a[1]), np = d(a[2]), pv = d(a[3]), fv = a.count > 4 ? d(a[4]) : 0, t = a.count > 5 ? d(a[5]) : 0
            return real(FinancialMath.pmt(rate: r, nper: np, pv: pv, fv: fv, type: t) - FinancialMath.ipmt(rate: r, per: per, nper: np, pv: pv, fv: fv, type: t)) } }
        for n in Int32(3)...6 { f("Rate", n) { a in real(FinancialMath.rate(nper: d(a[0]), pmt: d(a[1]), pv: d(a[2]), fv: a.count > 3 ? d(a[3]) : 0, type: a.count > 4 ? d(a[4]) : 0, guess: a.count > 5 ? d(a[5], 0.1) : 0.1)) } }
        f("SLN", 3) { a in real(FinancialMath.sln(cost: d(a[0]), salvage: d(a[1]), life: d(a[2]))) }
        f("SYD", 4) { a in real(FinancialMath.syd(cost: d(a[0]), salvage: d(a[1]), life: d(a[2]), period: d(a[3]))) }
        for n in Int32(4)...5 { f("DDB", n) { a in real(FinancialMath.ddb(cost: d(a[0]), salvage: d(a[1]), life: d(a[2]), period: d(a[3]), factor: a.count > 4 ? d(a[4], 2) : 2)) } }
        f("AccPow", 2) { a in guard let x = num(a[0]), let y = num(a[1]) else { return .null }; return number(pow(x, y)) }
        f("AccIDiv", 2) { a in guard let x = num(a[0]), let y = num(a[1]) else { return .null }; let d = y.rounded(.toNearestOrEven); if d == 0 { return .null }; return number((x.rounded(.toNearestOrEven) / d).rounded(.towardZero)) }
        f("Atn", 1) { a in num(a[0]).map { .real(atan($0)) } ?? .null }
        f("Str", 1) { a in guard let x = num(a[0]) else { return .null }; let t = x == x.rounded() && abs(x) < 1e15 ? String(Int64(x)) : String(x); return .text(x >= 0 ? " " + t : t) }
        f("CVar", 1) { a in a[0] }
        f("CDec", 1) { a in num(a[0]).map { .real($0) } ?? .null }
        f("Oct", 1) { a in num(a[0]).map { .text(String(Int64($0), radix: 8)) } ?? .null }
        f("TimeValue", 1) { a in guard let d = AccessDates.parse(str(a[0])) else { return .null }; let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "HH:mm:ss"; return .text(f.string(from: d)) }
        f("IsEmpty", 1) { a in .int(a[0].isNull ? 1 : 0) }
        f("IsArray", 1) { _ in .int(0) }
        f("IsError", 1) { _ in .int(0) }
        f("LBound", 1) { _ in .int(0) }
        f("Environ", 1) { a in .text(ProcessInfo.processInfo.environment[str(a[0])] ?? "") }
        f("Timer", 0) { _ in let t = Date().timeIntervalSince1970; return .real(t.truncatingRemainder(dividingBy: 86400)) }
        f("CurDir", 0) { _ in .text(FileManager.default.currentDirectoryPath) }
        f("Randomize", 0) { _ in .null }
        // --- conversion / inspection
        f("StrConv", 2) { a in
            if a[0].isNull { return .null }
            let s = str(a[0])
            switch Int(d(a[1])) & 0x7 {   // vbUpperCase=1, vbLowerCase=2, vbProperCase=3
            case 1: return .text(s.uppercased())
            case 2: return .text(s.lowercased())
            case 3: return .text(s.split(separator: " ", omittingEmptySubsequences: false).map { $0.prefix(1).uppercased() + $0.dropFirst().lowercased() }.joined(separator: " "))
            default: return .text(s)
            }
        }
        f("TypeName", 1) { a in
            switch a[0] { case .null: return .text("Null"); case .int: return .text("Long"); case .real: return .text("Double"); case .blob: return .text("Byte()"); default: return .text("String") } }
        f("VarType", 1) { a in
            switch a[0] { case .null: return .int(1); case .int: return .int(3); case .real: return .int(5); case .blob: return .int(8209); default: return .int(8) } }
    }
}
