import Foundation

/// At-a-glance status of one child, derived from the cached ``LocalEntity`` records — the data
/// behind the status widget. Pure (no SwiftData / SwiftUI) so it can be computed off a plain
/// array and unit-tested; the widget provider fetches from the shared store and calls
/// ``compute(from:childID:now:)``. Mirrors the Dashboard's "last event of kind" + today-count logic.
struct ChildStatus: Equatable {
    /// Whether a child is selected and present in the cache. `false` renders a "open the app" hint.
    let hasChild: Bool
    let childName: String?
    let feeding: KindStatus
    let sleep: KindStatus
    let change: KindStatus
    /// The child's currently-running timer, if any — drives the "timer running" header.
    let runningTimer: RunningTimer?

    /// The kinds surfaced by the status widget, in display order.
    static let kinds: [EntityKind] = [.feeding, .sleep, .change]

    var all: [KindStatus] { [feeding, sleep, change] }

    /// Placeholder used when no child is selected or the store is unavailable.
    static let unavailable = ChildStatus(
        hasChild: false, childName: nil,
        feeding: .empty(.feeding), sleep: .empty(.sleep), change: .empty(.change),
        runningTimer: nil)

    static func compute(from entities: [LocalEntity], childID: Int?, now: Date = .now, calendar: Calendar = .current) -> ChildStatus {
        guard let childID else { return .unavailable }

        let childRecord = entities.first { $0.kind == .child && $0.serverID == childID }
        // This child's own events (the denormalized `childID` is the FK), ignoring records queued
        // for deletion — the same visibility rule the Dashboard/timeline use.
        let mine = entities.filter { $0.childID == childID && $0.syncState != .pendingDelete }
        // A stopped draft remains visible while its server timer DELETE is queued.
        let statusTimers = entities.filter {
            $0.childID == childID && $0.kind == .timer
                && ($0.syncState != .pendingDelete || $0.stoppedAt != nil)
        }

        // A running timer is a cached `.timer` record for this child (most recent wins).
        let running = mine
            .filter(\.isRunningTimer)
            .max { $0.timestamp < $1.timestamp }
            .map { timer -> RunningTimer in
                let name = (timer.payloadObject["name"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                return RunningTimer(name: name ?? String(localized: "Timer"), start: timer.timestamp)
            }

        func status(for kind: EntityKind) -> KindStatus {
            let ofKind = mine.filter { $0.kind == kind }.sorted { $0.timestamp > $1.timestamp }
            let latest = ofKind.map { ($0, $0.activityRecency(now: now)) }.max { $0.1.date < $1.1.date }
            let last = latest?.0
            var timing = latest?.1
            if kind == .feeding || kind == .sleep {
                // A running sleep must say Sleeping, rather than continue an old Awake clock.
                // Stopped drafts are labelled as stopped timers until a record is actually saved.
                let timers = statusTimers.filter { TimerActivity(timer: $0)?.convertKind == kind }
                let newest = timers.compactMap {
                    ActivityRecency.timer(kind: kind.rawValue, start: $0.timestamp,
                                          stoppedAt: $0.stoppedAt, now: now)
                }.max { $0.date < $1.date }
                if let newest, newest.date > (timing?.date ?? .distantPast) { timing = newest }
            }
            let todayCount = ofKind.reduce(into: 0) { count, event in
                if calendar.isDate(event.timestamp, inSameDayAs: now) { count += 1 }
            }
            return KindStatus(kind: kind,
                              last: timing?.date,
                              detail: timing == latest?.1 ? last.flatMap(EntityFormatting.subtitle) : nil,
                              todayCount: todayCount, timing: timing)
        }

        return ChildStatus(
            hasChild: true,
            childName: childRecord.flatMap(Self.firstName),
            feeding: status(for: .feeding),
            sleep: status(for: .sleep),
            change: status(for: .change),
            runningTimer: running)
    }

    /// Compact "age" of a date relative to `now` for the widget tiles ("now", "20m", "2h",
    /// "2h 15m", "1d 20h", "2d").
    static func compactAge(from date: Date, to now: Date) -> String {
        let minutes = Int(max(0, now.timeIntervalSince(date)) / 60)
        if minutes < 1 { return String(localized: "now") }
        if minutes < 60 { return String(localized: "\(minutes)m") }
        let hours = minutes / 60
        if hours < 24 { let m = minutes % 60; return m > 0 ? String(localized: "\(hours)h \(m)m") : String(localized: "\(hours)h") }
        let days = hours / 24, h = hours % 24
        return h > 0 ? String(localized: "\(days)d \(h)h") : String(localized: "\(days)d")
    }

    /// The child's first name (falling back to last name, then "Child") — matches the Dashboard.
    static func firstName(_ child: LocalEntity) -> String {
        let p = child.payloadObject
        let first = (p["first_name"] as? String) ?? ""
        if !first.isEmpty { return first }
        let last = (p["last_name"] as? String) ?? ""
        return last.isEmpty ? String(localized: "Child") : last
    }
}

/// A currently-running Baby Buddy timer, surfaced in the widget header.
struct RunningTimer: Equatable {
    /// The timer's name (e.g. "Sleep"); falls back to "Timer" for an unnamed timer.
    let name: String
    /// When the timer started — the widget shows live-ticking elapsed time from here.
    let start: Date
}

/// Per-kind slice of a child's status: when it last happened, a short detail line, and how many
/// times it happened today.
struct KindStatus: Equatable {
    let kind: EntityKind
    /// Display time: a valid session end, explicit start fallback, or current timer's start/stop.
    let last: Date?
    /// A short human detail for the most recent event (e.g. "Formula · Bottle · 20m"), or `nil`.
    let detail: String?
    let todayCount: Int
    var timing: ActivityRecency? = nil

    static func empty(_ kind: EntityKind) -> KindStatus {
        KindStatus(kind: kind, last: nil, detail: nil, todayCount: 0)
    }

    /// Short caregiver-facing label for the widget ("Fed", "Slept", "Changed").
    var shortLabel: String {
        if let label = timing?.widgetLabel { return label }
        return kindLabel
    }

    /// The small widget's caption: `shortLabel`, with "Started" and "Stopped" for the long ones.
    var smallLabel: String { timing?.smallWidgetLabel ?? kindLabel }

    private var kindLabel: String {
        switch kind {
        case .feeding: return String(localized: "Fed")
        case .sleep: return String(localized: "Slept")
        case .change: return String(localized: "Changed")
        default: return kind.displayName
        }
    }
}

/// Pure timeline schedule for `StatusWidget`. Pre-generates 1-minute entries over a 60-minute
/// horizon so static ages (`compactAge`) and the freshness stamp keep advancing without consuming
/// extra WidgetKit reload budget, handles midnight rollover for `todayCount`, clears expired
/// forecasts at their exact expiry, and caps the reload policy at 30 minutes to avoid throttling.
struct StatusTimelinePlan: Equatable {
    struct Step: Equatable {
        let date: Date
        let status: ChildStatus
        let forecast: ForecastSnapshot?
    }

    /// How often WidgetKit is asked to wake the provider (~48/day, within iOS daily budget).
    static let reloadInterval: TimeInterval = 30 * 60
    /// How far ahead to pre-generate minute-by-minute entries in case iOS delays the next reload.
    static let horizon: TimeInterval = 60 * 60
    static let stepInterval: TimeInterval = 60

    let steps: [Step]
    let reloadAfter: Date

    static func build(
        entities: [LocalEntity],
        childID: Int?,
        lastSync: Date?,
        forecast: ForecastSnapshot?,
        now: Date = .now,
        calendar: Calendar = .current,
        needsMinuteTicks: Bool = true
    ) -> StatusTimelinePlan {
        let reloadAfter = now.addingTimeInterval(reloadInterval)
        let currentStatus = ChildStatus.compute(from: entities, childID: childID, now: now, calendar: calendar)
        guard currentStatus.hasChild else {
            return StatusTimelinePlan(
                steps: [Step(date: now, status: currentStatus, forecast: nil)],
                reloadAfter: reloadAfter)
        }

        let end = now.addingTimeInterval(horizon)
        let nextMidnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
        let forecastExpiry = forecastHardExpiry(forecast: forecast, lastSync: lastSync)

        var dates: Set<Date> = [now]
        if needsMinuteTicks {
            let stepCount = Int(horizon / stepInterval)
            for i in 1...stepCount {
                dates.insert(now.addingTimeInterval(TimeInterval(i) * stepInterval))
            }
        }
        if let nextMidnight, nextMidnight > now, nextMidnight <= end {
            dates.insert(nextMidnight)
        }
        // Even past the horizon: WidgetKit often delays the next reload, and only this entry clears the forecast.
        if let forecastExpiry, forecastExpiry > now {
            dates.insert(forecastExpiry)
        }

        let afterMidnightStatus: ChildStatus? = if let nextMidnight, nextMidnight <= end {
            ChildStatus.compute(from: entities, childID: childID, now: nextMidnight, calendar: calendar)
        } else {
            nil
        }

        let steps = dates.sorted().map { date -> Step in
            let status: ChildStatus
            if let nextMidnight, let afterMidnightStatus, date >= nextMidnight {
                status = afterMidnightStatus
            } else {
                status = currentStatus
            }
            let activeForecast: ForecastSnapshot?
            if let forecast, let forecastExpiry, date < forecastExpiry {
                activeForecast = forecast
            } else {
                activeForecast = nil
            }
            return Step(date: date, status: status, forecast: activeForecast)
        }

        return StatusTimelinePlan(steps: steps, reloadAfter: reloadAfter)
    }

    /// When the displayed forecast estimate (`ready.first`) actually becomes invalid: its window
    /// ends or the cached sync ages past `ForecastEngine.maximumCacheAge`. Unlike
    /// `ForecastSnapshot.expires(lastSync:)`, this does not impose a 15-minute cap that would
    /// hide still-valid estimates or force excessive WidgetKit reloads.
    private static func forecastHardExpiry(forecast: ForecastSnapshot?, lastSync: Date?) -> Date? {
        guard let displayed = forecast?.ready.first else { return nil }
        let deadlines = [
            displayed.window.end,
            lastSync?.addingTimeInterval(ForecastEngine.maximumCacheAge),
        ].compactMap { $0 }
        return deadlines.min()
    }
}
