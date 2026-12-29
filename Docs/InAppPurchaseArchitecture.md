# In-App Purchase — Architecture

**Every feature in the app is free.** Purchases exist only so customers can leave an optional tip.
Buying one marks them a *supporter* — a thank-you state today, cosmetic perks (themes, alternate app
icons) later. Nothing is ever gated on it.

Three layers, each with one job. Dependencies point downward only; nothing lower knows about the UI.

```
        ┌───────────────────── UI (SwiftUI) ─────────────────────┐
        │ Supporter screen · SettingsView (Support section)      │
        └───────────────┬────────────────────────┬───────────────┘
                        │ reads / actions         │ fire events
                        ▼                         ▼
                 PurchaseManager  ──────────►  Analytics
             (RevenueCat + StoreKit) funnel     (TelemetryDeck)
```

## Layer contracts

- **Purchase logic — `PurchaseManager`** (`Sources/Purchases/PurchaseManager.swift`)
  `@MainActor @Observable`. Combines RevenueCat's `CustomerInfo` and verified StoreKit tip history
  into `isSupporter`. Exposes `start()`, `refresh()`, `tips`,
  `purchase(tier:source:)` / `purchase(package:source:)`, `restore()`, plus `offeringIdentifier` and
  `supporterConfig`. Reports tip events to Analytics. The UI picks a `TipTier` and renders
  `TipProduct` values (tier + localized price).

- **Remote config — `SupporterRemoteConfig`** (`Sources/Features/Supporter/`)
  Parses the serving offering's `metadata` under a single `supporterConfig` key into the supporter
  sheet's and the support nudges' knobs. Every field optional, every absent one falling back to the
  compiled defaults (which *are* `SupportNudgeManager`'s constants), and the day windows clamped to
  absolute floors. A build with no key, no offering, or no metadata behaves identically to having
  none of this — it is a tuning dial, not a dependency. Copy is selected by *name* from variants
  compiled into the app; metadata never carries display text.

- **Analytics** (`Sources/Analytics/Analytics.swift`)
  TelemetryDeck wrapper. Tip events fire from `PurchaseManager` (business layer); the UI only emits
  what it alone knows (`Supporter.sheetViewed`, `Supporter.tipAgainPressed`). Every signal from the
  sheet onward carries the `Analytics.SupporterSource` that opened it, so per-entry-point conversion
  is a single-signal query rather than a cross-signal join — which is why there is deliberately no
  `Nudge.converted` event. Params are coarse (tip tier / sheet state / offering name / error code) —
  never PII. `PurchaseManager` also hands RevenueCat the TelemetryDeck App ID + anonymous hashed user
  so RevenueCat's server-side webhook can correlate purchase events; client-side revenue signals are
  deliberately absent, since that would double-count.

- **UI** (`Sources/Features/…`)
  Reads `PurchaseManager` via `@Environment` only. No view constructs a manager (except `#Preview`s)
  and no view references a RevenueCat purchase API.

## The supporter model

- **Three consumable tips**, repeatable — a customer can tip as many times as they like:

  | Tier     | Product ID                            | Price  | Package identifier |
  |----------|---------------------------------------|--------|--------------------|
  | `small`  | `com.kurtisguy.BabyBuddy.tip.small`   | $4.99  | `tip.small`        |
  | `medium` | `com.kurtisguy.BabyBuddy.tip.medium`  | $9.99  | `tip.medium`       |
  | `large`  | `com.kurtisguy.BabyBuddy.tip.large`   | $19.99 | `tip.large`        |

- All three tips attach to RevenueCat's **`supporter`** entitlement. Tips have no expiration.
- Tiers are resolved from the offering **by package identifier** (falling back to the product id's
  suffix) — never by position in `availablePackages`, whose order is dashboard-configurable.

## Recognizing earlier tips

RevenueCat handles purchases and restores on every supported iOS version. An active `supporter`
entitlement or a recorded non-subscription purchase counts. On iOS 17, this is the only check.

On iOS 18 and later, the app also checks StoreKit history at launch and when someone taps
**Restore Purchases**. A supporter who reinstalls or switches devices can use the same App Store
account to recover their status even if RevenueCat sees a new customer.

The app target in `project.yml` sets
[`SKIncludeConsumableInAppPurchaseHistory`](https://developer.apple.com/documentation/bundleresources/information-property-list/skincludeconsumableinapppurchasehistory)
so [`Transaction.all`](https://developer.apple.com/documentation/storekit/transaction/all) includes
finished tips. A single verified consumable with an exact product ID from the table and no
revocation date qualifies. A refund or revocation of one tip leaves other tips valid, even at the
same tier. Each completed check replaces the previous StoreKit result. A tip from either source
is enough, so an empty history cannot remove a supporter status that RevenueCat still confirms.

At launch the two checks run independently. **Restore Purchases** checks history, then asks
RevenueCat to restore. If neither finds a tip and the customer hasn't cancelled, the app requests
an [App Store sync](https://developer.apple.com/documentation/storekit/appstore/sync()) and checks
history again. Only this last step can request a StoreKit sign-in through `AppStore.sync()`.

The history check only answers whether the customer has tipped. It never delivers anything,
finishes a transaction, reports a new purchase, or sends transaction details to analytics.
RevenueCat still handles the purchase lifecycle. The app shares the resulting status with the
widget and App Intents through `SharedDefaults.isSupporter` in the App Group.

## Invariants (enforced by review / tests)

1. `import RevenueCat` appears only in `PurchaseManager.swift`. No feature view names a RevenueCat
   type — `SupporterSheet` renders tips from `PurchaseManager.tips` (plain `TipProduct` values).
2. Managers are constructed once, at the composition root (`BabyBuddyApp`), and injected with
   `.environment(...)`; everything else reads them from the environment.
3. **Nothing is gated.** `isSupporter` is display-only (a thank-you state, later cosmetics); it must
   never decide whether a feature works.
4. Builds without a RevenueCat key, demo mode (`BB_DEMO`), and UI tests (`BB_UITEST`) skip both
   purchase services. `BB_SUPPORTER` and the debug override can still simulate supporter status.

See `Docs/InAppPurchaseTesting.md` for the test matrix.
