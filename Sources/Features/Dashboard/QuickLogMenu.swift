import Foundation

/// The kinds in Home's + menu, between Start timer and More…, in the order chosen in
/// Settings ▸ Appearance ▸ Quick log. One setting for every child, kept beside Today tiles.
enum QuickLogMenu {
    static let key = "quickLogMenu"
    /// More rows crowd a short screen, such as iPhone Duo's front display.
    static let limit = 4

    /// Every kind the menu can show, in the order Settings lists the ones that are off.
    static let eligible: [EntityKind] = [
        .feeding, .change, .sleep, .tummyTime, .pumping, .note,
        .weight, .height, .headCircumference, .temperature, .bmi, .medication,
    ]
    /// The menu before anyone changed it.
    static let defaults: [EntityKind] = [.feeding, .change, .sleep, .tummyTime]

    /// Stored like Today tiles: `nil` is the default, an empty string is none. Unknown, repeated
    /// and ineligible kinds are dropped, and only the first `limit` count.
    static func decode(_ raw: String?) -> [EntityKind] {
        guard let raw else { return defaults }
        var seen = Set<EntityKind>()
        return Array(raw.split(separator: ",").compactMap { EntityKind(rawValue: String($0)) }
            .filter { eligible.contains($0) && seen.insert($0).inserted }
            .prefix(limit))
    }

    /// Short, pill-friendly label (the full `displayName` is too long for the menu and the
    /// All activities grid).
    static func label(_ kind: EntityKind) -> String {
        switch kind {
        case .change: return String(localized: "Diaper")
        case .tummyTime: return String(localized: "Tummy time")
        case .headCircumference: return String(localized: "Head")
        default: return kind.displayName
        }
    }
}
