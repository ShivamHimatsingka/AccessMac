import Foundation

/// Attachment fields store one file as a BLOB: `MXATT1\n<file name>\n` followed by the file's bytes.
public enum AttachmentCodec {
    static let magic = Array("MXATT1\n".utf8)
    public static func encode(name: String, data: Data) -> Data {
        var d = Data(magic); d.append(Data((name.replacingOccurrences(of: "\n", with: " ") + "\n").utf8)); d.append(data); return d
    }
    public static func decode(_ blob: Data) -> (name: String, data: Data)? {
        guard blob.count > magic.count, Array(blob.prefix(magic.count)) == magic else { return nil }
        let rest = blob.dropFirst(magic.count)
        guard let nl = rest.firstIndex(of: 10) else { return nil }
        return (String(decoding: rest[rest.startIndex..<nl], as: UTF8.self), Data(rest[(nl + 1)...]))
    }
    public static func describe(_ blob: Data) -> String {
        let size = ByteCountFormatter.string(fromByteCount: Int64(decode(blob)?.data.count ?? blob.count), countStyle: .file)
        return "📎 \(decode(blob)?.name ?? "attachment") (\(size))"
    }
}

public extension TableData {
    /// Sets a BLOB/Attachment value (the text-based `update` can't carry binary data).
    func updateBlob(rowid: Int64, field: String, data: Data?) throws {
        guard let f = def.fields.first(where: { $0.name == field }), f.type == .blob || f.type == .attachment else { throw DBError("'\(field)' is not an attachment or OLE field.") }
        try project.db.execute("UPDATE \(quoteIdent(table)) SET \(quoteIdent(field))=? WHERE rowid=?", [data.map { .blob($0) } ?? .null, .int(rowid)])
    }
}
