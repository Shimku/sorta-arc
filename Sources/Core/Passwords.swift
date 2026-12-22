import Foundation
import CommonCrypto
import Security

struct SavedLogin: Hashable {
    let url: String
    let username: String
    let password: String
    let note: String
}

/// Arc saves passwords the way Chrome does on a Mac: encrypted with AES, using
/// a key derived from a secret Arc stored in the login Keychain as
/// "Arc Safe Storage". macOS asks the person before handing that secret over.
enum Passwords {
    static let keychainService = "Arc Safe Storage"

    static func databases(in profile: ArcProfile) -> [URL] {
        ["Login Data", "Login Data For Account"]
            .map { profile.url.appendingPathComponent($0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Counts saved logins without decrypting anything.
    static func count(in profile: ArcProfile) -> Int {
        databases(in: profile).reduce(0) { total, url in
            guard let db = try? DatabaseCopy(of: url), db.hasTable("logins") else { return total }
            let sql = "SELECT COUNT(*) FROM logins WHERE blacklisted_by_user = 0 AND length(password_value) > 0"
            return total + Int(db.rows(sql).first?.first?.int ?? 0)
        }
    }

    static func keychainSecret() throws -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        switch status {
        case errSecSuccess:
            guard let data = item as? Data, let secret = String(data: data, encoding: .utf8), !secret.isEmpty else {
                throw ArcError.keychain("Arc's key in the Keychain was empty, so passwords were skipped.")
            }
            return secret
        case errSecItemNotFound:
            throw ArcError.keychain("Arc's key (\"Arc Safe Storage\") isn't in this Mac's Keychain, so passwords were skipped. They can only be unlocked on the Mac where Arc saved them.")
        case errSecUserCanceled, errSecAuthFailed:
            throw ArcError.keychain("The Keychain request was cancelled, so passwords were skipped. Run it again and click Allow to include them.")
        default:
            throw ArcError.keychain("The Keychain refused the request (error \(status)), so passwords were skipped.")
        }
    }

    static func deriveKey(_ secret: String) -> Data {
        let salt = Array("saltysalt".utf8)
        var key = [UInt8](repeating: 0, count: kCCKeySizeAES128)
        CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), secret, secret.utf8.count, salt, salt.count,
                             CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA1), 1003, &key, key.count)
        return Data(key)
    }

    static func decrypt(_ blob: Data, key: Data) -> String? {
        guard blob.starts(with: Data("v10".utf8)) else {
            return String(data: blob, encoding: .utf8) // very old, unencrypted rows
        }
        guard let plain = aes(CCOperation(kCCDecrypt), Data(blob.dropFirst(3)), key: key) else { return nil }
        if let text = String(data: plain, encoding: .utf8) { return text }
        // Newer Chromium can prefix a 32-byte hash of the site.
        if plain.count >= 32 { return String(data: plain.dropFirst(32), encoding: .utf8) }
        return nil
    }

    static func aes(_ operation: CCOperation, _ input: Data, key: Data) -> Data? {
        let iv = [UInt8](repeating: 0x20, count: kCCBlockSizeAES128)
        let capacity = input.count + kCCBlockSizeAES128
        var output = [UInt8](repeating: 0, count: capacity)
        var moved = 0
        let status = input.withUnsafeBytes { inBytes in
            key.withUnsafeBytes { keyBytes in
                CCCrypt(operation, CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionPKCS7Padding),
                        keyBytes.baseAddress, key.count, iv,
                        inBytes.baseAddress, input.count, &output, capacity, &moved)
            }
        }
        return status == kCCSuccess ? Data(output.prefix(moved)) : nil
    }

    static func read(_ profile: ArcProfile, key: Data) -> (logins: [SavedLogin], failed: Int) {
        var logins: [SavedLogin] = []
        var seen = Set<SavedLogin>()
        var failed = 0
        for url in databases(in: profile) {
            guard let db = try? DatabaseCopy(of: url), db.hasTable("logins") else { continue }
            let note = db.hasTable("password_notes")
                ? "(SELECT n.value FROM password_notes n WHERE n.parent_id = l.id ORDER BY n.key LIMIT 1)"
                : "NULL"
            let sql = """
                SELECT l.origin_url, l.signon_realm, l.username_value, l.password_value, \(note)
                FROM logins l WHERE l.blacklisted_by_user = 0 ORDER BY l.origin_url
                """
            for row in db.rows(sql) {
                let blob = row[3].data
                guard !blob.isEmpty else { continue }
                guard let password = decrypt(blob, key: key) else { failed += 1; continue }
                let noteBlob = row[4].data
                let login = SavedLogin(
                    url: row[0].string.isEmpty ? row[1].string : row[0].string,
                    username: row[2].string,
                    password: password,
                    note: noteBlob.isEmpty ? "" : (decrypt(noteBlob, key: key) ?? "")
                )
                if seen.insert(login).inserted { logins.append(login) }
            }
        }
        return (logins, failed)
    }
}
