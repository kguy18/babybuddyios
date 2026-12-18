import XCTest
import RevenueCat
@testable import BabyBuddy

/// Covers the two halves of ``PurchaseManager`` that *can* be tested without live StoreKit:
///
/// 1. **Resilience when purchases are not configured** — the state a build is in before `start()`
///    runs, when no API key is present (open-source/clone builds), in demo mode, and effectively
///    when launched offline before the SDK has any cached customer info. Every entry point must be
///    a safe, non-crashing no-op that never touches `Purchases.shared`.
/// 2. **The supporter rule** — ``PurchaseManager/isSupporter(from:)``, the pure derivation of
///    supporter status from a `CustomerInfo` snapshot.
///
/// The purchase/restore/refresh flows themselves run against RevenueCat's `Purchases.shared`
/// singleton, which cannot be mocked in a unit test (it would require live StoreKit + network).
/// Those paths — a successful tip, a restore, RevenueCat errors, and network timeouts — are covered
/// by the manual procedures in `Docs/InAppPurchaseTesting.md`.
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

    // MARK: - Tip-funnel attribution

    #if DEBUG

    #endif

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
