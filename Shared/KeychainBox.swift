import Foundation
import Security

/// One value in the Keychain of whoever calls: the app and the extension each have their
/// own. No access group is named, because signing with another certificate changes them.
struct KeychainBox: Sendable {
    struct Problem: Error, CustomStringConvertible {
        var status: OSStatus

        var description: String {
            // After a restart nothing in here can be read until the first unlock.
            if status == errSecInteractionNotAllowed { return "the iPhone has to be unlocked once after it started (Keychain \(status))" }
            return "Keychain \(status), \(SecCopyErrorMessageString(status, nil) as String? ?? "without a reason")"
        }
    }

    var name: String

    private var query: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "loopway", kSecAttrAccount: name]
    }

    func save(_ data: Data) throws {
        // "After first unlock", so that the VPN can start by itself while the phone is
        // locked. "This device only" keeps it out of backups.
        let values: [CFString: Any] = [
            kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        var status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(values) { _, new in new } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Problem(status: status) }
    }

    func load() throws -> Data? {
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query.merging([kSecReturnData: true]) { _, new in new } as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw Problem(status: status) }
        return result as? Data
    }

    func delete() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Problem(status: status) }
    }
}
