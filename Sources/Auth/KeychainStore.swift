import Foundation
import Security

/// Minimal Keychain wrapper for the server URL, API token and custom headers. The token and the
/// header values are the secrets; all three are stored with `AfterFirstUnlockThisDeviceOnly` so
/// they stay device-bound (never synced or backed up) while remaining readable to background
/// refreshes (`BGAppRefreshTask`) and Lock Screen / widget intents while the phone is locked.
///
/// Items are stored in a shared keychain access group so the widget/intents extension can read
/// the token to push timer changes to the server immediately. When the entitlement isn't
/// applied (e.g. unsigned `CODE_SIGNING_ALLOWED=NO` simulator builds) the access-group queries
/// fail with `errSecMissingEntitlement`, so every operation falls back to the app-only keychain.
enum KeychainStore {
    /// Thin seam over the Security framework C functions so accessibility and migration rules can
    /// be unit-tested on unsigned (`CODE_SIGNING_ALLOWED=NO`) builds where Keychain returns `-34018`.
    struct Backend {
        let add: ([String: Any]) -> OSStatus
        let copyMatching: ([String: Any]) -> (OSStatus, Any?)
        let update: ([String: Any], [String: Any]) -> OSStatus
        let delete: ([String: Any]) -> OSStatus

        static let system = Backend(
            add: { SecItemAdd($0 as CFDictionary, nil) },
            copyMatching: { query in
                var item: CFTypeRef?
                let status = SecItemCopyMatching(query as CFDictionary, &item)
                return (status, item)
            },
            update: { SecItemUpdate($0 as CFDictionary, $1 as CFDictionary) },
            delete: { SecItemDelete($0 as CFDictionary) }
        )
    }

    static let service = "com.kurtisguy.BabyBuddy"
    /// Accessibility for all stored credentials: unreadable before first unlock after boot,
    /// readable in the background once unlocked, and excluded from backups / sync.
    static let accessibility: CFString = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly

    private static let tokenAccount = "api-token"
    private static let urlAccount = "server-url"
    /// The custom headers as a JSON array, absent when there are none.
    private static let headersAccount = "custom-headers"

    /// Shared keychain group; must match the `keychain-access-groups` entitlement on both
    /// targets. This equals the app's pre-existing default group (`<teamID>.<appBundleID>`),
    /// so tokens saved before sharing was added are already readable here.
    static let accessGroup = "547DWTTFY6.com.kurtisguy.BabyBuddy"

    static func save(config: ServerConfig, backend: Backend = .system) {
        set(config.token, account: tokenAccount, backend: backend)
        set(config.baseURL.absoluteString, account: urlAccount, backend: backend)
        if config.headers.isEmpty {
            delete(account: headersAccount, backend: backend)
        } else if let json = try? JSONEncoder().encode(config.headers) {
            set(String(decoding: json, as: UTF8.self), account: headersAccount, backend: backend)
        }
    }

    static func load(backend: Backend = .system) -> ServerConfig? {
        guard let token = get(account: tokenAccount, backend: backend),
              let urlString = get(account: urlAccount, backend: backend),
              let url = URL(string: urlString) else { return nil }
        let headers = get(account: headersAccount, backend: backend)
            .flatMap { try? JSONDecoder().decode([CustomHeader].self, from: Data($0.utf8)) }
        return ServerConfig(baseURL: url, token: token, headers: headers ?? [])
    }

    static func clear(backend: Backend = .system) {
        delete(account: tokenAccount, backend: backend)
        delete(account: urlAccount, backend: backend)
        delete(account: headersAccount, backend: backend)
    }

    // MARK: Primitives

    private static func set(_ value: String, account: String, backend: Backend) {
        delete(account: account, backend: backend)
        var query = baseQuery(account: account, shared: true)
        query[kSecValueData as String] = Data(value.utf8)
        query[kSecAttrAccessible as String] = accessibility
        // Fall back to the app-only keychain on any failure — the access group is unavailable
        // on unsigned builds, and the simulator reports it inconsistently.
        if backend.add(query) != errSecSuccess {
            var legacy = baseQuery(account: account, shared: false)
            legacy[kSecValueData as String] = Data(value.utf8)
            legacy[kSecAttrAccessible as String] = accessibility
            _ = backend.add(legacy)
        }
    }

    private static func get(account: String, backend: Backend) -> String? {
        if let value = copy(account: account, shared: true, backend: backend) { return value }
        // A token stored before keychain sharing (or on an unsigned build) lives in the
        // app-only keychain; read it and migrate it into the shared group.
        if let legacy = copy(account: account, shared: false, backend: backend) {
            set(legacy, account: account, backend: backend)
            return legacy
        }
        return nil
    }

    private static func copy(account: String, shared: Bool, backend: Backend) -> String? {
        var query = baseQuery(account: account, shared: shared)
        query[kSecReturnData as String] = true
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        let (status, item) = backend.copyMatching(query)
        guard status == errSecSuccess,
              let attrs = item as? [String: Any],
              let data = attrs[kSecValueData as String] as? Data else { return nil }
        // Upgrade shared-group items written by earlier versions (`WhenUnlockedThisDeviceOnly`)
        // in place so background refreshes can read them on subsequent locked launches. Legacy
        // (`shared: false`) items are rewritten by `get` via `set` right after this returns.
        if shared, (attrs[kSecAttrAccessible as String] as? String) != (accessibility as String) {
            _ = backend.update(
                baseQuery(account: account, shared: true),
                [kSecAttrAccessible as String: accessibility])
        }
        return String(data: data, encoding: .utf8)
    }

    private static func delete(account: String, backend: Backend) {
        _ = backend.delete(baseQuery(account: account, shared: true))
        _ = backend.delete(baseQuery(account: account, shared: false))
    }

    private static func baseQuery(account: String, shared: Bool) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        if shared { query[kSecAttrAccessGroup as String] = accessGroup }
        return query
    }
}
