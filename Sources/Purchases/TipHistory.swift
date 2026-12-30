import Foundation
import StoreKit

/// Read-only access to the App Store account's tips. RevenueCat handles purchase processing.
///
/// Finished consumables only appear in `Transaction.all` on iOS 18 and later, and only because
/// `SKIncludeConsumableInAppPurchaseHistory` is set in `project.yml`.
enum TipHistory {
    /// Returns `nil` before iOS 18 or when cancellation interrupts the search.
    static func containsTip() async -> Bool? {
        guard #available(iOS 18.0, *) else { return nil }
        for await result in Transaction.all {
            // Ignore anything StoreKit couldn't verify.
            guard case .verified(let transaction) = result else { continue }
            if isTip(productID: transaction.productID, productType: transaction.productType,
                     revocationDate: transaction.revocationDate) {
                return true
            }
        }
        // Cancellation ends the sequence early, which must not read as "no tips".
        return Task.isCancelled ? nil : false
    }

    /// The rule for one verified transaction. A refund only disqualifies the tip it refunded.
    static func isTip(productID: String, productType: Product.ProductType, revocationDate: Date?) -> Bool {
        productType == .consumable && revocationDate == nil
            && TipTier.allCases.contains { $0.productIdentifier == productID }
    }

    /// Fetches the account's history from the App Store. Shows a sign-in prompt, so call it only from
    /// Restore Purchases. Does nothing before iOS 18, where the history can't show a finished tip.
    static func sync() async throws {
        guard #available(iOS 18.0, *) else { return }
        try await AppStore.sync()
    }
}
