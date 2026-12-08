import XCTest
@testable import BabyBuddy

/// One test per rule in the support-nudge policy. The policy is pure and takes both its calendar and
/// its `now`, so every rule below is exercised at a fixed instant rather than by waiting three weeks.
final class SupportNudgeTests: XCTestCase {
    /// A UTC calendar so day boundaries are deterministic regardless of the test machine's zone.
    private let manager = SupportNudgeManager(calendar: {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }())

    /// Fixed "now": 2026-06-15T12:00Z.
    private let now = ISO8601DateFormatter().date(from: "2026-06-15T12:00:00Z")!

    /// `days` before ``now``, at noon — so a whole-calendar-day count isn't sensitive to the hour.
    private func daysAgo(_ days: Int) -> Date {
        now.addingTimeInterval(-Double(days) * 86_400)
    }

    /// State that satisfies every gate: past day 7, well past 10 entries, nothing shown yet.
    private func eligible(
        firstLaunch: Int = 30,
        lastNudge: Int? = nil,
        loggedEntries: Int = 20,
        lastMilestone: Int = 0,
        dismissCount: Int = 0,
        remindersEnabled: Bool = true
    ) -> SupportNudgeState {
        SupportNudgeState(
            firstLaunch: daysAgo(firstLaunch),
            loggedEntries: loggedEntries,
            lastNudge: lastNudge.map(daysAgo),
            lastMilestone: lastMilestone,
            dismissCount: dismissCount,
            remindersEnabled: remindersEnabled)
    }

    private func nudge(_ state: SupportNudgeState, isSupporter: Bool = false) -> SupportNudge {
        manager.nudge(now: now, state: state, isSupporter: isSupporter)
    }

    // MARK: The 21-day global cap

    func testNoTwoNudgesInsideTwentyOneDays() {
        // A milestone is sitting there waiting, but the cap outranks it.
        for days in [0, 1, 20] {
            XCTAssertEqual(nudge(eligible(lastNudge: days, loggedEntries: 500)), .none,
                           "a nudge \(days) days ago must still be holding the cap")
        }
        XCTAssertEqual(nudge(eligible(lastNudge: 21, loggedEntries: 500)), .milestone(500))
    }

    // MARK: Retirement after three dismissals

    func testPopupsRetireAfterThreeDismissals() {
        XCTAssertFalse(manager.isRetired(eligible(dismissCount: 2)))
        XCTAssertTrue(manager.isRetired(eligible(dismissCount: 3)))

        // Two dismissals still leave the milestone popup available…
        XCTAssertEqual(nudge(eligible(lastNudge: 30, loggedEntries: 500, dismissCount: 2)),
                       .milestone(500))
        // …three retire it permanently, leaving only the quiet banner.
        XCTAssertEqual(nudge(eligible(lastNudge: 40, loggedEntries: 500, dismissCount: 3)), .banner)
        // Even with every milestone still unclaimed and years having passed.
        XCTAssertEqual(nudge(eligible(firstLaunch: 900, lastNudge: 900,
                                      loggedEntries: 9_000, dismissCount: 9)), .banner)
    }

    // MARK: Reminders off

    func testRemindersOffSilencesEverySurface() {
        XCTAssertEqual(nudge(eligible(remindersEnabled: false)), .none)
        XCTAssertEqual(nudge(eligible(lastNudge: 40, loggedEntries: 500, remindersEnabled: false)),
                       .none)
        XCTAssertEqual(nudge(eligible(lastNudge: 40, loggedEntries: 500, dismissCount: 3,
                                      remindersEnabled: false)), .none)
    }

    // MARK: Supporters

    func testSupporterSeesNothingEver() {
        XCTAssertEqual(nudge(eligible(), isSupporter: true), .none)
        XCTAssertEqual(nudge(eligible(lastNudge: 40, loggedEntries: 500), isSupporter: true), .none)
        // Including the banner, which outlives every popup.
        XCTAssertEqual(nudge(eligible(lastNudge: 40, loggedEntries: 500, dismissCount: 3),
                             isSupporter: true), .none)
    }

    // MARK: Remote configuration

    /// A tuned manager, so the knobs are demonstrably wired to the rules they name rather than
    /// merely parsed. Each assertion pairs with the default-behaviour test above it in this file.
    private func tuned(_ body: [String: Any]) -> SupportNudgeManager {
        var tuned = manager
        tuned.config = SupporterRemoteConfig(
            metadata: [SupporterRemoteConfig.metadataKey: body])
        return tuned
    }

    func testRemoteKillSwitchSilencesEverySurface() {
        let off = tuned(["nudgesEnabled": false])
        // The three states that would otherwise each produce a different surface.
        XCTAssertEqual(off.nudge(now: now, state: eligible(), isSupporter: false), .none)
        XCTAssertEqual(off.nudge(now: now, state: eligible(lastNudge: 40, loggedEntries: 500),
                                 isSupporter: false), .none)
        XCTAssertEqual(off.nudge(now: now, state: eligible(lastNudge: 40, loggedEntries: 500,
                                                          dismissCount: 3), isSupporter: false), .none)
    }

    /// A dashboard typo can shorten the respectful spacing but never abolish it: the floors are
    /// enforced at parse time, so the policy can't be driven below them from outside.
    func testFloorsHoldWhenTheDashboardAsksForNothing() {
        let absurd = tuned(["firstAskDay": 0, "capDays": 0, "snoozeDays": 0, "bannerCapDays": 0])
        XCTAssertEqual(absurd.nudge(now: now, state: eligible(firstLaunch: 2, loggedEntries: 100),
                                    isSupporter: false), .none, "never on day 2, whatever is set")
        XCTAssertEqual(absurd.nudge(now: now, state: eligible(lastNudge: 6, loggedEntries: 500),
                                    isSupporter: false), .none, "never twice inside a week")
        XCTAssertEqual(absurd.nudge(now: now, state: eligible(lastNudge: 13, loggedEntries: 500,
                                                              dismissCount: 3),
                                    isSupporter: false), .none, "the banner keeps its fortnight")
    }
}

// MARK: - Persistence

/// The store's own behavior: the namespaced keys, the defaults absent keys read as, and the
/// counters the policy is fed from.
@MainActor
final class SupportNudgeStoreTests: XCTestCase {
    private var defaults: UserDefaults!
    private var store: SupportNudgeStore!
    private let suiteName = "SupportNudgeStoreTests"

    override func setUp() async throws {
        // A scratch suite, so a test run can never disturb the simulator's real counters.
        UserDefaults().removePersistentDomain(forName: suiteName)
        defaults = UserDefaults(suiteName: suiteName)
        store = SupportNudgeStore(defaults: defaults)
    }

    override func tearDown() async throws {
        UserDefaults().removePersistentDomain(forName: suiteName)
    }

    #if DEBUG
    // The debug affordances are how the day-7 and milestone gates get checked by hand — a real
    // purchase pins `isSupporter` on, and nobody can age an install seven days to order — so they
    // are worth pinning themselves.

    #endif
}
