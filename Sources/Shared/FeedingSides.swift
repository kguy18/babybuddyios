import SwiftUI

/// Which breast a running feeding timer is on, and when it switched. Baby Buddy has no per-side
/// time, so this stays on the device until the feeding is saved with it as a method and a note.
struct FeedingSides: Codable, Hashable {
    enum Side: String, Codable, CaseIterable, Identifiable {
        case left, right
        var id: String { rawValue }
        var label: String {
            switch self {
            case .left: return String(localized: "Left")
            case .right: return String(localized: "Right")
            }
        }
    }

    struct Turn: Codable, Hashable {
        let side: Side
        let at: Date
    }

    private(set) var turns: [Turn] = []
    var current: Side? { turns.last?.side }

    mutating func select(_ side: Side, at date: Date = .now) {
        guard side != current else { return }
        turns.append(Turn(side: side, at: date))
    }

    /// Time on `side` between the timer's `start` and `end`. The first side counts from `start`,
    /// so the two sides always add up to the feeding, even after its start is corrected.
    func total(_ side: Side, start: Date, end: Date) -> TimeInterval {
        var total: TimeInterval = 0
        for (index, turn) in turns.enumerated() where turn.side == side {
            let from = index == 0 ? start : max(turn.at, start)
            let to = index + 1 < turns.count ? min(turns[index + 1].at, end) : end
            total += max(0, to.timeIntervalSince(from))
        }
        return total
    }

    /// What a feeding from `start` to `end` is logged with, or `nil` if no side was chosen.
    func summary(start: Date, end: Date) -> (method: FeedingMethod, note: String)? {
        let used = Side.allCases.map { ($0, total($0, start: start, end: end)) }.filter { $0.1 >= 1 }
        guard let first = used.first?.0 else { return nil }
        let method: FeedingMethod = used.count > 1 ? .bothBreasts : first == .left ? .leftBreast : .rightBreast
        let note = used.map { side, seconds in
            let minutes = max(1, Int((seconds / 60).rounded()))
            return "\(side.label) \(String(localized: "\(minutes) min"))"
        }
        return (method, note.joined(separator: ", "))
    }
}

/// One side's running total, ticking by itself while the baby is on it.
struct FeedingSideTime: View {
    let sides: FeedingSides
    let side: FeedingSides.Side
    let start: Date

    var body: some View {
        let now = Date.now
        let total = sides.total(side, start: start, end: now)
        Group {
            if sides.current == side {
                Text(now.addingTimeInterval(-total), style: .timer)
            } else {
                Text(EntityFormatting.clock(total))
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
}

/// The fill behind a side's button, shared by the app's card and the widgets.
struct FeedingSideBackground: View {
    let selected: Bool
    let cornerRadius: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(selected ? BBColor.feeding.opacity(0.18) : BBColor.controlFill)
            .overlay {
                if selected {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(BBColor.feeding, lineWidth: 2)
                }
            }
    }
}
