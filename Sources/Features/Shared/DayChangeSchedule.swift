import SwiftUI

/// A `TimelineView` schedule that redraws now and then at the start of each new day, so whatever
/// reads "today" (Home's date and Today tiles, the Timeline's Today and Yesterday) moves at
/// midnight while the app stays open or waits in the background. Nothing else redraws a screen
/// just because the date changed: SwiftUI redraws on data, and a sync that pulls nothing new
/// changes none.
struct DayChangeSchedule: TimelineSchedule {
    var calendar: Calendar = .current

    func entries(from startDate: Date, mode: TimelineScheduleMode) -> AnyIterator<Date> {
        var next: Date? = startDate
        return AnyIterator {
            defer { next = next.flatMap(nextDayStart(after:)) }
            return next
        }
    }

    /// The first moment of the day after `date`'s, DST included: on a day that starts at 01:00,
    /// that's 01:00.
    func nextDayStart(after date: Date) -> Date? {
        calendar.nextDate(after: date, matching: DateComponents(hour: 0, minute: 0, second: 0),
                          matchingPolicy: .nextTime)
    }
}

extension TimelineSchedule where Self == DayChangeSchedule {
    static var dayChange: DayChangeSchedule { DayChangeSchedule() }
}
