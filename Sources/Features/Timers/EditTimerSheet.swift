import SwiftUI
import SwiftData

/// Edits a running timer without stopping it (#382): its activity, and its start, set with the
/// picker or moved back with "−5 / −15 / −30 min". Unlike the Start sheet's chips, each tap moves
/// the start shown here, so −5 twice is ten minutes. Save goes through
/// ``LocalRepository/editRunningTimer`` and syncs like any edit.
struct EditTimerSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(SyncEngine.self) private var sync
    @Environment(LiveActivityManager.self) private var liveActivity
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    let timer: LocalEntity
    private let originalStart: Date
    private let originalKind: EntityKind?
    @State private var start: Date
    @State private var selected: EntityKind?
    @State private var wide = false

    /// The same set as the Start Timer grid.
    private let activities: [EntityKind] = [.feeding, .sleep, .tummyTime, .pumping]
    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    init(timer: LocalEntity) {
        self.timer = timer
        let kind = TimerActivity(timer: timer)?.convertKind
        originalStart = timer.timestamp
        originalKind = kind
        _start = State(initialValue: timer.timestamp)
        _selected = State(initialValue: kind)
    }

    private var actionsInSideColumn: Bool { wide && !typeSize.isAccessibilitySize }

    var body: some View {
        NavigationStack {
            ScrollView {
                SheetColumns(wide: wide) {
                    SectionHeader(String(localized: "Activity"))
                    if typeSize.isAccessibilitySize {
                        VStack(spacing: 12) { activityTiles }
                    } else {
                        LazyVGrid(columns: columns, spacing: 12) { activityTiles }
                    }
                } trailing: {
                    detailsCard
                    Text("The timer keeps running while you edit it.")
                        .font(.caption).foregroundStyle(.secondary)
                    if actionsInSideColumn { saveButton }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, typeSize.isAccessibilitySize ? 16 : 0)
            }
            .trackingWide($wide)
            .background(BBColor.surface)
            .navigationTitle("Edit Timer")
            .accessibilityIdentifier("screen-edit-timer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !actionsInSideColumn {
                    saveButton
                        .padding(.horizontal, 16)
                        .padding(.top, 10)
                        .padding(.bottom, 6)
                        .background(BBColor.surface)
                }
            }
        }
    }

    /// A timer keeps a type once it has one, so a tap picks rather than toggles.
    private var activityTiles: some View {
        ForEach(activities) { kind in
            ActivityPickTile(kind: kind, isSelected: selected == kind) { selected = kind }
        }
    }

    // MARK: Start

    private var detailsCard: some View {
        BBCard(cornerRadius: BBRadius.card, padding: 0) {
            VStack(spacing: 0) {
                VStack(spacing: 10) {
                    TimerStartRow(title: String(localized: "Started"), wide: wide, selection: Binding(
                        get: { start },
                        set: { start = min($0, .now) }
                    ))
                    bumpButtons
                    // The picker drops seconds, so a start set to the same minute isn't a move.
                    if abs(originalStart.timeIntervalSince(start)) >= 60 { movedLine }
                }
                .padding(.horizontal, 15).padding(.vertical, 11)

                Rectangle().fill(BBColor.divider).frame(height: 1).padding(.leading, 15)

                HStack {
                    Text("Running for").font(.subheadline).foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Text(start, style: .timer).font(.body.weight(.semibold)).monospacedDigit()
                }
                .padding(.horizontal, 15).padding(.vertical, 13)
                // The live seconds aren't read out, as on the Home card.
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(String(localized: "Running for \(EntityFormatting.spokenDuration(Date.now.timeIntervalSince(start)))"))
            }
        }
    }

    private var bumpButtons: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            ForEach([5, 15, 30], id: \.self) { minutes in
                Button { start = start.addingTimeInterval(-Double(minutes) * 60) } label: {
                    Text(verbatim: "−\(minutes) min")
                        .font(.subheadline.weight(.medium))
                        .monospacedDigit()
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(BBColor.controlFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(localized: "Start \(minutes) minutes earlier"))
            }
        }
    }

    /// How far the start has moved from where it was, and the way back.
    private var movedLine: some View {
        let moved = originalStart.timeIntervalSince(start)
        let amount = EntityFormatting.formatInterval(abs(moved))
        let was = originalStart.formatted(date: .omitted, time: .shortened)
        return HStack(alignment: .firstTextBaseline) {
            Text(moved > 0 ? "\(amount) earlier than \(was)" : "\(amount) later than \(was)")
                .font(.footnote).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Button("Reset") { start = originalStart }
                .font(.footnote.weight(.medium))
                .foregroundStyle(BBColor.brandAccent)
        }
    }

    // MARK: Save

    private var saveButton: some View {
        Button("Save", action: save).buttonStyle(saveStyle)
    }

    /// The selected activity's color, as on the Start sheet; brand blue for an untyped timer.
    private var saveStyle: BBFilledButton {
        guard let selected else { return .bbPrimary }
        return BBFilledButton(background: BBColor.activity(selected),
                              foreground: Color.adaptive(light: "FFFFFF", dark: "0C0E12"))
    }

    private func save() {
        if start != originalStart || selected != originalKind {
            // Only what changed here is sent, so neither can undo a change another device made
            // while the sheet was open.
            LocalRepository(context: context).editRunningTimer(
                timer, start: start != originalStart ? start : timer.timestamp,
                activity: selected != originalKind ? selected.flatMap(TimerActivity.init(convertKind:)) : nil)
            Task { await sync.push() }
            Task { await liveActivity.reconcile() } // the Live Activity shows the start and type
        }
        dismiss()
    }
}
