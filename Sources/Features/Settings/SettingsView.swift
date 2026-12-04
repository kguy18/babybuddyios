import SwiftUI
import SwiftData
import PhotosUI
import WidgetKit

/// Server/account, offline-first sync status, app lock, and sign-out — styled to the Baby
/// Buddy design system: a child-profile masthead over grouped white ``BBCard`` sections, each
/// row carrying a small tinted glyph tile (server=blue, sync=cyan, conflicts=orange, lock=indigo),
/// brand-blue toggles, and the lone destructive sign-out kept in its own card.
struct SettingsView: View {
    @Environment(AppSession.self) private var session
    @Environment(SyncEngine.self) private var sync
    @Environment(AppLockManager.self) private var lock
    @Environment(PurchaseManager.self) private var purchases
    @Environment(LiveActivityManager.self) private var liveActivity
    @Environment(AppIconManager.self) private var icons
    @Environment(\.modelContext) private var context
    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var photoItem: PhotosPickerItem?

    @Query(filter: #Predicate<LocalEntity> { $0.kindRaw == "child" }, sort: \.timestamp)
    private var children: [LocalEntity]
    @Query private var pendingMutations: [PendingMutation]
    /// Queued photo uploads count as pending work too — they were invisible here, so a stuck
    /// upload sat behind an "All synced" row with no way to see or discard it.
    @Query private var pendingUploads: [PendingImageUpload]
    @Query private var conflicts: [ConflictRecord]

    // Shared with the Dashboard/Timeline tabs and the widget, so "Switch" here moves them too.
    @AppStorage("selectedChildID", store: SharedDefaults.suite) private var selectedChildID = 0
    // Mirrors SharedDefaults.liveActivitiesEnabled; keep the key and default in sync.
    @AppStorage("liveActivitiesEnabled", store: SharedDefaults.suite) private var liveActivitiesEnabled = true
    @AppStorage(SharedDefaults.stalenessThresholdKey, store: SharedDefaults.suite)
    private var stalenessThresholdMinutes = SyncFreshness.defaultThresholdMinutes
    @AppStorage(FeedingDefaults.modeKey) private var feedingDefaultsMode: FeedingDefaults.Mode = .app
    @AppStorage(FeedingDefaults.typeKey) private var feedingDefaultsType: FeedingType = .breastMilk
    @AppStorage(FeedingDefaults.methodKey) private var feedingDefaultsMethod: FeedingMethod = .leftBreast
    // Mirror SharedDefaults.quickFeedType/Method — the Quick Log widget's one-tap Feeding
    // defaults, read by the widget's intent. Keep the keys and defaults in sync.
    @AppStorage("quickFeedType", store: SharedDefaults.suite) private var quickFeedType: FeedingType = .breastMilk
    @AppStorage("quickFeedMethod", store: SharedDefaults.suite) private var quickFeedMethod: FeedingMethod = .bothBreasts
    // The support-nudge switch. App-only defaults, not the App Group — nudges are an app-process
    // concern; the key comes from ``SupportNudgeStore`` so the two can't drift apart.
    @AppStorage(SupportNudgeStore.remindersEnabledKey) private var supportRemindersEnabled = true
    // Mirrors ForgottenTimerPolicy.isEnabled; keep the key in sync.
    @AppStorage(ForgottenTimerPolicy.enabledKey, store: SharedDefaults.suite) private var timerAlertsEnabled = false
    // Mirrors MedicationReminderPolicy.isEnabled.
    @AppStorage(MedicationReminderPolicy.enabledKey, store: SharedDefaults.suite) private var doseRemindersEnabled = false
    @AppStorage(UndoToastCenter.enabledKey) private var undoToastEnabled = true
    @AppStorage(QuickLogFeedback.enabledKey, store: SharedDefaults.suite) private var quickLogConfirmation = true
    @AppStorage(TodayTiles.key, store: SharedDefaults.suite) private var todayTilesRaw: String?
    // Sick mode (see ``SickMode``): the keys and defaults are the ones it reads.
    @State private var sickMode = SickModeStore.shared
    @State private var medicineColors = MedicineColorStore.shared
    @AppStorage(TemperatureUnit.key, store: SharedDefaults.suite) private var storedUnit: TemperatureUnit?
    @AppStorage(SickMode.feverLineKey, store: SharedDefaults.suite) private var feverLineCelsius = SickMode.defaultFeverLine
    @AppStorage(SickMode.suggestKey, store: SharedDefaults.suite) private var suggestsSickMode = true
    @AppStorage(SickMode.checkHoursKey, store: SharedDefaults.suite) private var checkHours = SickMode.defaultCheckHours

    @AppStorage(DailyRhythmPreferences.visibleKey) private var showDailyRhythm = true

    @State private var debugConflict: ConflictRecord?
    @State private var debugIcons = false
    @State private var showingAppIcons = false
    @State private var showingPending = false
    @State private var showingSignOut = false
    @State private var showingAcknowledgements = false
    @State private var showingWhatsNew = false
    @State private var showingSupporter = false
    /// Whether a nudge has been shown yet, which is what reveals the "Support reminders" switch.
    /// Refreshed on appear rather than observed: nudges only ever fire from the Dashboard, so this
    /// tab is re-entered after any change.
    @State private var hasSeenNudge = false

    var body: some View {
        NavigationStack {
            // On iPhone Duo's open display the account and sync sections go left of the fold and
            // the app's own settings right of it. Everywhere else it is one list.
            FoldSplitView {
                ScrollView { pane { accountSections(split: true) } }
            } main: { split in
                ScrollView {
                    pane {
                        if !split { accountSections(split: false) }
                        appSections
                    }
                }
                // "Sick mode ended" and its Undo, when it's ended from here. On this pane rather
                // than the whole screen, so on the open display it stays off the fold.
                .overlay(alignment: .bottom) { UndoToastView().padding(.bottom, 12) }
            }
            .background(BBColor.surface)
            .navigationTitle("Settings")
            .accessibilityIdentifier("screen-settings")
            .fullScreenCover(isPresented: $showingSignOut) {
                SignOutDialog(host: serverHost, pendingCount: pendingCount,
                              onCancel: { setSignOutDialog(false) },
                              onSignOut: { setSignOutDialog(false); session.signOut() })
                    .presentationBackground(.clear)
            }
            .sheet(isPresented: $showingSupporter) { SupporterSheet(source: .settings) }
            .sheet(isPresented: $showingAcknowledgements) { AcknowledgementsView() }
            .sheet(isPresented: $showingWhatsNew) {
                if let note = whatsNewNote {
                    WhatsNewView(note: note, source: .settings, dismissTitle: String(localized: "Done"))
                }
            }
            .sheet(isPresented: $showingPending) { PendingChangesView() }
            .sheet(item: $debugConflict) { c in
                NavigationStack { ConflictResolutionView(conflict: c) }
            }
            #if DEBUG
            // Second route to the picker, for `BB_APP_ICON=1` — the real one is the Appearance row.
            .navigationDestination(isPresented: $showingAppIcons) { AppIconPickerView() }
            #endif
            .sheet(isPresented: $debugIcons) {
                #if DEBUG
                NavigationStack { IconGalleryView() }
                #endif
            }
            .onAppear {
                hasSeenNudge = SupportNudgeStore.shared.hasShownANudge
                #if DEBUG
                if ProcessInfo.processInfo.environment["BB_OPEN_CONFLICT"] == "1" {
                    debugConflict = conflicts.first
                }
                if ProcessInfo.processInfo.environment["BB_OPEN_PENDING"] == "1" {
                    showingPending = true
                }
                if ProcessInfo.processInfo.environment["BB_ICONS"] == "1" {
                    debugIcons = true
                }
                if ProcessInfo.processInfo.environment["BB_SUPPORTER_SHEET"] == "1" {
                    showingSupporter = true
                }
                if ProcessInfo.processInfo.environment["BB_APP_ICON"] == "1" {
                    showingAppIcons = true
                }
                #endif
            }
        }
    }

    private func pane<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 18, content: content)
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 28)
    }

    /// The child, supporting the app, and this phone's link to the server.
    @ViewBuilder private func accountSections(split: Bool) -> some View {
        masthead

        sectioned(String(localized: "Support the app")) {
            supporterCard
            footnote("Everything in the app is free. Supporting is optional and helps fund development.")
        }

        sectioned(String(localized: "Server")) { serverCard(split: split) }

        sectioned(String(localized: "Security")) {
            securityCard
            if !lock.biometryAvailable {
                footnote("Set up Face ID, Touch ID, or a device passcode to enable app lock.")
            }
        }

        sectioned(String(localized: "Sick mode")) { sickModeCard }
    }

    /// How the app behaves on this phone, feedback, and signing out.
    @ViewBuilder private var appSections: some View {
        sectioned(String(localized: "Notifications")) {
            notificationsCard
            footnote("Each phone schedules its own medication reminders from synced doses, so pull to refresh before giving a dose in case someone else just logged one.")
        }

        sectioned(String(localized: "Appearance")) { appearanceCard }

        sectioned(String(localized: "Feedings")) {
            feedingDefaultsCard
            footnote("Defaults for new feedings you log in the app on this device.")
            if feedingDefaultsMode == .remember {
                footnote("Saving a new feeding updates these choices. Amounts and times are not remembered.")
            } else if feedingDefaultsMode == .fixed {
                footnote("New feedings start with these choices. You can change them before saving.")
            }
        }

        sectioned(String(localized: "Quick Log")) {
            quickFeedCard
            footnote("Defaults for the one-tap Feeding tile in the Quick Log widget.")
        }

        sectioned(String(localized: "Feedback")) { feedbackCard }

        #if DEBUG
        sectioned(String(localized: "Developer")) { developerCard }
        #endif

        signOutCard.padding(.top, 4)

        acknowledgementsFooter
    }

    private func footnote(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 4)
            .padding(.top, 2)
    }

    // MARK: Masthead

    /// Child-profile card: avatar + name + age, with a "Switch" affordance when there's more
    /// than one child (reuses the shared `selectedChildID` so every tab follows the choice).
    private var masthead: some View {
        // At accessibility sizes the name and age get the card's whole width, under the photo:
        // beside it and "Switch" they broke mid-word.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 13))
        return BBCard(cornerRadius: BBRadius.tile, padding: 14) {
            layout {
                PhotosPicker(selection: $photoItem, matching: .images) {
                    ChildAvatar(
                        pictureURL: currentChild?.payloadObject["picture"] as? String,
                        initial: avatarInitial, size: 48)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "camera.fill")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(4)
                            .background(BBColor.primary, in: Circle())
                            .overlay(Circle().stroke(BBColor.card, lineWidth: 1.5))
                    }
                }
                .disabled(currentChild == nil)
                .onChange(of: photoItem) { _, item in loadChildPhoto(item) }
                .accessibilityLabel("Child photo")
                .accessibilityHint("Change photo")
                VStack(alignment: .leading, spacing: 2) {
                    Text(childDisplayName).font(.headline)
                    if let subtitle = childSubtitle {
                        Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
                switchControl
            }
        }
    }

    @ViewBuilder private var switchControl: some View {
        if children.count > 1 {
            Menu {
                ForEach(children, id: \.serverID) { child in
                    Button {
                        if let id = child.serverID { selectedChildID = id }
                    } label: {
                        Label(fullName(child), systemImage: child.serverID == selectedChildID
                              ? "checkmark" : "person.crop.circle")
                    }
                }
            } label: {
                Text("Switch")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(BBColor.brandAccent)
            }
        }
    }

    // MARK: Server

    /// The server connection plus the offline-first sync truth (last sync, queued writes, conflicts)
    /// — combined into one "Server" card.
    private func serverCard(split: Bool) -> some View {
        card {
            if case .authenticated(let config) = session.state {
                serverRow(config)
                rowDivider
                headersRow(config)
                rowDivider
            }

            Button { Task { await sync.sync() } } label: {
                SettingsRow(symbol: "arrow.triangle.2.circlepath", tint: BBColor.info,
                            title: String(localized: "Sync now")) { syncTrailing }
            }
            .buttonStyle(.plain)
            .disabled(sync.status == .syncing)

            rowDivider

            pendingRow

            rowDivider

            conflictRow
            rowDivider
            stalenessRow(split: split)
        }
    }

    private func stalenessRow(split: Bool) -> some View {
        SettingsRow(symbol: "clock.arrow.circlepath", tint: BBColor.warning,
                    title: String(localized: "Stale after")) {
            if split {
                NavigationLink {
                    SettingsChoices(
                        title: String(localized: "Stale after"),
                        options: SyncFreshness.thresholdOptions,
                        selection: $stalenessThresholdMinutes,
                        label: SyncFreshness.thresholdLabel,
                        footer: String(localized: "The sync time on Home and in the status widget changes color after this long."),
                        dismissOnSelection: true
                    )
                } label: {
                    HStack(spacing: 4) {
                        Text(SyncFreshness.thresholdLabel(stalenessThresholdMinutes))
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(BBColor.brandAccent)
                        disclosure
                    }
                }
                .buttonStyle(.plain)
            } else {
                Menu {
                    Picker("Stale after", selection: $stalenessThresholdMinutes) {
                        ForEach(SyncFreshness.thresholdOptions, id: \.self) {
                            Text(SyncFreshness.thresholdLabel($0)).tag($0)
                        }
                    }
                } label: { menuValue(SyncFreshness.thresholdLabel(stalenessThresholdMinutes)) }
            }
        }
    }

    private func serverRow(_ config: ServerConfig) -> some View {
        SettingsRow(symbol: "cloud", tint: BBColor.brand,
                    glyphColor: BBColor.brandAccent, title: String(localized: "Server")) {
            HStack(spacing: 6) {
                Circle().fill(BBColor.success).frame(width: 7, height: 7)
                Text(config.baseURL.host() ?? config.baseURL.absoluteString)
                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }

    /// The custom header names, never their values.
    private func headersRow(_ config: ServerConfig) -> some View {
        NavigationLink { CustomHeadersView() } label: {
            SettingsRow(symbol: "list.bullet.rectangle", tint: BBColor.brand,
                        glyphColor: BBColor.brandAccent, title: String(localized: "Custom headers")) {
                HStack(spacing: 4) {
                    Text(config.headers.isEmpty ? String(localized: "None") : config.headers.map(\.name).joined(separator: ", "))
                        .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    disclosure
                }
            }
        }
        .buttonStyle(.plain)
    }

    /// Everything waiting to reach the server: queued record writes and queued photo uploads.
    private var pendingCount: Int { pendingMutations.count + pendingUploads.count }

    /// Whether any queued item was refused in a way sync won't keep retrying — those need the
    /// user, so the row says so rather than implying it will clear itself.
    private var hasBlocked: Bool {
        pendingMutations.contains(where: \.isBlocked) || pendingUploads.contains(where: \.isBlocked)
    }

    /// Pending writes open the queue when any exist; otherwise the row reads "All synced".
    @ViewBuilder private var pendingRow: some View {
        if pendingCount == 0 {
            SettingsRow(symbol: "checkmark.icloud", tint: BBColor.success, title: String(localized: "Pending changes")) {
                Text("All synced")
                    .font(.subheadline.weight(.medium)).foregroundStyle(BBColor.success)
            }
        } else {
            let tint = hasBlocked ? BBColor.danger : BBColor.warning
            Button { showingPending = true } label: {
                SettingsRow(symbol: hasBlocked ? "exclamationmark.icloud" : "icloud.and.arrow.up",
                            tint: tint, title: String(localized: "Pending changes")) {
                    HStack(spacing: 4) {
                        Text(hasBlocked ? String(localized: "\(pendingCount) need attention") : String(localized: "\(pendingCount) queued"))
                            .font(.subheadline.weight(.medium)).foregroundStyle(tint)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold)).foregroundStyle(.tertiary)
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder private var syncTrailing: some View {
        switch sync.status {
        case .syncing:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Syncing…").font(.subheadline).foregroundStyle(.secondary)
            }
        case .failed(let message):
            Text(message).font(.caption).foregroundStyle(BBColor.danger).lineLimit(1)
        case .idle:
            if let last = sync.lastSyncDate {
                Text(last.formatted(.relative(presentation: .named)))
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                Text("Never").font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    /// Conflicts surface the resolution inbox when any exist; otherwise the row reads "All clear".
    @ViewBuilder private var conflictRow: some View {
        if conflicts.isEmpty {
            SettingsRow(symbol: "arrow.triangle.merge", tint: BBColor.restart, title: String(localized: "Conflicts")) {
                Text("All clear").font(.subheadline).foregroundStyle(.secondary)
            }
        } else {
            NavigationLink {
                ConflictInboxView()
            } label: {
                SettingsRow(symbol: "arrow.triangle.merge", tint: BBColor.restart, title: String(localized: "Conflicts")) {
                    HStack(spacing: 4) {
                        Text("\(conflicts.count) to resolve")
                            .font(.subheadline.weight(.medium)).foregroundStyle(BBColor.restart)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold)).foregroundStyle(.tertiary)
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: Security

    private var securityCard: some View {
        card {
            SettingsRow(symbol: "faceid", tint: BBColor.sleep, title: String(localized: "Require Face ID")) {
                Toggle("Require Face ID", isOn: Binding(
                    get: { lock.isEnabled },
                    set: { newValue in
                        lock.isEnabled = newValue
                        Analytics.settingChanged("appLock", enabled: newValue)
                    }))
                    .labelsHidden()
                    .tint(BBColor.primary)
                    .disabled(!lock.biometryAvailable)
            }
        }
    }

    // MARK: Sick mode

    /// Boards j3 and c1. The first row starts or ends sick mode for the child in the masthead; the
    /// rest are this phone's settings for it.
    private var sickModeCard: some View {
        let unit = storedUnit ?? .region
        return card {
            sickModeRow
            rowDivider
            SettingsRow(symbol: "thermometer.medium", tint: BBColor.brand, title: String(localized: "Temperature unit"),
                        subtitle: storedUnit == nil ? String(localized: "Set from your region") : nil) {
                // Only a real change is stored, so tapping the region's own unit keeps "from your region".
                BBSegmentedControl(selection: Binding(get: { unit }, set: { if $0 != unit { storedUnit = $0 } }),
                                   options: TemperatureUnit.allCases) { $0.symbol }
                    .frame(width: typeSize.isAccessibilitySize ? 200 : 96)
            }
            rowDivider
            NavigationLink { FeverLineView() } label: {
                SettingsRow(symbol: "thermometer.medium", tint: BBColor.brand, title: String(localized: "Fever line")) {
                    HStack(spacing: 4) {
                        Text(unit.format(unit.convert(feverLineCelsius, from: .celsius)))
                            .font(.subheadline).foregroundStyle(.secondary)
                        disclosure
                    }
                }
            }
            .buttonStyle(.plain)
            rowDivider
            SettingsRow(symbol: "scope", tint: BBColor.brand, title: String(localized: "Suggest after a fever"),
                        subtitle: String(localized: "Shows the banner on Home")) {
                Toggle("Suggest after a fever", isOn: $suggestsSickMode)
                    .labelsHidden()
                    .tint(BBColor.primary)
            }
            rowDivider
            NavigationLink { TemperatureChecksView() } label: {
                SettingsRow(symbol: "stopwatch", tint: BBColor.brand, title: String(localized: "Temperature checks")) {
                    HStack(spacing: 4) {
                        Text(TemperatureChecksView.label(checkHours))
                            .font(.subheadline).foregroundStyle(.secondary)
                        disclosure
                    }
                }
            }
            .buttonStyle(.plain)
            rowDivider
            NavigationLink { MedicineColorsView() } label: {
                SettingsRow(symbol: "pills.fill", tint: MedicineColor.purple.color, title: String(localized: "Medicine colors"),
                            trailingBeside: true) {
                    HStack(spacing: 6) {
                        HStack(spacing: 3) {
                            ForEach(medicineColors.assigned.prefix(6), id: \.self) { name in
                                Circle().fill(medicineColors.color(name).color).frame(width: 10, height: 10)
                            }
                        }
                        .accessibilityHidden(true)
                        disclosure
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }

    private var sickModeRow: some View {
        let child = currentChild?.serverID
        let startedAt = child.flatMap { sickMode[$0].startedAt }
        return SettingsRow(symbol: "thermometer.medium", tint: BBColor.danger, title: String(localized: "Sick mode"),
                           subtitle: startedAt.map { String(localized: "On · day \(SickMode.day(since: $0, now: .now))") } ?? String(localized: "Off")) {
            if let child {
                if startedAt == nil {
                    smallButton(String(localized: "Start"), tinted: true) { sickMode.turnOn(child, at: .now, source: .settings) }
                        .accessibilityLabel("Start sick mode")
                } else {
                    smallButton(String(localized: "End"), tinted: false) { sickMode.turnOff(child, source: .settings, in: context) }
                        .accessibilityLabel("End sick mode")
                }
            }
        }
    }

    /// The row-sized buttons: tinted to start, neutral to end.
    private func smallButton(_ title: String, tinted: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(tinted ? BBColor.brandAccent : Color.primary)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .frame(minHeight: 34)
                .background(tinted ? BBColor.brandTint : BBColor.controlFill,
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: Notifications

    /// A running timer shown as a Live Activity / Dynamic Island. Toggling it reconciles
    /// immediately, so turning it off ends any live banner and turning it on starts one for a
    /// currently-running timer.
    private var notificationsCard: some View {
        card {
            SettingsRow(symbol: "clock.badge", tint: BBColor.info, title: String(localized: "Live Activity")) {
                Toggle("Live Activity", isOn: Binding(
                    get: { liveActivitiesEnabled },
                    set: { newValue in
                        liveActivitiesEnabled = newValue
                        Analytics.settingChanged("liveActivities", enabled: newValue)
                        Task { await liveActivity.reconcile() }
                    }))
                    .labelsHidden()
                    .tint(BBColor.primary)
            }

            rowDivider

            // The switch and its five per-activity thresholds live on their own screen
            // (`TimerAlertsView`); unfolding them here pushed the rest of Settings off the page.
            NavigationLink {
                TimerAlertsView()
            } label: {
                SettingsRow(symbol: "bell.badge", tint: BBColor.restart, title: String(localized: "Forgotten timer alerts")) {
                    HStack(spacing: 4) {
                        Text(timerAlertsEnabled ? String(localized: "On") : String(localized: "Off"))
                            .font(.subheadline).foregroundStyle(.secondary)
                        disclosure
                    }
                }
            }
            .buttonStyle(.plain)

            rowDivider

            SettingsRow(symbol: "pills.fill", tint: BBColor.activity(.medication), title: String(localized: "Medication reminders")) {
                Self.alertToggle(String(localized: "Medication reminders"), $doseRemindersEnabled, setting: "medicationReminders")
            }
        }
    }

    /// A notifications switch: turning it on asks for permission, and either way the scheduled
    /// notifications catch up. `title` repeats the row's so VoiceOver names the switch itself.
    static func alertToggle(_ title: String, _ isOn: Binding<Bool>, setting: String) -> some View {
        Toggle(title, isOn: Binding(
            get: { isOn.wrappedValue },
            set: { newValue in
                isOn.wrappedValue = newValue
                Analytics.settingChanged(setting, enabled: newValue)
                Task {
                    if newValue { _ = await LocalAlerts.shared.requestAuthorization() }
                    await LocalAlerts.shared.reconcile()
                }
            }))
            .labelsHidden()
            .tint(BBColor.primary)
    }

    // MARK: Appearance

    /// Home's Today tiles and activity estimates, and the Home Screen icon shown by name with the picker one tap away.
    /// Icons are free for everyone — the row carries no lock, badge, or price, and never consults
    /// ``PurchaseManager``. Devices that can't switch icons get no icon row.
    private var appearanceCard: some View {
        card {
            SettingsRow(symbol: "clock", tint: BBColor.sleep, title: DailyRhythmPreferences.text("Daily rhythm in Trends")) {
                Toggle(DailyRhythmPreferences.text("Daily rhythm in Trends"), isOn: $showDailyRhythm).labelsHidden().tint(BBColor.primary)
            }
            rowDivider
            NavigationLink {
                TodayTilesView()
            } label: {
                SettingsRow(symbol: "square.grid.2x2.fill", tint: BBColor.brand, title: String(localized: "Today tiles")) {
                    HStack(spacing: 4) {
                        Text("\(TodayTiles.decode(todayTilesRaw).count) on")
                            .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        disclosure
                    }
                }
            }
            .buttonStyle(.plain)
            rowDivider
            NavigationLink { ForecastSettingsView() } label: {
                SettingsRow(symbol: "clock.arrow.circlepath", tint: BBColor.brand,
                            title: forecastText("Activity estimates"), trailingBeside: true) { disclosure }
            }
            .buttonStyle(.plain)
            if icons.isSupported {
                rowDivider
                NavigationLink {
                    AppIconPickerView()
                } label: {
                    SettingsRow(symbol: "paintbrush.fill", tint: BBColor.tummy, title: String(localized: "App Icon")) {
                        HStack(spacing: 4) {
                            Text(icons.selected.displayName)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            disclosure
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: Feedings

    private var feedingDefaultsCard: some View {
        card {
            SettingsRow(symbol: "slider.horizontal.3", tint: BBColor.feeding,
                        title: String(localized: "Prefill new feedings")) {
                Menu {
                    Picker("Prefill new feedings", selection: $feedingDefaultsMode) {
                        ForEach(FeedingDefaults.Mode.allCases) { Text($0.label).tag($0) }
                    }
                } label: { menuValue(feedingDefaultsMode.label) }
                .accessibilityIdentifier("feeding-defaults-mode")
            }
            if feedingDefaultsMode != .app {
                rowDivider
                SettingsRow(symbol: "drop.fill", tint: BBColor.feeding, title: String(localized: "Feeding type")) {
                    Menu {
                        Picker("Feeding type", selection: $feedingDefaultsType) {
                            ForEach(FeedingType.allCases) { Text($0.label).tag($0) }
                        }
                    } label: { menuValue(feedingDefaultsType.label) }
                    .accessibilityIdentifier("feeding-defaults-type")
                }
                rowDivider
                SettingsRow(symbol: "fork.knife", tint: BBColor.feeding, title: String(localized: "Feeding method")) {
                    Menu {
                        Picker("Feeding method", selection: $feedingDefaultsMethod) {
                            ForEach(FeedingMethod.allCases) { Text($0.label).tag($0) }
                        }
                    } label: { menuValue(feedingDefaultsMethod.label) }
                    .accessibilityIdentifier("feeding-defaults-method")
                }
            }
        }
    }

    // MARK: Quick Log

    /// The type + method the Quick Log widget's one-tap Feeding tile records. Stored in the App
    /// Group so the widget's App Intent reads the same values across the process boundary; changing
    /// them here changes what a future tap logs. Any FeedingType/Method combination is valid to the
    /// Baby Buddy API, so all choices are offered.
    private var quickFeedCard: some View {
        card {
            SettingsRow(symbol: "checkmark.circle", tint: BBColor.feeding,
                        title: String(localized: "Quick log confirmation", table: "QuickLogFeedback")) {
                Toggle(String(localized: "Quick log confirmation", table: "QuickLogFeedback"), isOn: $quickLogConfirmation).labelsHidden().tint(BBColor.primary)
                    .onChange(of: quickLogConfirmation) { _, _ in
                        WidgetCenter.shared.reloadTimelines(ofKind: "BabyBuddyQuickLog")
                    }
            }
            rowDivider
            SettingsRow(symbol: "drop.fill", tint: BBColor.feeding, title: String(localized: "Feeding type")) {
                Menu {
                    Picker("Feeding type", selection: $quickFeedType) {
                        ForEach(FeedingType.allCases) { Text($0.label).tag($0) }
                    }
                } label: { menuValue(quickFeedType.label) }
            }
            rowDivider
            SettingsRow(symbol: "fork.knife", tint: BBColor.feeding, title: String(localized: "Feeding method")) {
                Menu {
                    Picker("Feeding method", selection: $quickFeedMethod) {
                        ForEach(FeedingMethod.allCases) { Text($0.label).tag($0) }
                    }
                } label: { menuValue(quickFeedMethod.label) }
            }
            rowDivider
            SettingsRow(symbol: "arrow.uturn.backward", tint: BBColor.brand, title: String(localized: "Undo after logging")) {
                Toggle("Undo after logging", isOn: Binding(
                    get: { undoToastEnabled },
                    set: { newValue in
                        undoToastEnabled = newValue
                        Analytics.settingChanged("undoToast", enabled: newValue)
                    }))
                    .labelsHidden()
                    .tint(BBColor.primary)
            }
        }
    }

    /// Trailing label for a menu-backed settings row: the current value plus an up/down chevron,
    /// styled like the masthead's "Switch" affordance.
    private func menuValue(_ text: String) -> some View {
        HStack(spacing: 4) {
            Text(text)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(BBColor.brandAccent)
            Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.tertiary)
        }
    }

    // MARK: Support the app

    /// A single row carrying supporter status, opening the ``SupporterSheet``. Nothing in the app
    /// is gated on supporting it, so the row is an invitation ("Join") rather than an upsell — and
    /// once someone has tipped it settles into a quiet green "Active".
    private var supporterCard: some View {
        card {
            Button {
                // No separate CTA signal: opening the sheet emits `Supporter.sheetViewed` with
                // `source: .settings` on this same tap, which is the same event counted once.
                showingSupporter = true
            } label: {
                SettingsRow(symbol: "heart.fill", tint: BBColor.brand,
                            glyphColor: BBColor.brandAccent, title: String(localized: "Baby Buddy App Supporter")) {
                    supporterStatus
                }
            }
            .buttonStyle(.plain)

            // Only appears when this release shipped card copy — see Docs/release-notes.md. A row
            // that opens an empty screen is worse than no row.
            if let note = whatsNewNote {
                rowDivider

                Button { showingWhatsNew = true } label: {
                    SettingsRow(symbol: "sparkles", tint: BBColor.brand, title: String(localized: "What's New")) {
                        HStack(spacing: 4) {
                            Text(note.version)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            disclosure
                        }
                    }
                }
                .buttonStyle(.plain)
            }

            supportRemindersRow
        }
    }

    /// The opt-out for the support nudges (see ``SupportNudgeManager``), on by default.
    ///
    /// Held back until the first nudge has actually been shown. A switch offered before then asks
    /// someone to decide about something they have never seen — and pre-emptively turning it off
    /// would silence an ask they'd never have minded. Once they have met one, the control is theirs.
    /// It also disappears for supporters, who are never nudged at all, rather than sitting there
    /// governing nothing.
    @ViewBuilder private var supportRemindersRow: some View {
        if !purchases.isSupporter, hasSeenNudge {
            rowDivider
            SettingsRow(symbol: "sparkles", tint: BBColor.pumping, title: String(localized: "Support reminders")) {
                Toggle("Support reminders", isOn: Binding(
                    get: { supportRemindersEnabled },
                    set: { newValue in
                        supportRemindersEnabled = newValue
                        Analytics.settingChanged("supportReminders", enabled: newValue)
                    }))
                    .labelsHidden()
                    .tint(BBColor.primary)
            }
        }
    }

    @ViewBuilder private var supporterStatus: some View {
        if purchases.isSupporter {
            HStack(spacing: 4) {
                Image(systemName: "checkmark").font(.system(size: 13, weight: .semibold))
                Text("Active")
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(BBColor.success)
        } else {
            HStack(spacing: 4) {
                Text("Join").font(.subheadline.weight(.medium)).foregroundStyle(BBColor.brandAccent)
                disclosure
            }
        }
    }

    private var disclosure: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.tertiary)
    }

    #if DEBUG
    /// Debug-only controls for the supporter/nudge states, which are otherwise slow or impossible to
    /// reach by hand. Compiled out of release (TestFlight/App Store) builds.
    ///
    /// "Supporter mode" overrides status in both directions — forcing it *off* is the only way to see
    /// the ask, and the nudges, on a device that has genuinely tipped. "Arm support nudge" ages the
    /// counters past every gate so the real policy fires on the next Dashboard visit, and "Reset"
    /// puts them back to a fresh install.
    private var developerCard: some View {
        card {
            SettingsRow(symbol: "wand.and.stars", tint: BBColor.warning, title: String(localized: "Supporter mode")) {
                Menu {
                    Picker("Supporter mode", selection: Binding(
                        get: { purchases.debugSupporterOverride },
                        set: { purchases.setDebugSupporter($0) })) {
                        ForEach(PurchaseManager.DebugSupporterOverride.allCases) {
                            Text($0.label).tag($0)
                        }
                    }
                } label: { menuValue(purchases.debugSupporterOverride.label) }
            }

            rowDivider

            Button { SupportNudgeStore.shared.debugArm() } label: {
                SettingsRow(symbol: "bell.badge", tint: BBColor.pumping, title: String(localized: "Arm support nudge")) {
                    Text("Go to Home").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)

            rowDivider

            Button { SupportNudgeStore.shared.debugReset() } label: {
                SettingsRow(symbol: "arrow.counterclockwise", tint: BBColor.restart,
                            title: String(localized: "Reset support nudges")) {
                    Text("Fresh install").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)
        }
    }
    #endif

    // MARK: Feedback

    /// Send Feedback pushes ``SendFeedbackView``, which holds the ways into the feedback widget.
    private var feedbackCard: some View {
        card {
            NavigationLink { SendFeedbackView() } label: {
                SettingsRow(symbol: "bubble.left", tint: BBColor.brand, title: String(localized: "Send Feedback"),
                            trailingBeside: true) {
                    disclosure
                }
            }
            .buttonStyle(.plain)

            rowDivider

            Link(destination: Self.sourceCodeURL) {
                SettingsRow(symbol: "GitHubMark", symbolIsAsset: true, tint: BBColor.note,
                            glyphColor: .primary, title: String(localized: "Source Code on GitHub"),
                            trailingBeside: true) {
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)

            rowDivider

            Link(destination: Self.reviewURL) {
                SettingsRow(symbol: "star", tint: BBColor.warning, title: String(localized: "Rate on the App Store"),
                            trailingBeside: true) {
                    disclosure
                }
            }
            .buttonStyle(.plain)

        }
        .environment(\.openURL, OpenURLAction { url in
            switch url {
            case Self.sourceCodeURL: Analytics.feedbackLinkTapped(.sourceCode)
            case Self.reviewURL: Analytics.feedbackLinkTapped(.rate)
            default: break
            }
            return .systemAction
        })
    }

    /// The current release's card copy, read once per body evaluation rather than held in state —
    /// it is a small file read, and it cannot change while the app is running.
    private var whatsNewNote: ReleaseNote? {
        ReleaseNotes.note(for: ReleaseNotes.currentVersion)
    }

    /// Opens the App Store listing with its review composer already up. Deliberately not
    /// `SKStoreReviewController`: the system prompt is rate-limited and silently does nothing once
    /// a user has seen it, which is wrong for a row they tapped on purpose.
    private static let reviewURL =
        URL(string: "https://apps.apple.com/app/id6788966667?action=write-review")!

    private static let sourceCodeURL = URL(string: "https://github.com/kguy18/babybuddyios")!

    // MARK: Sign out

    private var serverHost: String {
        session.config.map { $0.baseURL.host() ?? $0.baseURL.absoluteString } ?? String(localized: "this server")
    }

    /// Present and dismiss without the cover's slide-up transition — ``SignOutDialog`` animates
    /// itself in, the way an alert appears.
    private func setSignOutDialog(_ shown: Bool) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { showingSignOut = shown }
    }

    private var signOutCard: some View {
        Button { setSignOutDialog(true) } label: {
            BBCard(cornerRadius: BBRadius.tile, padding: 14) {
                HStack(spacing: 7) {
                    Spacer()
                    Image(systemName: "rectangle.portrait.and.arrow.right")
                    Text("Sign out")
                    Spacer()
                }
                .font(.callout.weight(.semibold))
                .foregroundStyle(BBColor.danger)
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: Acknowledgements

    /// A deliberately quiet footer link — third-party license disclosures and the Baby Buddy
    /// open-source credit live one tap away, without competing with the settings above.
    private var acknowledgementsFooter: some View {
        VStack(spacing: 6) {
            Button { showingAcknowledgements = true } label: {
                Text("Acknowledgements")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // The build number is what a bug report needs; it's the first thing to read off a
            // screenshot of this screen.
            Text("Version \(SupportContact.appVersion)")
                .font(.footnote)
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, alignment: .center)
        }
        .padding(.top, 10)
    }

    // MARK: Layout helpers

    private func sectioned<V: View>(_ title: String, @ViewBuilder content: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title)
            content()
        }
    }

    /// A grouped card of settings rows: zero outer padding, rows inset to the mockup's 15pt.
    private func card<V: View>(@ViewBuilder _ content: @escaping () -> V) -> some View {
        BBCard(cornerRadius: BBRadius.tile, padding: 0) {
            VStack(spacing: 0) { content() }
                .padding(.horizontal, 15)
        }
    }

    private var rowDivider: some View {
        Rectangle().fill(BBColor.divider).frame(height: 0.5)
    }

    // MARK: Child derivation

    private var currentChild: LocalEntity? {
        children.first { $0.serverID == selectedChildID } ?? children.first
    }

    /// Decode the picked photo, attach it to the selected child (immediate `file://` preview), and
    /// enqueue the upload. Children are already synced, so the sync drain PATCHes it right away.
    private func loadChildPhoto(_ item: PhotosPickerItem?) {
        guard let item, let child = currentChild else { return }
        Task {
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data) else { return }
            LocalRepository(context: context).enqueueImageUpload(
                for: child, imageData: image.bbUploadJPEG() ?? data)
            await sync.sync()
        }
    }

    private var childDisplayName: String {
        currentChild.map(firstName) ?? "Baby Buddy"
    }

    private var avatarInitial: String {
        String(childDisplayName.prefix(1)).uppercased()
    }

    private var childSubtitle: String? {
        guard let child = currentChild,
              let raw = child.payloadObject["birth_date"] as? String,
              let birth = APIDate.parse(raw) else { return nil }
        let born = birth.formatted(.dateTime.month(.abbreviated).day())
        return String(localized: "Born \(born) · \(ageString(birth))")
    }

    private func firstName(_ entity: LocalEntity) -> String {
        let p = entity.payloadObject
        let first = (p["first_name"] as? String) ?? ""
        let last = (p["last_name"] as? String) ?? ""
        if !first.isEmpty { return first }
        return last.isEmpty ? String(localized: "Child") : last
    }

    private func fullName(_ entity: LocalEntity) -> String {
        let p = entity.payloadObject
        let first = (p["first_name"] as? String) ?? ""
        let last = (p["last_name"] as? String) ?? ""
        let name = [first, last].filter { !$0.isEmpty }.joined(separator: " ")
        return name.isEmpty ? String(localized: "Child") : name
    }

    /// A friendly age: years for ≥2y, otherwise months, then weeks, then days.
    private func ageString(_ birth: Date) -> String {
        let cal = Calendar.current
        let now = Date()
        let comps = cal.dateComponents([.year, .month], from: birth, to: now)
        let years = comps.year ?? 0
        if years >= 2 { return String(localized: "\(years) years") }
        let months = years * 12 + (comps.month ?? 0)
        if months >= 1 { return String(localized: "\(months) months") }
        let days = cal.dateComponents([.day], from: birth, to: now).day ?? 0
        let weeks = days / 7
        if weeks >= 1 { return String(localized: "\(weeks) weeks") }
        return days <= 1 ? String(localized: "Newborn") : String(localized: "\(days) days")
    }
}

// MARK: - Settings row

/// One grouped-settings row: a small tinted glyph tile, a title, and trailing content
/// (a value, a status, a toggle, or a chevron). Mirrors ``ActivityTile``'s tint wash.
/// When the trailing content doesn't fit beside the title, as at accessibility text sizes, it
/// goes under the title instead, where it isn't truncated or wrapped mid-word.
struct SettingsRow<Trailing: View>: View {
    @Environment(\.colorScheme) private var scheme
    let symbol: String
    /// `symbol` names a template image in the asset catalog rather than an SF Symbol: the GitHub
    /// mark, which SF Symbols doesn't have.
    var symbolIsAsset = false
    let tint: Color
    var glyphColor: Color? = nil
    let title: String
    var subtitle: String? = nil
    /// Keeps the trailing content beside the title at every size, for a bare chevron, which means
    /// nothing on a line of its own. The title wraps instead.
    var trailingBeside = false
    @ViewBuilder var trailing: () -> Trailing
    // Scaled with the text, but capped: at the largest sizes a 30 pt tile would pass 90 pt.
    @ScaledMetric(relativeTo: .callout) private var tileSize: CGFloat = 30

    var body: some View {
        Group {
            if trailingBeside {
                inline
            } else {
                ViewThatFits(in: .horizontal) {
                    inline
                    HStack(alignment: .top, spacing: 12) {
                        tile
                        VStack(alignment: .leading, spacing: 6) {
                            titles
                            trailing()
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
        }
        .padding(.vertical, 11)
        .contentShape(Rectangle())
    }

    private var inline: some View {
        HStack(spacing: 12) {
            tile
            titles
            Spacer(minLength: 8)
            trailing()
        }
    }

    private var tile: some View {
        let side = min(tileSize, 44)
        return RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(tint.opacity(scheme == .dark ? 0.22 : 0.15))
            .frame(width: side, height: side)
            .overlay {
                if symbolIsAsset {
                    Image(symbol)
                        .resizable()
                        .scaledToFit()
                        .frame(width: side * 0.53, height: side * 0.53)
                        .foregroundStyle(glyphColor ?? tint)
                        .accessibilityHidden(true)
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: side / 2, weight: .semibold))
                        .foregroundStyle(glyphColor ?? tint)
                }
            }
    }

    private var titles: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.callout)
            if let subtitle { Text(subtitle).font(.caption).foregroundStyle(.secondary) }
        }
    }
}
