import Foundation

/// The rows in Home's + menu above More…, in the order chosen in
/// Settings ▸ Appearance ▸ Quick log. One setting for every child, kept beside Today tiles.
enum QuickLogMenu {
    static let key = "quickLogMenu"
    /// More rows crowd a short screen, such as iPhone Duo's front display.
    static let limit = 5

    /// Every kind the menu can show, in the order Settings lists the ones that are off.
    static let eligible: [EntityKind] = [
        .timer, .feeding, .change, .sleep, .tummyTime, .pumping, .note,
        .weight, .height, .headCircumference, .temperature, .bmi, .medication,
    ]
    /// The menu before anyone changed it.
    static let defaults: [EntityKind] = [.timer, .feeding, .change, .sleep, .tummyTime]

    /// Stored like Today tiles: `nil` is the default. Unknown, repeated and ineligible kinds are
    /// dropped, and only the first `limit` count. Start timer is put back first whenever nothing
    /// else on the menu can start a timer, so turning everything off never hides timers.
    static func decode(_ raw: String?) -> [EntityKind] {
        guard let raw else { return defaults }
        var seen = Set<EntityKind>()
        let kinds = raw.split(separator: ",").compactMap { EntityKind(rawValue: String($0)) }
            .filter { eligible.contains($0) && seen.insert($0).inserted }
            .prefix(limit)
        if kinds.contains(where: { $0 == .timer || TimerActivity(convertKind: $0) != nil }) { return Array(kinds) }
        return [.timer] + kinds.prefix(limit - 1)
    }

    /// Short, pill-friendly label (the full `displayName` is too long for the menu and the
    /// All activities grid).
    static func label(_ kind: EntityKind) -> String {
        switch kind {
        case .timer: return String(localized: "Start timer")
        case .change: return String(localized: "Diaper")
        case .tummyTime: return String(localized: "Tummy time")
        case .headCircumference: return String(localized: "Head")
        default: return kind.displayName
        }
    }
}
