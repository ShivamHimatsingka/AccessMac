import Foundation
import CryptoKit

/// A database document. **The `.accdb` / `.mdb` file is the only file the user ever sees and the only place data lives.**
///
/// Internally, SQLite is used as a fast working engine (queries, constraints, transactions) inside a private cache
/// folder. Every change is written back to the Access file by `save()` (autosave, ⌘S, close, quit). A clean close deletes
/// the working copy, so at rest only the Access file exists. If the app crashes, the working copy is detected on the next
/// open and offered for recovery.
public final class AccessDocument {
    public private(set) var url: URL
    public let project: Project
    public private(set) var format: String
    /// Access objects (queries/forms/reports/macros/VBA) found in the file that this app cannot preserve.
    public private(set) var foreignObjects: [String]
    /// Set when the user chose to overwrite a file whose unsupported objects would be lost.
    public var mayDiscardForeignObjects = false
    private let workingDir: URL
    private var savedChangeCount: Int
    private let saveLock = NSLock()
    public private(set) var lastSaved: Date?

    // MARK: locations
    public static var cacheRoot: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("AccessMac/Working", isDirectory: true)
    }
    static func workingDir(for url: URL) -> URL {
        let h = SHA256.hash(data: Data(url.standardizedFileURL.path.utf8)).map { String(format: "%02x", $0) }.joined().prefix(16)
        return cacheRoot.appendingPathComponent(String(h), isDirectory: true)
    }
    public static func isAccessFile(_ url: URL) -> Bool { ["accdb", "mdb"].contains(url.pathExtension.lowercased()) }

    private init(url: URL, project: Project, workingDir: URL, format: String, foreign: [String]) {
        self.url = url; self.project = project; self.workingDir = workingDir; self.format = format; self.foreignObjects = foreign
        savedChangeCount = project.db.totalChanges
        project.db.onWrite { [weak self] in self?.markDirtyOnce() }
    }
    private var markerWritten = false
    private func markDirtyOnce() {
        guard !markerWritten else { return }; markerWritten = true
        FileManager.default.createFile(atPath: dirtyMarker.path, contents: Data())
    }

    // MARK: create / open
    /// Creates a brand-new, empty database file on disk.
    public static func create(at url: URL) throws -> AccessDocument {
        guard isAccessFile(url) else { throw DBError("Database files must end in .accdb or .mdb.") }
        guard AccessBridge.isAvailable else { throw DBError(AccessBridge.missingReason) }
        let dir = workingDir(for: url)
        try? FileManager.default.removeItem(at: dir)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let p = try Project(url: dir.appendingPathComponent("work.sqlite"))
        let doc = AccessDocument(url: url, project: p, workingDir: dir, format: url.pathExtension.lowercased() == "mdb" ? "V2000" : "V2016", foreign: [])
        try doc.save(force: true)
        return doc
    }

    /// If the previous session ended without saving (crash / force quit), returns the working copy that holds newer changes.
    public static func pendingRecovery(for url: URL) -> Date? {
        let dir = workingDir(for: url); let w = dir.appendingPathComponent("work.sqlite")
        let fm = FileManager.default
        guard fm.fileExists(atPath: w.path) else { return nil }
        guard fm.fileExists(atPath: dir.appendingPathComponent("dirty").path) else { return nil }      // nothing was ever changed in that session
        func mtime(_ u: URL) -> Date? { (try? fm.attributesOfItem(atPath: u.path))?[.modificationDate] as? Date }
        let work = [w, dir.appendingPathComponent("work.sqlite-wal")].compactMap(mtime).max()
        guard let wm = work else { return nil }
        guard let am = mtime(url) else { return wm }            // file vanished: the working copy is the only copy
        return wm > am.addingTimeInterval(1) ? wm : nil
    }

    /// Opens an existing Access file. `recover`: use the unsaved working copy from a crashed session instead of the file.
    public static func open(url: URL, recover: Bool = false) throws -> AccessDocument {
        guard isAccessFile(url) else { throw DBError("Only .accdb and .mdb database files can be opened.") }
        guard AccessBridge.isAvailable else { throw DBError(AccessBridge.missingReason) }
        let dir = workingDir(for: url); let work = dir.appendingPathComponent("work.sqlite")
        let fm = FileManager.default
        if recover, fm.fileExists(atPath: work.path) {
            let p = try Project(url: work)
            let fmt = url.pathExtension.lowercased() == "mdb" ? "V2000" : "V2016"
            let d = AccessDocument(url: url, project: p, workingDir: dir, format: fmt, foreign: [])
            d.savedChangeCount = -1          // recovered content is, by definition, not yet in the file
            return d
        }
        guard fm.fileExists(atPath: url.path) else { throw DBError("The file \(url.lastPathComponent) does not exist.") }
        try? fm.removeItem(at: dir)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let p = try Project(url: work)
        do {
            let r = try AccessBridge.importFile(project: p, url: url)
            return AccessDocument(url: url, project: p, workingDir: dir, format: r.format, foreign: r.foreign)
        } catch { p.db.close(); try? fm.removeItem(at: dir); throw error }
    }

    // MARK: saving
    /// Set when the database was opened read-only: nothing is ever written back to the file.
    public var isReadOnly = false
    public var isDirty: Bool { !isReadOnly && project.db.totalChanges != savedChangeCount }
    private var dirtyMarker: URL { workingDir.appendingPathComponent("dirty") }
    /// Called regularly by the app: leaves a marker next to the working copy while there are unsaved changes (so a crash is only reported when it matters).
    public func noteDirtyState() {
        let fm = FileManager.default
        if isDirty { if !fm.fileExists(atPath: dirtyMarker.path) { fm.createFile(atPath: dirtyMarker.path, contents: Data()) } }
        else { try? fm.removeItem(at: dirtyMarker) }
    }

    /// Writes the whole database to the Access file: consistent snapshot → staged file → atomic replace.
    /// Safe to call from a background thread.
    public func save(force: Bool = false) throws {
        try LinkedTables.flush(project)          // edits to back-end linked tables go to their own database first
        saveLock.lock(); defer { saveLock.unlock() }
        if isReadOnly { return }
        guard force || isDirty else { return }
        if !foreignObjects.isEmpty && !mayDiscardForeignObjects {
            throw DBError("This file contains Access objects (\(foreignObjects.prefix(3).joined(separator: ", "))…) that this app can't preserve. Use Save As to write a copy instead.")
        }
        let changeMark = project.db.totalChanges
        let snap = workingDir.appendingPathComponent("snapshot-\(UUID().uuidString.prefix(6)).sqlite")
        try? FileManager.default.removeItem(at: snap)
        try project.db.execute("VACUUM INTO \(quoteLiteral(snap.path))")          // consistent point-in-time copy
        defer { for e in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: snap.path + e) } }
        let sp = try Project(url: snap)
        defer { sp.db.close() }
        try AccessBridge.export(project: sp, to: url, format: format)
        savedChangeCount = changeMark; lastSaved = Date()
        if !isDirty { try? FileManager.default.removeItem(at: dirtyMarker); markerWritten = false }
        foreignObjects = []                                                          // file now contains only what we wrote
    }

    /// Saves a copy under a new name and switches this document to it (the original file is left untouched).
    public func saveAs(_ newURL: URL) throws {
        guard AccessDocument.isAccessFile(newURL) else { throw DBError("Database files must end in .accdb or .mdb.") }
        let old = url
        let wasForeign = foreignObjects
        url = newURL; foreignObjects = []; mayDiscardForeignObjects = true
        do { try save(force: true) } catch { url = old; foreignObjects = wasForeign; mayDiscardForeignObjects = false; throw error }
        if newURL.pathExtension.lowercased() == "mdb", !["V2000", "V2003"].contains(format) { format = "V2000" }
    }

    /// Writes a copy to another Access file without changing which file this document is bound to.
    public func saveCopy(to copyURL: URL) throws {
        guard AccessDocument.isAccessFile(copyURL) else { throw DBError("Database files must end in .accdb or .mdb.") }
        saveLock.lock(); defer { saveLock.unlock() }
        let snap = workingDir.appendingPathComponent("copy-\(UUID().uuidString.prefix(6)).sqlite")
        try project.db.execute("VACUUM INTO \(quoteLiteral(snap.path))")
        defer { for e in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: snap.path + e) } }
        let sp = try Project(url: snap); defer { sp.db.close() }
        try AccessBridge.export(project: sp, to: copyURL, format: format)
    }

    /// Final save + removal of the working copy. After this, only the Access file remains on disk.
    public func close(save doSave: Bool = true) throws {
        if doSave { try save() }
        project.db.close()
        try? FileManager.default.removeItem(at: workingDir)
    }

    /// Discards unsaved changes and the working copy (used when the user declines to recover).
    public static func discardWorkingCopy(for url: URL) { try? FileManager.default.removeItem(at: workingDir(for: url)) }
}
