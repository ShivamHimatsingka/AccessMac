import Foundation

/// Summary properties shown in File ▸ Info ▸ View and edit database properties (stored inside the .accdb).
public struct DatabaseProperties: Codable, Equatable, Sendable {
    public var title = "", subject = "", author = "", manager = "", company = "", category = "", keywords = "", comments = ""
    public var compactOnClose = false
    public init() {}
    public static let key = "dbprops"
}

public extension Project {
    var properties: DatabaseProperties {
        get {
            guard let v = try? db.scalar("SELECT json FROM _mx_layout WHERE key=?", [.text(DatabaseProperties.key)]), !v.isNull,
                  let d = v.description.data(using: .utf8), let p = try? JSONDecoder().decode(DatabaseProperties.self, from: d) else { return DatabaseProperties() }
            return p
        }
    }
    func setProperties(_ p: DatabaseProperties) throws {
        let j = String(data: try JSONEncoder().encode(p), encoding: .utf8) ?? "{}"
        try db.execute("INSERT OR REPLACE INTO _mx_layout(key, json) VALUES(?,?)", [.text(DatabaseProperties.key), .text(j)])
    }
}
