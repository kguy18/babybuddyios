import SwiftUI
import SwiftData
import UIKit

/// Merged chronological activity feed across all event kinds for the selected child, grouped
/// by day and laid out as a continuous left "rail": each event's tinted glyph tile is a node
/// on a spine that resets at every day boundary. Reads from the local cache.
struct TimelineView: View {
    @Environment(SyncEngine.self) private var sync
    @Environment(\.modelContext) private var context
    @Environment(DeepLinkRouter.self) private var router
    @Binding var selectedChildID: Int

    @Query(filter: #Predicate<LocalEntity> { $0.kindRaw == "child" }, sort: \.timestamp)
    private var children: [LocalEntity]
    @Query private var cachedTags: [CachedTag]
    /// Rows whose queued write the server refused, so the timeline can flag them.
    @Query(filter: #Predicate<PendingMutation> { $0.dispositionRaw != nil })
    private var blockedMutations: [PendingMutation]
    @State private var kindFilter: EntityKind?
    @State private var editing: LocalEntity?
    /// The record open in the right pane on iPhone Duo's open display.
    @State private var selected: LocalEntity?
    @State private var keyboardHeight: CGFloat = 0
    @State private var didAutoLoadHistory = false
    @State private var didSearchOlderHistory = false
    @State private var isSearchingAllOlderHistory = false
    @State private var searchText = ""
    @State private var appliedSearchText = ""
    @State private var searchResultsAreEmpty = false
    @State private var dateFrom: Date?
    @State private var dateTo: Date?
    @State private var showingFilters = false
    @State private var windowStart = TimelinePaging.initialStart(now: .now)
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Lowercased tag name → server `#RRGGBB` color, for tinting timeline chips.
    private var tagColors: [String: String] {
        Dictionary(
            cachedTags.compactMap { tag in tag.colorHex.map { (tag.name.lowercased(), $0) } },
            uniquingKeysWith: { first, _ in first })
    }

    var body: some View {
        let blockedIDs = Set(blockedMutations.map(\.localID))
        TimelineEvents(childID: selectedChildID, kind: kindFilter,
                       windowStart: isFilteringOrSearching ? nil : windowStart,
                       dateFrom: dateFrom, dateTo: dateTo) { events, oldestCached in
            timeline(events, oldestCached: oldestCached, blockedIDs: blockedIDs)
        }
    }

    private func timeline(_ events: [LocalEntity], oldestCached: Date?, blockedIDs: Set<UUID>) -> some View {
        // Compute once for both layouts and search analytics.
        let items = timelineItems(events)
        let tagColors = self.tagColors
        let hasMoreHistory = selectedChildID != 0 && sync.hasMoreHistory
        // A pull saves each kind separately. Keep showing progress until it finishes, even
        // if its first write has already extended the cache.
        let step: TimelinePaging.Step?
        if sync.isLoadingHistory || (isFilteringOrSearching && items.isEmpty && hasMoreHistory) {
            step = .server(horizon: sync.historyHorizon)
        } else {
            step = TimelinePaging.nextStep(windowStart: isFilteringOrSearching ? nil : windowStart,
                                           oldestCached: oldestCached, horizon: sync.historyHorizon,
                                           hasMoreHistory: hasMoreHistory)
        }
        return NavigationStack {
            // On iPhone Duo's open display the list goes left of the fold and the tapped record
            // opens right of it, ready to edit. Everywhere else the list is the whole screen.
            FoldSplitView {
                VStack(spacing: 0) {
                    paneHeader
                    results(items, tagColors: tagColors, blockedIDs: blockedIDs, step: step, split: true)
                }
            } main: { split in
                Group {
                    if split {
                        detailPane
                    } else {
                        // Split, the search field and the child pill are in the left pane's
                        // header instead: in the navigation bar they ran across the fold.
                        results(items, tagColors: tagColors, blockedIDs: blockedIDs, step: step, split: false)
                            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always),
                                        prompt: String(localized: "Search notes, tags, type…"))
                    }
                }
                .navigationTitle("Timeline")
                .toolbar {
                    if split {
                        // The bar keeps its title, which names the screen to VoiceOver, but shows
                        // nothing: in the middle of the bar it would sit on the fold.
                        ToolbarItem(placement: .principal) {
                            Color.clear.frame(width: 1, height: 1).accessibilityHidden(true)
                        }
                    } else {
                        ChildSwitcher(children: children, selectedChildID: $selectedChildID)
                        ToolbarItem(placement: .topBarTrailing) { filterButton }
                    }
                }
                // Folding the phone with a record open carries it into the phone's editor sheet.
                .onChange(of: split) { _, split in
                    if !split, let selected {
                        editing = selected
                        self.selected = nil
                    }
                }
            }
            .background(BBColor.surface)
            .accessibilityIdentifier("screen-timeline")
            // Here rather than on the empty search, which appears after the keyboard has.
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) {
                keyboardHeight = ($0.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect)?.height ?? 0
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                keyboardHeight = 0
            }
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: selectedChildID) { _, _ in
                windowStart = TimelinePaging.initialStart(now: .now)
                resetOlderSearch()
            }
            .onChange(of: appliedSearchText) { _, _ in resetOlderSearch() }
            .onChange(of: kindFilter) { _, _ in resetOlderSearch() }
            .onChange(of: dateFrom) { _, _ in resetOlderSearch() }
            .onChange(of: dateTo) { _, _ in resetOlderSearch() }
            .onChange(of: searchText) { previous, current in
                if !Self.hasSearchText(current) {
                    appliedSearchText = ""
                } else if !Self.hasSearchText(previous) {
                    Analytics.search(.started)
                }
            }
            .onChange(of: items.isEmpty, initial: true) { _, empty in
                searchResultsAreEmpty = empty
                if !empty { isSearchingAllOlderHistory = false }
            }
            .task(id: searchText) {
                let query = searchText
                guard Self.hasSearchText(query) else { return }
                let clock = ContinuousClock()
                let idleDeadline = clock.now + .milliseconds(700)
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                appliedSearchText = query
                try? await clock.sleep(until: idleDeadline)
                guard !Task.isCancelled else { return }
                Analytics.search(searchResultsAreEmpty ? .noResults : .completed)
            }
            .onAppear(perform: autoLoadOlderIfRequested)
            .onAppear { applyRequestedKind(router.showTimelineKind) }
            .onChange(of: router.showTimelineKind) { _, kind in applyRequestedKind(kind) }
            .sheet(item: $editing) { entity in
                EntityEditorView(kind: entity.kind, childID: selectedChildID, entity: entity)
            }
            .sheet(isPresented: $showingFilters) {
                TimelineFiltersView(kindFilter: $kindFilter, dateFrom: $dateFrom, dateTo: $dateTo)
            }
        }
    }

    /// Empty search and filter results have their own scroll view so their actions can scroll
    /// above the keyboard on iPhone Duo.
    @ViewBuilder private func results(
        _ items: [TimelineItem], tagColors: [String: String], blockedIDs: Set<UUID>,
        step: TimelinePaging.Step?, split: Bool
    ) -> some View {
        if items.isEmpty && isFilteringOrSearching {
            let searchHorizon = isSearchingAllOlderHistory ? sync.historyHorizon : nil
            ScrollView { noResults(step: step) }
                .scrollDismissesKeyboard(.never)
                // iPhone Duo (iOS 27.1) gives this scroll view no keyboard safe area, so the room
                // to scroll the actions above the keyboard is added here.
                .contentMargins(.bottom, keyboardHeight, for: .scrollContent)
                .task(id: searchHorizon) {
                    guard let searchHorizon, !Task.isCancelled, isSearchingAllOlderHistory else { return }
                    guard sync.hasMoreHistory, sync.historyError == nil else {
                        isSearchingAllOlderHistory = false
                        return
                    }
                    // Finish the current chunk if the search ends while it is in flight.
                    await Task { await sync.loadOlderHistory() }.value
                    if !Task.isCancelled && sync.historyHorizon >= searchHorizon {
                        isSearchingAllOlderHistory = false
                    }
                }
        } else {
            list(items, tagColors: tagColors, blockedIDs: blockedIDs, step: step, split: split)
        }
    }

    /// The day-grouped rows. `split` is the open display's left pane, where a tap opens the record
    /// in the right pane instead of a sheet, and the open record's row is highlighted.
    private func list(
        _ items: [TimelineItem], tagColors: [String: String], blockedIDs: Set<UUID>,
        step: TimelinePaging.Step?, split: Bool
    ) -> some View {
        List {
            if items.isEmpty {
                ContentUnavailableView("No Activity", systemImage: "list.bullet",
                    description: Text("Logged events will appear here."))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
            ForEach(items) { item in
                switch item {
                case .header(let day, let summary):
                    dayHeader(day, summary: summary)
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                case .event(let entity, let connectsDown):
                    let isOpen = split && selected?.localID == entity.localID
                    TimelineRailRow(entity: entity, connectsDown: connectsDown, tagColors: tagColors,
                                    blocked: blockedIDs.contains(entity.localID))
                        .accessibilityAddTraits(isOpen ? .isSelected : [])
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                        .listRowBackground(isOpen ? BBColor.brandTint : Color.clear)
                        .contentShape(Rectangle())
                        .onTapGesture { open(entity, split: split) }
                        .swipeActions(edge: .leading, allowsFullSwipe: true) {
                            Button { repeatEvent(entity) } label: {
                                Label("Repeat", systemImage: "arrow.clockwise")
                            }
                            .tint(BBColor.repeatAction)
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) { delete(entity) } label: {
                                Label("Delete", systemImage: "trash")
                            }
                            .tint(BBColor.danger)
                            Button { open(entity, split: split) } label: {
                                Label("Edit", systemImage: "pencil")
                            }
                            .tint(BBColor.primary)
                        }
                }
            }
            if let step {
                let automaticStep = step.shouldLoadAutomatically(hasVisibleActivity: !items.isEmpty) ? step : nil
                historyFooter(step, loadButtonTitle: items.isEmpty ? "Load older activity" : nil)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .task(id: automaticStep) {
                        guard let automaticStep, !Task.isCancelled else { return }
                        switch automaticStep {
                        case .cached(let start):
                            windowStart = start
                        case .server:
                            guard sync.historyError == nil, !sync.isLoadingHistory else { return }
                            // Keep the fetch running if the footer moves offscreen.
                            Task { await sync.loadOlderHistory() }
                        }
                    }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(BBColor.surface)
        .overlay(alignment: .bottom) { UndoToastView().padding(.bottom, 12) }
        .refreshable { await sync.sync() }
    }

    private func open(_ entity: LocalEntity, split: Bool) {
        if split { selected = entity } else { editing = entity }
    }

    /// The left pane's own title bar, with the filter button, the child pill and the search field:
    /// on iPhone Duo only the right pane's actions go in the rail, and the navigation bar's search
    /// field and pill ran across the fold.
    private var paneHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Timeline").font(.title3.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                filterButton.font(.title3)
            }
            // Neutral, as in the navigation bar: in a pane the menu's label would take the tint.
            ChildPill(children: children, selectedChildID: $selectedChildID).tint(.primary)
            searchField
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 8)
        .background(BBColor.surface)
    }

    /// The left pane's search field, on the same text as the navigation bar's.
    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("Search notes, tags, type…", text: $searchText)
                .autocorrectionDisabled()
                .submitLabel(.search)
            if !searchText.isEmpty {
                Button { searchText = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .accessibilityLabel("Clear text")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(BBColor.controlFill, in: Capsule())
    }

    private var detailPane: some View {
        TimelineDetailPane(childID: selectedChildID, selection: selected?.localID) {
            selected = nil
        }
    }

    private func noResults(step: TimelinePaging.Step?) -> some View {
        ContentUnavailableView {
            // The icon would push the Clear button under the keyboard. A bare Text gets the
            // title's size but not its weight, which only a Label gets.
            if typeSize.isAccessibilitySize {
                Text("No Results").bold()
            } else {
                Label("No Results", systemImage: "magnifyingglass")
            }
        } description: {
            Text("No activity matches your search and filters.")
        } actions: {
            Button("Clear Search & Filters") { clearAllFilters() }
            if let step, case .server = step {
                let month = sync.historyHorizon.formatted(.dateTime.month(.wide).year())
                historyFooter(
                    step,
                    loadButtonTitle: didSearchOlderHistory ? "Search all older activity" : "Search older activity",
                    progressTitle: isSearchingAllOlderHistory && sync.historyError == nil ? "Searching back to \(month)…" : nil
                ) {
                    if didSearchOlderHistory {
                        isSearchingAllOlderHistory = true
                    } else {
                        didSearchOlderHistory = true
                        Task { await sync.loadOlderHistory() }
                    }
                }
            }
        }
    }

    private func resetOlderSearch() {
        didSearchOlderHistory = false
        isSearchingAllOlderHistory = false
    }

    // MARK: History footer

    /// DEBUG-only: `BB_LOAD_OLDER=<n>` auto-pages history `n` times on first appearance, so the
    /// load-older merge can be verified deterministically in the simulator via screenshots
    /// (alongside `BB_DEMO`). Runs once per view lifetime.
    private func autoLoadOlderIfRequested() {
        #if DEBUG
        guard !didAutoLoadHistory,
              let n = ProcessInfo.processInfo.environment["BB_LOAD_OLDER"].flatMap(Int.init), n > 0
        else { return }
        didAutoLoadHistory = true
        Task { for _ in 0..<n { await sync.loadOlderHistory() } }
        #endif
    }

    @ViewBuilder
    private func historyFooter(
        _ step: TimelinePaging.Step, loadButtonTitle: LocalizedStringKey?,
        progressTitle: LocalizedStringKey? = nil, loadOlder: (() -> Void)? = nil
    ) -> some View {
        if case .server = step, sync.isLoadingHistory || sync.historyError != nil || loadButtonTitle != nil {
            VStack(spacing: 8) {
                if sync.isLoadingHistory || progressTitle != nil {
                    ProgressView()
                    Text(progressTitle ?? "Loading older activity…")
                        .font(.caption).foregroundStyle(.secondary)
                } else if let error = sync.historyError {
                    Text(error)
                        .font(.caption).foregroundStyle(BBColor.danger)
                        .multilineTextAlignment(.center)
                    Button("Retry") {
                        isSearchingAllOlderHistory = false
                        Task { await sync.loadOlderHistory() }
                    }
                        .buttonStyle(.bordered)
                        .tint(BBColor.primary)
                } else if let loadButtonTitle {
                    Button(loadButtonTitle) {
                        if let loadOlder { loadOlder() } else { Task { await sync.loadOlderHistory() } }
                    }
                        .buttonStyle(.bordered)
                        .tint(BBColor.primary)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 20)
        } else {
            Color.clear.frame(height: 1)
                .accessibilityHidden(true)
        }
    }

    // MARK: Day header

    /// The day over its summary at accessibility sizes, where side by side the summary truncated.
    private func dayHeader(_ day: Date, summary: String) -> some View {
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        return layout {
            // Today and Yesterday move at midnight while the Timeline stays open.
            SwiftUI.TimelineView(.dayChange) { _ in
                Text(dayLabel(day))
                    .font(.subheadline.weight(.semibold))
            }
            if !stacked { Spacer(minLength: 8) }
            Text(summary)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(stacked ? nil : 1)
        }
        .padding(.horizontal, 18)
        .padding(.top, 16)
        .padding(.bottom, 10)
    }

    private var filterButton: some View {
        Button { showingFilters = true } label: {
            Image(systemName: hasActiveFilters
                  ? "line.3.horizontal.decrease.circle.fill"
                  : "line.3.horizontal.decrease.circle")
        }
        .accessibilityLabel("Filters")
    }

    // MARK: Derived data

    /// The selected child's display name, included in the search haystack so activity can be
    /// found by child even though the payload only carries the child's id.
    private var selectedChildName: String? {
        guard let child = children.first(where: { $0.serverID == selectedChildID }) else { return nil }
        let p = child.payloadObject
        let parts = [p["first_name"] as? String, p["last_name"] as? String]
            .compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    private var hasActiveFilters: Bool { kindFilter != nil || dateFrom != nil || dateTo != nil }

    private var isFilteringOrSearching: Bool { hasActiveFilters || !appliedSearchText.isEmpty }

    private static func hasSearchText(_ text: String) -> Bool {
        text.contains { !$0.isWhitespace }
    }

    /// A Latest row on Home asked for this kind: filter to it alone, replacing whatever was set.
    private func applyRequestedKind(_ kind: EntityKind?) {
        guard let kind else { return }
        clearAllFilters()
        kindFilter = kind
        router.showTimelineKind = nil
    }

    private func clearAllFilters() {
        kindFilter = nil
        dateFrom = nil
        dateTo = nil
        searchText = ""
        appliedSearchText = ""
    }

    /// Flattened header and event rows with each day's summary precomputed. The query sorts
    /// newest-first, so each day's events remain contiguous after searching.
    private func timelineItems(_ events: [LocalEntity]) -> [TimelineItem] {
        let visible: [LocalEntity]
        if !appliedSearchText.isEmpty {
            let search = TimelineFiltering.Search(query: appliedSearchText, childName: selectedChildName)
            visible = events.filter(search.matches)
        } else {
            visible = events
        }
        let calendar = Calendar.current
        var result: [TimelineItem] = []
        result.reserveCapacity(visible.count + 16)
        var groups: [(day: Date, events: ArraySlice<LocalEntity>)] = []
        // No header past today, or past the "to" day of a date filter.
        let filterEnd = TimelineFiltering.dateBounds(from: dateFrom, to: dateTo).endExclusive
        let lastHeaderDay = min(calendar.startOfDay(for: .now), filterEnd.map { $0.addingTimeInterval(-1) } ?? .distantFuture)
        var index = 0
        while index < visible.count {
            let day = calendar.startOfDay(for: visible[index].timestamp)
            let dayStart = index
            while index < visible.count, calendar.startOfDay(for: visible[index].timestamp) == day { index += 1 }
            // Last night's sleep on a morning with nothing logged yet: its day still gets a header.
            let lastWake = visible[dayStart..<index].filter { $0.kind == .sleep }.compactMap { $0.startEndDates.end }.max()
            if let lastWake, case let spillDay = calendar.startOfDay(for: lastWake), spillDay > day,
               lastWake > spillDay, spillDay <= lastHeaderDay, groups.last.map({ $0.day > spillDay }) ?? true {
                groups.append((spillDay, []))
            }
            groups.append((day, visible[dayStart..<index]))
        }
        for (position, group) in groups.enumerated() {
            let bounds = calendar.dateInterval(of: .day, for: group.day) ?? DateInterval(start: group.day, duration: 86_400)
            // The next group is older: a sleep there that ran past midnight counts toward this day too.
            let older = position + 1 < groups.count ? groups[position + 1].events : []
            result.append(.header(group.day, summary: daySummary(group.events, spill: older, day: bounds)))
            for (offset, entity) in group.events.enumerated() {
                result.append(.event(entity, connectsDown: offset < group.events.count - 1))
            }
        }
        return result
    }

    // MARK: Day labels & summary

    private func dayLabel(_ day: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(day) { return String(localized: "Today") }
        if cal.isDateInYesterday(day) { return String(localized: "Yesterday") }
        return day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }

    /// One-line tally for a day's events (e.g. "6 feeds · 5h 20m sleep · 4 diapers"). Sleep counts
    /// only its part inside `day`, including a sleep from `spill` that began the day before.
    private func daySummary(_ events: ArraySlice<LocalEntity>, spill: ArraySlice<LocalEntity>,
                            day: DateInterval) -> String {
        var parts: [String] = []

        let feeds = events.filter { $0.kind == .feeding }.count
        if feeds > 0 { parts.append(String(localized: "\(feeds) feeds")) }

        let sleep = (events + spill).filter { $0.kind == .sleep }.reduce(0) { $0 + $1.seconds(in: day) }
        if sleep > 0 { parts.append(String(localized: "\(EntityFormatting.formatInterval(sleep)) sleep")) }

        let diapers = events.filter { $0.kind == .change }.count
        if diapers > 0 { parts.append(String(localized: "\(diapers) diapers")) }

        if parts.isEmpty {
            let n = events.count
            return String(localized: "\(n) events")
        }
        return parts.joined(separator: " · ")
    }

    // MARK: Mutations

    private func delete(_ entity: LocalEntity) {
        if selected?.localID == entity.localID { selected = nil }
        LocalRepository(context: context).delete(entity)
        Task { await sync.push() }
    }

    /// Re-log an event as a fresh record stamped to now (see ``LocalRepository/repeatEvent(_:now:)``).
    private func repeatEvent(_ entity: LocalEntity) {
        LocalRepository(context: context).repeatEvent(entity)
        Task { await sync.push() }
    }
}

/// Updating the query inputs keeps the List and its scroll position in the same view identity.
private struct TimelineEvents<Content: View>: View {
    @Query private var events: [LocalEntity]
    @Query private var oldestEvent: [LocalEntity]
    private let content: ([LocalEntity], Date?) -> Content

    init(childID: Int, kind: EntityKind?, windowStart: Date?, dateFrom: Date?, dateTo: Date?,
         @ViewBuilder content: @escaping ([LocalEntity], Date?) -> Content) {
        self.content = content
        let allKinds = EntityKind.timelineKinds.map(\.rawValue)
        let kinds = kind.map { [$0.rawValue] } ?? allKinds
        let pendingDelete = SyncState.pendingDelete.rawValue
        let range = TimelineFiltering.dateBounds(from: dateFrom, to: dateTo)
        let start = windowStart ?? range.start ?? .distantPast
        let end = range.endExclusive ?? .distantFuture
        _events = Query(filter: #Predicate<LocalEntity> {
            $0.childID == childID && kinds.contains($0.kindRaw) && $0.syncStateRaw != pendingDelete
                && $0.timestamp >= start && $0.timestamp < end
        }, sort: \LocalEntity.timestamp, order: .reverse)

        var oldest = FetchDescriptor<LocalEntity>(predicate: #Predicate {
            $0.childID == childID && allKinds.contains($0.kindRaw) && $0.syncStateRaw != pendingDelete
        }, sortBy: [SortDescriptor(\.timestamp)])
        oldest.fetchLimit = 1
        _oldestEvent = Query(oldest)
    }

    var body: some View {
        content(events, oldestEvent.first?.timestamp)
    }
}

/// The Duo's editor keeps its selection across searches and filters. Query that record directly
/// so deletion and reassignment still close it even when it falls outside the list's query.
/// The editor right of the fold. It closes when its record is deleted, moves to another child, or,
/// given `within`, moves out of that day: the list on the left no longer shows it.
struct TimelineDetailPane: View {
    @Query private var selected: [LocalEntity]
    let childID: Int
    let onClose: () -> Void

    init(childID: Int, selection: UUID?, within day: DateInterval? = nil, onClose: @escaping () -> Void) {
        self.childID = childID
        self.onClose = onClose
        let pendingDelete = SyncState.pendingDelete.rawValue
        if let selection, let day {
            let start = day.start, end = day.end
            _selected = Query(filter: #Predicate<LocalEntity> {
                $0.localID == selection && $0.childID == childID && $0.syncStateRaw != pendingDelete
                    && $0.timestamp >= start && $0.timestamp < end
            })
        } else if let selection {
            _selected = Query(filter: #Predicate<LocalEntity> {
                $0.localID == selection && $0.childID == childID && $0.syncStateRaw != pendingDelete
            })
        } else {
            _selected = Query(filter: #Predicate<LocalEntity> { _ in false })
        }
    }

    var body: some View {
        Group {
            if let entity = selected.first {
                EntityEditorView(kind: entity.kind, childID: childID, entity: entity, onClose: onClose)
                    .id(entity.localID)
            } else {
                ContentUnavailableView("No activity open", systemImage: "list.bullet",
                                       description: Text("Tap an activity on the left to edit it here."))
            }
        }
        // The record went (deleted, or moved out of reach): drop the selection too, so its row
        // stops reading as open and a fold doesn't reopen it.
        .onChange(of: selected.isEmpty) { _, gone in if gone { onClose() } }
    }
}

/// A header or an event in the flattened, day-grouped timeline. The header carries its
/// precomputed summary line so rendering never refilters the day's events.
private enum TimelineItem: Identifiable {
    case header(Date, summary: String)
    case event(LocalEntity, connectsDown: Bool)

    var id: String {
        switch self {
        case .header(let day, _): return "h-\(day.timeIntervalSince1970)"
        case .event(let entity, _): return "e-\(entity.localID.uuidString)"
        }
    }
}

/// One event on the rail: a tinted glyph node on the spine, beside its detail card.
/// Shared with ``DayTimelineView`` so scoped day slices render identical rows.
struct TimelineRailRow: View {
    let entity: LocalEntity
    let connectsDown: Bool
    let tagColors: [String: String]
    var blocked: Bool = false
    /// Watched so a temperature redraws in a unit picked in Settings.
    @AppStorage(TemperatureUnit.key, store: SharedDefaults.suite) private var unit: TemperatureUnit?
    /// Watched so an amount relabels in a volume unit picked in Settings.
    @AppStorage(VolumeUnit.key, store: SharedDefaults.suite) private var volume: VolumeUnit = .ml
    /// At accessibility sizes the time goes under the title: beside it, both broke mid-word.
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            RailNode(kind: entity.kind, connectsDown: connectsDown)
            card.padding(.bottom, 9)
        }
        .padding(.horizontal, 16)
        // One combined element; the row's tap (edit) and swipe actions stay reachable via VoiceOver.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(rowLabel)
        .accessibilityHint("Opens the editor")
        .accessibilityAddTraits(.isButton)
    }

    private var rowLabel: String {
        var label = EntityFormatting.accessibilityLabel(entity, blocked: blocked)
        if noteImageURL != nil { label += ", photo attached" }
        if let next = nextDose { label += ", next dose OK at \(next.formatted(date: .omitted, time: .shortened))" }
        return label
    }

    /// When a medication's next dose is OK, while that is still ahead.
    private var nextDose: Date? {
        MedicationReminderPolicy.nextDose(after: entity).flatMap { $0 > .now ? $0 : nil }
    }

    /// A note's attached image URL, if this row is a note with an image set.
    private var noteImageURL: String? {
        guard entity.kind == .note, let url = entity.payloadObject["image"] as? String, !url.isEmpty
        else { return nil }
        return url
    }

    private var card: some View {
        BBCard(cornerRadius: BBRadius.tile, padding: 13) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(EntityFormatting.title(entity))
                        .font(.subheadline.weight(.semibold))
                    if typeSize.isAccessibilitySize {
                        HStack(spacing: 6) { time }.padding(.top, 2)
                    }
                    if let subtitle = EntityFormatting.subtitle(entity, unit: unit ?? .region), !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.caption).foregroundStyle(.secondary)
                            .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                            .padding(.top, 2)
                    }
                    if let nextDose {
                        HStack(spacing: 4) {
                            Image(systemName: "clock")
                            Text("Next dose OK at \(nextDose.formatted(date: .omitted, time: .shortened))")
                        }
                        .font(.caption).foregroundStyle(.secondary)
                            .padding(.top, 2)
                    }
                    let tags = EntityFormatting.tags(entity)
                    if !tags.isEmpty {
                        FlowLayout(spacing: 6) {
                            ForEach(tags, id: \.self) { name in
                                TagDotChip(name: name, colorHex: tagColors[name.lowercased()])
                            }
                        }
                        .padding(.top, 7)
                    }
                }
                if let noteImageURL {
                    RemoteImage(urlString: noteImageURL) {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(BBColor.controlFill)
                            .overlay(Image(systemName: "photo")
                                .font(.caption).foregroundStyle(.secondary))
                    }
                    .frame(width: 46, height: 46)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .padding(.leading, 4)
                }
                if !typeSize.isAccessibilitySize {
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 2) { time }
                }
            }
        }
    }

    @ViewBuilder private var time: some View {
        // The day header above already says the day, and a date-only record has no time.
        if !entity.kind.isDateOnly {
            Text(entity.timestamp.formatted(date: .omitted, time: .shortened))
                .font(.subheadline.weight(.semibold)).monospacedDigit()
        }
        SyncStateBadge(state: entity.syncState, blocked: blocked).font(.caption2)
    }
}

/// The 40pt rail column: the activity's glyph tile as a node, plus a 2pt spine descending to
/// the next node (drawn only when the spine continues — the day's last event has none).
private struct RailNode: View {
    // Matches ActivityTile's Dynamic-Type scaling so the column widens with the tile instead of
    // clipping the glyph at large accessibility text sizes.
    @ScaledMetric(relativeTo: .body) private var typeScale: CGFloat = 1
    let kind: EntityKind
    let connectsDown: Bool

    private var columnWidth: CGFloat { 40 * min(typeScale, 1.6) }

    var body: some View {
        ActivityTile(kind: kind, size: 38, glyph: 20)
            .padding(.top, 5)
            .frame(width: columnWidth, alignment: .top)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(alignment: .top) {
                if connectsDown {
                    Rectangle()
                        .fill(BBColor.railLine)
                        .frame(width: 2)
                        .padding(.top, columnWidth + 3)
                }
            }
    }
}

/// Sheet for the timeline's activity-type and date-range filters. Bindings write straight back
/// to the timeline, so changes apply live behind the sheet; combines with the search field.
private struct TimelineFiltersView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Binding var kindFilter: EntityKind?
    @Binding var dateFrom: Date?
    @Binding var dateTo: Date?
    @State private var wide = false

    private var hasActiveFilters: Bool { kindFilter != nil || dateFrom != nil || dateTo != nil }

    /// Default seed when a date bound is first enabled: 30 days back for "from", today for "to".
    private var defaultFrom: Date {
        Calendar.current.date(byAdding: .day, value: -30, to: Calendar.current.startOfDay(for: .now)) ?? .now
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Activity Type") {
                    typePicker
                }
                Section("Date Range") {
                    dateBound(label: String(localized: "From"), date: $dateFrom, default: defaultFrom)
                    dateBound(label: String(localized: "To"), date: $dateTo, default: Calendar.current.startOfDay(for: .now))
                }
                if hasActiveFilters {
                    Section {
                        Button("Clear Filters", role: .destructive) {
                            kindFilter = nil; dateFrom = nil; dateTo = nil
                        }
                    }
                }
            }
            .navigationTitle("Filters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .trackingWide($wide)
        // Full height at accessibility sizes: at half height the date range was cut off.
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
    }

    @ViewBuilder private var typePicker: some View {
        if wide && typeSize.isAccessibilitySize {
            NavigationLink {
                SettingsChoices(
                    title: String(localized: "Type"),
                    options: [nil] + EntityKind.timelineKinds.map(Optional.some),
                    selection: $kindFilter,
                    label: typeLabel,
                    dismissOnSelection: true,
                    withinSheet: true
                )
                .keepsNavigationBar()
            } label: {
                LabeledContent("Type", value: typeLabel(kindFilter))
            }
            .accessibilityLabel("Type")
            .accessibilityValue(Text(typeLabel(kindFilter)))
        } else {
            Picker("Type", selection: $kindFilter) {
                Text("All Types").tag(EntityKind?.none)
                ForEach(EntityKind.timelineKinds) { kind in
                    Text(kind.displayName).tag(EntityKind?.some(kind))
                }
            }
        }
    }

    private func typeLabel(_ kind: EntityKind?) -> String {
        kind?.displayName ?? String(localized: "All Types")
    }

    /// A toggle that enables/clears an optional date bound, plus a date picker shown when on.
    @ViewBuilder
    private func dateBound(label: String, date: Binding<Date?>, default seed: Date) -> some View {
        Toggle(label, isOn: Binding(
            get: { date.wrappedValue != nil },
            set: { date.wrappedValue = $0 ? seed : nil }))
        if date.wrappedValue != nil {
            DatePicker(label, selection: Binding(
                get: { date.wrappedValue ?? seed },
                set: { date.wrappedValue = $0 }),
                displayedComponents: .date)
            .labelsHidden()
        }
    }
}
