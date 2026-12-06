import SwiftUI
import XCTest
@testable import BabyBuddy

/// The redraws that move "today" at midnight: now, then the start of each following day.
final class DayChangeScheduleTests: XCTestCase {
    private func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    private func date(_ text: String, in calendar: Calendar) -> Date {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = calendar.timeZone
        format.dateFormat = "yyyy-MM-dd HH:mm"
        return format.date(from: text)!
    }

    func testRedrawsNowThenAtEachMidnight() {
        let cal = calendar("America/New_York")
        let schedule = DayChangeSchedule(calendar: cal)
        let start = date("2026-12-05 23:58", in: cal)
        let entries = Array(schedule.entries(from: start, mode: .normal).prefix(3))
        XCTAssertEqual(entries, [start, date("2026-12-06 00:00", in: cal), date("2026-12-07 00:00", in: cal)])
    }

    /// A schedule asked for at exactly midnight still moves on to the next one.
    func testMidnightStartMovesToTheNextDay() {
        let cal = calendar("America/New_York")
        let midnight = date("2026-12-06 00:00", in: cal)
        XCTAssertEqual(DayChangeSchedule(calendar: cal).nextDayStart(after: midnight),
                       date("2026-12-07 00:00", in: cal))
    }

    /// Where daylight saving starts at midnight there is no 00:00; the day starts at 01:00.
    func testDayThatSkipsMidnight() {
        let cal = calendar("America/Havana") // DST began 2026-03-08 at 00:00
        let evening = date("2026-03-07 23:30", in: cal)
        let next = DayChangeSchedule(calendar: cal).nextDayStart(after: evening)
        XCTAssertEqual(next, cal.startOfDay(for: evening.addingTimeInterval(3 * 3600)))
        XCTAssertTrue(cal.isDate(next!, inSameDayAs: evening.addingTimeInterval(3 * 3600)))
    }
}

/// Latest's age is worked out against the time the row is drawn for, so a redraw moves it.
final class EventRowAgeTests: XCTestCase {
    func testAgeFollowsTheTimeItIsDrawnFor() {
        let event = Date(timeIntervalSince1970: 1_800_000_000)
        let early = EventRow.relativeAge(event, now: event.addingTimeInterval(3 * 60))
        let later = EventRow.relativeAge(event, now: event.addingTimeInterval(8 * 3600))
        XCTAssertNotEqual(early, later)
        XCTAssertTrue(later.contains("8"), later)
    }
}

/// Latest has no day headers, so a time from before midnight carries its day.
final class DayAndTimeTests: XCTestCase {
    private let calendar = Calendar.current
    private var now: Date { calendar.date(bySettingHour: 0, minute: 5, second: 0, of: Date(timeIntervalSince1970: 1_800_000_000))! }

    private func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

    func testTodayIsJustTheTime() {
        let event = now.addingTimeInterval(-60)
        XCTAssertEqual(EntityFormatting.dayAndTime(event, now: now), time(event))
    }

    func testLastNightSaysYesterday() {
        let event = now.addingTimeInterval(-10 * 60)
        XCTAssertEqual(EntityFormatting.dayAndTime(event, now: now), "Yesterday, \(time(event))")
    }

    func testOlderSaysTheDate() {
        let event = calendar.date(byAdding: .day, value: -3, to: now)!
        let day = event.formatted(.dateTime.month(.abbreviated).day())
        XCTAssertEqual(EntityFormatting.dayAndTime(event, now: now), "\(day), \(time(event))")
    }
}
