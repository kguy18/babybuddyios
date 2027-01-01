import SwiftUI
import SwiftData
import StoreKit
import UIKit

/// Baby Buddy-style overview: active timer hero, today's running totals, and the most-recent
/// event of each kind for the selected child. Reads entirely from the local cache.
struct DashboardView: View {
    @Environment(SyncEngine.self) private var sync
    @Environment(\.modelContext) private var context
    @Environment(DeepLinkRouter.self) private var router
    @Environment(LiveActivityManager.self) private var liveActivity
    @Environment(PurchaseManager.self) private var purchases
    @Environment(AppLockManager.self) private var lock
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.requestReview) private var requestReview
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.hasVerticalBar) private var hasVerticalBar
    @Binding var selectedChildID: Int
    @AppStorage(SharedDefaults.stalenessThresholdKey, store: SharedDefaults.suite)
    private var stalenessThresholdMinutes = SyncFreshness.defaultThresholdMinutes

    /// The records the Dashboard actually reads, filtered store-side: the selected child's
    /// ``RecentRows``, every child record (for the header/switcher), and every timer (deep links
    /// can target a timer belonging to any child). Rebuilt on child switch via `init`.
    @Query private var allEntities: [LocalEntity]
    /// Where `allEntities` stops for the kinds logged many times a day.
    private let recentCutoff: Date
    /// Every child record, and every timer, queried on their own so the header and the timer cards
    /// don't each scan the selected child's whole history on every redraw.
    @Query private var children: [LocalEntity]
    @Query private var timers: [LocalEntity]
    /// Navigation path for the day-timeline pushes (in-app "Today" tiles + the status widget).
    @State private var navPath: [EntityKind] = []
    @State private var addKind: EntityKind?
    @State private var editing: LocalEntity?
    /// A dose whose reminder was tapped: the editor opens a new dose pre-filled from it.
    @State private var repeatingDose: LocalEntity?
    /// A reading or dose logged from sick mode, in its own sheet so the log is attributed to it.
    @State private var sickModeLog: SickModeLog?
    @State private var startingTimer = false
    @State private var quickAddOpen = false
    @State private var showAllActivities = false
    /// A kind chosen from the "More" sheet, opened in the editor once that sheet has dismissed
    /// (so the editor doesn't try to present while another sheet is still on screen).
    @State private var pendingAddKind: EntityKind?
    @State private var stoppingTimer: LocalEntity?
    /// The running timer whose start or type is being changed (#382).
    @State private var editingTimer: LocalEntity?
    @State private var convertRequest: ConvertRequest?
    /// A convert deferred until the Stop sheet finishes dismissing, so the detail editor doesn't
    /// try to present while another sheet is still on screen.
    @State private var pendingConvert: ConvertRequest?

    // MARK: Support nudge state
    //
    // The Dashboard is the only place the support nudges appear (see ``SupportNudgeManager``), so it
    // owns their presentation — and the "is anything else happening?" judgement they depend on.

    /// The nudge the Dashboard draws itself: the gentle-ask overlay or the inline banner. The
    /// milestone sheet is tracked separately in `milestoneAsk`, because `.sheet(item:)` owns a
    /// lifecycle (a swipe-down) that an overlay has no equivalent of.
    @State private var inlineNudge: SupportNudge = .none
    @State private var milestoneAsk: MilestoneAsk?
    /// Set when a nudge's blue button is tapped, so closing that surface isn't counted as a refusal
    /// and the supporter sheet takes its place.
    @State private var acceptedNudge = false
    @State private var showingSupporter = false
    /// Which nudge sent the customer to the supporter sheet — the tip's attribution.
    @State private var supporterSource: Analytics.SupporterSource = .nudgeGentle
    /// Bumped to re-ask the policy (on foreground); `.task(id:)` also runs it on first appearance.
    @State private var nudgeCheck = 0
    // Watched so a surface already on screen can be taken back the moment the reminders are switched
    // off; the key comes from ``SupportNudgeStore`` so it can't drift from the one the policy reads.
    @AppStorage(SupportNudgeStore.remindersEnabledKey) private var supportRemindersEnabled = true
    /// Whether the "Enjoying Baby Buddy?" bar sits above the header. See `refreshRatingBar()`.
    @State private var showsRatingBar = false

    // MARK: Sick mode state (see ``SickMode``)

    @State private var sickMode = SickModeStore.shared
    // Watched so Home follows Settings ▸ Sick mode; the keys and defaults are the ones SickMode reads.
    @AppStorage(TemperatureUnit.key, store: SharedDefaults.suite) private var storedUnit: TemperatureUnit?
    // Watched so amounts on the Today tiles relabel in a volume unit picked in Settings.
    @AppStorage(VolumeUnit.key, store: SharedDefaults.suite) private var volume: VolumeUnit = .ml
    /// Watched so Latest re-sorts when Settings switches a feeding or sleep to its start time.
    @AppStorage(ActivityRecency.feedingShowsStartKey, store: SharedDefaults.suite) private var feedingShowsStart = false
    @AppStorage(ActivityRecency.sleepShowsStartKey, store: SharedDefaults.suite) private var sleepShowsStart = false
    @AppStorage(SickMode.feverLineKey, store: SharedDefaults.suite) private var feverLineCelsius = SickMode.defaultFeverLine
    @AppStorage(SickMode.suggestKey, store: SharedDefaults.suite) private var suggestsSickMode = true
    // Settings ▸ Today tiles; `nil` until changed, which is the default four (``TodayTiles``).
    @AppStorage(TodayTiles.key, store: SharedDefaults.suite) private var todayTilesRaw: String?
    @AppStorage(ForecastPreferences.enabledKey, store: SharedDefaults.suite) private var showsEstimates = false
    @AppStorage(ForecastPreferences.tilesKey, store: SharedDefaults.suite) private var estimatesOnTiles = true
    @AppStorage(ForecastPreferences.sectionKey, store: SharedDefaults.suite) private var showsWhatsNext = true

    /// A request to convert a specific timer into a specific activity kind.
    private struct ConvertRequest: Identifiable {
        let timer: LocalEntity
        let kind: EntityKind
        var id: String { "\(timer.localID)-\(kind.rawValue)" }
    }

    /// A new reading, or the next dose pre-filled from the last one.
    private struct SickModeLog: Identifiable {
        let kind: EntityKind
        var template: LocalEntity?
        var id: String { template.map { $0.localID.uuidString } ?? kind.rawValue }
    }

    /// Wraps a milestone count so `.sheet(item:)` has an `Identifiable` to present.
    private struct MilestoneAsk: Identifiable {
        let count: Int
        var id: Int { count }
    }

    private let columns = [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)]

    /// Latest shows the newest record of each of these, however old it is.
    private let recentKinds: [EntityKind] = [.feeding, .change, .sleep, .tummyTime, .pumping,
                                             .medication, .note, .weight, .height,
                                             .headCircumference, .temperature, .bmi]

    init(selectedChildID: Binding<Int>) {
        _selectedChildID = selectedChildID
        let child = selectedChildID.wrappedValue
        let childKind = EntityKind.child.rawValue
        let timerKind = EntityKind.timer.rawValue
        recentCutoff = RecentRows.cutoff()
        _allEntities = Query(RecentRows.descriptor(childID: child, cutoff: recentCutoff))
        _children = Query(filter: #Predicate<LocalEntity> { $0.kindRaw == childKind },
                          sort: \LocalEntity.timestamp, order: .reverse)
        _timers = Query(filter: #Predicate<LocalEntity> { $0.kindRaw == timerKind },
                        sort: \LocalEntity.timestamp, order: .reverse)
    }

    var body: some View {
        NavigationStack(path: $navPath) {
            FoldSplitView {
                sidePane
            } main: { split in
                #if DEBUG
                // `BB_HOME_SCROLL=today|next`: start with Today or What's next at the top, for the
                // estimates screenshots.
                ScrollViewReader { proxy in
                    mainPane(split: split).task {
                        guard let target = ProcessInfo.processInfo.environment["BB_HOME_SCROLL"] else { return }
                        try? await Task.sleep(for: .milliseconds(300))
                        proxy.scrollTo("home-\(target)", anchor: .top)
                    }
                }
                #else
                mainPane(split: split)
                #endif
            }
            .background(BBColor.surface)
            .accessibilityIdentifier("screen-home")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: EntityKind.self) { kind in
                // Today's list, so it moves to the new day at midnight like the rest of Home.
                SwiftUI.TimelineView(.dayChange) { timeline in
                    DayTimelineView(kind: kind, childID: selectedChildID, day: max(timeline.date, Date.now))
                }
            }
            .sheet(item: $addKind) { kind in
                EntityEditorView(kind: kind, childID: selectedChildID)
            }
            .sheet(isPresented: $showAllActivities, onDismiss: {
                // Open the editor only after the "More" sheet is fully gone.
                if let pendingAddKind { addKind = pendingAddKind; self.pendingAddKind = nil }
            }) {
                AllActivitiesSheet(
                    showsSickMode: sickModeStart == nil,
                    opensLarge: typeSize.isAccessibilitySize,
                    onPick: { kind in pendingAddKind = kind; showAllActivities = false },
                    onStartSickMode: {
                        sickMode.turnOn(selectedChildID, at: .now, source: .addSheet)
                        showAllActivities = false
                    })
            }
            .sheet(item: $editing) { entity in
                EntityEditorView(kind: entity.kind, childID: selectedChildID, entity: entity)
            }
            .sheet(item: $repeatingDose) { dose in
                EntityEditorView(kind: .medication, childID: dose.childID ?? selectedChildID, template: dose)
            }
            .sheet(item: $sickModeLog) { log in
                EntityEditorView(kind: log.kind, childID: log.template?.childID ?? selectedChildID,
                                 template: log.template, source: .sickMode)
            }
            .sheet(isPresented: $startingTimer) {
                StartTimerSheet(childID: selectedChildID)
            }
            .sheet(item: $editingTimer) { EditTimerSheet(timer: $0) }
            .sheet(item: $convertRequest) { request in
                EntityEditorView(kind: request.kind,
                                 childID: request.timer.childID ?? selectedChildID,
                                 sourceTimer: request.timer)
            }
            .sheet(item: $stoppingTimer, onDismiss: {
                // Open the detail editor only after the Stop sheet is fully gone.
                if let pendingConvert { convertRequest = pendingConvert; self.pendingConvert = nil }
            }) { timer in
                StopTimerSheet(timer: timer,
                               onLog: { kind in stopTimer(timer, as: kind) },
                               onResume: { resumeTimer(timer); stoppingTimer = nil },
                               onDiscard: { discardTimer(timer); stoppingTimer = nil })
            }
            .sheet(item: $milestoneAsk, onDismiss: finishMilestoneAsk) { ask in
                SupportMilestoneSheet(
                    count: ask.count,
                    onSupport: { acceptedNudge = true; milestoneAsk = nil },
                    onDismiss: { milestoneAsk = nil })
            }
            .sheet(isPresented: $showingSupporter) { SupporterSheet(source: supporterSource) }
            .refreshable { await sync.sync() }
            .onChange(of: router.openTimerLocalID) { _, id in showTimer(id) }
            .onChange(of: router.stopTimerLocalID) { _, id in openStop(id) }
            .onChange(of: router.convertTarget) { _, target in openConvert(target) }
            .onChange(of: router.openDayKind) { _, kind in openDay(kind) }
            .onChange(of: router.repeatDoseLocalID) { _, id in openRepeatDose(id) }
            .onAppear {
                // handle a deep link that arrived before this view existed
                showTimer(router.openTimerLocalID)
                openStop(router.stopTimerLocalID)
                openConvert(router.convertTarget)
                openDay(router.openDayKind)
                openRepeatDose(router.repeatDoseLocalID)
                refreshRatingBar()
                #if DEBUG
                if let raw = ProcessInfo.processInfo.environment["BB_OPEN"], !children.isEmpty {
                    if raw == "timer", !startingTimer {
                        startingTimer = true
                    } else if let kind = EntityKind(rawValue: raw), addKind == nil {
                        addKind = kind
                    }
                }
                #endif
            }
            .overlay {
                if children.isEmpty { ContentUnavailableView(
                    "No Children", systemImage: "person.crop.circle.badge.questionmark",
                    description: Text("Add a child in Baby Buddy to get started.")) }
            }
            // Above the quick-add stack and the empty state: while the gentle ask is up it is the
            // only thing on screen that should be reachable.
            .overlay {
                if inlineNudge == .gentleAsk, !nudgesSilenced {
                    SupportGentleAskCard(
                        onSupport: { acceptNudge(.gentle) },
                        onDismiss: { dismissNudge(.gentle) })
                }
            }
            .task(id: nudgeCheck) { await considerNudge() }
            .onChange(of: scenePhase) { _, phase in
                // A returning customer gets the ask, rather than only ever a cold launch.
                if phase == .active { nudgeCheck += 1; refreshRatingBar() }
            }
            .onChange(of: nudgesSilenced) { _, silenced in
                if silenced { withdrawNudges() }
            }
        }
    }

    // MARK: Panes

    /// Home as a phone draws it. On iPhone Duo's open display it is the pane right of the fold,
    /// and in sick mode its running timers move to the side pane.
    private func mainPane(split: Bool) -> some View {
        let usesToolbarAdd = split || hasVerticalBar
        return ScrollView {
            VStack(spacing: 18) {
                if showsRatingBar, sickModeStart == nil {
                    RatingBar(onRate: rateFromBar, onDismiss: dismissRatingBar)
                }
                header

                if let startedAt = sickModeStart {
                    sickHome(startedAt: startedAt, part: split ? .main : .all)
                } else {
                    if suggestsSickMode, let reading = SickMode.bannerReading(
                        SickMode.readings(childEntities, unit: unit), state: sickMode[selectedChildID],
                        line: feverLine) {
                        FeverBanner(
                            reading: reading, unit: unit,
                            onStart: { sickMode.turnOn(selectedChildID, at: reading.time, source: .banner) },
                            onDismiss: {
                                sickMode.dismissBanner(selectedChildID, reading: reading.entity.localID)
                                Analytics.sickModeBannerDismissed()
                            })
                        // `task(id:)` rather than onAppear: a newer reading can replace this one
                        // while the banner stays on screen.
                        .task(id: reading.entity.localID) {
                            sickMode.countBanner(selectedChildID, reading: reading.entity.localID)
                        }
                    }

                    if activeTimers.isEmpty {
                        startTimerCard
                    } else {
                        timerHeroes
                    }

                    let doses = waitingDoses
                    if !doses.isEmpty { nextDoseSection(doses) }

                    if inlineNudge == .banner, !nudgesSilenced {
                        SupportBanner(
                            onSupport: { acceptNudge(.banner) },
                            onDismiss: { dismissNudge(.banner) })
                    }

                    todayAndNext
                    // The newest of a kind nobody has logged lately is older than `allEntities` reaches.
                    OlderRows(childID: selectedChildID,
                              kinds: RecentRows.missing(RecentRows.bulkyKinds, from: allEntities),
                              before: recentCutoff) { older in
                        // "3 minutes ago" and which feed or sleep is newest change with the clock, so
                        // Latest redraws each minute, as Today does with estimates on.
                        SwiftUI.TimelineView(.everyMinute) { timeline in
                            let now = max(timeline.date, Date.now)
                            let latest = latestEvents(now: now, older: older)
                            if !latest.isEmpty { latestSection(latest, now: now) }
                        }
                    }
                }
            }
            .padding(.horizontal)
            .padding(.top, 8)
            // Leave room so the last row can scroll clear of the floating add button.
            .padding(.bottom, usesToolbarAdd ? 24 : 88)
        }
        .toolbar {
            if usesToolbarAdd, !children.isEmpty {
                AddToolbarItem(title: quickAddOpen ? String(localized: "Close") : String(localized: "Add"),
                               isOpen: quickAddOpen) {
                    withAnimation(QuickAddMenu.spring) { quickAddOpen.toggle() }
                }
            }
        }
        // Below the scroll view, not over it, so it never covers a row. On the open display it goes
        // under the timeline left of the fold, clear of the timers; in sick mode the timers move
        // left, so it stays here.
        .undoToastFooter(when: !split || sickModeStart != nil, bottomPadding: usesToolbarAdd ? 12 : 84)
        .overlay {
            if !children.isEmpty {
                QuickAddMenu(
                    isOpen: $quickAddOpen,
                    showsButton: !usesToolbarAdd,
                    onStartTimer: { startingTimer = true },
                    onLog: { addKind = $0 },
                    onMore: { showAllActivities = true })
            }
        }
    }

    /// Left of the fold on the open display: today's timeline, or in sick mode the running timers
    /// above the sick timeline. Edits open from Home's own sheet, so folding the phone with one
    /// open, which takes this pane away, doesn't close it.
    @ViewBuilder private var sidePane: some View {
        if let startedAt = sickModeStart {
            ScrollView {
                sickHome(startedAt: startedAt, part: .side)
                    .padding(.horizontal)
                    .padding(.top, 8)
                    .padding(.bottom, 24)
            }
        } else {
            SwiftUI.TimelineView(.dayChange) { timeline in
                DayTimelineView(kind: nil, childID: selectedChildID, day: max(timeline.date, Date.now),
                                onEdit: { editing = $0 })
            }
            .undoToastFooter()
        }
    }

    // MARK: Support nudge

    /// Whether the ask has been settled since the surface went up — by tipping from another entry
    /// point, or by switching the reminders off.
    ///
    /// The policy is consulted once, at the moment a nudge is due; this is the live half of the same
    /// two rules, because the customer can reach Settings (the tab bar stays live, and the banner
    /// never blocked anything) while a nudge is on screen. Without it, a banner keeps asking someone
    /// who has just paid — and `isBusy` would hold it there for the rest of the session.
    private var nudgesSilenced: Bool {
        purchases.isSupporter || !supportRemindersEnabled
    }

    /// Take back whatever is on screen. Not a dismissal: nobody refused this ask, it stopped being
    /// the right thing to show — so the retirement tally and the snooze are both left alone.
    private func withdrawNudges() {
        withAnimation(.snappy(duration: 0.2)) { inlineNudge = .none }
        milestoneAsk = nil
    }

    /// Whether something else has the screen. Every sheet, the editor, the quick-add stack, both
    /// halves of the timer-stop flow, the app lock, and the no-children empty state all count: a
    /// nudge landing on a tired parent mid-log is the exact thing this policy exists to avoid. So
    /// does a sick child: nobody should be asked for a tip over a fever.
    private var isBusy: Bool {
        addKind != nil || editing != nil || startingTimer || quickAddOpen || showAllActivities
            || pendingAddKind != nil || stoppingTimer != nil || editingTimer != nil || convertRequest != nil
            || pendingConvert != nil || showingSupporter || router.showSupporter
            || inlineNudge != .none || milestoneAsk != nil
            || lock.isLocked || children.isEmpty || sickModeStart != nil
    }

    /// Ask the policy whether a support surface is due — a beat after the Dashboard settles.
    ///
    /// The delay earns its keep twice: a modal that arrives with the first frame reads as an ambush,
    /// and it gives a deep link or a restored sheet time to claim the screen first. So the guards are
    /// re-checked on the far side of it.
    ///
    /// Including the foreground check, which is not redundant: backgrounding doesn't disappear this
    /// view, so `.task` isn't cancelled and the continuation would otherwise fire during iOS's
    /// post-background wind-down. `present` would then stamp `lastNudge` — permanently consuming the
    /// once-ever gentle ask, or retiring a milestone — for a surface nobody ever saw. The state must
    /// be read live rather than from the captured `scenePhase`, which is snapshotted per body pass
    /// and is stale by the time the sleep returns.
    private func considerNudge() async {
        guard !isBusy else { return }
        try? await Task.sleep(for: .seconds(1.2))
        guard !Task.isCancelled, !isBusy,
              UIApplication.shared.applicationState == .active
        else { return }
        present(SupportNudgeStore.shared.pending(isSupporter: purchases.isSupporter,
                                                 config: purchases.supporterConfig))
    }

    /// Decide whether the rating bar is offered on this visit. Only when Home appears or the app
    /// comes back, never mid-visit: a bar arriving at the top would move every button down under a
    /// thumb. It stays out of sick mode, like every other ask.
    private func refreshRatingBar() {
        showsRatingBar = !children.isEmpty && sickModeStart == nil
            && SupportNudgeStore.shared.ratingIsDue(syncIsHealthy: sync.isHealthy)
        if showsRatingBar { SupportNudgeStore.shared.markRatingShown() }
    }

    /// The bar or its Rate button: Apple's rating prompt, over Home, and the bar is done for good.
    /// StoreKit decides whether the prompt appears (three times a year at most, never in
    /// TestFlight) and doesn't say, so a tap can show nothing. Settings keeps the App Store link.
    private func rateFromBar() {
        SupportNudgeStore.shared.markRated()
        Analytics.ratingPromptCompleted()
        withAnimation(.snappy(duration: 0.2)) { showsRatingBar = false }
        requestReview()
    }

    private func dismissRatingBar() {
        SupportNudgeStore.shared.markRatingDismissed()
        withAnimation(.snappy(duration: 0.2)) { showsRatingBar = false }
    }

    /// Put a due nudge on screen and record that it was shown (which restarts the interval cap).
    ///
    /// The silencing check is here as well as at each render site so all three surfaces obey it
    /// identically — the milestone sheet has no `if` of its own to hang it off, and without this the
    /// `BB_NUDGE` force would show a milestone to a supporter while suppressing the other two.
    private func present(_ nudge: SupportNudge) {
        guard nudge != .none, !nudgesSilenced else { return }
        SupportNudgeStore.shared.markShown(nudge)
        showsRatingBar = false // one ask on screen at a time
        acceptedNudge = false
        if let count = nudge.milestoneCount {
            milestoneAsk = MilestoneAsk(count: count)
        } else {
            withAnimation(.snappy(duration: 0.25)) { inlineNudge = nudge }
        }
    }

    /// The blue button on the gentle ask or the banner: close the surface, then open the app's one
    /// purchase sheet, credited to the variant that sent them there.
    private func acceptNudge(_ variant: Analytics.NudgeVariant) {
        withAnimation(.snappy(duration: 0.2)) { inlineNudge = .none }
        openSupporter(from: variant == .banner ? .nudgeBanner : .nudgeGentle)
    }

    /// The quiet button, the scrim, or the banner's "×": one tap, counted against the retirement
    /// tally, and snoozed for the configured quiet window (three weeks by default).
    private func dismissNudge(_ variant: Analytics.NudgeVariant) {
        SupportNudgeStore.shared.markDismissed(variant, config: purchases.supporterConfig)
        withAnimation(.snappy(duration: 0.2)) { inlineNudge = .none }
    }

    /// The milestone sheet has finished dismissing. A swipe-down is a "no" every bit as much as
    /// "Not now" is; only the blue button isn't — and the supporter sheet can only be presented now
    /// that this one is fully gone.
    private func finishMilestoneAsk() {
        let accepted = acceptedNudge
        acceptedNudge = false
        if accepted {
            openSupporter(from: .nudgeMilestone)
        } else if !nudgesSilenced {
            // Withdrawn by ``withdrawNudges()`` rather than turned down — a tip from Settings or the
            // reminders switch isn't a refusal, so it must not count toward retirement.
            SupportNudgeStore.shared.markDismissed(.milestone, config: purchases.supporterConfig)
        }
    }

    /// Open the supporter sheet. The source is the whole conversion signal: a tip that follows
    /// carries it, so there is no separate "converted" event to join against.
    private func openSupporter(from source: Analytics.SupporterSource) {
        supporterSource = source
        showingSupporter = true
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                // Turns over at midnight; nothing else redraws Home just because the date changed.
                SwiftUI.TimelineView(.dayChange) { _ in
                    Text(PinnedDate.now, format: .dateTime.weekday(.wide).month().day())
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Text(currentChildName).font(.title.weight(.semibold))
                freshnessStamp
            }
            Spacer()
            avatar
        }
    }

    /// "Updated 4m ago" (or "Updating…" while a pull is in flight) — how fresh the cache is, since
    /// every "last fed" below is only as true as the last pull. Warning colour once it's older than
    /// the Settings threshold. Re-evaluated each minute by `TimelineView` so the age and the colour
    /// keep up without a sync.
    private var freshnessStamp: some View {
        SwiftUI.TimelineView(.periodic(from: .now, by: 60)) { context in
            if sync.status == .syncing {
                Label {
                    Text("Updating…")
                } icon: {
                    SpinningRefreshIcon()
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            } else {
                let stale = SyncFreshness.isStale(
                    lastSync: sync.lastSyncDate, now: context.date,
                    thresholdMinutes: stalenessThresholdMinutes)
                Label(SyncFreshness.label(lastSync: sync.lastSyncDate, now: context.date),
                      systemImage: stale ? "exclamationmark.arrow.triangle.2.circlepath"
                                         : "arrow.triangle.2.circlepath")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(stale ? BBColor.warning : .secondary)
            }
        }
    }

    private var avatar: some View {
        let photo = ChildAvatar(
            pictureURL: currentChild?.payloadObject["picture"] as? String,
            initial: String(currentChildName.prefix(1)),
            size: 42)
        return Group {
            if children.count > 1 {
                Menu {
                    ForEach(children, id: \.serverID) { child in
                        Button {
                            if let id = child.serverID { selectedChildID = id }
                        } label: {
                            Label(childName(child), systemImage: child.serverID == selectedChildID
                                  ? "checkmark" : "person.crop.circle")
                        }
                    }
                } label: { photo }
                .accessibilityLabel("Current child, \(currentChildName)")
                .accessibilityHint("Switch child")
            } else {
                photo // decorative — the child's name is shown in the header beside it
            }
        }
    }

    // MARK: Sick mode

    private var sickModeStart: Date? { sickMode[selectedChildID].startedAt }
    private var unit: TemperatureUnit { storedUnit ?? .region }
    private var feverLine: Double { unit.convert(feverLineCelsius, from: .celsius) }

    /// Home while sick mode is on for this child: the sick layout, with running timers above it.
    private func sickHome(startedAt: Date, part: SickHomePart) -> some View {
        SickHomeView(
            childID: selectedChildID, startedAt: startedAt, entities: childEntities, unit: unit, line: feverLine,
            part: part,
            timers: { if !activeTimers.isEmpty { timerHeroes } },
            onLogTemperature: { sickModeLog = SickModeLog(kind: .temperature) },
            onLogDose: { sickModeLog = SickModeLog(kind: .medication, template: $0) },
            onEdit: { editing = $0 },
            onSeeAll: { router.showTimeline = true },
            onEnd: { sickMode.turnOff(selectedChildID, source: $0, in: context) },
            onKeepOn: {
                sickMode.keepOn(selectedChildID, until: .now.addingTimeInterval(86_400))
                Analytics.sickModeKeptOn()
            })
    }

    // MARK: Active timer

    private var timerHeroes: some View {
        VStack(spacing: 12) {
            ForEach(activeTimers) { timerHero($0) }
        }
    }

    private func timerHero(_ timer: LocalEntity) -> some View {
        let started = timer.timestamp.formatted(date: .omitted, time: .shortened)
        // Edit sits beside the title; at the largest sizes it goes under the start time.
        let header = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
        return BBCard {
            VStack(alignment: .leading, spacing: 12) {
                header {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 8) {
                            // At the largest sizes the dot took a column of its own and squeezed the
                            // title; the title says "running" anyway.
                            if timer.stoppedAt == nil, !typeSize.isAccessibilitySize {
                                RunningDot().accessibilityHidden(true)
                            }
                            Text(timerTitle(timer))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(timer.stoppedAt == nil ? BBColor.success : .secondary)
                            Spacer()
                        }
                        Group {
                            if let stoppedAt = timer.stoppedAt {
                                Text(EntityFormatting.clock(stoppedAt.timeIntervalSince(timer.timestamp)))
                                    .monospacedDigit()
                            } else {
                                Text(timer.timestamp, style: .timer)
                            }
                        }
                        .font(BBFont.timer)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        Text("Started \(started)")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    // Read the timer as one phrase; the live seconds aren't announced (they'd fire
                    // VoiceOver every second), but the label and start time are, and a stopped
                    // timer's frozen duration.
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(timer.stoppedAt.map {
                        String(localized: "\(timerTitle(timer)) after \(EntityFormatting.spokenDuration($0.timeIntervalSince(timer.timestamp))), started \(started)")
                    } ?? String(localized: "\(timerTitle(timer)), started \(started)"))
                    if timer.stoppedAt == nil {
                        Button { editingTimer = timer } label: { Label("Edit", systemImage: "pencil") }
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(BBColor.brandAccent)
                            // A bigger target without moving the label off the title's line.
                            .padding(10).contentShape(Rectangle()).padding(-10)
                            .accessibilityIdentifier("Edit \(timerTitle(timer))")
                    }
                }
                if timer.stoppedAt == nil {
                    if TimerActivity(timer: timer) == .feeding { sideButtons(timer) }
                    Button { beginStop(timer) } label: {
                        Label("Stop", systemImage: "stop.fill")
                    }
                    .buttonStyle(.bbStop)
                    // Every running timer has a "Stop", so a UI test picks its own timer's by name.
                    .accessibilityIdentifier("Stop \(timerTitle(timer))")
                } else {
                    // Stopped but not yet logged: pick up where the Stop sheet was left.
                    Button("Log timer") { stoppingTimer = timer }
                        .buttonStyle(.bbPrimary)
                }
            }
        }
    }

    /// Left and Right on a running feeding: the side being timed, and a tap to switch.
    private func sideButtons(_ timer: LocalEntity) -> some View {
        let sides = timer.feedingSides
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            ForEach(FeedingSides.Side.allCases) { side in
                let selected = sides.current == side
                let hint = selected ? String(localized: "Timing now")
                    : sides.current == nil ? String(localized: "Tap to start") : String(localized: "Tap to switch")
                Button {
                    LocalRepository(context: context).selectSide(side, for: timer)
                    Task { await liveActivity.reconcile() }
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(side.label).font(.headline)
                        FeedingSideTime(sides: sides, side: side, start: timer.timestamp)
                            .font(.title2.weight(.semibold))
                        Text(hint)
                            .font(.footnote.weight(selected ? .semibold : .regular))
                            .foregroundStyle(selected ? BBColor.successAccent : .secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(FeedingSideBackground(selected: selected, cornerRadius: BBRadius.tile))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(side.label)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private var startTimerCard: some View {
        Button { startingTimer = true } label: {
            BBCard {
                HStack(spacing: 12) {
                    // Beside the tile, the largest sizes left the title a word per line.
                    if !typeSize.isAccessibilitySize { ActivityTile(kind: .timer, size: 40, glyph: 21) }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Start a timer").font(.headline)
                        Text("Feeding, sleep, tummy time…")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(children.isEmpty)
    }

    /// Title shown above the timer. Uses the timer's name when set.
    private func timerTitle(_ timer: LocalEntity) -> String {
        let state = timer.stoppedAt == nil ? String(localized: "running") : String(localized: "stopped")
        if let name = timer.payloadObject["name"] as? String, !name.isEmpty {
            return String(localized: "\(EntityFormatting.timerName(name)) \(state)")
        }
        return String(localized: "Timer \(state)")
    }

    // MARK: Today

    /// Today, then What's next when it's chosen. Both read one estimate snapshot, redrawn each
    /// minute. Sick mode draws its own Home, so What's next never shows there.
    @ViewBuilder private var todayAndNext: some View {
        let tiles = showsEstimates && estimatesOnTiles
        let section = showsEstimates && showsWhatsNext
        if tiles || section {
            // On the minute, not a minute after Home appeared, so the tiles turn over at midnight.
            SwiftUI.TimelineView(.everyMinute) { timeline in
                // A save can arrive between ticks. Its end time must not read as being in the
                // future merely because the last scheduled date is a minute old.
                let now = max(timeline.date, Date.now)
                let forecast = ForecastCache.snapshot(
                    allEntities, childID: selectedChildID, lastSync: sync.lastSyncDate, now: now)
                VStack(spacing: 18) {
                    todaySection(now: now, forecast: tiles ? forecast : nil)
                    if section {
                        WhatsNextSection(snapshot: forecast, tilesShown: tiles, now: now).id("home-next")
                    }
                }
            }
        } else {
            SwiftUI.TimelineView(.dayChange) { timeline in
                todaySection(now: max(timeline.date, Date.now), forecast: nil)
            }
        }
    }

    /// The tiles chosen in Settings ▸ Today tiles; with none chosen the section is left out.
    @ViewBuilder private func todaySection(now: Date, forecast: ForecastSnapshot?) -> some View {
        let kinds = TodayTiles.decode(todayTilesRaw)
        if !kinds.isEmpty {
            VStack(alignment: .leading, spacing: 9) {
                SectionHeader(String(localized: "Today"))
                todayGrid(kinds, now: now, forecast: forecast)
            }
            .id("home-today")
        }
    }

    private func todayGrid(_ kinds: [EntityKind], now: Date, forecast: ForecastSnapshot?) -> some View {
        // `allEntities` is newest first, so today's rows are a prefix: no need to read the rest.
        let day = Calendar.current.dateInterval(of: .day, for: now)
            ?? DateInterval(start: Calendar.current.startOfDay(for: now), duration: 86_400)
        // Last night's sleep began yesterday: its part after midnight counts today too.
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: day.start) ?? day.start
        let today = allEntities.prefix { $0.timestamp >= yesterday }.filter {
            $0.childID == selectedChildID && $0.syncState != .pendingDelete && $0.timestamp < day.end
                && ($0.timestamp >= day.start || ([.sleep, .tummyTime].contains($0.kind) && $0.seconds(in: day) > 0))
        }
        // Two columns at the largest sizes broke the labels a syllable per line.
        return LazyVGrid(columns: typeSize.isAccessibilitySize ? [GridItem(.flexible())] : columns, spacing: 9) {
            ForEach(kinds) { kind in
                metricLink(kind) {
                    MetricTile(kind: kind, label: TodayTiles.label(kind),
                               value: TodayTiles.value(kind, today: today, day: day, unit: unit),
                               detail: TodayTiles.detail(kind, today: today),
                               caption: kind == .feeding
                                   ? TodayTiles.lastSide(allEntities, childID: selectedChildID) : nil,
                               footer: forecast.flatMap { tileFooter(kind, forecast: $0, now: now) },
                               fillsRow: true)
                }
                // Latest repeats the label ("Pumping, …"), so UI tests find tiles by id.
                .accessibilityIdentifier("today-\(kind.rawValue)")
            }
        }
    }

    private func tileFooter(_ kind: EntityKind, forecast: ForecastSnapshot, now: Date) -> MetricTile.Footer? {
        guard let recordKind = ForecastRecord.Kind(rawValue: kind.rawValue),
              let estimate = forecast.tileEstimate(recordKind) else { return nil }
        let time = ForecastFormat.time(estimate.window.midpoint, now: now)
        return MetricTile.Footer(label: estimate.kind.tileLabel, time: "~\(time)",
                                 spoken: estimate.kind.tileSpokenText(time))
    }

    /// Wrap a "Today" tile so tapping it pushes a single-day, single-kind timeline slice.
    private func metricLink<Content: View>(_ kind: EntityKind,
                                           @ViewBuilder _ tile: () -> Content) -> some View {
        NavigationLink(value: kind) { tile() }
            .buttonStyle(.plain)
    }

    // MARK: Next dose

    /// Medications whose next dose isn't OK yet, each with a countdown. The timeline redraws at
    /// each dose's time, so a row leaves as soon as its dose is OK. (Its `context.date` is the
    /// schedule entry, which for an explicit schedule starts at the first dose — hence `.now`.)
    private func nextDoseSection(_ doses: [(dose: LocalEntity, next: Date)]) -> some View {
        SwiftUI.TimelineView(.explicit(doses.map(\.next))) { _ in
            let now = Date.now
            let waiting = doses.filter { $0.next > now }
            if !waiting.isEmpty {
                VStack(alignment: .leading, spacing: 9) {
                    SectionHeader(String(localized: "Next dose"))
                    VStack(spacing: 9) {
                        ForEach(waiting, id: \.dose.localID) { wait in
                            Button { editing = wait.dose } label: {
                                nextDoseRow(wait.dose, next: wait.next, now: now)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private func nextDoseRow(_ dose: LocalEntity, next: Date, now: Date) -> some View {
        let name = dose.payloadObject["name"] as? String ?? String(localized: "Medication")
        let time = next.formatted(date: .omitted, time: .shortened)
        return BBCard(cornerRadius: BBRadius.row, padding: 13) {
            HStack(spacing: 12) {
                ActivityTile(kind: .medication, size: 40, glyph: 21)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.subheadline.weight(.semibold))
                    Text("Next dose OK at \(time)").font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Text(timerInterval: now...next, countsDown: true)
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), next dose OK at \(time)")
    }

    // MARK: Latest

    private func latestSection(_ latestEvents: [LocalEntity], now: Date) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            SectionHeader(String(localized: "Latest"))
            VStack(spacing: 9) {
                ForEach(latestEvents) { entity in
                    Button { router.showTimelineKind = entity.kind } label: { EventRow(entity: entity, now: now) }
                        .buttonStyle(.plain)
                }
            }
        }
    }

    /// Show a timer whose widget, Live Activity or alert was tapped: switch to its child. The tap
    /// isn't a Stop, so the timer keeps running.
    private func showTimer(_ id: UUID?) {
        guard let id else { return }
        router.openTimerLocalID = nil
        if let child = timers.first(where: { $0.localID == id })?.childID {
            selectedChildID = child
        }
    }

    /// Stop on a widget or Live Activity for an untyped timer: stop it and ask what to log.
    private func openStop(_ id: UUID?) {
        guard let id,
              let timer = timers.first(where: { $0.localID == id })
        else { return }
        router.stopTimerLocalID = nil
        beginStop(timer)
    }

    /// Open a new dose pre-filled from the one a tapped medication reminder was about. Looked up in
    /// the store, not the selected child's query, since the dose may be a sibling's.
    private func openRepeatDose(_ id: UUID?) {
        guard let id else { return }
        router.repeatDoseLocalID = nil
        if let dose = LocalStore.fetch(localID: id, in: context), dose.kind == .medication {
            repeatingDose = dose
        }
    }

    /// Open the pre-filled convert editor for a timer arriving via deep link — the widget Stop
    /// button for activities that need extra fields (feeding/pumping).
    private func openConvert(_ target: DeepLinkRouter.ConvertTarget?) {
        guard let target,
              let timer = timers.first(where: { $0.localID == target.localID })
        else { return }
        // ponytail: the link's arrival stands in for the tap, a second or two later on a cold launch.
        // An intent that stops before opening the app would pin it exactly.
        stop(timer)
        convertRequest = ConvertRequest(timer: timer, kind: target.kind)
        router.convertTarget = nil
    }

    /// Push a kind's day timeline for a status-widget tile tap (same destination as the in-app
    /// "Today" tiles).
    private func openDay(_ kind: EntityKind?) {
        guard let kind else { return }
        navPath = [kind]
        router.openDayKind = nil
    }

    /// Stop tapped: the timer stops now, here and (once the DELETE lands) on the server, then the
    /// Stop sheet asks what to log it as.
    private func beginStop(_ timer: LocalEntity) {
        stop(timer)
        stoppingTimer = timer
    }

    private func stop(_ timer: LocalEntity) {
        guard timer.stoppedAt == nil else { return }
        LocalRepository(context: context).stopTimer(timer)
        Task { await sync.push() }
        Task { await liveActivity.reconcile() } // the Live Activity ends at Stop, not at Log
    }

    /// Stop was a mistake: the timer runs on from its original start.
    private func resumeTimer(_ timer: LocalEntity) {
        LocalRepository(context: context).resumeTimer(timer)
        Task { await sync.push() }
        Task { await liveActivity.reconcile() }
    }

    /// File a stopped timer as the chosen activity. Sleep/tummy time log in one tap; feeding and
    /// pumping need extra fields, so they defer to the pre-filled convert editor (opened once the
    /// Stop sheet has dismissed). The timer's existing type may be overridden by the picker.
    private func stopTimer(_ timer: LocalEntity, as kind: EntityKind) {
        guard TimerActivity(convertKind: kind)?.isInstantLoggable == true else {
            pendingConvert = ConvertRequest(timer: timer, kind: kind)
            stoppingTimer = nil
            return
        }
        LocalRepository(context: context).convertTimer(timer, to: kind, payload: timer.stoppedTimerPayload())
        let activity = TimerActivity(convertKind: kind)?.rawValue ?? "other"
        Analytics.timerStopped(activity: activity, source: .app)
        Task { await sync.push() }
        Task { await liveActivity.reconcile() } // end the Live Activity for the stopped timer
        stoppingTimer = nil
    }

    /// Discard a stopped timer without logging anything.
    private func discardTimer(_ timer: LocalEntity) {
        LocalRepository(context: context).discardStoppedTimer(timer)
        Task { await sync.push() }
        Task { await liveActivity.reconcile() } // end the Live Activity for the discarded timer
    }

    // MARK: Derived data

    private var childEntities: [LocalEntity] {
        allEntities.filter { $0.childID == selectedChildID && $0.syncState != .pendingDelete }
    }

    private var currentChild: LocalEntity? { children.first { $0.serverID == selectedChildID } }

    private var currentChildName: String {
        currentChild.map { childName($0, firstOnly: true) } ?? "Baby Buddy"
    }

    private func childName(_ entity: LocalEntity, firstOnly: Bool = false) -> String {
        let p = entity.payloadObject
        let first = p["first_name"] as? String ?? ""
        let last = p["last_name"] as? String ?? ""
        if firstOnly { return first.isEmpty ? (last.isEmpty ? String(localized: "Child") : last) : first }
        let name = [first, last].filter { !$0.isEmpty }.joined(separator: " ")
        return name.isEmpty ? String(localized: "Child") : name
    }

    /// The newest record of each of `recentKinds`, newest first, from one pass over the history.
    /// Feedings and sleeps go by when they ended, so the newest start isn't always the one.
    private func latestEvents(now: Date, older: [LocalEntity]) -> [LocalEntity] {
        let byKind = Dictionary(grouping: childEntities + older, by: \.kind)
        return recentKinds.compactMap { kind -> LocalEntity? in
            guard let rows = byKind[kind] else { return nil }
            guard kind == .feeding || kind == .sleep else { return rows.first }
            // Rows are newest start first, and this runs every minute: only the newest few can have
            // ended last, so don't decode the whole history's start and end each time.
            return rows.prefix(5).map { ($0, $0.activityRecency(now: now).date) }.max { $0.1 < $1.1 }?.0
        }
            .map { ($0, $0.activityRecency(now: now).date) }
            .sorted { $0.1 > $1.1 }
            .map(\.0)
    }

    /// The newest dose of each medication whose next dose is still ahead, soonest first.
    private var waitingDoses: [(dose: LocalEntity, next: Date)] {
        MedicationReminderPolicy.latestDoses(childEntities)
            .compactMap { dose in MedicationReminderPolicy.nextDose(after: dose).map { (dose, $0) } }
            .filter { $0.next > .now }
            .sorted { $0.next < $1.next }
    }

    /// Running timers, and stopped ones not yet logged or discarded (whose DELETE may be queued).
    private var activeTimers: [LocalEntity] {
        timers.filter {
            $0.childID == selectedChildID && ($0.isRunningTimer || $0.stoppedAt != nil)
        }
    }
}

/// A child's rows of `kinds` from before Home's own query starts (``RecentRows/older``), so Latest
/// can show a kind nobody has logged lately. With every kind logged lately it reads nothing.
private struct OlderRows<Content: View>: View {
    @Query private var rows: [LocalEntity]
    private let content: ([LocalEntity]) -> Content

    init(childID: Int, kinds: [EntityKind], before cutoff: Date,
         @ViewBuilder content: @escaping ([LocalEntity]) -> Content) {
        self.content = content
        _rows = Query(RecentRows.older(childID: childID, kinds: kinds, before: cutoff))
    }

    var body: some View { content(rows) }
}

// MARK: - Quick-add menu

/// The floating "+" action and its quick-action stack. Tapping the button dims the screen and
/// fans up a column of labeled actions — Start timer and the record types chosen in Settings —
/// over a "More…" row that opens the full activity list. The "+" morphs into an "×" while open.
private struct QuickAddMenu: View {
    @Binding var isOpen: Bool
    /// False when the + is in the rail and the stack opens on its own.
    var showsButton = true
    var onStartTimer: () -> Void
    var onLog: (EntityKind) -> Void
    var onMore: () -> Void

    /// The record types surfaced directly in the stack, as chosen in Settings; the rest live
    /// behind "More…".
    @AppStorage(QuickLogMenu.key, store: SharedDefaults.suite) private var quickKindsRaw: String?
    static let spring = Animation.spring(response: 0.32, dampingFraction: 0.82)
    private let tileSize: CGFloat = 46
    private var tileShape: RoundedRectangle { RoundedRectangle(cornerRadius: 46 * 0.29, style: .continuous) }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if isOpen {
                Color.black.opacity(0.42)
                    .ignoresSafeArea()
                    .transition(.opacity)
                    .onTapGesture { close() }
            }
            VStack(alignment: .trailing, spacing: 12) {
                if isOpen {
                    ForEach(QuickLogMenu.decode(quickKindsRaw)) { kind in
                        actionRow(label: QuickLogMenu.label(kind), kind: kind) {
                            if kind == .timer { onStartTimer() } else { onLog(kind) }
                        }
                    }
                    moreRow
                }
                if showsButton { fab }
            }
            .padding(.trailing, 20)
            .padding(.bottom, 16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
    }

    private var fab: some View {
        FloatingAddButton(rotated: isOpen,
                          accessibilityLabelText: isOpen ? String(localized: "Close") : String(localized: "Add")) {
            withAnimation(Self.spring) { isOpen.toggle() }
        }
    }

    /// A labeled quick action: a tinted glyph tile beside a pill label. Closes the menu, then
    /// runs `action` so the resulting sheet presents after the dim has dismissed.
    private func actionRow(label: String, kind: EntityKind, action: @escaping () -> Void) -> some View {
        Button {
            close()
            action()
        } label: {
            HStack(spacing: 10) {
                pill(label)
                tile(fill: BBColor.activity(kind)) { kind.icon(23) }
            }
        }
        .buttonStyle(.plain)
        .transition(.move(edge: .trailing).combined(with: .opacity))
    }

    private var moreRow: some View {
        Button {
            close()
            onMore()
        } label: {
            HStack(spacing: 10) {
                pill(String(localized: "More…"))
                tile(fill: BBColor.note) {
                    Image(systemName: "ellipsis").font(.system(size: 18, weight: .semibold))
                }
            }
        }
        .buttonStyle(.plain)
        .transition(.move(edge: .trailing).combined(with: .opacity))
    }

    /// A solid, filled glyph tile for the stack: the activity color as an opaque fill with a white
    /// glyph. High contrast for every kind and clearly legible over the dim — the shared
    /// translucent ``ActivityTile`` muddied against the dark backdrop.
    private func tile<Glyph: View>(fill: Color, @ViewBuilder glyph: () -> Glyph) -> some View {
        glyph()
            .foregroundStyle(.white)
            .frame(width: tileSize, height: tileSize)
            .background(fill, in: tileShape)
            .shadow(color: .black.opacity(0.18), radius: 5, y: 2)
    }

    private func pill(_ text: String) -> some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .lineLimit(2)
            .multilineTextAlignment(.trailing)
            .fixedSize(horizontal: false, vertical: true) // wrap at the largest sizes, don't truncate
            .foregroundStyle(.primary)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(BBColor.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .shadow(color: .black.opacity(0.12), radius: 5, y: 2)
    }

    private func close() { withAnimation(Self.spring) { isOpen = false } }
}

// MARK: - All activities sheet

/// The full activity picker reached from the quick-add stack's "More…" row: every loggable
/// record type as a tinted glyph tile, grouped into everyday logs and measurements, and a way into
/// sick mode while it's off.
private struct AllActivitiesSheet: View {
    @Environment(\.dismiss) private var dismiss
    var showsSickMode: Bool
    var onPick: (EntityKind) -> Void
    var onStartSickMode: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    private let logKinds: [EntityKind] = [.feeding, .change, .sleep, .tummyTime, .pumping, .note]
    private let measureKinds: [EntityKind] = [.weight, .height, .headCircumference, .temperature, .bmi, .medication]
    /// A wide sheet, on iPhone Duo's open display, fits each group on one row of six.
    @State private var wide = false
    /// Half height on a phone. The open display is short for its width, and a wide sheet opens
    /// full height there so the sick mode row isn't cut off. So do the largest text sizes, and the
    /// front display of iPhone Duo (see ``openTallEnough()``).
    @State private var detent: PresentationDetent
    /// The middle of the first Measure tile and the bottom of the visible sheet, in global
    /// coordinates, for ``openTallEnough()``. Zero until measured.
    @State private var measureMid: CGFloat = 0
    @State private var visibleBottom: CGFloat = 0
    @State private var checkedHeight = false
    /// Fewer columns at the largest sizes, so the labels fit.
    private var columns: [GridItem] {
        let count = typeSize.isAccessibilitySize ? (wide ? 2 : 1) : (wide ? 6 : 3)
        return Array(repeating: GridItem(.flexible()), count: count)
    }

    init(showsSickMode: Bool, opensLarge: Bool, onPick: @escaping (EntityKind) -> Void,
         onStartSickMode: @escaping () -> Void) {
        self.showsSickMode = showsSickMode
        self.onPick = onPick
        self.onStartSickMode = onStartSickMode
        _detent = State(initialValue: opensLarge ? .large : .medium)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    section(String(localized: "Log"), logKinds)
                    section(String(localized: "Measure"), measureKinds)
                    if showsSickMode { sickModeRow }
                }
                .padding()
            }
            .accessibilityIdentifier("screen-add-activity")
            .trackingWide($wide)
            .onChange(of: wide) { if wide { detent = .large } }
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { visibleBottom = $0 }
            .task(id: visibleBottom) { await openTallEnough() }
            .background(BBColor.surface)
            .navigationTitle("Add Activity")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large], selection: $detent)
    }

    /// Opens the sheet full height when less than half of the first Measure row shows at half
    /// height, as on iPhone Duo's front display, which is short for its width. Waits for the
    /// presenting sheet to hold still, then decides once, as ``StopTimerSheet`` does.
    private func openTallEnough() async {
        guard !checkedHeight, visibleBottom > 0, measureMid > 0 else { return }
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled, !checkedHeight else { return }
        checkedHeight = true
        if detent == .medium, measureMid > visibleBottom { detent = .large }
    }

    /// Board j2: starting sick mode by hand, for when there's no fever reading to offer it.
    private var sickModeRow: some View {
        Button(action: onStartSickMode) {
            BBCard(cornerRadius: BBRadius.row, padding: 13) {
                HStack(spacing: 12) {
                    ActivityTile(kind: .temperature, size: 40, glyph: 21, color: BBColor.danger)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Start sick mode").font(.subheadline.weight(.semibold))
                        Text("Temperatures, doses and diapers on one screen")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func section(_ title: String, _ kinds: [EntityKind]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title)
            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(kinds) { kind in
                    Button { onPick(kind) } label: {
                        VStack(spacing: 7) {
                            ActivityTile(kind: kind, size: 56, glyph: 27)
                            Text(QuickLogMenu.label(kind))
                                .font(.caption).foregroundStyle(.secondary)
                                // Shrinks a little rather than wrap: two lines hyphenated "Tempera- / ture".
                                .lineLimit(1).minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).midY } action: {
                        if kind == measureKinds.first { measureMid = $0 }
                    }
                }
            }
        }
    }
}

/// Continuously rotating refresh glyph shown in the header while a sync pull is in flight.
/// Respects Reduce Motion by staying static when enabled.
private struct SpinningRefreshIcon: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var spinning = false

    var body: some View {
        Image(systemName: "arrow.triangle.2.circlepath")
            .rotationEffect(.degrees(spinning ? 360 : 0))
            .animation(
                reduceMotion ? nil : .linear(duration: 1).repeatForever(autoreverses: false),
                value: spinning
            )
            .onAppear {
                if !reduceMotion { spinning = true }
            }
    }
}
