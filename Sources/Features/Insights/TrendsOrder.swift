import Foundation

/// The cards on Trends, in the order the customer chose in Settings ▸ Appearance ▸ Trends order.
/// One setting for every child. Daily rhythm keeps its place while its own switch hides it.
enum TrendsCard: String, CaseIterable, Identifiable {
    case sleep, dailyRhythm, feeding, diaper, tummyTime, pumping, temperature, growth

    var id: String { rawValue }

    var label: String {
        switch self {
        case .sleep: return String(localized: "Sleep")
        case .dailyRhythm: return DailyRhythmPreferences.text("Daily rhythm")
        case .feeding: return String(localized: "Feedings")
        case .diaper: return String(localized: "Diapers")
        case .tummyTime: return String(localized: "Tummy time")
        case .pumping: return String(localized: "Pumping")
        case .temperature: return String(localized: "Temperature")
        case .growth: return String(localized: "Growth")
        }
    }

    /// The activity whose tile stands for the card in Settings; Daily rhythm draws its own.
    var kind: EntityKind? {
        switch self {
        case .sleep: return .sleep
        case .dailyRhythm: return nil
        case .feeding: return .feeding
        case .diaper: return .change
        case .tummyTime: return .tummyTime
        case .pumping: return .pumping
        case .temperature: return .temperature
        case .growth: return .weight
        }
    }
}

enum TrendsOrder {
    static let key = "trendsOrder"

    /// The stored list is comma-separated raw values; `nil` is the order Trends always had.
    /// Unknown and repeated cards are dropped, and a card missing from the list (one added in a
    /// later version) goes on the end, so no card is ever lost.
    static func decode(_ raw: String?) -> [TrendsCard] {
        var seen = Set<TrendsCard>()
        let stored = (raw ?? "").split(separator: ",").compactMap { TrendsCard(rawValue: String($0)) }
            .filter { seen.insert($0).inserted }
        return stored + TrendsCard.allCases.filter { !seen.contains($0) }
    }

    static func encode(_ cards: [TrendsCard]) -> String { cards.map(\.rawValue).joined(separator: ",") }
}
