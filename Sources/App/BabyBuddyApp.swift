import SwiftUI
import SwiftData
import BackgroundTasks
import WidgetKit
import UserNotifications

@main
struct BabyBuddyApp: App {
    @State private var session: AppSession
    @State private var sync: SyncEngine
    @State private var purchases: PurchaseManager
    @State private var lock = AppLockManager()
    @State private var router: DeepLinkRouter
    @State private var liveActivity = LiveActivityManager()
    @State private var icons = AppIconManager()
    @Environment(\.scenePhase) private var scenePhase
    private let container: ModelContainer
    private let timerAlerts: TimerAlertDelegate

    static let refreshTaskID = "com.kurtisguy.BabyBuddy.sync"

    /// Whether this process is running the unit-test suite rather than serving a customer.
    ///
    /// `BabyBuddyTests` is hosted *in* the app (`TEST_HOST`), so this initializer runs before the
    /// tests do. Left unguarded, a plain `xcodebuild test` stamps a first launch and counts every
    /// record the persistence tests create into the real support-nudge counters — leaving any
    /// simulator that has run the suite with a pre-aged, pre-counted install that can't be used to
    /// check the day-7 / 10-entry gate by hand. ``PurchaseManagerTests`` guards its own defaults the
    /// same way, by save-and-restore; automatic wiring has no test to do that from.
    ///
    /// XCTest is never loaded into a release build, so this is always `false` in the shipped app.
    private static var isHostingTests: Bool {
        NSClassFromString("XCTestCase") != nil
    }

    init() {
        let container = LocalStore.makeContainer()
        LocalStore.appContainer = container
        #if DEBUG
        // `BB_UITEST`: wipe to a clean install before anything below reads defaults or the store.
        DemoData.resetForUITests(container.mainContext)
        FeedbackSession.resetForUITests()
        #endif
        if !Self.isHostingTests {
            // Stamped before any Dashboard can ask whether a support nudge is due — every time-based
            // rule in the policy hangs off it.
            SupportNudgeStore.shared.registerFirstLaunch()
            // Count records logged in the app, which is the nudge policy's usage gate. See the hook's
            // documentation for why `LocalRepository` doesn't reach for the store directly.
            LocalRepository.didLogActivity = { entity in
                SupportNudgeStore.shared.recordLoggedEntry()
                if UndoToastCenter.isEnabled { UndoToastCenter.shared.show(entity) }
            }
        }
        let router = DeepLinkRouter()
        _router = State(initialValue: router)
        OpenTimerIntent.didRequestOpen = { router.openPendingTimer() }
        timerAlerts = TimerAlertDelegate(router: router)
        UNUserNotificationCenter.current().delegate = timerAlerts
        let session = AppSession(context: container.mainContext)
        let purchases = PurchaseManager()
        self.container = container
        _session = State(initialValue: session)
        _sync = State(initialValue: SyncEngine(session: session, context: container.mainContext))
        _purchases = State(initialValue: purchases)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
                .environment(sync)
                .environment(purchases)
                .environment(lock)
                .environment(router)
                .environment(liveActivity)
                .environment(icons)
                .modelContainer(container)
                .onOpenURL { router.handle($0) }
                // Signing out clears the cache the banner is drawn from — reconcile so a timer's
                // Live Activity doesn't outlive the data behind it.
                .onChange(of: session.isAuthenticated) { _, _ in
                    Task { await liveActivity.reconcile() }
                }
        }
        // Analytics and purchases start once a scene is in the foreground, not in `init`. A
        // background-refresh launch runs `init` too, and the SDK would count it as a session.
        // Starting on `.inactive` rather than `.active` matters: the first screen appears in
        // between, and a launch-time signal such as `WhatsNew.shown` would be lost. Purchases
        // follow analytics so RevenueCat gets the TelemetryDeck identity. Repeat calls do nothing.
        // Unit tests host the app, and starting RevenueCat there registers a new anonymous sandbox
        // customer on every fresh simulator, so a test host never starts purchases.
        .onChange(of: scenePhase, initial: true) { _, phase in
            guard phase != .background else { return }
            session.reloadFromKeychainIfNeeded()
            Analytics.start()
            if !Self.isHostingTests {
                purchases.start()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                lock.willEnterForeground()
                router.openPendingTimer() // a running Quick start tile's OpenTimerIntent
                if session.isAuthenticated && !lock.isLocked { Task { await sync.syncIfStale() } }
                // Sync the Live Activity to the current running timer — covers timers started or
                // stopped from the widget/Siri, whose extension-process intents can't touch it.
                Task { await liveActivity.reconcile() }
            case .background:
                lock.didEnterBackground()
                scheduleBackgroundSync()
                WidgetCenter.shared.reloadAllTimelines() // reflect in-app timer changes on the widgets
            default:
                break
            }
        }
        .backgroundTask(.appRefresh(Self.refreshTaskID)) {
            await MainActor.run {
                scheduleBackgroundSync()
                session.reloadFromKeychainIfNeeded()
            }
            await sync.sync()
        }
    }

    private func scheduleBackgroundSync() {
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshTaskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }
}
