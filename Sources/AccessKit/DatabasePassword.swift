import Foundation
import CryptoKit

/// An application-level database password. It is stored (salted and hashed) inside the Access file and checked when this app opens the file.
/// It is NOT encryption: the .accdb stays readable by other programs, including Microsoft Access, which will not ask for it.
public extension Project {
    private static let pwKey = "security:password"
    private static func hash(_ pw: String, salt: String) -> String {
        var d = Data((salt + pw).utf8)
        for _ in 0..<20_000 { d = Data(SHA256.hash(data: d)) }
        return d.map { String(format: "%02x", $0) }.joined()
    }
    var hasPassword: Bool { ((try? db.scalar("SELECT json FROM _mx_layout WHERE key=?", [.text(Project.pwKey)])) ?? .null).isNull == false }
    func setPassword(_ pw: String?) throws {
        guard let pw = pw, !pw.isEmpty else { try db.execute("DELETE FROM _mx_layout WHERE key=?", [.text(Project.pwKey)]); return }
        let salt = UUID().uuidString
        try db.execute("INSERT OR REPLACE INTO _mx_layout(key, json) VALUES(?,?)", [.text(Project.pwKey), .text("\(salt)$\(Project.hash(pw, salt: salt))")])
    }
    func verifyPassword(_ pw: String) -> Bool {
        guard let v = try? db.scalar("SELECT json FROM _mx_layout WHERE key=?", [.text(Project.pwKey)]), !v.isNull else { return true }
        let parts = v.description.split(separator: "$", maxSplits: 1).map(String.init)
        return parts.count == 2 && Project.hash(pw, salt: parts[0]) == parts[1]
    }
}
