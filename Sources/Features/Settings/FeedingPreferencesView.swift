import SwiftUI

struct FeedingPreferencesView: View {
    @AppStorage(FeedingDefaults.modeKey) private var feedingDefaultsMode: FeedingDefaults.Mode = .app
    @AppStorage(FeedingDefaults.typeKey) private var feedingDefaultsType: FeedingType = .breastMilk
    @AppStorage(FeedingDefaults.methodKey) private var feedingDefaultsMethod: FeedingMethod = .leftBreast
    // These App Group keys and defaults match SharedDefaults, which the widget intent reads.
    @AppStorage("quickFeedType", store: SharedDefaults.suite) private var quickFeedType: FeedingType = .breastMilk
    @AppStorage("quickFeedMethod", store: SharedDefaults.suite) private var quickFeedMethod: FeedingMethod = .bothBreasts

    var body: some View {
        FoldSplitView {
            ScrollView { settingsPane { appSection } }
        } main: { split in
            ScrollView {
                settingsPane {
                    if !split { appSection }
                    widgetSection
                }
            }
        }
        .background(BBColor.surface)
        .navigationTitle("Feeding preferences")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var appSection: some View {
        settingsSection(String(localized: "In the app")) {
            settingsCard {
                SettingsRow(symbol: "slider.horizontal.3", tint: BBColor.feeding,
                            title: String(localized: "Prefill new feedings")) {
                    Menu {
                        Picker("Prefill new feedings", selection: $feedingDefaultsMode) {
                            ForEach(FeedingDefaults.Mode.allCases) { Text($0.label).tag($0) }
                        }
                    } label: { settingsMenuValue(feedingDefaultsMode.label) }
                    .accessibilityIdentifier("feeding-defaults-mode")
                }
                if feedingDefaultsMode != .app {
                    settingsRowDivider
                    feedingRows(type: $feedingDefaultsType, method: $feedingDefaultsMethod,
                                typeID: "feeding-defaults-type", methodID: "feeding-defaults-method")
                }
            }
            if feedingDefaultsMode == .remember {
                settingsFootnote("Saving a new feeding updates these choices and the amount. Times are not remembered.")
            } else {
                settingsFootnote("Used when you add a feeding with + ▸ Feeding. You can change them before saving.")
            }
        }
    }

    private var widgetSection: some View {
        settingsSection(String(localized: "Quick Log widget")) {
            settingsCard {
                feedingRows(type: $quickFeedType, method: $quickFeedMethod,
                            typeID: "quick-feed-type", methodID: "quick-feed-method")
            }
            settingsFootnote("Logged straight away when you tap Feeding on the widget.")
        }
    }

    @ViewBuilder
    private func feedingRows(type: Binding<FeedingType>, method: Binding<FeedingMethod>,
                             typeID: String, methodID: String) -> some View {
        let selectedMethod = Binding(
            get: { method.wrappedValue.allowedMethod(for: type.wrappedValue) },
            set: { method.wrappedValue = $0 })
        let selectedType = Binding(
            get: { type.wrappedValue },
            set: { newType in
                let newMethod = selectedMethod.wrappedValue.allowedMethod(for: newType)
                method.wrappedValue = newMethod
                type.wrappedValue = newType
            })
        SettingsRow(symbol: "drop.fill", tint: BBColor.feeding, title: String(localized: "Feeding type")) {
            Menu {
                Picker("Feeding type", selection: selectedType) {
                    ForEach(FeedingType.allCases) { Text($0.label).tag($0) }
                }
            } label: { settingsMenuValue(type.wrappedValue.label) }
            .accessibilityIdentifier(typeID)
        }
        settingsRowDivider
        SettingsRow(symbol: "fork.knife", tint: BBColor.feeding, title: String(localized: "Feeding method")) {
            Menu {
                Picker("Feeding method", selection: selectedMethod) {
                    ForEach(FeedingMethod.options(for: type.wrappedValue)) { Text($0.label).tag($0) }
                }
            } label: { settingsMenuValue(selectedMethod.wrappedValue.label) }
            .accessibilityIdentifier(methodID)
        }
    }
}
