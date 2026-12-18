import Foundation

/// Preferences on this device, independent of the widget's one-tap logging settings.
/// Type and method are reused, and in remember mode the amount too. Times and notes always start fresh.
enum FeedingDefaults {
    enum Mode: String, CaseIterable, Identifiable {
        case app, fixed, remember
        var id: String { rawValue }
        var label: String {
            switch self {
            case .app: return String(localized: "App defaults")
            case .fixed: return String(localized: "My defaults")
            case .remember: return String(localized: "Last saved choices")
            }
        }
    }

    static let modeKey = "feedingDefaults.mode"
    static let typeKey = "feedingDefaults.type"
    static let methodKey = "feedingDefaults.method"
    static let amountKey = "feedingDefaults.amount"

    static func choices(in defaults: UserDefaults = .standard)
        -> (type: FeedingType, method: FeedingMethod, amount: Double?) {
        let mode = defaults.string(forKey: modeKey).flatMap(Mode.init(rawValue:)) ?? .app
        guard mode != .app else { return (.breastMilk, .leftBreast, nil) }
        let type = defaults.string(forKey: typeKey).flatMap(FeedingType.init(rawValue:)) ?? .breastMilk
        let method = defaults.string(forKey: methodKey).flatMap(FeedingMethod.init(rawValue:)) ?? .leftBreast
        let amount = mode == .remember ? defaults.object(forKey: amountKey) as? Double : nil
        return (type, method.allowedMethod(for: type), amount)
    }

    /// Called only after saving a new feeding, including a converted timer, never on Cancel or edit.
    /// A feeding saved with no amount clears the remembered one, so it prefills what was saved last.
    static func remember(type: FeedingType, method: FeedingMethod, amount: Double?,
                         in defaults: UserDefaults = .standard) {
        guard defaults.string(forKey: modeKey) == Mode.remember.rawValue else { return }
        defaults.set(type.rawValue, forKey: typeKey)
        defaults.set(method.rawValue, forKey: methodKey)
        defaults.set(amount, forKey: amountKey)
    }

    static func clear(in defaults: UserDefaults = .standard) {
        for key in [modeKey, typeKey, methodKey, amountKey] { defaults.removeObject(forKey: key) }
    }
}
