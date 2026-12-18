import Foundation

extension GrowthMetric {
    var title: String {
        switch self {
        case .weight: return String(localized: "Weight")
        case .height: return String(localized: "Length / height")
        case .headCircumference: return String(localized: "Head circumference")
        }
    }
}

extension GrowthPeriod {
    var title: String {
        switch self {
        case .month: return String(localized: "30 days")
        case .threeMonths: return String(localized: "90 days")
        case .year: return String(localized: "1 year")
        case .all: return String(localized: "All")
        }
    }
}

extension GrowthReferenceSex {
    var label: String {
        switch self {
        case .none: return String(localized: "Choose")
        case .girls: return String(localized: "Girls")
        case .boys: return String(localized: "Boys")
        }
    }
}
