import Foundation
import Observation
import SwiftData
import WidgetKit

/// App-wide authentication state. Owns the active ``ServerConfig`` and the ``APIClient``
/// built from it. Persists credentials in the Keychain.
@MainActor
@Observable
final class AppSession {
    enum State: Equatable {
        case unauthenticated
        case authenticated(ServerConfig)
    }

    private(set) var state: State
    private(set) var client: APIClient?

    /// Set when a request fails validation during onboarding, for inline display.
    var lastError: String?

    /// What answered the last failed probe in Baby Buddy's place, if something did. Sign-in opens
    /// Advanced configuration when it's a gate that custom headers can get through. Cleared at the
    /// start of every attempt, not only in ``probe(_:context:)``: an attempt that fails before the
    /// probe, on the address or a header, would otherwise keep the gate from the attempt before and
    /// reopen Advanced configuration over its own error, every time (#241).
    private(set) var lastGate: AccessGate?

    /// When true (DEBUG launch with `BB_DEMO=1`), the app runs against seeded local data
    /// and skips all network access.
    let isDemo: Bool

    /// Main-actor handle on the local cache, so leaving a server can clear it. `nil` in tests,
    /// which construct a session without a store.
    private let context: ModelContext?

    /// Loads saved credentials from the Keychain. Injectable for unit tests.
    private let loadCredentials: () -> ServerConfig?

    /// Which server the cache currently belongs to (see ``serverKey(for:)``). Deliberately in
    /// `UserDefaults` rather than the Keychain: it has to outlive ``signOut``, which clears the
    /// credentials, so a later sign-in can still tell "same server" from "different server".
    private static let cachedServerKey = "cachedServerURL"

    init(context: ModelContext? = nil,
         loadCredentials: @escaping () -> ServerConfig? = { KeychainStore.load() }) {
        self.context = context
        self.loadCredentials = loadCredentials
        #if DEBUG
        isDemo = ProcessInfo.processInfo.environment["BB_DEMO"] == "1"
        #else
        isDemo = false
        #endif
        if isDemo {
            state = .authenticated(ServerConfig(baseURL: URL(string: "https://demo.local")!, token: "demo"))
            return
        }
        #if DEBUG
        // `BB_GATE_PREVIEW` opens Advanced configuration as if this gate had answered a sign-in
        // (OnboardingView); a real answer would have left the gate here too.
        if let raw = ProcessInfo.processInfo.environment["BB_GATE_PREVIEW"] { lastGate = AccessGate(rawValue: raw) }
        #endif
        if let config = loadCredentials() {
            state = .authenticated(config)
            client = APIClient(config: config)
        } else {
            state = .unauthenticated
        }
    }

    /// Re-checks the Keychain when currently unauthenticated. Recovers a process that cold-launched
    /// in the background while Keychain items were still locked (before first unlock after reboot,
    /// or before an older `WhenUnlockedThisDeviceOnly` item was migrated on first unlocked open).
    func reloadFromKeychainIfNeeded() {
        guard !isAuthenticated, let config = loadCredentials() else { return }
        state = .authenticated(config)
        client = APIClient(config: config)
    }

    var isAuthenticated: Bool {
        if case .authenticated = state { return true }
        return false
    }

    /// The active server connection, if authenticated.
    var config: ServerConfig? {
        if case .authenticated(let config) = state { return config }
        return nil
    }

    /// Identity of a server for cache-ownership purposes: the normalized URL, lowercased and
    /// without a trailing slash, so `https://Baby.example.com/` and `https://baby.example.com`
    /// are the same server and don't trigger a needless wipe of unsynced work.
    static func serverKey(for url: URL) -> String {
        var key = url.absoluteString.lowercased()
        while key.hasSuffix("/") { key.removeLast() }
        return key
    }

    /// Normalize a user- or QR-supplied server address into an `https` URL string.
    ///
    /// Plain `http://` is upgraded to `https://`: iOS App Transport Security blocks cleartext,
    /// so HTTP can never connect anyway, and Baby Buddy servers behind a TLS-terminating proxy
    /// emit `http://` in their `/user/add-device/` QR even though they're only reachable over
    /// https (Django sees the proxied request as http). A bare host gets an `https://` prefix.
    static func normalizedServerURLString(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        if lower.hasPrefix("https://") { return trimmed }
        if lower.hasPrefix("http://") { return "https://" + trimmed.dropFirst("http://".count) }
        return "https://" + trimmed
    }

    /// Validate a URL + token (and any custom headers) against the server and, on success, persist
    /// and activate it.
    func signIn(serverURL: String, token: String, headers: [CustomHeader] = []) async -> Bool {
        lastError = nil
        lastGate = nil
        let normalized = Self.normalizedServerURLString(serverURL)
        guard let url = URL(string: normalized), url.host != nil else {
            Analytics.report(.invalidURL, context: "signIn")
            lastError = String(localized: "That doesn't look like a valid server address.")
            return false
        }
        guard let headers = validated(headers) else { return false }
        let config = ServerConfig(
            baseURL: url, token: token.trimmingCharacters(in: .whitespaces), headers: headers)
        guard let probe = await probe(config, context: "signIn") else { return false }
        // A different server than the cache was pulled from: drop it before its records can
        // mix with the new server's. Covers the path where the token was rejected mid-sync
        // (which signs out without clearing) and the customer then moves to another server.
        let key = Self.serverKey(for: url)
        if UserDefaults.standard.string(forKey: Self.cachedServerKey) != key { clearLocalData() }
        UserDefaults.standard.set(key, forKey: Self.cachedServerKey)
        KeychainStore.save(config: config)
        // Before the state flips: `MainTabView` reads this as it appears.
        ReleaseNotes.markCurrentSeen()
        state = .authenticated(config)
        client = probe
        return true
    }

    /// Replace the custom headers on the signed-in server, but only once the server answers the
    /// same probe sign-in runs. A failed probe keeps the old headers.
    func updateHeaders(_ headers: [CustomHeader]) async -> Bool {
        lastError = nil
        lastGate = nil
        guard var config, let headers = validated(headers) else { return false }
        config.headers = headers
        guard let probe = await probe(config, context: "editHeaders") else { return false }
        KeychainStore.save(config: config)
        state = .authenticated(config)
        client = probe
        return true
    }

    private func validated(_ headers: [CustomHeader]) -> [CustomHeader]? {
        do {
            return try CustomHeader.validated(headers)
        } catch {
            lastError = (error as? CustomHeader.Problem)?.message ?? error.localizedDescription
            return nil
        }
    }

    /// A client for `config` if the server answers ``APIClient/validateToken()``; otherwise `nil`,
    /// with ``lastError`` saying why.
    private func probe(_ config: ServerConfig, context: String) async -> APIClient? {
        let probe = APIClient(config: config)
        do {
            try await probe.validateToken()
            return probe
        } catch let error as APIError {
            // Sign-in is the step this app is most likely to lose someone at — a URL typo, a
            // server that isn't reachable from outside the LAN, a self-signed certificate, a
            // mistyped token all end here, and `Onboarding.completed` only ever fires on the
            // happy path. Without this the funnel has no denominator.
            Analytics.report(error, context: context)
            // A server that refuses the token here says 401 or 403 depending on how it's configured
            // (Django REST answers 403 when it sends no authentication challenge). Both mean the
            // same thing to someone signing in — the token — so don't send them off to look at
            // permissions for a mistyped one.
            var message = error.isForbidden ? APIError.unauthorized.userMessage : error.userMessage
            // The API root always exists on a Baby Buddy server, so a 404 here is the wrong address,
            // not the record message the sync queue shows.
            if error == .notFound { message = String(localized: "There's no Baby Buddy API at that address. Check the server URL.") }
            if case .accessGate(let gate) = error {
                lastGate = gate
                switch gate {
                case .cloudflareAccess where !config.headers.isEmpty:
                    message = String(localized: "Cloudflare Access turned down the custom headers. Check the service token's client ID and secret.")
                case .unknown where !config.headers.isEmpty:
                    message += " Check the custom headers."
                default: break
                }
            }
            lastError = message
            return nil
        } catch {
            Analytics.error(network: "\(context)-unknown")
            lastError = error.localizedDescription
            return nil
        }
    }

    /// Return to the signed-out state.
    ///
    /// - Parameter clearLocalData: whether to erase the cached records too. `true` for a
    ///   deliberate sign-out — the cache belongs to the server being left, and the next server
    ///   must not inherit it. `false` when the server rejects our token mid-sync: that customer
    ///   almost always signs back in to the *same* server, and anything still queued has to
    ///   survive that. Moving to a different server clears the cache at sign-in instead.
    func signOut(clearLocalData shouldClear: Bool = true) {
        KeychainStore.clear()
        client = nil
        state = .unauthenticated
        if shouldClear {
            UserDefaults.standard.removeObject(forKey: Self.cachedServerKey)
            clearLocalData()
        }
    }

    /// Erase the cached server data and refresh the widgets, which read the same store.
    private func clearLocalData() {
        guard let context else { return }
        LocalStore.wipe(in: context)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
