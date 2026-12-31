import SwiftUI
import SwiftData

/// Starts a new Baby Buddy timer (open-ended: no end). It starts now unless back-dated with the
/// "−5 / −15 / −30 min" chips or the start picker, for the nap noticed late. Pick an activity from the
/// grid and the timer remembers it, so stopping it later files straight to that record with no
/// "convert to…?" step; or start an uncategorized timer with the quiet escape hatch. Created
/// through ``LocalRepository`` like any record, so it works offline and syncs when reconnected.
struct StartTimerSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(SyncEngine.self) private var sync
    @Environment(LiveActivityManager.self) private var liveActivity
    @Environment(\.dismiss) private var dismiss

    @Environment(\.dynamicTypeSize) private var typeSize

    let childID: Int
    @State private var name = ""
    @State private var selected: EntityKind?
    /// Minutes before the Start tap (0 = now); `nil` once a start is picked, which `customStart` holds.
    @State private var minutesBack: Int? = 0
    @State private var customStart = PinnedDate.now
    @State private var wide = false

    /// The convertible activities a timer can become — same set as the dashboard's convert menu.
    private let activities: [EntityKind] = [.feeding, .sleep, .tummyTime, .pumping]

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    private var actionsInSideColumn: Bool { wide && !typeSize.isAccessibilitySize }

    var body: some View {
        NavigationStack {
            ScrollView {
                // On iPhone Duo's open display: the activities left, the details and Start right.
                SheetColumns(wide: wide) {
                    SectionHeader(String(localized: "Activity"))
                    // Keep all four choices in the accessibility tree while the form scrolls.
                    if typeSize.isAccessibilitySize {
                        VStack(spacing: 12) { activityTiles }
                    } else {
                        LazyVGrid(columns: columns, spacing: 12) { activityTiles }
                    }
                } trailing: {
                    detailsCard
                    Text("The timer counts up from its start until you stop it.")
                        .font(.caption).foregroundStyle(.secondary)
                    if actionsInSideColumn {
                        startButtons
                    } else if typeSize.isAccessibilitySize {
                        untypedStartButton
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, typeSize.isAccessibilitySize ? 16 : 0)
            }
            .trackingWide($wide)
            .background(BBColor.surface)
            .navigationTitle("Start Timer")
            .accessibilityIdentifier("screen-start-timer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !actionsInSideColumn {
                    startButtons
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 16)
                        .padding(.top, 10)
                        .padding(.bottom, 6)
                        .background(BBColor.surface)
                }
            }
        }
    }

    private var activityTiles: some View {
        ForEach(activities) { kind in
            ActivityPickTile(kind: kind, isSelected: selected == kind) {
                selected = (selected == kind) ? nil : kind
            }
        }
    }

    // MARK: Details

    private var detailsCard: some View {
        BBCard(cornerRadius: BBRadius.card, padding: 0) {
            VStack(spacing: 0) {
                HStack {
                    Text("Name").font(.subheadline).foregroundStyle(.secondary)
                    TextField("Optional", text: $name)
                        .multilineTextAlignment(.trailing)
                        .submitLabel(.done)
                }
                .padding(.horizontal, 15).padding(.vertical, 13)

                Rectangle().fill(BBColor.divider).frame(height: 1).padding(.leading, 15)

                VStack(spacing: 10) {
                    startDateRow
                    if typeSize.isAccessibilitySize {
                        Picker("Starts", selection: $minutesBack) {
                            if minutesBack == nil {
                                Text("Custom").tag(nil as Int?)
                            }
                            ForEach([0, 5, 15, 30], id: \.self) { minutes in
                                Text(minutes == 0 ? String(localized: "Now") : "−\(minutes) min")
                                    .tag(Optional(minutes))
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(BBColor.brandAccent)
                    } else {
                        BBSegmentedControl(selection: $minutesBack, options: [0, 5, 15, 30]) { minutes in
                            minutes == 0 ? String(localized: "Now") : "−\(minutes ?? 0) min"
                        }
                    }
                }
                .padding(.horizontal, 15).padding(.vertical, 11)
            }
        }
    }

    private var startDateRow: some View {
        TimerStartRow(title: String(localized: "Starts"), wide: wide, selection: Binding(
            get: { startDate() },
            set: { customStart = min($0, .now); minutesBack = nil }
        ))
    }

    // MARK: Start actions

    private var startButtons: some View {
        VStack(spacing: 6) {
            Button { start(kind: selected) } label: { Text(startTitle) }
                .buttonStyle(startStyle)

            if !typeSize.isAccessibilitySize { untypedStartButton }
        }
    }

    /// Once an activity is picked, this still lets the user start an uncategorized timer.
    @ViewBuilder private var untypedStartButton: some View {
        if selected != nil {
            Button("Start without a type") { start(kind: nil) }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity)
        }
    }

    private var startTitle: String {
        if let selected { return String(localized: "Start \(selected.sentenceName) timer") }
        return String(localized: "Start timer")
    }

    /// The primary button adopts the chosen activity's color (dark-on-tint label for contrast in
    /// both modes); with nothing picked it falls back to the brand-blue primary.
    private var startStyle: BBFilledButton {
        guard let selected else { return .bbPrimary }
        return BBFilledButton(background: BBColor.activity(selected),
                              foreground: Color.adaptive(light: "FFFFFF", dark: "0C0E12"))
    }

    private func startDate(now: Date = PinnedDate.now) -> Date {
        minutesBack.map { now.addingTimeInterval(-Double($0) * 60) } ?? customStart
    }

    private func start(kind: EntityKind?) {
        var payload: [String: Any] = [
            "child": childID,
            "start": APIDate.isoDateTime.string(from: startDate()),
        ]
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            payload["name"] = trimmed
        } else if let kind, let activity = TimerActivity(convertKind: kind) {
            // Default the display name to the activity so the running timer reads "Sleep", etc.
            payload["name"] = activity.timerName
        }
        LocalRepository(context: context).create(kind: .timer, payload: payload, timerActivity: kind)
        let activity = kind.flatMap { TimerActivity(convertKind: $0) }?.rawValue ?? "other"
        Analytics.timerStarted(activity: activity, source: .app)
        Task { await sync.push() }
        Task { await liveActivity.reconcile() } // start the Live Activity for the new timer
        dismiss()
    }
}

/// A timer sheet's start: a compact date and time picker that can't go past now, with its title
/// above it where the two don't fit side by side, and the date and time on lines of their own in
/// iPhone Duo's narrow column at the largest text sizes.
struct TimerStartRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let title: String
    let wide: Bool
    @Binding var selection: Date

    var body: some View {
        let title = Text(self.title).font(.subheadline).foregroundStyle(.secondary).fixedSize()
        let picker = DatePicker(self.title, selection: $selection,
                                in: ...Date.now, displayedComponents: [.date, .hourAndMinute])
            .labelsHidden()
            .datePickerStyle(.compact)
            .tint(BBColor.brandAccent)
        let stacked = VStack(alignment: .leading, spacing: 8) {
            title
            picker
        }
        .frame(maxWidth: .infinity, alignment: .leading)

        return Group {
            if typeSize.isAccessibilitySize, wide {
                // A 290 pt column on iPhone Duo's open display: the date and time each take a line.
                VStack(alignment: .leading, spacing: 8) {
                    title
                    ColumnDatePickers(selection: $selection, components: [.date, .hourAndMinute], range: ...Date.now)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else if typeSize.isAccessibilitySize {
                stacked
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack {
                        title
                        Spacer(minLength: 8)
                        picker
                    }
                    stacked
                }
            }
        }
    }
}
