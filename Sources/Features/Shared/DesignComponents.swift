import SwiftUI

/// Reusable building blocks for the Baby Buddy design language: tinted glyph tiles, calm
/// rounded cards, metric tiles, event rows, the running-status dot, and the filled-button
/// styles that carry the action-color grammar. Built on the tokens in `BBColor`/`BBRadius`.

// MARK: Tinted glyph tile

/// A soft tinted square holding a record's custom glyph — the recurring motif across the app.
/// The tile scales with Dynamic Type (clamped) so the glyph keeps pace with the text beside it
/// at large accessibility sizes instead of shrinking to a speck.
struct ActivityTile: View {
    @Environment(\.colorScheme) private var scheme
    @ScaledMetric(relativeTo: .body) private var typeScale: CGFloat = 1
    let kind: EntityKind
    var size: CGFloat = 38
    var glyph: CGFloat = 20
    /// Set false in dense grids (the metric tiles) where a growing glyph would crowd out the
    /// label; the tile there is purely decorative, so keeping it compact costs nothing.
    var scalesWithType: Bool = true
    /// Replaces the kind's activity color, as a medicine's own color does in sick mode.
    var color: Color? = nil

    /// Growth is capped so the 2-column metric grid and the timeline rail don't blow out.
    private var scale: CGFloat { scalesWithType ? min(typeScale, 1.6) : 1 }

    var body: some View {
        let color = color ?? BBColor.activity(kind)
        let side = size * scale
        RoundedRectangle(cornerRadius: side * 0.29, style: .continuous)
            .fill(color.opacity(scheme == .dark ? 0.22 : 0.15))
            .frame(width: side, height: side)
            .overlay { kind.icon(glyph * scale).foregroundStyle(color) }
    }
}

// MARK: Selectable activity tile

/// A large, selectable activity tile — the Start Timer picker grid. Tinted background, glyph in
/// the activity color, a dark-on-tint label; selecting it adds a 2pt activity-color ring and a
/// check badge. Distinct from the editor's activity *pills* (a different selection pattern), so
/// it's its own component rather than a forced share.
struct ActivityPickTile: View {
    @Environment(\.colorScheme) private var scheme
    let kind: EntityKind
    let isSelected: Bool
    var action: () -> Void

    var body: some View {
        let color = BBColor.activity(kind)
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    kind.icon(24).foregroundStyle(color)
                    Spacer(minLength: 0)
                    ZStack {
                        Circle().fill(color).frame(width: 20, height: 20)
                        Image(systemName: "checkmark").font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    .opacity(isSelected ? 1 : 0)
                }
                Spacer(minLength: 14)
                Text(kind.displayName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
            }
            .frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading)
            .padding(14)
            .background(color.opacity(scheme == .dark ? 0.22 : 0.15),
                        in: RoundedRectangle(cornerRadius: BBRadius.tile, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: BBRadius.tile, style: .continuous)
                    .strokeBorder(color, lineWidth: isSelected ? 2 : 0)
            }
        }
        .buttonStyle(.plain)
        .animation(.snappy(duration: 0.15), value: isSelected)
    }
}

// MARK: Card container

/// White (elevated, in dark mode) card with generous rounding — the base surface.
struct BBCard<Content: View>: View {
    var cornerRadius: CGFloat = BBRadius.card
    var padding: CGFloat = 16
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(BBColor.card, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

// MARK: Section header

/// Small uppercase section label (e.g. "Today", "Latest").
struct SectionHeader: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title.uppercased())
            .font(.caption.weight(.semibold))
            .kerning(0.4)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: Running-status dot

/// A small "alive" indicator — a colored dot inside a faint matching halo.
struct RunningDot: View {
    var color: Color = BBColor.success

    var body: some View {
        ZStack {
            Circle().fill(color.opacity(0.2)).frame(width: 16, height: 16)
            Circle().fill(color).frame(width: 9, height: 9)
        }
    }
}

// MARK: Metric tile

/// A compact "today" stat: tinted glyph + label over a large tabular figure.
struct MetricTile: View {
    /// A line under the value. `spoken` is added to the tile's VoiceOver label.
    struct Footer {
        let label: String
        let time: String
        let spoken: String
    }

    @Environment(\.dynamicTypeSize) private var typeSize
    let kind: EntityKind
    let label: String
    let value: String
    var detail: String? = nil
    /// A short line under the value, such as the sides of the last breast feeds.
    var caption: String? = nil
    var footer: Footer?
    /// Takes the row's height, so a tile without a footer matches the one beside it that has one.
    var fillsRow = false

    private var accessibilityText: String {
        var parts = [label, value]
        if let detail { parts.append(detail) }
        if let caption { parts.append(caption) }
        if let footer { parts.append(footer.spoken) }
        return parts.joined(separator: ", ")
    }

    var body: some View {
        BBCard(cornerRadius: BBRadius.tile, padding: 13) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 7) {
                    ActivityTile(kind: kind, size: 26, glyph: 16, scalesWithType: false)
                    Text(label).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true) // wrap, don't truncate
                }
                if let detail {
                    if typeSize.isAccessibilitySize {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(value).font(.title2.weight(.semibold)).monospacedDigit()
                            Text(detail).font(.subheadline.weight(.medium)).foregroundStyle(.secondary).monospacedDigit()
                        }
                    } else {
                        HStack(alignment: .firstTextBaseline, spacing: 0) {
                            Text(value).font(.title2.weight(.semibold)).monospacedDigit()
                                .lineLimit(1).minimumScaleFactor(0.7)
                                .layoutPriority(1)
                            Spacer(minLength: 6)
                            Text(detail).font(.subheadline.weight(.medium)).foregroundStyle(.secondary).monospacedDigit()
                                .lineLimit(1).minimumScaleFactor(0.7)
                        }
                    }
                } else {
                    Text(value).font(.title2.weight(.semibold)).monospacedDigit()
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                        .minimumScaleFactor(0.7)
                }
                if let caption {
                    Text(caption).font(.caption).foregroundStyle(.secondary)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 1).minimumScaleFactor(0.7)
                }
                if let footer {
                    VStack(spacing: 8) {
                        Rectangle().fill(BBColor.divider).frame(height: 1)
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(footer.label).font(.caption).foregroundStyle(.secondary)
                            Spacer(minLength: 0)
                            Text(footer.time).font(.footnote.weight(.semibold)).monospacedDigit()
                                .lineLimit(1).minimumScaleFactor(0.7)
                        }
                    }
                    .padding(.top, 1)
                }
            }
            .frame(maxHeight: fillsRow ? .infinity : nil, alignment: .top)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }
}

// MARK: Event row

/// A single recent event: tinted tile, title + detail, and an absolute-over-relative time.
struct EventRow: View {
    let entity: LocalEntity
    /// The time the row is drawn for. A caller that redraws on a clock passes its time, so the row
    /// counts as changed and its "3 minutes ago" moves; SwiftUI skips a row whose inputs are equal.
    var now: Date = .now
    private var recency: ActivityRecency { entity.activityRecency(now: now) }
    /// Watched so a temperature redraws in a unit picked in Settings.
    @AppStorage(TemperatureUnit.key, store: SharedDefaults.suite) private var unit: TemperatureUnit?
    /// Watched so the row redraws with the start or end time picked in Settings.
    @AppStorage(ActivityRecency.feedingShowsStartKey, store: SharedDefaults.suite) private var feedingShowsStart = false
    @AppStorage(ActivityRecency.sleepShowsStartKey, store: SharedDefaults.suite) private var sleepShowsStart = false
    /// Watched so an amount relabels in a volume unit picked in Settings.
    @AppStorage(VolumeUnit.key, store: SharedDefaults.suite) private var volume: VolumeUnit = .ml

    var body: some View {
        BBCard(cornerRadius: BBRadius.row, padding: 13) {
            HStack(spacing: 12) {
                ActivityTile(kind: entity.kind, size: 40, glyph: 21)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entity.kind.displayName).font(.subheadline.weight(.semibold))
                    if let subtitle = EntityFormatting.subtitle(entity, unit: unit ?? .region), !subtitle.isEmpty {
                        Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    if let label = recency.rowLabel {
                        Text(label).font(.caption2).foregroundStyle(.secondary)
                    }
                    if entity.kind.isDateOnly {
                        Text(EntityFormatting.dayText(recency.date))
                            .font(.subheadline.weight(.semibold))
                    } else {
                        // Latest has no day headers, so a time from before midnight says its day.
                        Text(EntityFormatting.dayAndTime(recency.date, now: now))
                            .font(.subheadline.weight(.semibold)).monospacedDigit()
                        // Formatted here against `now`: `Text(date, format: .relative…)` compares
                        // only the date and the style, so a redraw a minute later kept "3 minutes ago".
                        Text(ActivityRecency.age(recency.date, now: now))
                            .font(.caption2).foregroundStyle(.tertiary)
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(EntityFormatting.accessibilityLabel(entity, recency: recency, now: now))
    }
}

// MARK: Inline tag chip

/// A neutral pill carrying a small colored dot — the inline tag treatment for timeline rows.
/// Deliberately distinct from the solid ``TagChip`` activity-style pill: the pill stays
/// neutral and only the dot uses the tag's server color (via `TagColor`).
struct TagDotChip: View {
    let name: String
    var colorHex: String?
    /// When set, the chip shows a trailing "×" that removes it — the editor's committed-tag style.
    var onRemove: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(TagColor.color(forHex: colorHex)).frame(width: 6, height: 6)
            Text(name).font(.caption2.weight(.medium)).lineLimit(1)
            if let onRemove {
                Button(action: onRemove) {
                    Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
                        .padding(6) // enlarge the tap target beyond the tiny glyph
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.tertiary)
                .padding(-6) // ...without inflating the chip's visual size
                .accessibilityLabel("Remove tag \(name)")
            }
        }
        .foregroundStyle(BBColor.tagChipText)
        .padding(.leading, 7).padding(.trailing, onRemove == nil ? 9 : 6).padding(.vertical, 3)
        .background(BBColor.tagChipFill, in: Capsule())
    }
}

// MARK: Segmented control

/// A calm, tinted segmented control: a soft track with a raised thumb under the selection.
/// Generic over any `Hashable` value, so the same control drives the feeding-type picker here
/// and the Keep-mine / Keep-server / Merge choice on the Conflict screen.
struct BBSegmentedControl<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [Value]
    let label: (Value) -> String
    var spokenLabel: ((Value) -> String)? = nil

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                let isSelected = option == selection
                Text(label(option))
                    .font(.subheadline.weight(isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    // Keeps a gap between neighbours that fill their segments, such as "Formula"
                    // and "Fortified" in a narrow column on iPhone Duo's open display.
                    .padding(.horizontal, 4)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(BBColor.segmentThumb)
                                .shadow(color: .black.opacity(0.06), radius: 1.5, y: 1)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(.snappy(duration: 0.18)) { selection = option }
                    }
                    // Expose each segment as a selectable button — a bare Text + onTapGesture is
                    // invisible to VoiceOver as a control.
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(spokenLabel?(option) ?? label(option))
                    .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
                    .accessibilityAction { withAnimation(.snappy(duration: 0.18)) { selection = option } }
            }
        }
        .padding(3)
        .background(BBColor.segmentTrack, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }
}

// MARK: Add buttons

/// The add action in the navigation toolbar, which iPhone Duo puts in its vertical rail.
struct AddToolbarItem: ToolbarContent {
    let title: String
    var isOpen = false
    let action: () -> Void

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button(action: action) {
                Image(systemName: isOpen ? "xmark" : "plus")
            }
            .accessibilityLabel(title)
        }
    }
}

/// The floating circular "+" action button — brand-filled, shadowed, 58pt. Shared between the
/// Dashboard's quick-add stack (where `rotated` morphs it into an "×" while the stack is open)
/// and the scoped day-timeline screens (a plain add action). Callers position it (padding /
/// overlay alignment) and provide the accessibility label for their context.
struct FloatingAddButton: View {
    /// Rotates the glyph 45° (the "+"→"×" morph); left false where there's no open/close state.
    var rotated: Bool = false
    var accessibilityLabelText: String = String(localized: "Add")
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "plus")
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(.white)
                .rotationEffect(.degrees(rotated ? 45 : 0))
                .frame(width: 58, height: 58)
                .background(BBColor.brand, in: Circle())
                .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
        }
        .accessibilityLabel(accessibilityLabelText)
    }
}

// MARK: Dialogs

/// Fits the full copy at the available width, then scrolls it if there is too little height.
struct DialogCopy<Content: View>: View {
    var alignment: Alignment = .center
    @ViewBuilder var content: () -> Content

    var body: some View {
        ViewThatFits(in: .vertical) {
            copy
            ScrollView { copy }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicatorsFlash(onAppear: true)
        }
    }

    private var copy: some View {
        content()
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: alignment)
    }
}

// MARK: Content-fitted bottom sheet

/// A bottom sheet exactly as tall as what's in it, over the standard card background.
///
/// The detent follows the laid-out content height, so a short sheet doesn't leave half a screen of
/// empty card below it. `.medium` covers the first frame only, before the measurement lands; content
/// taller than the sheet (large Dynamic Type) scrolls, and the system clamps an over-tall
/// measurement to the maximum sheet height for us. `actions` stay pinned under the scrolling
/// content, so they are in view however long it runs. Callers supply their own padding.
struct FittedSheet<Content: View, Actions: View>: View {
    /// The laid-out heights of the content and the pinned actions, measured from inside.
    @State private var contentHeight: CGFloat = 0
    @State private var actionsHeight: CGFloat = 0
    /// The sheet's own height, which stops short of `height` once the system clamps it.
    @State private var sheetHeight: CGFloat = 0
    /// The detent the sheet is at, moved along with the height. Changing only the set of detents
    /// can leave an open sheet where it was on iPhone Duo (iOS 27), e.g. when the tips load in.
    @State private var detent: PresentationDetent = .medium
    @ViewBuilder var content: () -> Content
    @ViewBuilder var actions: () -> Actions

    private var height: CGFloat { contentHeight + actionsHeight }
    /// Whether the content runs past the sheet, which then fills the screen. 20 pt of slack, so
    /// rounding at a detent that fits never reads as overflowing.
    private var overflows: Bool { sheetHeight > 0 && height > sheetHeight + 20 }

    var body: some View {
        ScrollView {
            content().onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0; fit() }
        }
        // Content taller than the detent scrolls; anything shorter doesn't.
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicatorsFlash(onAppear: true)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            // Measured at its own height: an empty view on its own reports all the height it is
            // offered, and the detent would grow to match it.
            VStack(spacing: 0) { actions() }
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { actionsHeight = $0; fit() }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { sheetHeight = $0 }
        // iPhone Duo's front display insets the trailing edge for its rail, and the sheet would
        // centre its content in what's left. A phone's sheet has no side insets. A sheet that fills
        // the screen keeps out of the rail, though: the clock sits at its top.
        .ignoresSafeArea(.container, edges: overflows ? [] : .horizontal)
        .presentationDetents(height > 0 ? [.height(height)] : [.medium], selection: $detent)
        .presentationDragIndicator(.visible)
        .presentationBackground(BBColor.card)
    }

    /// Moves the detent in the same update as the height, so the selection is always one of the
    /// detents offered.
    private func fit() {
        detent = height > 0 ? .height(height) : .medium
    }
}

extension FittedSheet where Actions == EmptyView {
    init(@ViewBuilder content: @escaping () -> Content) {
        self.init(content: content, actions: { EmptyView() })
    }
}

/// Choice rows for a card, with a checkmark and accessibility selection on the current value.
struct BBChoiceRows<Value: Hashable>: View {
    let options: [Value]
    let selection: Value
    let label: (Value) -> String
    let select: (Value) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(options.enumerated()), id: \.element) { index, option in
                if index > 0 { Rectangle().fill(BBColor.divider).frame(height: 0.5) }
                Button {
                    select(option)
                } label: {
                    HStack {
                        Text(label(option))
                            .font(.body)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        if option == selection {
                            Image(systemName: "checkmark")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(BBColor.brandAccent)
                                .accessibilityHidden(true)
                        }
                    }
                    .padding(.vertical, 13)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(option == selection ? .isSelected : [])
            }
        }
    }
}

// MARK: Buttons

/// Full-width filled button carrying the action-color grammar (stop=yellow, primary=blue…).
struct BBFilledButton: ButtonStyle {
    var background: Color
    var foreground: Color

    func makeBody(configuration: Configuration) -> some View {
        Filled(configuration: configuration, background: background, foreground: foreground)
    }

    /// Nested so the style can read `isEnabled`: a `ButtonStyle` isn't a `View`, so it can't
    /// observe the environment itself, and the explicit `foregroundStyle` below defeats the
    /// automatic dimming. Without this a `.disabled` button stays full-strength and looks
    /// tappable — it then appears to do nothing when tapped.
    private struct Filled: View {
        let configuration: ButtonStyleConfiguration
        let background: Color
        let foreground: Color
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .foregroundStyle(foreground)
                .background(background, in: RoundedRectangle(cornerRadius: BBRadius.control, style: .continuous))
                .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.4)
                .scaleEffect(configuration.isPressed ? 0.98 : 1)
        }
    }
}

extension ButtonStyle where Self == BBFilledButton {
    /// Yellow "stop" button (action-color grammar).
    static var bbStop: BBFilledButton { BBFilledButton(background: BBColor.stop, foreground: Color(uiColor: UIColor(hex: "5C4300"))) }
    /// Blue primary / edit-convert button.
    static var bbPrimary: BBFilledButton { BBFilledButton(background: BBColor.primary, foreground: .white) }
    /// Brand-tinted secondary action (soft blue fill, brand-accent label) — Connect / Try again.
    static var bbTinted: BBFilledButton { BBFilledButton(background: BBColor.brandTint, foreground: BBColor.brandAccent) }
    /// Neutral gray fill with a primary label, for the quiet half of a pair such as "Not now".
    static var bbNeutral: BBFilledButton { BBFilledButton(background: BBColor.controlFill, foreground: .primary) }
}
