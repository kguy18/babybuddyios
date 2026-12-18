import Foundation

/// The label this phone puts on feeding and pumping amounts.
///
/// Baby Buddy stores an amount as a bare number with no unit, so this only changes the label:
/// nothing is converted, and "90" reads "90 ml" or "90 oz". Medication doses carry their own unit.
enum VolumeUnit: String, CaseIterable {
    case ml, oz

    /// The Settings choice, in the App Group suite so the widget labels amounts the same way.
    static let key = "volumeUnit"

    /// Milliliters until someone picks a unit. Not taken from the region: amounts logged before this
    /// setting existed are millilitres, and a US phone would silently relabel 90 ml as 90 oz.
    static var current: VolumeUnit {
        SharedDefaults.suite.string(forKey: key).flatMap(VolumeUnit.init) ?? .ml
    }

    /// How much the editor's amount "−" and "+" change the amount, kept per unit so switching keeps a sensible step.
    var stepKey: String { "amountStep.\(rawValue)" }
    var steps: [Double] { self == .ml ? [5, 10, 15, 30] : [0.25, 0.5, 1] }
    var defaultStep: Double { self == .ml ? 5 : 0.5 }
    var step: Double {
        let stored = SharedDefaults.suite.double(forKey: stepKey)
        return steps.contains(stored) ? stored : defaultStep
    }

    /// "5 ml", "0.25 oz": a step needs two decimals where `format` keeps one.
    func stepLabel(_ step: Double) -> String {
        "\(step.formatted(.number.precision(.fractionLength(0...2)).grouping(.never))) \(symbol)"
    }

    /// One press of "−" or "+": never below 0, rounded to hundredths so 0.25s don't gather float noise.
    func stepped(_ value: Double, up: Bool) -> Double {
        (max(0, value + (up ? step : -step)) * 100).rounded() / 100
    }

    var symbol: String { rawValue }
    var name: String { self == .ml ? String(localized: "Milliliters (ml)") : String(localized: "Ounces (oz)") }

    /// "90 ml", "4.5 oz": one decimal at most, none when it would be ".0".
    func format(_ value: Double) -> String {
        "\(value.formatted(.number.precision(.fractionLength(0...1)).grouping(.never))) \(symbol)"
    }

    /// What VoiceOver reads for an amount.
    func spoken(_ value: Double) -> String {
        self == .ml ? String(localized: "\(Int(value)) millilitres") : format(value)
    }
}
