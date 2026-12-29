import SwiftUI

/// Settings ▸ Appearance ▸ Trends order: drag handles to order the cards on Trends.
struct TrendsOrderView: View {
    @Environment(\.colorScheme) private var scheme
    @AppStorage(TrendsOrder.key) private var raw: String?

    private var cards: [TrendsCard] { TrendsOrder.decode(raw) }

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
            List {
                Section {
                    ForEach(cards) { card in
                        HStack(spacing: 12) {
                            icon(card)
                            Text(card.label).font(.body)
                        }
                        .listRowBackground(BBColor.card)
                    }
                    .onMove { from, to in
                        var order = cards
                        order.move(fromOffsets: from, toOffset: to)
                        raw = TrendsOrder.encode(order)
                    }
                } footer: {
                    if !split { instructions }
                }
            }
            .environment(\.editMode, .constant(.active))
            .scrollContentBackground(.hidden)
        }
        .background(BBColor.surface)
        .navigationTitle("Trends Order")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var instructions: Text {
        Text("Drag to change the order of the cards in Trends.")
    }

    @ViewBuilder
    private func icon(_ card: TrendsCard) -> some View {
        if let kind = card.kind {
            ActivityTile(kind: kind, size: 30, glyph: 16)
        } else {
            // Daily rhythm has no activity of its own; the clock matches its switch in Settings.
            RoundedRectangle(cornerRadius: 30 * 0.29, style: .continuous)
                .fill(BBColor.sleep.opacity(scheme == .dark ? 0.22 : 0.15))
                .frame(width: 30, height: 30)
                .overlay { Image(systemName: "clock").font(.system(size: 14)).foregroundStyle(BBColor.sleep) }
                .accessibilityHidden(true)
        }
    }
}
