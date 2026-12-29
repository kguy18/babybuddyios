import XCTest
import RevenueCat
import enum StoreKit.StoreKitError
@testable import BabyBuddy

/// Exercises supporter status and restoration without contacting either store.
/// See `Docs/InAppPurchaseTesting.md` for the live StoreKit and RevenueCat checks.
@MainActor
final class PurchaseManagerTests: XCTestCase {

    #if DEBUG
    private var savedDebugOverride = PurchaseManager.DebugSupporterOverride.store

    /// The DEBUG "Supporter mode" override persists in `UserDefaults`, and these tests are hosted by
    /// the app — so they share its defaults. Without this, a developer who left it forced on in the
    /// simulator would fail every assertion about the default (non-supporter) state. Neutralize it
    /// for the duration and put it back afterwards, so running tests doesn't silently change their
    /// setting either.
    override func setUp() async throws {
        savedDebugOverride = PurchaseManager().debugSupporterOverride
        PurchaseManager().setDebugSupporter(.store)
    }

    override func tearDown() async throws {
        PurchaseManager().setDebugSupporter(savedDebugOverride)
    }

    #endif

    /// Every tier must be an equally safe no-op.
    func testPurchaseTierWhenUnconfiguredIsSafeNoOp() async {
        let manager = PurchaseManager()
        for tier in TipTier.allCases {
            // must not touch Purchases.shared / crash
            let result = await manager.purchase(tier: tier, source: .settings)
            XCTAssertFalse(result, "\(tier) should be a no-op when unconfigured")
            XCTAssertFalse(manager.isSupporter)
            XCTAssertFalse(manager.isLoading)
        }
    }

    /// Without a key, a restore must not read the App Store account either.
    func testRestoreWhenUnconfiguredReadsNothing() async {
        var reads = 0
        let manager = PurchaseManager { reads += 1; return true }
        let restored = await manager.restore()
        XCTAssertFalse(restored)
        XCTAssertFalse(manager.isSupporter)
        XCTAssertFalse(manager.isLoading)
        XCTAssertNil(manager.errorMessage)
        XCTAssertEqual(reads, 0)
    }

    // MARK: - The supporter rule

    /// An active `supporter` entitlement is the intended signal.
    func testIsSupporterWhenEntitlementIsActive() {
        let info = Self.customerInfo(entitlements: [
            PurchaseManager.entitlementID: Self.entitlement(isActive: true)
        ])
        XCTAssertTrue(PurchaseManager.isSupporter(from: info))
    }

    /// An entitlement that has lapsed (or one we don't read) must not grant supporter status.
    func testIsSupporterWhenEntitlementIsInactiveOrUnrelated() {
        let expired = Self.customerInfo(entitlements: [
            PurchaseManager.entitlementID: Self.entitlement(isActive: false)
        ])
        XCTAssertFalse(PurchaseManager.isSupporter(from: expired))

        let other = Self.customerInfo(entitlements: [
            "something-else": Self.entitlement(isActive: true)
        ])
        XCTAssertFalse(PurchaseManager.isSupporter(from: other))
    }

    /// Belt and braces: a tip recorded as a non-subscription purchase counts even when the dashboard
    /// hasn't attached the product to the entitlement, so a misconfiguration can't strand a tipper.
    func testIsSupporterWhenNonSubscriptionPurchaseExistsWithNoEntitlement() throws {
        let info = try Self.customerInfoWithTip(productID: "com.kurtisguy.BabyBuddy.tip.small")
        XCTAssertTrue(info.entitlements.all.isEmpty, "fixture should carry no entitlement")
        XCTAssertFalse(info.nonSubscriptions.isEmpty, "fixture should carry the tip")
        XCTAssertTrue(PurchaseManager.isSupporter(from: info))
    }

    /// A purchase call that throws is still a success if RevenueCat learned of a first tip during it.
    /// A repeat tip proves nothing, so its failure must be reported.
    func testOnlyAFirstTipProvesAFailedPurchaseWentThrough() throws {
        let none = Self.noTips()
        let tip = try Self.customerInfoWithTip(productID: "com.kurtisguy.BabyBuddy.tip.small")
        XCTAssertTrue(PurchaseManager.becameSupporter(from: nil, to: tip))
        XCTAssertTrue(PurchaseManager.becameSupporter(from: none, to: tip))
        XCTAssertFalse(PurchaseManager.becameSupporter(from: tip, to: tip))
        XCTAssertFalse(PurchaseManager.becameSupporter(from: none, to: none))
        XCTAssertFalse(PurchaseManager.becameSupporter(from: none, to: nil))
    }

    // MARK: - Tip history

    private static let tipIDs = [
        "com.kurtisguy.BabyBuddy.tip.small",
        "com.kurtisguy.BabyBuddy.tip.medium",
        "com.kurtisguy.BabyBuddy.tip.large"
    ]

    /// The IDs are spelled out because they must match App Store Connect.
    func testExactlyTheThreeTipProductsCount() {
        XCTAssertEqual(TipTier.allCases.map(\.productIdentifier), Self.tipIDs)
        for id in Self.tipIDs {
            XCTAssertTrue(TipHistory.isTip(productID: id, productType: .consumable, revocationDate: nil), id)
        }
        for id in ["com.kurtisguy.BabyBuddy.tip.huge", "com.kurtisguy.BabyBuddy.tip.small.old",
                   "com.example.tip.small", "tip.small", ""] {
            XCTAssertFalse(TipHistory.isTip(productID: id, productType: .consumable, revocationDate: nil), id)
        }
    }

    func testOtherProductTypesDoNotCount() {
        XCTAssertFalse(TipHistory.isTip(productID: Self.tipIDs[0], productType: .nonConsumable, revocationDate: nil))
        XCTAssertFalse(TipHistory.isTip(productID: Self.tipIDs[0], productType: .nonRenewable, revocationDate: nil))
        XCTAssertFalse(TipHistory.isTip(productID: Self.tipIDs[0], productType: .autoRenewable, revocationDate: nil))
    }

    /// Tips repeat, so a refund disqualifies its own transaction and not another at the same tier.
    func testRefundOnlyDisqualifiesTheTipItRefunded() {
        func counts(_ revocationDates: [Date?]) -> Bool {
            revocationDates.contains {
                TipHistory.isTip(productID: Self.tipIDs[0], productType: .consumable, revocationDate: $0)
            }
        }
        XCTAssertFalse(counts([Self.referenceDate]))
        XCTAssertFalse(counts([Self.referenceDate, Self.referenceDate]))
        XCTAssertTrue(counts([Self.referenceDate, nil]))
        XCTAssertTrue(counts([nil, nil]))
    }

    /// StoreKit leaves finished tips out of the history without this key, and says nothing about it.
    func testAppAsksStoreKitToKeepFinishedTips() {
        XCTAssertEqual(
            Bundle.main.object(forInfoDictionaryKey: "SKIncludeConsumableInAppPurchaseHistory") as? Bool, true)
    }

    // MARK: - Combining the two sources

    /// Neither source's "no" may erase the other's "yes", whichever answers first.
    func testEitherSourceIsEnoughInEitherOrder() async throws {
        let tip = try Self.customerInfoWithTip(productID: Self.tipIDs[0])
        for (inHistory, info) in [(true, Self.noTips()), (false, tip)] {
            let historyFirst = PurchaseManager { inHistory }
            await historyFirst.refreshTipHistory()
            historyFirst.apply(info)
            XCTAssertTrue(historyFirst.isSupporter, "history first, tip in history: \(inHistory)")

            let revenueCatFirst = PurchaseManager { inHistory }
            revenueCatFirst.apply(info)
            await revenueCatFirst.refreshTipHistory()
            XCTAssertTrue(revenueCatFirst.isSupporter, "RevenueCat first, tip in history: \(inHistory)")
        }
    }

    /// A refund or account change clears an earlier answer. An inconclusive read keeps it.
    func testLaterHistoryReadReplacesTheAnswerUnlessInconclusive() async {
        var answers: [Bool?] = [true, nil, false]
        let manager = PurchaseManager { answers.removeFirst() }
        await manager.refreshTipHistory()
        XCTAssertTrue(manager.isSupporter)
        await manager.refreshTipHistory()
        XCTAssertTrue(manager.isSupporter, "an inconclusive read says nothing")
        await manager.refreshTipHistory()
        XCTAssertFalse(manager.isSupporter)
    }

    func testSlowOlderHistoryReadCannotOverwriteANewerAnswer() async {
        /// Supporter status after a second read starts and finishes while the first is still out.
        func status(older: Bool?, newer: Bool?) async -> Bool {
            var reads = 0
            var manager: PurchaseManager!
            defer { manager = nil }
            manager = PurchaseManager {
                reads += 1
                guard reads == 1 else { return newer }
                await manager.refreshTipHistory()
                return older
            }
            await manager.refreshTipHistory()
            return manager.isSupporter
        }
        let staleTip = await status(older: true, newer: false)
        XCTAssertFalse(staleTip)
        let staleNothing = await status(older: false, newer: true)
        XCTAssertTrue(staleNothing)
        let newerInconclusive = await status(older: true, newer: nil)
        XCTAssertTrue(newerInconclusive, "a read that couldn't answer must not discard one that did")
    }

    /// The widgets read the status through the App Group, so it has to follow history both ways.
    func testHistoryStatusReachesTheAppGroup() async {
        var answers: [Bool?] = [true, false]
        let manager = PurchaseManager { answers.removeFirst() }
        XCTAssertFalse(SharedDefaults.isSupporter)
        await manager.refreshTipHistory()
        XCTAssertTrue(SharedDefaults.isSupporter)
        await manager.refreshTipHistory()
        XCTAssertFalse(SharedDefaults.isSupporter)
    }

    #if DEBUG
    func testForcedOffOutranksATipInHistory() async {
        let manager = PurchaseManager { true }
        manager.setDebugSupporter(.off)
        await manager.refreshTipHistory()
        XCTAssertFalse(manager.isSupporter)
        XCTAssertFalse(SharedDefaults.isSupporter)
        manager.setDebugSupporter(.store)
        XCTAssertTrue(manager.isSupporter)
    }

    /// Recognizing an old tip is neither a sale nor a new supporter.
    func testTipInHistoryReportsNoNewTip() async throws {
        let recorder = SignalRecorder()
        defer { recorder.stop() }
        let manager = PurchaseManager { true }
        manager.apply(Self.noTips())
        await manager.refreshTipHistory()
        manager.apply(try Self.customerInfoWithTip(productID: Self.tipIDs[0]))
        XCTAssertTrue(manager.isSupporter)
        XCTAssertFalse(recorder.names.contains("Supporter.activated"))
        XCTAssertFalse(recorder.names.contains("Tip.purchased"))
    }

    // MARK: - Restore

    /// What one restore left behind. `signIns` counts App Store syncs, each of which can prompt.
    private struct RestoreOutcome: Equatable {
        var isSupporter: Bool
        var message: String?
        var reported: String?
        var signIns: Int
    }

    private func restore(
        history: Bool?, revenueCat: Result<CustomerInfo, Error>,
        sync: Result<Void, Error> = .success(()), historyAfterSync: Bool? = false
    ) async -> RestoreOutcome {
        let recorder = SignalRecorder()
        defer { recorder.stop() }
        var signIns = 0
        let manager = PurchaseManager { signIns == 0 ? history : historyAfterSync }
        let restored = await manager.restore(
            customerInfo: { try revenueCat.get() },
            syncHistory: {
                signIns += 1
                try sync.get()
            }
        )
        XCTAssertEqual(restored, manager.isSupporter)
        XCTAssertFalse(manager.isLoading)
        return RestoreOutcome(isSupporter: restored, message: manager.errorMessage,
                              reported: recorder.parameters("Purchase.restored")?["result"], signIns: signIns)
    }

    /// One source finding a tip is a success without a sign-in, even when the other failed.
    func testRestoreFromOneSourceNeedsNoSignIn() async throws {
        let success = RestoreOutcome(isSupporter: true, reported: "activated", signIns: 0)
        let fromHistory = await restore(history: true, revenueCat: .failure(Self.publicError(.networkError)))
        XCTAssertEqual(fromHistory, success)

        let tip = try Self.customerInfoWithTip(productID: Self.tipIDs[0])
        for history in [false, nil] as [Bool?] {
            let fromRevenueCat = await restore(history: history, revenueCat: .success(tip))
            XCTAssertEqual(fromRevenueCat, success)
        }
    }

    /// When neither knows of a tip, the App Store sync can still turn one up.
    func testRestoreSyncsWhenNeitherSourceKnowsOfATip() async {
        let success = RestoreOutcome(isSupporter: true, reported: "activated", signIns: 1)
        let found = await restore(history: false, revenueCat: .success(Self.noTips()), historyAfterSync: true)
        XCTAssertEqual(found, success)
        let foundDespiteFailure = await restore(
            history: false, revenueCat: .failure(Self.publicError(.networkError)), historyAfterSync: true)
        XCTAssertEqual(foundDespiteFailure, success)

        let nothing = await restore(history: false, revenueCat: .success(Self.noTips()))
        XCTAssertEqual(nothing, RestoreOutcome(isSupporter: false, reported: "nothing", signIns: 1))
    }

    /// "Nothing found" would be wrong when a source never answered, so its error is shown.
    func testRestoreReportsAFailureWhenNoTipIsFound() async {
        let refused = Self.publicError(.purchaseNotAllowedError)
        let offline = StoreKitError.networkError(URLError(.notConnectedToInternet))
        let refusedOutcome = RestoreOutcome(
            isSupporter: false, message: PurchaseManager.userMessage(for: refused), reported: "failed", signIns: 1)

        let revenueCatFailed = await restore(history: false, revenueCat: .failure(refused))
        XCTAssertEqual(revenueCatFailed, refusedOutcome)
        let bothFailed = await restore(history: false, revenueCat: .failure(refused), sync: .failure(offline))
        XCTAssertEqual(bothFailed, refusedOutcome)

        let syncFailed = await restore(history: false, revenueCat: .success(Self.noTips()), sync: .failure(offline))
        XCTAssertEqual(syncFailed, RestoreOutcome(
            isSupporter: false, message: PurchaseManager.userMessage(for: Self.publicError(.networkError)),
            reported: "failed", signIns: 1))
    }

    /// Backing out of a store prompt shows no error, reports nothing, and isn't followed by another.
    func testCancelledRestoreIsSilent() async {
        for cancellation in [Self.publicError(.purchaseCancelledError), StoreKitError.userCancelled,
                             CancellationError()] as [Error] {
            let atRevenueCat = await restore(history: false, revenueCat: .failure(cancellation))
            XCTAssertEqual(atRevenueCat, RestoreOutcome(isSupporter: false, signIns: 0), "\(cancellation)")
            let atSync = await restore(history: false, revenueCat: .failure(Self.publicError(.networkError)),
                                       sync: .failure(cancellation))
            XCTAssertEqual(atSync, RestoreOutcome(isSupporter: false, signIns: 1), "\(cancellation)")
        }
    }

    func testSuccessfulRetryClearsTheRestoreError() async throws {
        let manager = PurchaseManager { false }
        _ = await manager.restore(customerInfo: { throw Self.publicError(.networkError) }, syncHistory: {})
        XCTAssertNotNil(manager.errorMessage)
        let tip = try Self.customerInfoWithTip(productID: Self.tipIDs[0])
        let restored = await manager.restore(customerInfo: { tip }, syncHistory: {})
        XCTAssertTrue(restored)
        XCTAssertNil(manager.errorMessage)
    }
    #endif

    /// The buttons stay disabled until the last of two overlapping requests ends.
    func testLoadingOutlastsAnOverlappingRequest() async {
        let manager = PurchaseManager { true }
        _ = await manager.restore(customerInfo: {
            _ = await manager.restore(customerInfo: { Self.noTips() }, syncHistory: {})
            XCTAssertTrue(manager.isLoading)
            return Self.noTips()
        }, syncHistory: {})
        XCTAssertFalse(manager.isLoading)
    }

    // MARK: - Error messages

    /// Every code the SDK can throw must map to customer-readable copy: no Foundation placeholder, no
    /// RevenueCat internals, no documentation links. Covers codes added by future SDK versions too,
    /// since it walks `ErrorCode.allCases`.
    func testMessageForEveryErrorCodeIsPresentableToACustomer() {
        for code in ErrorCode.allCases {
            let message = PurchaseManager.userMessage(for: Self.publicError(code))
            XCTAssertFalse(message.isEmpty, "\(code) produced an empty message")
            XCTAssertFalse(
                message.contains("RevenueCat") || message.contains("couldn't be completed"),
                "\(code) leaked Foundation's placeholder: \(message)"
            )
            XCTAssertFalse(
                message.localizedCaseInsensitiveContains("rev.cat")
                    || message.contains("http")
                    || message.contains("API key")
                    || message.contains("dashboard"),
                "\(code) leaked developer-facing detail: \(message)"
            )
            XCTAssertTrue(message.hasSuffix("."), "\(code) should read as a sentence: \(message)")
        }
    }

    // MARK: - Fixtures

    /// A stand-in for what RevenueCat actually throws. `Purchases.offerings()` surfaces
    /// `result.error?.asPublicError`, and `PurchasesError.asPublicError` builds exactly this:
    /// `NSError(domain: ErrorCode.errorDomain, code: <code>, userInfo:)` with the code's description
    /// plus the internal message under `NSLocalizedDescriptionKey`. The message used here is the real
    /// one the SDK emits for this app's symptom (an offering whose products don't resolve), so the
    /// test exercises the true bridging behaviour rather than a synthetic error.
    private static func publicError(_ code: ErrorCode) -> Error {
        let internalMessage = """
        You have configured the SDK with an App Store API key, but there are no App Store products \
        registered in the RevenueCat dashboard for your offerings. \
        More information: https://rev.cat/why-are-offerings-empty
        """
        return NSError(
            domain: ErrorCode.errorDomain,
            code: code.rawValue,
            userInfo: [
                NSLocalizedDescriptionKey: "\(code.description) \(internalMessage)",
                "readable_error_code": code.description
            ]
        )
    }

    private static let referenceDate = Date(timeIntervalSince1970: 1_700_000_000)

    /// Built with RevenueCat's public unit-testing initializers — no wire format involved.
    private static func customerInfo(entitlements: [String: EntitlementInfo]) -> CustomerInfo {
        CustomerInfo(
            entitlements: EntitlementInfos(entitlements: entitlements),
            requestDate: referenceDate,
            firstSeen: referenceDate,
            originalAppUserId: "test-user"
        )
    }

    private static func noTips() -> CustomerInfo { customerInfo(entitlements: [:]) }

    private static func entitlement(isActive: Bool) -> EntitlementInfo {
        EntitlementInfo(
            identifier: PurchaseManager.entitlementID,
            isActive: isActive,
            willRenew: false,
            periodType: .normal,
            store: .appStore,
            productIdentifier: "com.kurtisguy.BabyBuddy.tip.medium",
            isSandbox: true,
            ownershipType: .purchased
        )
    }

    /// A customer whose only purchase is a consumable tip, and who has **no** entitlements.
    ///
    /// Decoded from a backend payload because RevenueCat's public test initializer above can only
    /// populate entitlements — `nonSubscriptions` has no public constructor. `CustomerInfo` is
    /// `Codable`, so this decodes the same shape the SDK receives from the server; the decoder is
    /// configured to match (snake-case keys, ISO-8601 dates).
    private static func customerInfoWithTip(productID: String) throws -> CustomerInfo {
        let json = """
        {
          "request_date": "2023-11-14T22:13:20Z",
          "subscriber": {
            "original_app_user_id": "test-user",
            "first_seen": "2023-11-14T22:13:20Z",
            "management_url": null,
            "subscriptions": {},
            "entitlements": {},
            "non_subscriptions": {
              "\(productID)": [
                {
                  "id": "test-transaction",
                  "store_transaction_id": "2000000000000001",
                  "purchase_date": "2023-11-14T22:13:20Z",
                  "original_purchase_date": "2023-11-14T22:13:20Z",
                  "store": "app_store",
                  "is_sandbox": true
                }
              ]
            }
          }
        }
        """
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(CustomerInfo.self, from: Data(json.utf8))
    }
}
