import Foundation
import Security

struct Credentials: Codable {
    let username: String
    let password: String
    let canteen: String
}

/// Remembered credentials in the Keychain, readable by the background refresh after first unlock.
enum CredentialStore {
    private static let query: [CFString: Any] = [
        kSecClass: kSecClassGenericPassword,
        kSecAttrService: "strava_credentials",
        kSecAttrAccount: "login",
    ]

    static func save(_ credentials: Credentials) {
        clear()
        var item = query
        item[kSecValueData] = try? JSONEncoder().encode(credentials)
        item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }

    static func load() -> Credentials? {
        var request = query
        request[kSecReturnData] = true
        var result: AnyObject?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(Credentials.self, from: data)
    }

    static func clear() { SecItemDelete(query as CFDictionary) }
}

/// Stores the last known local selection of ordered meals to detect external changes.
enum OrderStateStore {
    private static let key = "saved_orders_v3"

    /// Process-wide lock for "load state → compare → save state". The UI and the background refresh
    /// both check for changes; without the lock they could both notify about the same change.
    @MainActor static let lock = AsyncLock()

    static func save(_ state: [String: String]) { UserDefaults.standard.set(state, forKey: key) }
    static func load() -> [String: String] { UserDefaults.standard.dictionary(forKey: key) as? [String: String] ?? [:] }
    static func clear() { UserDefaults.standard.removeObject(forKey: key) }
}
