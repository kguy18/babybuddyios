import WidgetKit
import SwiftUI
import SwiftData

/// At-a-glance status of the selected child: when they last fed / slept / were changed (live
/// relative times) plus today's counts. Home Screen (small/medium) and Lock Screen / StandBy
/// accessories. Read-only — it fetches the shared cache the app keeps fresh; no network.
struct StatusWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "BabyBuddyStatus", provider: StatusProvider()) { entry in
            StatusWidgetView(entry: entry)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Child status")
        .description("See when your child last fed, slept, and was changed, plus today's counts.")
        .supportedFamilies([
            .systemSmall, .systemMedium,
            .accessoryInline, .accessoryCircular, .accessoryRectangular,
        ])
    }
}

struct StatusEntry: TimelineEntry {
    let date: Date
    let status: ChildStatus
    var lastSync: Date? = SharedDefaults.lastSyncDate
    var forecast: ForecastSnapshot? = nil
}

struct StatusProvider: TimelineProvider {
    func placeholder(in context: Context) -> StatusEntry {
        StatusEntry(date: .now, status: .sample, lastSync: .now.addingTimeInterval(-4 * 60))
    }

    func getSnapshot(in context: Context, completion: @escaping (StatusEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context)
                                     : Self.currentEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<StatusEntry>) -> Void) {
        // Home Screen families render static ages (`compactAge`) and/or `freshnessStamp`, so
        // pre-generate 1-minute entries over a 60-minute horizon while asking WidgetKit to wake
        // the provider every 30 minutes. Lock Screen accessories use live `Text(_, style: .relative)`
        // and omit the freshness stamp and forecast, so they only need `now` plus midnight rollover.
        let now = Date.now
        guard let inputs = Self.loadInputs(now: now) else {
            let entry = StatusEntry(date: now, status: .unavailable, lastSync: SharedDefaults.lastSyncDate)
            completion(Timeline(entries: [entry], policy: .after(now.addingTimeInterval(StatusTimelinePlan.reloadInterval))))
            return
        }
        let needsMinuteTicks = context.family == .systemSmall || context.family == .systemMedium
        let plan = StatusTimelinePlan.build(
            entities: inputs.entities,
            childID: inputs.childID,
            lastSync: inputs.lastSync,
            forecast: needsMinuteTicks ? inputs.forecast : nil,
            now: now,
            needsMinuteTicks: needsMinuteTicks)
        let entries = plan.steps.map {
            StatusEntry(date: $0.date, status: $0.status, lastSync: inputs.lastSync, forecast: $0.forecast)
        }
        completion(Timeline(entries: entries, policy: .after(plan.reloadAfter)))
    }

    /// Status of the selected child from the shared store, or `.unavailable` if none/no store.
    static func currentStatus() -> ChildStatus {
        currentEntry().status
    }

    static func currentEntry() -> StatusEntry {
        let now = Date.now
        guard let inputs = loadInputs(now: now) else {
            return StatusEntry(date: now, status: .unavailable, lastSync: SharedDefaults.lastSyncDate)
        }
        return StatusEntry(
            date: now,
            status: ChildStatus.compute(from: inputs.entities, childID: inputs.childID, now: now),
            lastSync: inputs.lastSync,
            forecast: inputs.forecast)
    }

    private struct LoadedInputs {
        let entities: [LocalEntity]
        let childID: Int?
        let lastSync: Date?
        let forecast: ForecastSnapshot?
    }

    private static func loadInputs(now: Date) -> LoadedInputs? {
        guard let container = try? ModelContainer(
            for: LocalStore.schema,
            configurations: ModelConfiguration(schema: LocalStore.schema, url: LocalStore.storeURL))
        else { return nil }
        let context = ModelContext(container)
        let childID = SharedDefaults.selectedChildID
        let lastSync = SharedDefaults.lastSyncDate
        let entities = childID.map { ChildStatus.fetch(childID: $0, in: context, now: now) } ?? []
        let forecast = ForecastPreferences.shows(ForecastPreferences.widgetKey) ? childID.map {
            ForecastCache.snapshot(entities, childID: $0, lastSync: lastSync, now: now)
        } : nil
        return LoadedInputs(entities: entities, childID: childID, lastSync: lastSync, forecast: forecast)
    }
}

// MARK: - Sample (previews / placeholder)

extension ChildStatus {
    static let sample = ChildStatus(
        hasChild: true, childName: "Ada",
        feeding: KindStatus(kind: .feeding, last: .now.addingTimeInterval(-2 * 3600),
                            detail: String(localized: "Formula · Bottle · 20m"), todayCount: 4,
                            timing: ActivityRecency(date: .now.addingTimeInterval(-2 * 3600), basis: .feedEnded)),
        sleep: KindStatus(kind: .sleep, last: .now.addingTimeInterval(-45 * 60),
                          detail: String(localized: "1h 10m · Nap"), todayCount: 3,
                          timing: ActivityRecency(date: .now.addingTimeInterval(-45 * 60), basis: .woke)),
        change: KindStatus(kind: .change, last: .now.addingTimeInterval(-35 * 60),
                           detail: String(localized: "Wet"), todayCount: 6),
        runningTimer: nil)
}

// MARK: - Views

struct StatusWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: StatusEntry

    private var status: ChildStatus { entry.status }
    private let homeURL = URL(string: "babybuddy://home")

    /// Deep link to a kind's day timeline (matches the in-app "Today" tile).
    private func dayURL(_ kind: EntityKind) -> URL {
        URL(string: "babybuddy://day/\(kind.rawValue)")!
    }

    var body: some View {
        switch family {
        case .accessoryInline: inline
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        case .systemMedium: medium
        default: small
        }
    }

    // MARK: Home Screen — small

    /// Compact layout: the relative time sits under the label, with today's count on the right,
    /// so a narrow tile never has to fit a label and a long "1 day, 20 hr" on one line.
    @ViewBuilder private var small: some View {
        if status.hasChild {
            VStack(alignment: .leading, spacing: 6) {
                smallHeader
                VStack(spacing: 9) {
                    ForEach(status.all, id: \.kind) { smallRow($0) }
                }
                freshnessStamp
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .widgetURL(homeURL)
        } else {
            noChild.widgetURL(homeURL)
        }
    }

    /// Small header: the child's name, or a condensed running-timer line — name on the left,
    /// elapsed and the running dot right-aligned.
    @ViewBuilder private var smallHeader: some View {
        if let timer = status.runningTimer {
            HStack(spacing: 5) {
                Text(EntityFormatting.timerName(timer.name)).font(.system(size: 13, weight: .semibold))
                    .lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 2)
                Text(timer.start, style: .timer)
                    .font(.system(size: 12, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(BBColor.success)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .frame(width: 48, alignment: .trailing)
                WidgetRunningDot(diameter: 11, dot: 6)
            }
        } else {
            Text(status.childName ?? "Baby Buddy")
                .font(.system(size: 14, weight: .semibold)).lineLimit(1)
        }
    }

    private func smallRow(_ s: KindStatus) -> some View {
        // 4 pt and 12 pt so "Sleep started" fits the small column without shrinking.
        HStack(spacing: 4) {
            glyph(s, side: 24, icon: 12)
            VStack(alignment: .leading, spacing: 1) {
                Text(s.shortLabel).font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.5)
                relative(s).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            // Priority over the count, so the labels take the width before they shrink.
            .frame(maxWidth: .infinity, alignment: .leading).layoutPriority(1)
            VStack(alignment: .trailing, spacing: 0) {
                Text("\(s.todayCount)").font(.system(size: 14, weight: .semibold)).monospacedDigit()
                Text("today").font(.system(size: 9)).foregroundStyle(.secondary)
            }
            .fixedSize()
        }
    }

    // MARK: Home Screen — medium

    /// Colour-tile layout: a header (child name, or the running-timer line) over three tinted
    /// activity tiles, each with a solid glyph chip, its "last" age, and today's count.
    @ViewBuilder private var medium: some View {
        if status.hasChild {
            VStack(alignment: .leading, spacing: 8) {
                mediumHeader
                HStack(spacing: 10) {
                    ForEach(status.all, id: \.kind) { s in
                        // Each tile opens that kind's day timeline — same as the in-app "Today"
                        // tile. (Links work in medium/large widgets; small uses widgetURL.)
                        Link(destination: dayURL(s.kind)) { colourTile(s) }
                    }
                }
                .frame(maxHeight: .infinity)   // tiles flex to fill the height below the header
                // The estimate shares the stamp's line: a row of its own pushed the name and stamp out of the widget.
                HStack(spacing: 6) {
                    freshnessStamp
                    if let estimate = entry.forecast?.ready.first {
                        Spacer(minLength: 0)
                        Text("\(forecastText("Estimate")): \(estimate.kind.title) · \(ForecastFormat.window(estimate.window, now: entry.date))")
                            .font(.system(size: 9, weight: .medium)).foregroundStyle(.secondary)
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .widgetURL(homeURL)
        } else {
            noChild.widgetURL(homeURL)
        }
    }

    /// Medium header: the child's name on the left; when a timer is running, the timer name and
    /// its live counting-up elapsed time are right-aligned, with a green running dot. The elapsed
    /// text gets an explicit fixed-width frame — `Text(style: .timer)` reports a greedy width that
    /// otherwise squeezes the names out (or, with `.fixedSize`, blanks the widget entirely).
    @ViewBuilder private var mediumHeader: some View {
        if let timer = status.runningTimer {
            HStack(spacing: 6) {
                Text(status.childName ?? "Baby Buddy")
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 6)
                Text(EntityFormatting.timerName(timer.name))
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(timer.start, style: .timer)
                    .font(.system(size: 15, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(BBColor.success)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .frame(width: 58, alignment: .trailing)
                WidgetRunningDot(diameter: 13, dot: 7)
            }
        } else {
            Text(status.childName ?? "Baby Buddy")
                .font(.system(size: 15, weight: .semibold)).lineLimit(1)
        }
    }

    private func colourTile(_ s: KindStatus) -> some View {
        let tint = BBColor.activity(s.kind)
        // Clear and Tinted draw non-accented content in one colour, so a white glyph on a solid chip vanishes.
        let fullColor = renderingMode == .fullColor
        return VStack(alignment: .leading, spacing: 2) {
            Image(systemName: s.kind.systemImage)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(fullColor ? Color.white : tint)
                .frame(width: 32, height: 32)
                .background(fullColor ? tint : tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            Spacer(minLength: 6)
            Text(s.timing?.tileLabel ?? tileLabel(s.kind))
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.65)
            Text(lastAge(s))
                .font(.system(size: 18, weight: .semibold)).foregroundStyle(.primary)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text("\(s.todayCount) today")
                .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(11)
        .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
    }

    // MARK: Shared pieces

    /// "Updated 4m ago", warning-coloured past the Settings threshold. Evaluated at entry time —
    /// the provider refreshes every ~30 min, which is the granularity the threshold needs.
    private var freshnessStamp: some View {
        let stale = SyncFreshness.isStale(lastSync: entry.lastSync, now: entry.date,
                                          thresholdMinutes: SharedDefaults.stalenessThresholdMinutes)
        return Text(SyncFreshness.label(lastSync: entry.lastSync, now: entry.date))
            .font(.system(size: 9, weight: .medium))
            .foregroundStyle(stale ? BBColor.warning : .secondary)
            .lineLimit(1)
    }

    /// Short tile caption per kind ("Feeding", "Sleep", "Diaper").
    private func tileLabel(_ kind: EntityKind) -> String {
        switch kind {
        case .feeding: return String(localized: "Feeding")
        case .sleep: return String(localized: "Sleep")
        case .change: return String(localized: "Diaper")
        default: return kind.displayName
        }
    }

    /// Compact "last" age for a tile ("20m", "2h", "1d 20h"), relative to the entry time, a running
    /// timer's start time, or "—".
    private func lastAge(_ s: KindStatus) -> String {
        if let timing = s.timing, timing.isRunning { return timing.timeText }
        guard let last = s.last else { return "—" }
        return ChildStatus.compactAge(from: last, to: entry.date)
    }

    private func glyph(_ s: KindStatus, side: CGFloat, icon: CGFloat) -> some View {
        let tint = BBColor.activity(s.kind)
        return Image(systemName: s.kind.systemImage)
            .font(.system(size: icon, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: side, height: side)
            .background(tint.opacity(0.15), in: RoundedRectangle(cornerRadius: side * 0.28))
    }

    /// The kind's relative "last" time, self-updating via `Text(_, style: .relative)`, "since 1:10 PM"
    /// while its timer runs, or "—".
    @ViewBuilder private func relative(_ s: KindStatus) -> some View {
        if let timing = s.timing, timing.isRunning {
            Text(timing.sinceText)
        } else if let last = s.last {
            Text(last, style: .relative)
        } else {
            Text("—")
        }
    }

    private var noChild: some View {
        VStack(spacing: 6) {
            Image(systemName: "person.crop.circle.badge.questionmark")
                .font(.system(size: 22)).foregroundStyle(BBColor.brand)
            Text("Open Baby Buddy")
                .font(.system(size: 13, weight: .medium)).multilineTextAlignment(.center)
            Text("to pick a child").font(.system(size: 11)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Lock Screen / StandBy accessories (tap-to-open only)

    /// One glanceable line — the most recent of the tracked kinds, e.g. "Fed 2h ago".
    private var inline: some View {
        let recent = mostRecent
        return Label {
            if let timing = recent?.timing, timing.isRunning {
                Text(timing.spokenTime())
            } else if let recent, let last = recent.last {
                Text("\(recent.shortLabel) ") + Text(last, style: .relative)
            } else {
                Text("No activity yet")
            }
        } icon: {
            Image(systemName: (recent ?? status.feeding).kind.systemImage)
        }
    }

    private var circular: some View {
        let feeding = status.feeding
        return ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 1) {
                Image(systemName: EntityKind.feeding.systemImage)
                    .font(.system(size: 13, weight: .semibold))
                if let last = feeding.last {
                    Group {
                        if let timing = feeding.timing, timing.isRunning {
                            Text(timing.timeText)
                        } else {
                            Text(last, style: .relative)
                        }
                    }
                        .font(.system(size: 10, weight: .medium))
                        .monospacedDigit()
                        .minimumScaleFactor(0.5).lineLimit(1)
                } else {
                    Text("—").font(.system(size: 11, weight: .medium))
                }
            }
            .padding(3)
        }
        .widgetURL(homeURL)
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(status.all, id: \.kind) { kind in
                HStack(spacing: 4) {
                    Image(systemName: kind.kind.systemImage)
                        .font(.system(size: 11, weight: .semibold))
                        .widgetAccentable()
                        .frame(width: 14)
                    Text(kind.shortLabel).font(.system(size: 9)).lineLimit(1).minimumScaleFactor(0.6)
                    relative(kind).font(.system(size: 12)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).layoutPriority(1)
                    Spacer(minLength: 2)
                    Text("\(kind.todayCount)")
                        .font(.system(size: 12, weight: .semibold)).monospacedDigit()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .widgetURL(homeURL)
    }

    /// The most recently occurring tracked kind (for the single-line inline accessory).
    private var mostRecent: KindStatus? {
        status.all.filter { $0.last != nil }.max { ($0.last ?? .distantPast) < ($1.last ?? .distantPast) }
    }
}

/// A green running dot with a faint halo, shared by the widgets. Matches the app's `RunningDot`.
struct WidgetRunningDot: View {
    let diameter: CGFloat
    let dot: CGFloat

    var body: some View {
        ZStack {
            Circle().fill(BBColor.success.opacity(0.25)).frame(width: diameter, height: diameter)
            Circle().fill(BBColor.success).frame(width: dot, height: dot)
        }
    }
}
