import XCTest
@testable import BabyBuddy

/// Covers the date-range matching used to filter the local cache.
final class TimelineFilteringTests: XCTestCase {
    // A UTC calendar so day-boundary assertions don't depend on the test machine's timezone.
    private var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }
    private func date(_ y: Int, _ m: Int, _ d: Int, _ hh: Int = 12) -> Date {
        utc.date(from: DateComponents(year: y, month: m, day: d, hour: hh))!
    }

    // MARK: Date range

    func testToBoundIncludesWholeDay() {
        let to = date(2024, 1, 20)
        XCTAssertTrue(TimelineFiltering.inDateRange(date(2024, 1, 20, 23), from: nil, to: to, calendar: utc))
        XCTAssertFalse(TimelineFiltering.inDateRange(date(2024, 1, 21, 0), from: nil, to: to, calendar: utc))
    }
}
