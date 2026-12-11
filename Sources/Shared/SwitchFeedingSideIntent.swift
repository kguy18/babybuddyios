import ActivityKit
import AppIntents
import SwiftData
import WidgetKit

/// Moves a running feeding timer to the left or right side, from the Active Timer widget or the
/// Live Activity. A ``LiveActivityIntent`` so it runs in the app's process and can update the banner.
struct SwitchFeedingSideIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Switch feeding side"
    static var isDiscoverable = false

    @Parameter(title: "Timer")
    var timerLocalID: String

    @Parameter(title: "Side")
    var side: String

    init() {}
    init(timerLocalID: String, side: FeedingSides.Side) {
        self.timerLocalID = timerLocalID
        self.side = side.rawValue
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        // The app's own container, so a switch made here shows on Home at once.
        let container = try LocalStore.appContainer ?? ModelContainer(
            for: LocalStore.schema,
            configurations: ModelConfiguration(schema: LocalStore.schema, url: LocalStore.storeURL))
        let context = container.mainContext

        if let id = UUID(uuidString: timerLocalID), let side = FeedingSides.Side(rawValue: side),
           let timer = LocalStore.fetch(localID: id, in: context) {
            LocalRepository(context: context).selectSide(side, for: timer)
            for activity in Activity<RunningTimerAttributes>.activities
            where activity.attributes.timerLocalID == timerLocalID {
                var state = activity.content.state
                state.sides = timer.feedingSides
                await activity.update(ActivityContent(state: state, staleDate: nil))
            }
        }
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}
