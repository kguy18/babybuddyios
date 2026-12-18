import XCTest
import Security
import SwiftData
@testable import BabyBuddy

/// Signing out (or signing in to a different server) must leave nothing behind: the previous
/// family's activities can't show up on the next server, and a queued write must never be
/// replayed against a server that never saw the record.
@MainActor
final class SignOutWipeTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!
    private var savedChildID: Int?

    override func setUp() async throws {
        container = LocalStore.makeContainer(inMemory: true)
        context = container.mainContext
        savedChildID = SharedDefaults.selectedChildID
    }

    override func tearDown() async throws {
        SharedDefaults.selectedChildID = savedChildID
    }

    func testWipeRemovesRecordsQueuedWritesAndImageBytes() throws {
        let repo = LocalRepository(context: context)
        let feeding = repo.create(kind: .feeding, payload: [
            "child": 1, "start": "2024-01-15T10:00:00-05:00", "end": "2024-01-15T10:20:00-05:00",
            "type": "formula", "method": "bottle",
        ])!
        let note = repo.create(kind: .note, payload: ["child": 1, "time": "2024-01-15T10:00:00-05:00", "note": "a"])!
        repo.enqueueImageUpload(for: note, imageData: Data("jpeg".utf8))
        LocalStore.upsertTag(TagDTO(slug: "nap", name: "nap", color: "#fff", last_used: nil), in: context)
        context.insert(ConflictRecord(localID: feeding.localID, kind: .feeding, op: .update, serverID: 7,
                                      localPayload: feeding.payload, serverPayload: feeding.payload,
                                      basePayload: feeding.payload))
        try context.save()
        SharedDefaults.selectedChildID = 1
        var growth = GrowthProfile()
        growth.showWHO = true
        growth.dueDate = "2025-01-01"
        GrowthProfileStore.write(growth, childID: 1)

        let filename = try XCTUnwrap(
            try context.fetch(FetchDescriptor<PendingImageUpload>()).first?.filename)
        XCTAssertTrue(FileManager.default.fileExists(atPath: ImageUploadStore.url(for: filename).path))

        LocalStore.wipe(in: context)

        XCTAssertTrue(try context.fetch(FetchDescriptor<LocalEntity>()).isEmpty)
        XCTAssertTrue(try context.fetch(FetchDescriptor<PendingMutation>()).isEmpty)
        XCTAssertTrue(try context.fetch(FetchDescriptor<PendingImageUpload>()).isEmpty)
        XCTAssertTrue(try context.fetch(FetchDescriptor<CachedTag>()).isEmpty)
        XCTAssertTrue(try context.fetch(FetchDescriptor<ConflictRecord>()).isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: ImageUploadStore.url(for: filename).path))
        XCTAssertNil(SharedDefaults.selectedChildID)
        XCTAssertEqual(GrowthProfileStore.read(childID: 1), GrowthProfile())
    }

    /// The same server typed with a trailing slash or different casing must *not* count as a
    /// move — that would wipe unsynced work on an ordinary re-login.
    func testServerKeyIgnoresTrailingSlashAndCase() throws {
        let key = { AppSession.serverKey(for: URL(string: $0)!) }
        XCTAssertEqual(key("https://baby.example.com/"), key("https://Baby.Example.com"))
        XCTAssertEqual(key("https://baby.example.com:8000/sub/"), key("https://baby.example.com:8000/sub"))
        XCTAssertNotEqual(key("https://baby.example.com"), key("https://other.example.com"))
    }
}

@MainActor
final class KeychainAccessibilityTests: XCTestCase {
    /// In-memory Keychain double enforcing `WhenUnlockedThisDeviceOnly` vs
    /// `AfterFirstUnlockThisDeviceOnly` while the simulated device is locked.
    private final class FakeKeychain {
        struct Key: Hashable {
            let service: String
            let account: String
            let accessGroup: String?
        }
        struct Entry {
            var data: Data
            var accessible: String
        }

        var entries: [Key: Entry] = [:]
        var isDeviceLocked = false
        var denySharedAccessGroup = false
        var updateCount = 0

        private func key(from query: [String: Any]) -> Key {
            Key(
                service: query[kSecAttrService as String] as? String ?? "",
                account: query[kSecAttrAccount as String] as? String ?? "",
                accessGroup: query[kSecAttrAccessGroup as String] as? String
            )
        }

        var backend: KeychainStore.Backend {
            KeychainStore.Backend(
                add: { [self] query in
                    let k = key(from: query)
                    if denySharedAccessGroup && k.accessGroup != nil {
                        return errSecMissingEntitlement
                    }
                    guard entries[k] == nil,
                          let data = query[kSecValueData as String] as? Data,
                          let accessible = query[kSecAttrAccessible as String] as? String
                    else { return errSecDuplicateItem }
                    entries[k] = Entry(data: data, accessible: accessible)
                    return errSecSuccess
                },
                copyMatching: { [self] query in
                    let k = key(from: query)
                    if denySharedAccessGroup && k.accessGroup != nil {
                        return (errSecMissingEntitlement, nil)
                    }
                    guard let entry = entries[k] else { return (errSecItemNotFound, nil) }
                    if isDeviceLocked && entry.accessible == (kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String) {
                        return (errSecInteractionNotAllowed, nil)
                    }
                    let result: [String: Any] = [
                        kSecValueData as String: entry.data,
                        kSecAttrAccessible as String: entry.accessible,
                    ]
                    return (errSecSuccess, result)
                },
                update: { [self] query, attrs in
                    let k = key(from: query)
                    if denySharedAccessGroup && k.accessGroup != nil {
                        return errSecMissingEntitlement
                    }
                    guard var entry = entries[k] else { return errSecItemNotFound }
                    if isDeviceLocked && entry.accessible == (kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String) {
                        return errSecInteractionNotAllowed
                    }
                    if let accessible = attrs[kSecAttrAccessible as String] as? String {
                        entry.accessible = accessible
                    }
                    if let data = attrs[kSecValueData as String] as? Data {
                        entry.data = data
                    }
                    entries[k] = entry
                    updateCount += 1
                    return errSecSuccess
                },
                delete: { [self] query in
                    let k = key(from: query)
                    if denySharedAccessGroup && k.accessGroup != nil {
                        return errSecMissingEntitlement
                    }
                    return entries.removeValue(forKey: k) == nil ? errSecItemNotFound : errSecSuccess
                }
            )
        }

        func seed(account: String, value: String, accessible: CFString, shared: Bool = true) {
            let group = shared ? KeychainStore.accessGroup : nil
            let k = Key(service: KeychainStore.service, account: account, accessGroup: group)
            entries[k] = Entry(data: Data(value.utf8), accessible: accessible as String)
        }

        func accessible(account: String, shared: Bool = true) -> String? {
            let group = shared ? KeychainStore.accessGroup : nil
            return entries[Key(service: KeychainStore.service, account: account, accessGroup: group)]?.accessible
        }
    }

    func testSaveUsesAfterFirstUnlockAccessibilityAndReadableWhileLocked() {
        let fake = FakeKeychain()
        let config = ServerConfig(
            baseURL: URL(string: "https://baby.example.com")!,
            token: "secret-token",
            headers: [CustomHeader(name: "X-Gate", value: "abc")])
        KeychainStore.save(config: config, backend: fake.backend)

        let expected = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String
        XCTAssertEqual(fake.accessible(account: "api-token"), expected)
        XCTAssertEqual(fake.accessible(account: "server-url"), expected)
        XCTAssertEqual(fake.accessible(account: "custom-headers"), expected)

        // Credentials remain readable during background refresh while the phone is locked.
        fake.isDeviceLocked = true
        XCTAssertEqual(KeychainStore.load(backend: fake.backend), config)
        XCTAssertEqual(fake.updateCount, 0)
    }

    func testLoadMigratesWhenUnlockedItemsInPlaceAndPreservesThemWhileLocked() throws {
        let fake = FakeKeychain()
        let headers = [CustomHeader(name: "CF-Access-Client-Id", value: "id-123")]
        let headersJSON = String(decoding: try JSONEncoder().encode(headers), as: UTF8.self)
        fake.seed(account: "api-token", value: "legacy-token", accessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly)
        fake.seed(account: "server-url", value: "https://baby.example.com", accessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly)
        fake.seed(account: "custom-headers", value: headersJSON, accessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly)

        // While still unmigrated and locked, load fails cleanly without deleting items.
        fake.isDeviceLocked = true
        XCTAssertNil(KeychainStore.load(backend: fake.backend))
        XCTAssertEqual(fake.entries.count, 3)

        // First unlocked load returns the credentials and upgrades accessibility atomically.
        fake.isDeviceLocked = false
        let expectedConfig = ServerConfig(
            baseURL: URL(string: "https://baby.example.com")!,
            token: "legacy-token",
            headers: headers)
        XCTAssertEqual(KeychainStore.load(backend: fake.backend), expectedConfig)
        XCTAssertEqual(fake.updateCount, 3)

        let upgraded = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String
        XCTAssertEqual(fake.accessible(account: "api-token"), upgraded)
        XCTAssertEqual(fake.accessible(account: "server-url"), upgraded)
        XCTAssertEqual(fake.accessible(account: "custom-headers"), upgraded)

        // Subsequent locked background refreshes now succeed without redundant updates.
        fake.isDeviceLocked = true
        XCTAssertEqual(KeychainStore.load(backend: fake.backend), expectedConfig)
        XCTAssertEqual(fake.updateCount, 3)
    }

    func testLegacyAppOnlyItemsMigrateToSharedGroupWithAfterFirstUnlock() {
        let fake = FakeKeychain()
        fake.seed(account: "api-token", value: "old-token", accessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly, shared: false)
        fake.seed(account: "server-url", value: "https://baby.example.com", accessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly, shared: false)

        let loaded = KeychainStore.load(backend: fake.backend)
        XCTAssertEqual(loaded, ServerConfig(baseURL: URL(string: "https://baby.example.com")!, token: "old-token"))

        let upgraded = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String
        XCTAssertEqual(fake.accessible(account: "api-token", shared: true), upgraded)
        XCTAssertEqual(fake.accessible(account: "server-url", shared: true), upgraded)
        XCTAssertNil(fake.accessible(account: "api-token", shared: false))
        XCTAssertEqual(fake.updateCount, 0)
    }

    func testUnsignedFallbackUsesAfterFirstUnlockAccessibility() {
        let fake = FakeKeychain()
        fake.denySharedAccessGroup = true
        let config = ServerConfig(baseURL: URL(string: "https://baby.example.com")!, token: "sim-token")
        KeychainStore.save(config: config, backend: fake.backend)

        let expected = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String
        XCTAssertEqual(fake.accessible(account: "api-token", shared: false), expected)
        XCTAssertEqual(fake.accessible(account: "server-url", shared: false), expected)
        XCTAssertEqual(KeychainStore.load(backend: fake.backend), config)
    }

    func testAppSessionReloadsCredentialsAfterLockedLaunch() {
        var stored: ServerConfig? = nil
        var loadCount = 0
        let session = AppSession(loadCredentials: {
            loadCount += 1
            return stored
        })

        XCTAssertFalse(session.isAuthenticated)
        XCTAssertNil(session.config)
        XCTAssertNil(session.client)
        XCTAssertEqual(loadCount, 1)

        let config = ServerConfig(baseURL: URL(string: "https://baby.example.com")!, token: "tok")
        stored = config
        session.reloadFromKeychainIfNeeded()

        XCTAssertTrue(session.isAuthenticated)
        XCTAssertEqual(session.config, config)
        XCTAssertNotNil(session.client)
        XCTAssertEqual(loadCount, 2)

        // Already authenticated: subsequent calls do not hit Keychain again.
        session.reloadFromKeychainIfNeeded()
        XCTAssertEqual(loadCount, 2)
    }

    func testAppSessionReloadStaysUnauthenticatedWhenSignedOut() {
        let session = AppSession(loadCredentials: { nil })
        session.reloadFromKeychainIfNeeded()
        XCTAssertFalse(session.isAuthenticated)
        XCTAssertNil(session.config)
        XCTAssertNil(session.client)
    }

    /// Guard against `UIBackgroundModes` or the permitted task ID ever disappearing from the
    /// compiled app bundle (Xcode silently drops `INFOPLIST_KEY_UIBackgroundModes`).
    func testAppBundleDeclaresBackgroundRefreshCapability() {
        let modes = Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String] ?? []
        XCTAssertTrue(modes.contains("fetch"), "Info.plist must include UIBackgroundModes = [fetch]")

        let permitted = Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String] ?? []
        XCTAssertTrue(permitted.contains(BabyBuddyApp.refreshTaskID),
                      "Info.plist must declare \(BabyBuddyApp.refreshTaskID) in BGTaskSchedulerPermittedIdentifiers")
    }
}
