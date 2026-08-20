import Foundation
import Security

/// Thin Keychain wrapper for the one thing we must never put in a database:
/// the pairing key. Items are stored with `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`,
/// so they are unreadable while the device is locked and are excluded from
/// iCloud Keychain and from encrypted device backups.
enum Keychain {
    enum Failure: Error { case status(OSStatus) }

    private static let service = "com.dorian.periodtracker.pairing"

    static func set(_ data: Data, for account: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]

        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        switch status {
        case errSecSuccess:
            return
        case errSecItemNotFound:
            let insertStatus = SecItemAdd(query.merging(attributes) { $1 } as CFDictionary, nil)
            guard insertStatus == errSecSuccess else { throw Failure.status(insertStatus) }
        default:
            throw Failure.status(status)
        }
    }

    static func data(for account: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess else { return nil }
        return item as? Data
    }

    @discardableResult
    static func remove(_ account: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        return SecItemDelete(query as CFDictionary) == errSecSuccess
    }
}
