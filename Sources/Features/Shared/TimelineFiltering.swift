import Foundation

/// Pure, offline matching for the timeline's text search and date-range filters. Factored out
/// of the view so it's unit-testable. Search matches activity in the local cache.
enum TimelineFiltering {
    /// Whether the entity matches a free-text query. The query is split into whitespace tokens
    /// and every token must appear (AND), so "formula bottle" matches a feeding even though the
    /// words aren't adjacent in the rendered text. A blank query matches everything.
    static func matchesSearch(_ entity: LocalEntity, query: String, childName: String?) -> Bool {
        Search(query: query, childName: childName).matches(entity)
    }

    /// Prepare the query once for the whole list. Tokens contain no whitespace, so each can
    /// match either the activity or the child's name without joining the two strings.
    struct Search {
        private let tokens: [Substring]
        private let childName: String
        private let unit: TemperatureUnit

        init(query: String, childName: String?) {
            tokens = query.lowercased().split(whereSeparator: \.isWhitespace)
            self.childName = childName?.lowercased() ?? ""
            unit = .current
        }

        func matches(_ entity: LocalEntity) -> Bool {
            guard !tokens.isEmpty else { return true }
            let haystack = entity.searchHaystack(unit: unit)
            return tokens.allSatisfy { haystack.contains($0) || childName.contains($0) }
        }
    }

    /// Whether `timestamp` falls within an inclusive `[from, to]` day range. Each bound is a
    /// whole day: `from` includes everything from its start-of-day; `to` includes everything up
    /// to (but not including) the start of the following day. Either bound may be nil
    /// (open-ended). `calendar` is injectable for deterministic tests.
    static func inDateRange(_ timestamp: Date, from: Date?, to: Date?,
                            calendar: Calendar = .current) -> Bool {
        let bounds = dateBounds(from: from, to: to, calendar: calendar)
        if let start = bounds.start, timestamp < start { return false }
        if let end = bounds.endExclusive, timestamp >= end { return false }
        return true
    }

    static func dateBounds(from: Date?, to: Date?, calendar: Calendar = .current)
        -> (start: Date?, endExclusive: Date?) {
        let start = from.map { calendar.startOfDay(for: $0) }
        let end = to.flatMap { calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: $0)) }
        return (start, end)
    }
}
