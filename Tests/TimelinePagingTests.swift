import XCTest
@testable import BabyBuddy

final class TimelinePagingTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        return calendar
    }

    func testInitialWindowIncludesThirtyCalendarDaysAcrossDaylightSavingTime() {
        XCTAssertEqual(
            TimelinePaging.initialStart(now: date(4, 1, hour: 20), calendar: calendar),
            date(3, 3))
    }

    func testCachedPageStartsThirtyWholeDaysEarlier() {
        XCTAssertEqual(next(from: date(4, 1), oldest: date(3, 12), hasMore: false),
                       .cached(start: date(3, 2)))
    }

    func testSparseCacheWalksToServerHorizon() {
        XCTAssertEqual(next(from: date(4, 1), oldest: nil, horizon: date(3, 20, hour: 14)),
                       .cached(start: date(3, 2)))
    }

    func testReachingTheHorizonDayAllowsServerPull() {
        let horizon = date(3, 20, hour: 14)
        XCTAssertEqual(next(from: date(3, 20), oldest: date(3, 20), horizon: horizon),
                       .server(horizon: horizon))
    }

    func testCachedPagesLoadAutomaticallyWithOrWithoutActivity() {
        let step = TimelinePaging.Step.cached(start: date(3, 2))
        XCTAssertTrue(step.shouldLoadAutomatically(hasVisibleActivity: false))
        XCTAssertTrue(step.shouldLoadAutomatically(hasVisibleActivity: true))
    }

    func testServerHistoryLoadsAutomaticallyOnlyWithVisibleActivity() {
        let step = TimelinePaging.Step.server(horizon: date(3, 20))
        XCTAssertFalse(step.shouldLoadAutomatically(hasVisibleActivity: false))
        XCTAssertTrue(step.shouldLoadAutomatically(hasVisibleActivity: true))
    }

    func testOlderCachedRecordsAreShownBeforeFetchingAgain() {
        XCTAssertEqual(next(from: date(3, 20), oldest: date(3, 2), horizon: date(3, 20)),
                       .cached(start: date(2, 18)))
    }

    func testStopsOnceCachedHistoryIsCoveredAndServerIsExhausted() {
        XCTAssertNil(next(from: date(3, 20), oldest: date(3, 20, hour: 5), hasMore: false))
        XCTAssertNil(next(from: date(3, 20), oldest: nil, hasMore: false))
    }

    func testFilteredResultsStayInTheCache() {
        XCTAssertNil(next(from: nil, oldest: date(2, 1)))
        XCTAssertNil(next(from: nil, oldest: date(2, 1), hasMore: false))
    }

    private func next(from start: Date?, oldest: Date?, horizon: Date? = nil, hasMore: Bool = true)
        -> TimelinePaging.Step? {
        TimelinePaging.nextStep(windowStart: start, oldestCached: oldest, horizon: horizon ?? date(3, 1),
                                hasMoreHistory: hasMore, calendar: calendar)
    }

    private func date(_ month: Int, _ day: Int, hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }
}
