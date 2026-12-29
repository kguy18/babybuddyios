import Foundation

/// The tiles under TODAY on Home (#188): which kinds show, in the order the customer chose in
/// Settings ▸ Appearance ▸ Today tiles. One setting for every child, kept in the App Group like
/// the Quick Log defaults. Sick mode's grid is fixed and ignores it.
enum TodayTiles {
    static let key = "todayTiles"

    /// Every kind a tile can show, in the order Settings lists the ones that are off.
    static let eligible: [EntityKind] = [
        .feeding, .sleep, .change, .tummyTime, .pumping, .medication, .temperature, .note,
    ]
    /// Home before anyone changed it.
    static let defaults: [EntityKind] = [.feeding, .sleep, .change, .tummyTime]

    /// The stored list is comma-separated raw values. `nil` (never set) is the default; an empty
    /// string is "no tiles". Unknown and repeated kinds are dropped.
    static func decode(_ raw: String?) -> [EntityKind] {
        guard let raw else { return defaults }
        var seen = Set<EntityKind>()
        return raw.split(separator: ",").compactMap { EntityKind(rawValue: String($0)) }
            .filter { eligible.contains($0) && seen.insert($0).inserted }
    }

    static func encode(_ kinds: [EntityKind]) -> String { kinds.map(\.rawValue).joined(separator: ",") }

    static func label(_ kind: EntityKind) -> String {
        switch kind {
        case .feeding: return String(localized: "Feedings")
        case .change: return String(localized: "Diapers")
        case .tummyTime: return String(localized: "Tummy time")
        case .note: return String(localized: "Notes")
        case .medication: return String(localized: "Doses")
        case .temperature: return String(localized: "Highest temp")
        default: return kind.displayName
        }
    }

    /// The tile's value from one child's records logged today.
    static func value(_ kind: EntityKind, today: [LocalEntity], unit: TemperatureUnit) -> String {
        let records = today.filter { $0.kind == kind }
        switch kind {
        case .sleep, .tummyTime:
            let total = records.reduce(0.0) { acc, e in
                let dates = e.startEndDates
                guard let start = dates.start, let end = dates.end else { return acc }
                return acc + end.timeIntervalSince(start)
            }
            return total > 0 ? EntityFormatting.formatInterval(total) : "—"
        case .pumping:
            let total = records.compactMap { $0.payloadObject["amount"] as? Double }.reduce(0, +)
            return total > 0 ? EntityFormatting.formatAmount(total) : "—"
        case .temperature:
            return SickMode.highestText(today, unit: unit)
        default:
            return "\(records.count)"
        }
    }

    /// Secondary stat shown beside the primary value when present (total liquid feeding volume
    /// today). Solid food is left out: its amount isn't a volume.
    static func detail(_ kind: EntityKind, today: [LocalEntity]) -> String? {
        guard kind == .feeding else { return nil }
        let total = today.filter { $0.kind == .feeding }
            .filter { e in
                let type = (e.payloadObject["type"] as? String).flatMap(FeedingType.init(rawValue:))
                return [.breastMilk, .formula, .fortifiedBreastMilk].contains(type)
            }
            .compactMap { $0.payloadObject["amount"] as? Double }
            .reduce(0, +)
        return total > 0 ? EntityFormatting.formatAmount(total) : nil
    }

    /// Which side the newest two breast feeds ended on, newest first, e.g. "Last: Right · Left".
    /// `rows` is newest first; bottle and other feeds are skipped. `nil` with no breast feed.
    static func lastSides(_ rows: [LocalEntity], childID: Int) -> String? {
        let breast: [FeedingMethod] = [.leftBreast, .rightBreast, .bothBreasts]
        let sides = rows.lazy
            .filter { $0.kind == .feeding && $0.childID == childID && $0.syncState != .pendingDelete }
            .compactMap { e -> String? in
                let p = e.payloadObject
                let method = (p["method"] as? String).flatMap(FeedingMethod.init(rawValue:))
                guard let method, breast.contains(method) else { return nil }
                return FeedingSides.lastSide(method: method, note: p["notes"] as? String)?.label
                    ?? String(localized: "Both")
            }
            .prefix(2)
        return sides.isEmpty ? nil : String(localized: "Last: \(sides.joined(separator: " · "))")
    }
}
