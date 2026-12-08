import XCTest
@testable import BabyBuddy

/// Covers ``SupporterRemoteConfig`` — the parsing of RevenueCat offering metadata into the supporter
/// sheet's and the support nudges' knobs.
///
/// Two things are being defended here, and they pull in opposite directions:
///
/// 1. **Nothing is required.** A build with no key, no offering, no metadata, or a malformed blob has
///    to behave *exactly* as the app did before any of this existed. That is the whole premise —
///    this is a tuning dial, not a dependency — so "absent → compiled defaults" is asserted field by
///    field rather than in aggregate.
/// 2. **Nothing typed in a dashboard can make the app nag.** The floors are the respectful-ask
///    promise expressed as numbers the client enforces instead of trusts, so every one of them is
///    tested from below.
final class SupporterRemoteConfigTests: XCTestCase {

    /// Wrap a config body in the top-level key the parser looks under.
    private func metadata(_ body: [String: Any]) -> [String: Any] {
        [SupporterRemoteConfig.metadataKey: body]
    }

    // MARK: - Absent → compiled defaults

    /// The premise of the whole feature: no metadata reachable, in any of the ways that can happen,
    /// and the app runs the policy it shipped with.
    func testAbsentMetadataYieldsTheCompiledDefaults() {
        XCTAssertEqual(SupporterRemoteConfig(metadata: nil), .defaults, "no offering at all")
        XCTAssertEqual(SupporterRemoteConfig(metadata: [:]), .defaults, "an offering with no metadata")
        XCTAssertEqual(SupporterRemoteConfig(metadata: ["somethingElse": 1]), .defaults,
                       "metadata that is about something else entirely")
        XCTAssertEqual(SupporterRemoteConfig(metadata: metadata([:])), .defaults,
                       "our key present but empty")
    }

    // MARK: - Partial → merge

    /// JSON from a dashboard field arrives however whoever typed it left it. Numbers bridged as
    /// `NSNumber` and numbers typed as strings must both work, or a config silently half-applies.
    func testNumbersParseWhetherBridgedOrTyped() {
        let bridged = SupporterRemoteConfig(metadata: metadata(["firstAskDay": NSNumber(value: 12)]))
        XCTAssertEqual(bridged.firstAskDay, 12)

        let stringly = SupporterRemoteConfig(metadata: metadata(["firstAskDay": "12",
                                                                "nudgesEnabled": "false"]))
        XCTAssertEqual(stringly.firstAskDay, 12)
        XCTAssertFalse(stringly.nudgesEnabled)
    }

    // MARK: - Invalid → default

    /// A wrong type keeps the compiled value rather than zeroing the field, which is the failure
    /// mode that would actually hurt: `firstAskDay = 0` is an app that asks on day one.
    func testWrongTypesKeepTheDefaults() {
        let config = SupporterRemoteConfig(metadata: metadata([
            "firstAskDay": "not a number",
            "milestones": "50,100",
            "defaultTier": "enormous",
            "copyVariant": "shakespearean",
            "minLoggedEntries": [1, 2],
        ]))
        XCTAssertEqual(config, .defaults)
    }

    /// Counts that are zero or negative are nonsense rather than policy, so they keep the default.
    /// `maxDismissals: 0` would retire the popups before a single ask; `minLoggedEntries: 0` would
    /// drop the "has this app done anything for you yet?" gate entirely.
    func testNonPositiveCountsKeepTheDefaults() {
        for value in [0, -5] {
            let config = SupporterRemoteConfig(metadata: metadata([
                "minLoggedEntries": value, "maxDismissals": value,
            ]))
            XCTAssertEqual(config.minLoggedEntries, SupporterRemoteConfig.defaults.minLoggedEntries)
            XCTAssertEqual(config.maxDismissals, SupporterRemoteConfig.defaults.maxDismissals)
        }
    }

    // MARK: - Out of bounds → clamped to the floors

    /// The heart of it: every day-window floor, approached from below and from absurdity.
    func testDayWindowsAreClampedToTheirFloors() {
        for value in [1, 0, -100] {
            let config = SupporterRemoteConfig(metadata: metadata([
                "firstAskDay": value,
                "capDays": value,
                "snoozeDays": value,
                "bannerCapDays": value,
            ]))
            XCTAssertEqual(config.firstAskDay, SupporterRemoteConfig.Floor.firstAskDay)
            XCTAssertEqual(config.capDays, SupporterRemoteConfig.Floor.capDays)
            XCTAssertEqual(config.snoozeDays, SupporterRemoteConfig.Floor.snoozeDays)
            XCTAssertEqual(config.bannerCapDays, SupporterRemoteConfig.Floor.bannerCapDays)
        }
    }

    // MARK: - Milestones

    func testMilestonesMustBeStrictlyAscending() {
        for bad in [[100, 50], [50, 50, 100], [50, 100, 90]] {
            XCTAssertEqual(SupporterRemoteConfig(metadata: metadata(["milestones": bad])).milestones,
                           SupporterRemoteConfig.defaults.milestones,
                           "\(bad) is not strictly ascending and must be rejected wholesale")
        }
    }

    /// An empty list is a legitimate instruction — "no milestone asks" — and is quieter than the
    /// default, so unlike every other malformed case it is honoured rather than replaced.
    func testEmptyMilestoneListIsHonoured() {
        XCTAssertEqual(SupporterRemoteConfig(metadata: metadata(["milestones": [Int]()])).milestones, [])
    }

    // MARK: - The kill switch

    /// `nudgesEnabled: false` is the one field that overrides the others outright, and it can only
    /// ever quiet the app. Everything else stays parsed, so flipping it back restores the tuning.
    func testKillSwitchDisablesNudgesWithoutDiscardingTheRestOfTheConfig() {
        let config = SupporterRemoteConfig(metadata: metadata([
            "nudgesEnabled": false, "firstAskDay": 14, "defaultTier": "small",
        ]))
        XCTAssertFalse(config.nudgesEnabled)
        XCTAssertEqual(config.firstAskDay, 14)
        XCTAssertEqual(config.defaultTier, .small)
    }
}
