import Foundation
import SQLite3

/// A value stored in / read from SQLite.
public enum DBValue: Equatable, Hashable, CustomStringConvertible {
    case null
    case int(Int64)
    case real(Double)
    case text(String)
    case blob(Data)

    public var description: String {
        switch self {
        case .null: return ""
        case .int(let v): return String(v)
        case .real(let v): return v == v.rounded() && abs(v) < 1e15 ? String(Int64(v)) : String(v)
        case .text(let s): return s
        case .blob(let d): return "<\(d.count) bytes>"
        }
    }
    public var isNull: Bool { if case .null = self { return true } else { return false } }
    public var doubleValue: Double? {
        switch self { case .int(let v): return Double(v); case .real(let v): return v; case .text(let s): return Double(s); default: return nil }
    }
    public var intValue: Int64? {
        switch self { case .int(let v): return v; case .real(let v): return Int64(v); case .text(let s): return Int64(s); default: return nil }
    }
    /// Parse user-entered text into a value (empty -> NULL).
    public static func from(text: String) -> DBValue { text.isEmpty ? .null : .text(text) }
}

public struct DBError: Error, LocalizedError, CustomStringConvertible {
    public let message: String
    public let code: Int32
    public init(_ message: String, code: Int32 = -1) { self.message = message; self.code = code }
    public var errorDescription: String? { message }
    public var description: String { message }
}

public struct QueryResult {
    public var columns: [String]
    public var rows: [[DBValue]]
    public var rowsAffected: Int
    public var elapsed: TimeInterval
    public init(columns: [String] = [], rows: [[DBValue]] = [], rowsAffected: Int = 0, elapsed: TimeInterval = 0) {
        self.columns = columns; self.rows = rows; self.rowsAffected = rowsAffected; self.elapsed = elapsed
    }
}

/// Thin, thread-safe wrapper over the system SQLite3 library.
public final class SQLiteDB {
    private var handle: OpaquePointer?
    private let lock = NSRecursiveLock()
    public let path: String

    public init(path: String, readOnly: Bool = false) throws {
        self.path = path
        let flags = readOnly ? SQLITE_OPEN_READONLY : (SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE)
        let rc = sqlite3_open_v2(path, &handle, flags | SQLITE_OPEN_FULLMUTEX, nil)
        guard rc == SQLITE_OK else {
            let msg = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "open failed"
            sqlite3_close(handle)
            throw DBError(msg, code: rc)
        }
        sqlite3_busy_timeout(handle, 5000)
        if !readOnly {
            try execute("PRAGMA foreign_keys = ON")
            // WAL gives crash-safe, atomic commits so an app crash never corrupts the file.
            _ = try? query("PRAGMA journal_mode = WAL")
            try execute("PRAGMA synchronous = NORMAL")
        }
        AccessFunctions.register(on: self)     // IIf, Nz, Format, DateAdd, DLookup … for Access-style queries
    }

    deinit { sqlite3_close(handle) }

    public func close() { lock.lock(); sqlite3_close(handle); handle = nil; lock.unlock() }

    public var lastInsertRowID: Int64 { sqlite3_last_insert_rowid(handle) }
    public var totalChanges: Int { Int(sqlite3_total_changes(handle)) }

    var rawHandle: OpaquePointer? { handle }
    private final class HookBox { var fire: (() -> Void)?; init(_ f: @escaping () -> Void) { fire = f } }
    private var hookBox: HookBox?
    /// Calls `body` on every row change (insert / update / delete). Used to mark a document as having unsaved changes the moment it happens.
    public func onWrite(_ body: @escaping () -> Void) {
        let box = HookBox(body); hookBox = box
        sqlite3_update_hook(handle, { ctx, _, _, _, _ in if let ctx = ctx { Unmanaged<HookBox>.fromOpaque(ctx).takeUnretainedValue().fire?() } }, Unmanaged.passUnretained(box).toOpaque())
    }

    private var errorMessage: String {
        let m = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "closed"
        return m.contains("readonly database") ? "This database is open read-only. Close it and use Open to make changes." : m
    }
    /// Read-only mode (File ▸ Open ▸ Open Read-Only): every write fails.
    public func setReadOnly(_ on: Bool) { _ = try? execute("PRAGMA query_only = \(on ? "ON" : "OFF")") }

    @discardableResult
    public func execute(_ sql: String, _ params: [DBValue] = []) throws -> Int {
        lock.lock(); defer { lock.unlock() }
        let before = sqlite3_total_changes(handle)
        if params.isEmpty {
            // Allows multiple statements separated by ';'
            var err: UnsafeMutablePointer<CChar>?
            let rc = sqlite3_exec(handle, sql, nil, nil, &err)
            if rc != SQLITE_OK {
                let m = err.map { String(cString: $0) } ?? errorMessage
                sqlite3_free(err)
                throw DBError(m.contains("readonly database") ? "This database is open read-only. Close it and use Open to make changes." : m, code: rc)
            }
        } else {
            _ = try run(sql, params)
        }
        return Int(sqlite3_total_changes(handle) - before)
    }

    public func query(_ sql: String, _ params: [DBValue] = []) throws -> QueryResult {
        lock.lock(); defer { lock.unlock() }
        let start = Date()
        let before = sqlite3_total_changes(handle)
        var r = try run(sql, params)
        r.rowsAffected = Int(sqlite3_total_changes(handle) - before)
        r.elapsed = Date().timeIntervalSince(start)
        return r
    }

    private func run(_ sql: String, _ params: [DBValue]) throws -> QueryResult {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw DBError(errorMessage, code: sqlite3_errcode(handle))
        }
        defer { sqlite3_finalize(stmt) }
        for (i, p) in params.enumerated() {
            let idx = Int32(i + 1)
            switch p {
            case .null: sqlite3_bind_null(stmt, idx)
            case .int(let v): sqlite3_bind_int64(stmt, idx, v)
            case .real(let v): sqlite3_bind_double(stmt, idx, v)
            case .text(let s): sqlite3_bind_text(stmt, idx, s, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            case .blob(let d):
                d.withUnsafeBytes { raw in
                    _ = sqlite3_bind_blob(stmt, idx, raw.baseAddress, Int32(d.count), unsafeBitCast(-1, to: sqlite3_destructor_type.self))
                }
            }
        }
        let n = Int(sqlite3_column_count(stmt))
        var cols: [String] = []
        for i in 0..<n { cols.append(String(cString: sqlite3_column_name(stmt, Int32(i)))) }
        var rows: [[DBValue]] = []
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_ROW {
                var row: [DBValue] = []
                row.reserveCapacity(n)
                for i in 0..<n {
                    let c = Int32(i)
                    switch sqlite3_column_type(stmt, c) {
                    case SQLITE_INTEGER: row.append(.int(sqlite3_column_int64(stmt, c)))
                    case SQLITE_FLOAT: row.append(.real(sqlite3_column_double(stmt, c)))
                    case SQLITE_TEXT: row.append(.text(String(cString: sqlite3_column_text(stmt, c))))
                    case SQLITE_BLOB:
                        let len = Int(sqlite3_column_bytes(stmt, c))
                        if let p = sqlite3_column_blob(stmt, c) { row.append(.blob(Data(bytes: p, count: len))) } else { row.append(.blob(Data())) }
                    default: row.append(.null)
                    }
                }
                rows.append(row)
            } else if rc == SQLITE_DONE { break }
            else { throw DBError(errorMessage, code: rc) }
        }
        return QueryResult(columns: cols, rows: rows)
    }

    /// Run `body` inside a transaction; rolls back on error.
    private var txDepth = 0
    /// Runs `body` atomically; nested calls become savepoints, so a failure rolls back only the inner work.
    public func transaction<T>(_ body: () throws -> T) throws -> T {
        lock.lock(); defer { lock.unlock() }
        if txDepth > 0 {
            let sp = "sp\(txDepth)"; txDepth += 1; defer { txDepth -= 1 }
            try execute("SAVEPOINT \(sp)")
            do { let v = try body(); try execute("RELEASE \(sp)"); return v }
            catch { _ = try? execute("ROLLBACK TO \(sp)"); _ = try? execute("RELEASE \(sp)"); throw error }
        }
        try execute("BEGIN IMMEDIATE"); txDepth = 1; defer { txDepth = 0 }
        do { let v = try body(); try execute("COMMIT"); return v }
        catch { _ = try? execute("ROLLBACK"); throw error }
    }

    public func scalar(_ sql: String, _ params: [DBValue] = []) throws -> DBValue {
        try query(sql, params).rows.first?.first ?? .null
    }
}

public func quoteIdent(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
public func quoteLiteral(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "''") + "'" }
