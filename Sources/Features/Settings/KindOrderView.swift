import SwiftUI

/// Settings ▸ Appearance ▸ Today tiles (#188): a switch per kind and drag handles to order the
/// tiles under TODAY on Home.
struct TodayTilesView: View {
    var body: some View {
        KindOrderView(
            title: "Today Tiles", key: TodayTiles.key, eligible: TodayTiles.eligible,
            decode: TodayTiles.decode, label: TodayTiles.label,
            instructions: Text("Drag to change the order on Home. With every tile off, Home leaves out Today.")
        ) { Analytics.todayTilesChanged($0, isDefault: $0 == TodayTiles.defaults) }
    }
}

/// Settings ▸ Appearance ▸ Quick log: which kinds Home's + menu offers, and in what order.
struct QuickLogMenuView: View {
    var body: some View {
        KindOrderView(
            title: "Quick Log", key: QuickLogMenu.key, eligible: QuickLogMenu.eligible,
            decode: QuickLogMenu.decode, label: QuickLogMenu.label, limit: QuickLogMenu.limit,
            instructions: Text("Drag to change the order in the + menu on Home. Up to five show there; the rest stay under More…. Start timer stays on unless Feeding, Sleep, Tummy time or Pumping is on, since each of those can start a timer.")
        ) { Analytics.quickLogMenuChanged($0, isDefault: $0 == QuickLogMenu.defaults) }
    }
}

/// A switch per kind and drag handles to order the ones that are on. The kinds that are on come
/// first, in their order; the rest follow. With `limit` on, the other switches turn off.
struct KindOrderView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage private var raw: String?
    /// What the screen opened with, so leaving it reports only a real change.
    @State private var opened: [EntityKind]?

    let title: LocalizedStringKey
    let eligible: [EntityKind]
    let decode: (String?) -> [EntityKind]
    let label: (EntityKind) -> String
    let limit: Int?
    let instructions: Text
    let changed: ([EntityKind]) -> Void

    init(title: LocalizedStringKey, key: String, eligible: [EntityKind], decode: @escaping (String?) -> [EntityKind],
         label: @escaping (EntityKind) -> String, limit: Int? = nil, instructions: Text,
         changed: @escaping ([EntityKind]) -> Void) {
        _raw = AppStorage(key, store: SharedDefaults.suite)
        self.title = title
        self.eligible = eligible
        self.decode = decode
        self.label = label
        self.limit = limit
        self.instructions = instructions
        self.changed = changed
    }

    private var enabled: [EntityKind] { decode(raw) }
    private var rows: [EntityKind] { enabled + eligible.filter { !enabled.contains($0) } }
    private var full: Bool { limit.map { enabled.count >= $0 } ?? false }

    var body: some View {
        FoldSplitView {
            ScrollView {
                instructions
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        } main: { split in
            kindList(showInstructions: !split)
        }
        .background(BBColor.surface)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if opened == nil { opened = enabled } }
        .onDisappear {
            if let opened, opened != enabled {
                changed(enabled)
                self.opened = enabled
            }
        }
    }

    private func kindList(showInstructions: Bool) -> some View {
        List {
            Section {
                ForEach(rows) { kind in
                    kindRow(kind)
                        .listRowBackground(BBColor.card)
                }
                .onMove { from, to in
                    var order = rows
                    order.move(fromOffsets: from, toOffset: to)
                    let on = Set(enabled)
                    raw = TodayTiles.encode(order.filter(on.contains))
                }
            } footer: {
                if showInstructions { instructions }
            }
        }
        .environment(\.editMode, .constant(.active))
        .scrollContentBackground(.hidden)
    }

    @ViewBuilder
    private func kindRow(_ kind: EntityKind) -> some View {
        let label = label(kind)
        // At the limit, the kinds that are off can't go on; dimmed so they don't look tappable.
        // A kind `decode` would put straight back can't go off either.
        let locked = enabled.contains(kind)
            ? decode(TodayTiles.encode(enabled.filter { $0 != kind })).contains(kind)
            : full
        let icon = ActivityTile(kind: kind, size: 30, glyph: 16).opacity(locked ? 0.45 : 1)
        let name = Text(label).font(.body).foregroundStyle(locked ? .secondary : .primary)
        let toggle = Toggle(label, isOn: isOn(kind))
            .labelsHidden()
            .tint(BBColor.primary)
            .disabled(locked)

        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 8) {
                name.fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 12) {
                    icon
                    toggle
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(spacing: 12) {
                icon
                name
                Spacer(minLength: 8)
                toggle
            }
        }
    }

    private func isOn(_ kind: EntityKind) -> Binding<Bool> {
        Binding(
            get: { enabled.contains(kind) },
            set: { on in
                var kinds = enabled.filter { $0 != kind }
                if on { kinds.append(kind) }
                raw = TodayTiles.encode(kinds)
            })
    }
}
