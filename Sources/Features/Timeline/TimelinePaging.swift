import Foundation

enum TimelinePaging {
    private static let pageDays = 30

    enum Step: Equatable {
        case cached(start: Date)
        case server(horizon: Date)
    }

    static func initialStart(now: Date, calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: 1 - pageDays, to: today) ?? today
    }

    /// Walk cached days and the known server horizon before fetching another chunk. A nil window
    /// means the filtered query already sees the full cache.
    static func nextStep(windowStart: Date?, oldestCached: Date?, horizon: Date, hasMoreHistory: Bool,
                         calendar: Calendar = .current) -> Step? {
        if let windowStart {
            let hasOlderCached = oldestCached.map { $0 < windowStart } ?? false
            let horizonIsOlder = hasMoreHistory && calendar.startOfDay(for: horizon) < windowStart
            if (hasOlderCached || horizonIsOlder),
               let next = calendar.date(byAdding: .day, value: -pageDays, to: windowStart) {
                return .cached(start: next)
            }
        }
        return hasMoreHistory ? .server(horizon: horizon) : nil
    }
}
