import Foundation
import SwiftData

/// The rows Home and the status widget read for one child. The cache keeps every row it has ever
/// pulled, so reading a child's whole history took longer each week: 180 ms on Home and 400 ms in
/// the widget with two years cached. These read all of the kinds logged now and then, and only the
/// recent rows of the kinds logged many times a day.
enum RecentRows {
    static let bulkyKinds: [EntityKind] = [.feeding, .change, .sleep, .tummyTime, .pumping]

    /// A day before the estimates' own cutoff (``ForecastCache``), at the start of a day so the
    /// fetch is the same all day.
    static func cutoff(now: Date = .now, calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: -(ForecastEngine.lookbackDays + 2), to: today) ?? today
    }

    /// A child's rows since `cutoff`, its rows of any age of the kinds outside ``bulkyKinds``,
    /// every child record and every timer, newest first.
    static func descriptor(childID: Int, cutoff: Date) -> FetchDescriptor<LocalEntity> {
        let bulky = bulkyKinds.map(\.rawValue)
        let childKind = EntityKind.child.rawValue
        let timerKind = EntityKind.timer.rawValue
        return FetchDescriptor(predicate: #Predicate {
            ($0.childID == childID && ($0.timestamp >= cutoff || !bulky.contains($0.kindRaw)))
                || $0.kindRaw == childKind || $0.kindRaw == timerKind
        }, sortBy: [SortDescriptor(\.timestamp, order: .reverse)])
    }

    /// The kinds among `kinds` that `rows` shows nothing of: logged last before the cutoff, or never.
    static func missing(_ kinds: [EntityKind], from rows: [LocalEntity]) -> [EntityKind] {
        let seen = Set(rows.lazy.filter { $0.syncState != .pendingDelete }.map(\.kindRaw))
        return kinds.filter { !seen.contains($0.rawValue) }
    }

    /// A child's rows of `kinds` from before `cutoff`, newest first: where the newest of a kind
    /// nobody has logged lately is.
    static func older(childID: Int, kinds: [EntityKind], before cutoff: Date) -> FetchDescriptor<LocalEntity> {
        let raws = kinds.map(\.rawValue)
        let pendingDelete = SyncState.pendingDelete.rawValue
        return FetchDescriptor(predicate: #Predicate {
            $0.childID == childID && raws.contains($0.kindRaw) && $0.timestamp < cutoff
                && $0.syncStateRaw != pendingDelete
        }, sortBy: [SortDescriptor(\.timestamp, order: .reverse)])
    }
}

extension ChildStatus {
    /// What ``compute(from:childID:now:)`` and the forecast read for one child: its ``RecentRows``,
    /// and the newest older rows of a status kind with nothing recent. Five, as Home's Latest
    /// takes: the one that ended last isn't always the one that started last.
    static func fetch(childID: Int, in context: ModelContext, now: Date = .now) -> [LocalEntity] {
        let cutoff = RecentRows.cutoff(now: now)
        var rows = (try? context.fetch(RecentRows.descriptor(childID: childID, cutoff: cutoff))) ?? []
        for kind in RecentRows.missing(kinds, from: rows) {
            var older = RecentRows.older(childID: childID, kinds: [kind], before: cutoff)
            older.fetchLimit = 5
            rows += (try? context.fetch(older)) ?? []
        }
        return rows
    }
}
