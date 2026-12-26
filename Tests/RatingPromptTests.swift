import XCTest
@testable import BabyBuddy

/// The rules for when the app asks for an App Store rating. A wrong one either never asks or asks
/// someone the app isn't working for.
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
                       lastAsked: Int? = nil, syncIsHealthy: Bool = true) -> Bool {
        manager.ratingIsDue(
            now: now,
            state: SupportNudgeState(firstLaunch: firstLaunch.map(daysAgo), loggedEntries: entries,
                                     lastNudge: lastNudge.map(daysAgo)),
            lastAsked: lastAsked.map(daysAgo), syncIsHealthy: syncIsHealthy)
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

    func testAsksAgainOnlyAfterFourMonths() {
        XCTAssertFalse(isDue(lastAsked: 119))
        XCTAssertTrue(isDue(lastAsked: 120))
    }
}
