import Foundation

enum GrowthReferenceSex: String, Codable, CaseIterable {
    case none, girls, boys
}

/// The WHO curve choices for one child on this phone. The API has no field for a child's sex, so
/// the reference is picked here. The due date comes from the server.
struct GrowthProfile: Codable, Equatable {
    var showWHO = false
    var referenceSex: GrowthReferenceSex = .none

    /// The day WHO age 0 falls on: the due date when the child came early, as the server's own
    /// growth reports do, else the birth date. Nil while curves are off or no reference is picked.
    func referenceBirthDate(birth: Date?, due: Date?) -> Date? {
        guard showWHO, referenceSex != .none, let birth else { return nil }
        if let due, due > birth { return due }
        return birth
    }
}

enum GrowthProfileStore {
    private static func key(_ childID: Int) -> String { "growthChartProfile.\(childID)" }
    static func read(childID: Int, defaults: UserDefaults = .standard) -> GrowthProfile {
        guard let data = defaults.data(forKey: key(childID)),
              let profile = try? JSONDecoder().decode(GrowthProfile.self, from: data) else { return GrowthProfile() }
        return profile
    }
    static func write(_ profile: GrowthProfile, childID: Int, defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(profile) else { return }
        defaults.set(data, forKey: key(childID))
    }
    static func clear(defaults: UserDefaults = .standard) {
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("growthChartProfile.") {
            defaults.removeObject(forKey: key)
        }
    }
}
