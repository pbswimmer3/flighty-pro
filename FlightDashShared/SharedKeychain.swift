import Foundation
import Security

/// Small values the app keeps in the iOS Keychain.
///
/// Two kinds of things live here. The user's AeroDataBox key, because an API key
/// doesn't belong in a plist that ends up in unencrypted backups. And what the
/// app shares with its extensions, such as the snapshot the widgets draw: each
/// is a separate process, and a keychain group is the one shared place that
/// needs nothing registered in the developer portal (an App Group does).
enum SharedKeychain {
    enum Item: String, CaseIterable {
        case aeroDataBoxKey
        case widgetSnapshot
        case entitlement
        /// Names this copy of the app to the live data service. Not a person.
        case livePass
        /// The flights followed live, for the extension that iOS runs with an
        /// alert about one of them (`KeptFlights`).
        case followedFlights
    }

    private static let service = "com.personal.flightdeck"

    @discardableResult
    static func set(_ data: Data?, for item: Item) -> Bool {
        let query = baseQuery(item)
        guard let data else {
            let status = SecItemDelete(query as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
        // Readable after the first unlock, so a Lock Screen widget still has
        // something to draw; "this device only", so it never leaves in a backup.
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let update = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if update == errSecSuccess { return true }
        guard update == errSecItemNotFound else { return false }
        return SecItemAdd(query.merging(attributes) { $1 } as CFDictionary, nil) == errSecSuccess
    }

    static func data(for item: Item) -> Data? {
        var query = baseQuery(item)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    static func string(for item: Item) -> String? {
        data(for: item).flatMap { String(data: $0, encoding: .utf8) }
    }

    @discardableResult
    static func set(_ string: String?, for item: Item) -> Bool {
        set(string.flatMap { $0.isEmpty ? nil : Data($0.utf8) }, for: item)
    }

    /// No explicit access group: the first group in the entitlement is the
    /// shared one in the app and both its extensions, and that is the
    /// default for new items and searched on reads.
    private static func baseQuery(_ item: Item) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: item.rawValue]
    }
}
