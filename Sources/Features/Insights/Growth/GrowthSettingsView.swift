import SwiftUI

struct GrowthSettingsView: View {
    @Binding var profile: GrowthProfile
    @AppStorage(GrowthWeightUnit.key) private var weightUnit: GrowthWeightUnit = .kilograms
    @AppStorage(GrowthLengthUnit.key) private var lengthUnit: GrowthLengthUnit = .centimeters

    var body: some View {
        ScrollView {
            settingsPane {
                settingsSection(String(localized: "Units")) {
                    settingsCard {
                        SettingsRow(symbol: "scalemass", tint: BBColor.brand, title: String(localized: "Weight unit")) {
                            Menu {
                                Picker("Weight unit", selection: $weightUnit) {
                                    ForEach(GrowthWeightUnit.allCases, id: \.self) { Text($0.symbol).tag($0) }
                                }
                            } label: { settingsMenuValue(weightUnit.symbol) }
                        }
                        settingsRowDivider
                        SettingsRow(symbol: "ruler", tint: BBColor.brand, title: String(localized: "Length unit")) {
                            Menu {
                                Picker("Length unit", selection: $lengthUnit) {
                                    ForEach(GrowthLengthUnit.allCases, id: \.self) { Text($0.symbol).tag($0) }
                                }
                            } label: { settingsMenuValue(lengthUnit.symbol) }
                        }
                    }
                    settingsFootnote("Baby Buddy saves measurements without a unit. Pick the ones you log in. Your records are not converted.")
                }
                settingsSection(String(localized: "WHO percentiles")) {
                    settingsCard {
                        SettingsRow(symbol: "chart.line.uptrend.xyaxis", tint: BBColor.brand,
                                    title: String(localized: "Show WHO curves")) {
                            Toggle("Show WHO curves", isOn: $profile.showWHO)
                                .labelsHidden()
                                .tint(BBColor.primary)
                        }
                        if profile.showWHO {
                            settingsRowDivider
                            SettingsRow(symbol: "person", tint: BBColor.brand, title: String(localized: "Growth standard")) {
                                Menu {
                                    Picker("Growth standard", selection: $profile.referenceSex) {
                                        ForEach(GrowthReferenceSex.allCases, id: \.self) { Text($0.label).tag($0) }
                                    }
                                } label: { settingsMenuValue(profile.referenceSex.label) }
                            }
                        }
                    }
                    settingsFootnote("Adds the 3rd, 15th, 50th, 85th and 97th percentiles of the WHO Child Growth Standards, from birth to 5 years. When the child has a due date after their birth date, ages count from the due date. For reference only, not a diagnosis.")
                    Link("WHO Child Growth Standards",
                         destination: URL(string: "https://www.who.int/tools/child-growth-standards/standards")!)
                        .font(.footnote)
                        .padding(.horizontal, 4)
                }
            }
        }
        .background(BBColor.surface)
        .navigationTitle("Growth settings")
        .navigationBarTitleDisplayMode(.inline)
    }
}
