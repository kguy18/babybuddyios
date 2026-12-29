import SwiftUI
import SwiftData
import PhotosUI
import WidgetKit

/// Settings, kept to one screen: the supporter card, the child, the server, then a row per page
/// (notifications, sick mode, logging, appearance), feedback, and sign-out in its own card.
/// Every card is a white ``BBCard`` whose rows carry a small tinted glyph tile.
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
    @ScaledMetric(relativeTo: .title3) private var supporterGlyph: CGFloat = 40
    @ScaledMetric(relativeTo: .subheadline) private var supportAgainPadding: CGFloat = 7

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
    @AppStorage(QuickLogMenu.key, store: SharedDefaults.suite) private var quickLogMenuRaw: String?
    // Sick mode (see ``SickMode``): the keys and defaults are the ones it reads.
    @State private var sickMode = SickModeStore.shared
    @State private var medicineColors = MedicineColorStore.shared
    @AppStorage(TemperatureUnit.key, store: SharedDefaults.suite) private var storedUnit: TemperatureUnit?
    @AppStorage(VolumeUnit.key, store: SharedDefaults.suite) private var volumeUnit: VolumeUnit = .ml
    @AppStorage(VolumeUnit.ml.stepKey, store: SharedDefaults.suite) private var mlStep = VolumeUnit.ml.defaultStep
    @AppStorage(VolumeUnit.oz.stepKey, store: SharedDefaults.suite) private var ozStep = VolumeUnit.oz.defaultStep
    @AppStorage(SickMode.feverLineKey, store: SharedDefaults.suite) private var feverLineCelsius = SickMode.defaultFeverLine
    @AppStorage(SickMode.suggestKey, store: SharedDefaults.suite) private var suggestsSickMode = true
    @AppStorage(SickMode.checkHoursKey, store: SharedDefaults.suite) private var checkHours = SickMode.defaultCheckHours

    @AppStorage(DailyRhythmPreferences.visibleKey) private var showDailyRhythm = true
    @AppStorage(ActivityRecency.feedingShowsStartKey, store: SharedDefaults.suite) private var feedingShowsStart = false
    @AppStorage(ActivityRecency.sleepShowsStartKey, store: SharedDefaults.suite) private var sleepShowsStart = false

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
            // On iPhone Duo's open display the supporter card, the child and the server go left
            // of the fold and the rest right of it. Everywhere else it is one list.
            FoldSplitView {
                ScrollView { settingsPane { accountSections } }
            } main: { split in
                ScrollView {
                    settingsPane {
                        if !split { accountSections }
                        appSections
                    }
                }
            }
            .background(BBColor.surface)
            .navigationTitle("Settings")
            .accessibilityIdentifier("screen-settings")
            #if DEBUG
            // Second route to the picker, for `BB_APP_ICON=1` — the real one is the Appearance row.
            .navigationDestination(isPresented: $showingAppIcons) { AppIconPickerView() }
            #endif
        }
        // On the stack rather than its root, so the pages pushed from here can present them too.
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

    /// Supporting the app, the child, and this phone's link to the server.
    @ViewBuilder private var accountSections: some View {
        supporterCard
        masthead
        serverSummaryCard
    }

    /// One row per settings page, then feedback and signing out. Each page holds what used to be
    /// a run of sections here, so the top level fits on a screen.
    @ViewBuilder private var appSections: some View {
        settingsSection(String(localized: "Preferences")) {
            settingsCard {
                pageLink(String(localized: "Notifications"), symbol: "bell.fill", tint: BBColor.restart) {
                    notificationsPage
                }
                settingsRowDivider
                pageLink(String(localized: "Sick mode"), symbol: "thermometer.medium", tint: BBColor.danger,
                         value: sickModeStatus) {
                    sickModePage
                }
                settingsRowDivider
                pageLink(String(localized: "Logging"), symbol: "square.and.pencil", tint: BBColor.feeding) {
                    loggingPage
                }
                settingsRowDivider
                pageLink(String(localized: "Appearance"), symbol: "paintbrush.fill", tint: BBColor.tummy) {
                    settingsPage(String(localized: "Appearance")) { appearanceCard }
                }
                settingsRowDivider
                faceIDRow
            }
            if !lock.biometryAvailable {
                settingsFootnote("Set up Face ID, Touch ID, or a device passcode to enable app lock.")
            }
        }

        settingsSection(String(localized: "Feedback")) { feedbackCard }

        #if DEBUG
        settingsSection(String(localized: "Developer")) { developerCard }
        #endif

        signOutCard.padding(.top, 4)

        acknowledgementsFooter
    }

    /// A row that pushes one of the settings pages, with its current state on the right.
    private func pageLink<Page: View>(_ title: String, symbol: String, tint: Color, value: String? = nil,
                                      @ViewBuilder page: @escaping () -> Page) -> some View {
        NavigationLink(destination: page) {
            SettingsRow(symbol: symbol, tint: tint, title: title, trailingBeside: value == nil) {
                HStack(spacing: 4) {
                    if let value {
                        Text(value).font(.subheadline).foregroundStyle(.secondary)
                    }
                    disclosure
                }
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: Pages

    private var notificationsPage: some View {
        settingsPage(String(localized: "Notifications")) {
            VStack(alignment: .leading, spacing: 8) {
                notificationsCard
                settingsFootnote("Each phone schedules its own medication reminders from synced doses, so pull to refresh before giving a dose in case someone else just logged one.")
            }
            if !purchases.isSupporter, hasSeenNudge {
                settingsSection(String(localized: "Support the app")) {
                    settingsCard { supportRemindersRow }
                }
            }
        }
    }

    private var sickModePage: some View {
        // With the toast: "Sick mode ended" and its Undo, when it's ended from here.
        settingsPage(String(localized: "Sick mode"), showsUndoToast: true) { sickModeCard }
    }

    /// What new feedings start with, which time Latest shows, and how the Quick Log widget behaves.
    private var loggingPage: some View {
        settingsPage(String(localized: "Logging")) {
            settingsSection(String(localized: "Feedings")) {
                settingsCard {
                    NavigationLink { FeedingPreferencesView() } label: {
                        SettingsRow(symbol: "slider.horizontal.3", tint: BBColor.feeding,
                                    title: String(localized: "Feeding preferences"), trailingBeside: true) { disclosure }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("feeding-preferences-settings")
                    settingsRowDivider
                    SettingsRow(symbol: "drop.fill", tint: BBColor.feeding, title: String(localized: "Volume unit")) {
                        Menu {
                            Picker("Volume unit", selection: $volumeUnit) {
                                ForEach(VolumeUnit.allCases, id: \.self) { Text($0.name).tag($0) }
                            }
                        } label: { settingsMenuValue(volumeUnit.symbol) }
                    }
                    settingsRowDivider
                    SettingsRow(symbol: "plusminus", tint: BBColor.feeding, title: String(localized: "Amount step")) {
                        let step = volumeUnit == .ml ? $mlStep : $ozStep
                        Menu {
                            Picker("Amount step", selection: step) {
                                ForEach(volumeUnit.steps, id: \.self) { Text(volumeUnit.stepLabel($0)).tag($0) }
                            }
                        } label: { settingsMenuValue(volumeUnit.stepLabel(volumeUnit.step)) }
                    }
                }
                settingsFootnote("What new feedings start with, in the app and on the Quick Log widget. Baby Buddy stores amounts as a number only, so the volume unit changes the label, not the number.")
            }

            settingsSection(String(localized: "Latest")) {
                latestCard
                settingsFootnote("Which time Latest and the widgets show once a feeding or sleep has ended.")
            }

            settingsSection(String(localized: "Quick Log")) {
                quickLogCard
                settingsFootnote("How the Quick Log widget behaves when you tap a tile.")
            }
        }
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

    /// The top-level server row: the last sync, opening the server page. Queued changes and
    /// conflicts come up under it only while they need someone, so they aren't a tap away then.
    private var serverSummaryCard: some View {
        settingsCard {
            NavigationLink { serverPage } label: {
                SettingsRow(symbol: "cloud", tint: BBColor.brand, glyphColor: BBColor.brandAccent,
                            title: String(localized: "Server")) {
                    HStack(spacing: 4) {
                        syncTrailing
                        disclosure
                    }
                }
            }
            .buttonStyle(.plain)
            if pendingCount > 0 {
                settingsRowDivider
                pendingRow
            }
            if !conflicts.isEmpty {
                settingsRowDivider
                conflictRow
            }
        }
    }

    /// The server connection plus the offline-first sync truth (last sync, queued writes, conflicts).
    private var serverPage: some View {
        settingsPage(String(localized: "Server")) {
            VStack(alignment: .leading, spacing: 8) {
                settingsCard {
                    if case .authenticated(let config) = session.state {
                        serverRow(config)
                        settingsRowDivider
                        headersRow(config)
                        settingsRowDivider
                    }

                    Button { Task { await sync.sync() } } label: {
                        SettingsRow(symbol: "arrow.triangle.2.circlepath", tint: BBColor.info,
                                    title: String(localized: "Sync now")) { syncTrailing }
                    }
                    .buttonStyle(.plain)
                    .disabled(sync.status == .syncing)

                    settingsRowDivider
                    pendingRow
                    settingsRowDivider
                    conflictRow
                    settingsRowDivider
                    stalenessRow
                }
                settingsFootnote("The sync time on Home and in the status widget changes color after this long.")
            }
        }
    }

    private var stalenessRow: some View {
        SettingsRow(symbol: "clock.arrow.circlepath", tint: BBColor.warning,
                    title: String(localized: "Stale after")) {
            Menu {
                Picker("Stale after", selection: $stalenessThresholdMinutes) {
                    ForEach(SyncFreshness.thresholdOptions, id: \.self) {
                        Text(SyncFreshness.thresholdLabel($0)).tag($0)
                    }
                }
            } label: { settingsMenuValue(SyncFreshness.thresholdLabel(stalenessThresholdMinutes)) }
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

    private var faceIDRow: some View {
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

    // MARK: Sick mode

    /// Boards j3 and c1. The first row starts or ends sick mode for the child in the masthead; the
    /// rest are this phone's settings for it.
    private var sickModeCard: some View {
        let unit = storedUnit ?? .region
        return settingsCard {
            sickModeRow
            settingsRowDivider
            SettingsRow(symbol: "thermometer.medium", tint: BBColor.brand, title: String(localized: "Temperature unit"),
                        subtitle: storedUnit == nil ? String(localized: "Set from your region") : nil) {
                // Only a real change is stored, so tapping the region's own unit keeps "from your region".
                BBSegmentedControl(selection: Binding(get: { unit }, set: { if $0 != unit { storedUnit = $0 } }),
                                   options: TemperatureUnit.allCases) { $0.symbol }
                    .frame(width: typeSize.isAccessibilitySize ? 200 : 96)
            }
            settingsRowDivider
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
            settingsRowDivider
            SettingsRow(symbol: "scope", tint: BBColor.brand, title: String(localized: "Suggest after a fever"),
                        subtitle: String(localized: "Shows the banner on Home")) {
                Toggle("Suggest after a fever", isOn: $suggestsSickMode)
                    .labelsHidden()
                    .tint(BBColor.primary)
            }
            settingsRowDivider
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
            settingsRowDivider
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

    /// "On · day 2" or "Off", for the child in the masthead.
    private var sickModeStatus: String {
        let startedAt = currentChild?.serverID.flatMap { sickMode[$0].startedAt }
        return startedAt.map { String(localized: "On · day \(SickMode.day(since: $0, now: .now))") } ?? String(localized: "Off")
    }

    private var sickModeRow: some View {
        let child = currentChild?.serverID
        let startedAt = child.flatMap { sickMode[$0].startedAt }
        return SettingsRow(symbol: "thermometer.medium", tint: BBColor.danger, title: String(localized: "Sick mode"),
                           subtitle: sickModeStatus) {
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
        settingsCard {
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

            settingsRowDivider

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

            settingsRowDivider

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

    /// Home's Today tiles, + menu and activity estimates, and the Home Screen icon shown by name with the picker one tap away.
    /// Icons are free for everyone — the row carries no lock, badge, or price, and never consults
    /// ``PurchaseManager``. Devices that can't switch icons get no icon row.
    private var appearanceCard: some View {
        settingsCard {
            SettingsRow(symbol: "clock", tint: BBColor.sleep, title: DailyRhythmPreferences.text("Daily rhythm in Trends")) {
                Toggle(DailyRhythmPreferences.text("Daily rhythm in Trends"), isOn: $showDailyRhythm).labelsHidden().tint(BBColor.primary)
            }
            settingsRowDivider
            NavigationLink { TrendsOrderView() } label: {
                SettingsRow(symbol: "arrow.up.arrow.down", tint: BBColor.sleep,
                            title: String(localized: "Trends order"), trailingBeside: true) { disclosure }
            }
            .buttonStyle(.plain)
            settingsRowDivider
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
            settingsRowDivider
            NavigationLink {
                QuickLogMenuView()
            } label: {
                SettingsRow(symbol: "plus.circle.fill", tint: BBColor.brand, title: String(localized: "Quick log")) {
                    HStack(spacing: 4) {
                        Text("\(QuickLogMenu.decode(quickLogMenuRaw).count) on")
                            .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        disclosure
                    }
                }
            }
            .buttonStyle(.plain)
            settingsRowDivider
            NavigationLink { ForecastSettingsView() } label: {
                SettingsRow(symbol: "clock.arrow.circlepath", tint: BBColor.brand,
                            title: forecastText("Activity estimates"), trailingBeside: true) { disclosure }
            }
            .buttonStyle(.plain)
            if icons.isSupported {
                settingsRowDivider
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

    // MARK: Latest

    private var latestCard: some View {
        settingsCard {
            latestTimeRow(.feeding, ended: String(localized: "Finished"), showsStart: $feedingShowsStart)
            settingsRowDivider
            latestTimeRow(.sleep, ended: String(localized: "Woke"), showsStart: $sleepShowsStart)
        }
    }

    /// Ended or Started, worded as the Latest row's own label.
    private func latestTimeRow(_ kind: EntityKind, ended: String, showsStart: Binding<Bool>) -> some View {
        let started = String(localized: "Started")
        return SettingsRow(symbol: kind.systemImage, tint: BBColor.activity(kind), title: kind.displayName) {
            Menu {
                Picker(kind.displayName, selection: showsStart) {
                    Text(ended).tag(false)
                    Text(started).tag(true)
                }
            } label: { settingsMenuValue(showsStart.wrappedValue ? started : ended) }
        }
    }

    // MARK: Quick Log

    private var quickLogCard: some View {
        settingsCard {
            SettingsRow(symbol: "checkmark.circle", tint: BBColor.feeding,
                        title: String(localized: "Quick log confirmation", table: "QuickLogFeedback")) {
                Toggle(String(localized: "Quick log confirmation", table: "QuickLogFeedback"), isOn: $quickLogConfirmation).labelsHidden().tint(BBColor.primary)
                    .onChange(of: quickLogConfirmation) { _, _ in
                        WidgetCenter.shared.reloadTimelines(ofKind: "BabyBuddyQuickLog")
                    }
            }
            settingsRowDivider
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

    // MARK: Support the app

    /// The first thing in Settings: an invitation to support the app, or a thank-you once someone
    /// has, with a small "Support again" for another tip. Nothing in the app is gated on it, so it
    /// asks rather than upsells. Either way the whole card opens the ``SupporterSheet``.
    private var supporterCard: some View {
        // At accessibility sizes the heart goes above the words, which get the card's whole
        // width: beside it the title broke mid-word.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        let glyph = min(supporterGlyph, 56)
        return Button {
            // No separate CTA signal: opening the sheet emits `Supporter.sheetViewed` with
            // `source: .settings` on this same tap, which is the same event counted once.
            showingSupporter = true
        } label: {
            BBCard(cornerRadius: BBRadius.tile, padding: 16) {
                VStack(alignment: .leading, spacing: 14) {
                    layout {
                        Image(systemName: "heart.fill")
                            .font(.system(size: glyph / 2, weight: .semibold))
                            .foregroundStyle(BBColor.brandAccent)
                            .frame(width: glyph, height: glyph)
                            .background(BBColor.brandTint, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            (purchases.isSupporter ? Text("You're a Supporter ❤️") : Text("Support the app"))
                                .font(.headline)
                            (purchases.isSupporter
                                ? Text("Thank you for chipping in — it keeps Baby Buddy Companion free for everyone.")
                                : Text("Everything in the app is free. Supporting is optional and helps fund development."))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            if purchases.isSupporter {
                                // The paragraph's own size, under its first word, so it reads as
                                // part of the thank-you rather than a second ask.
                                Text("Support again")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(BBColor.brandAccent)
                                    .padding(.horizontal, supportAgainPadding * 2)
                                    .padding(.vertical, supportAgainPadding)
                                    .background(BBColor.brandTint, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .padding(.top, supportAgainPadding)
                            }
                        }
                        if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                    }
                    if !purchases.isSupporter {
                        Text("Become a Supporter")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .foregroundStyle(.white)
                            .background(BBColor.primary, in: RoundedRectangle(cornerRadius: BBRadius.control, style: .continuous))
                    }
                }
            }
        }
        .buttonStyle(.plain)
    }

    /// The opt-out for the support nudges (see ``SupportNudgeManager``), on by default.
    ///
    /// Held back until the first nudge has actually been shown. A switch offered before then asks
    /// someone to decide about something they have never seen — and pre-emptively turning it off
    /// would silence an ask they'd never have minded. Once they have met one, the control is theirs.
    /// It also disappears for supporters, who are never nudged at all, rather than sitting there
    /// governing nothing.
    private var supportRemindersRow: some View {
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
        settingsCard {
            SettingsRow(symbol: "wand.and.stars", tint: BBColor.warning, title: String(localized: "Supporter mode")) {
                Menu {
                    Picker("Supporter mode", selection: Binding(
                        get: { purchases.debugSupporterOverride },
                        set: { purchases.setDebugSupporter($0) })) {
                        ForEach(PurchaseManager.DebugSupporterOverride.allCases) {
                            Text($0.label).tag($0)
                        }
                    }
                } label: { settingsMenuValue(purchases.debugSupporterOverride.label) }
            }

            settingsRowDivider

            Button { SupportNudgeStore.shared.debugArm() } label: {
                SettingsRow(symbol: "bell.badge", tint: BBColor.pumping, title: String(localized: "Arm support nudge")) {
                    Text("Go to Home").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)

            settingsRowDivider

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
        settingsCard {
            // Only appears when this release shipped card copy — see Docs/release-notes.md. A row
            // that opens an empty screen is worse than no row.
            if let note = whatsNewNote {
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

                settingsRowDivider
            }

            NavigationLink { SendFeedbackView() } label: {
                SettingsRow(symbol: "bubble.left", tint: BBColor.brand, title: String(localized: "Send Feedback"),
                            trailingBeside: true) {
                    disclosure
                }
            }
            .buttonStyle(.plain)

            settingsRowDivider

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

            settingsRowDivider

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
            case Self.reviewURL:
                Analytics.feedbackLinkTapped(.rate)
                SupportNudgeStore.shared.markRated() // no need for Home to ask as well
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
    private static let reviewURL = SupportNudgeManager.reviewURL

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
            await sync.push()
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

// MARK: - Settings layout

func settingsPane<V: View>(@ViewBuilder _ content: () -> V) -> some View {
    VStack(alignment: .leading, spacing: 18, content: content)
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 28)
}

/// A settings page pushed from the top level: its sections right of the fold on the open iPhone
/// Duo, like the other settings pages, so a card never straddles it.
func settingsPage<V: View>(_ title: String, showsUndoToast: Bool = false,
                           @ViewBuilder _ content: @escaping () -> V) -> some View {
    FoldSplitView { Color.clear } main: { _ in
        ScrollView { settingsPane(content) }
            // On the pane, so on the open display it stays off the fold.
            .overlay(alignment: .bottom) {
                if showsUndoToast { UndoToastView().padding(.bottom, 12) }
            }
    }
    .background(BBColor.surface)
    .navigationTitle(title)
    .navigationBarTitleDisplayMode(.inline)
}

func settingsSection<V: View>(_ title: String, @ViewBuilder content: () -> V) -> some View {
    VStack(alignment: .leading, spacing: 8) {
        SectionHeader(title)
        content()
    }
}

func settingsFootnote(_ text: LocalizedStringKey) -> some View {
    Text(text)
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 4)
        .padding(.top, 2)
}

func settingsCard<V: View>(@ViewBuilder _ content: @escaping () -> V) -> some View {
    BBCard(cornerRadius: BBRadius.tile, padding: 0) {
        VStack(spacing: 0) { content() }
            .padding(.horizontal, 15)
    }
}

var settingsRowDivider: some View {
    Rectangle().fill(BBColor.divider).frame(height: 0.5)
}

func settingsMenuValue(_ text: String) -> some View {
    HStack(spacing: 4) {
        Text(text)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(BBColor.brandAccent)
        Image(systemName: "chevron.up.chevron.down")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.tertiary)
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
