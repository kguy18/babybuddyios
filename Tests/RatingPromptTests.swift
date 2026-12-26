import XCTest
@testable import BabyBuddy

/// The rules for when Home offers the rating bar. A wrong one either never asks, asks someone the
/// app isn't working for, or keeps asking someone who already answered.
final class RatingPromptTests: XCTestCase {
    /// A UTC calendar so day boundaries don't depend on the test machine's zone.
    private let manager = SupportNudgeManager(calendar: {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }())

    /// Fixed "now": 2026-06-15T12:00Z.
    private let now = ISO8601DateFormatter().date(from: "2026-06-15T12:00:00Z")!

    private func daysAgo(_ days: Int) -> Date {
        now.addingTimeInterval(-Double(days) * 86_400)
    }

    private func isDue(firstLaunch: Int? = 30, entries: Int = 50, lastNudge: Int? = nil,
                       rated: Bool = false, dismissCount: Int = 0, lastDismissed: Int? = nil,
                       syncIsHealthy: Bool = true) -> Bool {
        manager.ratingIsDue(
            now: now,
            state: SupportNudgeState(firstLaunch: firstLaunch.map(daysAgo), loggedEntries: entries,
                                     lastNudge: lastNudge.map(daysAgo)),
            rating: RatingPromptState(rated: rated, dismissCount: dismissCount,
                                      lastDismissed: lastDismissed.map(daysAgo)),
            syncIsHealthy: syncIsHealthy)
    }

    func testWaitsForAWeekAndTwentyLoggedRecords() {
        XCTAssertFalse(isDue(firstLaunch: nil), "no recorded first launch fails closed")
        XCTAssertFalse(isDue(firstLaunch: 6, entries: 20))
        XCTAssertFalse(isDue(firstLaunch: 7, entries: 19))
        XCTAssertTrue(isDue(firstLaunch: 7, entries: 20))
    }

    func testNeverAsksWhileSyncNeedsAttention() {
        XCTAssertFalse(isDue(syncIsHealthy: false))
    }

    func testStaysAWeekClearOfASupportNudge() {
        XCTAssertFalse(isDue(lastNudge: 6))
        XCTAssertTrue(isDue(lastNudge: 7))
    }

    func testADismissedBarComesBackOnceAfterFourMonths() {
        XCTAssertFalse(isDue(dismissCount: 1, lastDismissed: 119))
        XCTAssertTrue(isDue(dismissCount: 1, lastDismissed: 120))
        XCTAssertFalse(isDue(dismissCount: 2, lastDismissed: 400), "a second dismissal is final")
    }

    func testNeverAsksSomeoneWhoWentToRate() {
        XCTAssertFalse(isDue(rated: true))
    }
}
