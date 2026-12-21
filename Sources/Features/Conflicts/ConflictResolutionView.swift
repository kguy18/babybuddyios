import SwiftUI
import SwiftData

/// Resolve a single sync conflict in the Baby Buddy design language.
///
/// Three modes ride a `BBSegmentedControl` — the fast paths first, then Merge, which opens
/// the field-by-field diff. In Merge, only *differing* fields offer a choice (matching fields
/// resolve silently and are summarized in a quiet info row); Mine is brand-blue and Server is
/// neutral slate throughout, and the selected side gets a brand-blue ring + check badge.
///
/// Presentation only — the keep-mine / keep-server / merge resolution logic on `SyncEngine`
/// is unchanged; this view just restyles how the two sides are shown and picked.
struct ConflictResolutionView: View {
    @Environment(SyncEngine.self) private var sync
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var wide = false
    @State private var foldPanes: FoldLayout.Panes?
    private let contentPadding: CGFloat = 16

    let conflict: ConflictRecord

    /// Per-field merge choices keyed by field name; true = keep mine.
    @State private var keepMineByField: [String: Bool] = [:]
    @State private var mode: ResolveMode = .merge

    @Query private var cachedTags: [CachedTag]

    private enum ResolveMode: Hashable { case keepMine, keepServer, merge }

    private var mine: [String: Any] { dict(conflict.localPayload) }
    private var theirs: [String: Any] { dict(conflict.serverPayload) }

    /// Fields that differ, excluding read-only/derived keys.
    private var differingFields: [String] {
        let ignored: Set<String> = ["id", "duration", "slug"]
        let keys = Set(mine.keys).union(theirs.keys).subtracting(ignored)
        return keys.filter { !valuesEqual(mine[$0], theirs[$0]) }.sorted()
    }

    /// Modes offered for this conflict — Merge only appears when there's a diff to merge.
    private var modeOptions: [ResolveMode] {
        differingFields.isEmpty ? [.keepMine, .keepServer] : [.keepMine, .keepServer, .merge]
    }

    var body: some View {
        Group {
            if conflict.serverDeleted {
                deletedBody
            } else {
                mergeBody
            }
        }
        .trackingWide($wide)
        .onGeometryChange(for: FoldLayout.Panes?.self) { geometry in
            #if compiler(>=6.4)
            if #available(iOS 27.1, *),
               let fold = geometry.reservedRegions(kind: .division, options: .includeInactive)
                .first(where: { $0.frame.height > $0.frame.width }) {
                return FoldLayout.panes(width: geometry.size.width, fold: fold.frame)
            }
            #endif
            return nil
        } action: { foldPanes = $0 }
        .background(BBColor.surface)
        .navigationTitle("Resolve Conflict")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            for field in differingFields where keepMineByField[field] == nil {
                keepMineByField[field] = true
            }
            if differingFields.isEmpty { mode = .keepMine }
        }
    }

    // MARK: Main (update-vs-update) body

    private var mergeBody: some View {
        ScrollView {
            VStack(spacing: 16) {
                if wide {
                    columns { headerCard } trailing: { modeControl }
                } else {
                    headerCard
                    modeControl
                }

                legend

                switch mode {
                case .merge:
                    diffControlsRow
                    VStack(spacing: 13) {
                        ForEach(differingFields, id: \.self) { fieldDiffRow($0) }
                    }
                    if !wide { matchInfoRow }
                case .keepMine, .keepServer:
                    if wide {
                        columns { outcomeCard } trailing: { affectsLine }
                    } else {
                        outcomeCard
                        affectsLine
                    }
                }

                if wide {
                    columns {
                        if mode == .merge { matchInfoRow }
                    } trailing: { actionArea }
                } else {
                    actionArea.padding(.top, 2)
                }
            }
            .padding(.horizontal, contentPadding)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
    }

    /// Screen panes can be unequal because of the trailing rail. A centred sheet instead uses
    /// the shared sheet columns when it is too narrow for full screen panes.
    @ViewBuilder
    private func columns<Leading: View, Trailing: View>(
        spacing: CGFloat = 18, innerPadding: CGFloat = 0,
        @ViewBuilder leading: @escaping () -> Leading, @ViewBuilder trailing: @escaping () -> Trailing
    ) -> some View {
        if let foldPanes {
            let edge = contentPadding + innerPadding
            HStack(alignment: .top, spacing: foldPanes.fold + edge * 2) {
                VStack(alignment: .leading, spacing: spacing, content: leading)
                    .frame(width: foldPanes.side - edge * 2, alignment: .leading)
                VStack(alignment: .leading, spacing: spacing, content: trailing)
                    .frame(width: foldPanes.main - edge * 2, alignment: .leading)
            }
        } else {
            SheetColumns(wide: wide, spacing: spacing, leading: leading, trailing: trailing)
        }
    }

    @ViewBuilder private var modeControl: some View {
        if typeSize.isAccessibilitySize {
            VStack(spacing: 8) {
                ForEach(modeOptions, id: \.self) { option in
                    Button {
                        withAnimation(.snappy(duration: 0.18)) { mode = option }
                    } label: {
                        Text(title(for: option))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .buttonStyle(BBFilledButton(
                        background: mode == option ? BBColor.brandTint : BBColor.controlFill,
                        foreground: mode == option ? BBColor.brandAccent : .primary))
                    .accessibilityAddTraits(mode == option ? .isSelected : [])
                }
            }
        } else {
            BBSegmentedControl(selection: $mode, options: modeOptions, label: title(for:))
        }
    }

    // MARK: Server-deleted body

    private var deletedBody: some View {
        ScrollView {
            columns(spacing: 16) {
                headerCard
                deletedNotice
            } trailing: {
                deletedActions
            }
            .padding(.horizontal, contentPadding)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
    }

    private var deletedNotice: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "trash")
                .font(.system(size: 17))
                .foregroundStyle(BBColor.danger)
            Text("This \(conflict.kind.sentenceName) was deleted on the server while you had local changes here. Keep your version to restore it, or discard it to accept the deletion.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(13)
        .background(BBColor.danger.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var deletedActions: some View {
        VStack(spacing: 10) {
            Button("Keep my version") { sync.resolveKeepMine(conflict); dismiss() }
                .buttonStyle(.bbPrimary)
            Button("Discard it") { sync.resolveKeepTheirs(conflict); dismiss() }
                .buttonStyle(BBFilledButton(background: BBColor.danger, foreground: .white))
        }
        .padding(.top, 2)
    }

    // MARK: Header

    private var headerCard: some View {
        BBCard(cornerRadius: BBRadius.tile, padding: 14) {
            HStack(spacing: 12) {
                if !typeSize.isAccessibilitySize {
                    ActivityTile(kind: conflict.kind, size: 40, glyph: 22)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(conflict.kind.displayName) · \(recordTimeText)")
                        .font(.subheadline.weight(.semibold))
                    Text(conflict.serverDeleted
                         ? String(localized: "Deleted on the server while you edited it")
                         : String(localized: "Changed here and on the server"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if typeSize.isAccessibilitySize { conflictPill }
                }
                .fixedSize(horizontal: false, vertical: true)
                if !typeSize.isAccessibilitySize {
                    Spacer(minLength: 8)
                    conflictPill
                }
            }
        }
    }

    private var conflictPill: some View {
        HStack(spacing: 5) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11, weight: .semibold))
            Text("Conflict").font(.caption.weight(.semibold))
        }
        .foregroundStyle(BBColor.restart)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(BBColor.restart.opacity(0.15), in: Capsule())
    }

    // MARK: Legend (Mine = brand blue · Server = neutral slate)

    private var legend: some View {
        Group {
            if wide {
                columns(innerPadding: 2) { mineLegend } trailing: { serverLegend }
            } else {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                    : AnyLayout(HStackLayout(spacing: 18))
                layout {
                    mineLegend
                    serverLegend
                    if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 2)
    }

    private var mineLegend: some View {
        legendItem(dot: BBColor.brand, name: String(localized: "Mine"), nameColor: BBColor.brandAccent, detail: mineDetail)
    }

    private var serverLegend: some View {
        legendItem(dot: .secondary, name: String(localized: "Server"), nameColor: BBColor.tagChipText, detail: serverDetail)
    }

    private func legendItem(dot: Color, name: String, nameColor: Color, detail: String?) -> some View {
        HStack(spacing: 5) {
            Circle().fill(dot).frame(width: 8, height: 8)
            Text(name).font(.caption.weight(.semibold)).foregroundStyle(nameColor)
            if let detail {
                Text("· \(detail)").font(.caption).foregroundStyle(.secondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// When/how each side was edited — the local edit time (Mine) and when the server
    /// divergence was detected (Server). Both are real timestamps already on record.
    private var mineDetail: String? {
        LocalStore.fetch(localID: conflict.localID, in: modelContext)
            .map { $0.updatedAt.formatted(date: .omitted, time: .shortened) }
    }
    private var serverDetail: String? {
        conflict.detectedAt.formatted(date: .omitted, time: .shortened)
    }

    // MARK: Merge controls

    private var diffControlsRow: some View {
        Group {
            if wide {
                columns(spacing: 8, innerPadding: 2) { differenceCount } trailing: { bulkChoices }
            } else if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    differenceCount
                    bulkChoices
                }
            } else {
                HStack(spacing: 0) {
                    differenceCount
                    Spacer(minLength: 8)
                    bulkChoices
                }
            }
        }
        .font(.subheadline.weight(.medium))
        .tint(BBColor.brandAccent)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 2)
    }

    private var differenceCount: some View {
        Text("\(differingFields.count) fields differ")
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var bulkChoices: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 0))
        return layout {
            Button("All mine") { setAll(true) }
            if !typeSize.isAccessibilitySize { Text(" · ").foregroundStyle(.tertiary) }
            Button("All server") { setAll(false) }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func fieldDiffRow(_ field: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            if wide {
                columns(spacing: 8) {
                    fieldLabel(field)
                    choiceCard(field: field, keepMine: true)
                } trailing: {
                    fieldLabel(field)
                    choiceCard(field: field, keepMine: false)
                }
            } else {
                fieldLabel(field)
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                    : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
                layout {
                    choiceCard(field: field, keepMine: true)
                    choiceCard(field: field, keepMine: false)
                }
            }
        }
    }

    private func fieldLabel(_ field: String) -> some View {
        Text(label(field))
            .font(.footnote.weight(.semibold))
            .foregroundStyle(BBColor.tagChipText)
    }

    private func choiceCard(field: String, keepMine: Bool) -> some View {
        let value = keepMine ? mine[field] : theirs[field]
        let selected = (keepMineByField[field] ?? true) == keepMine
        return Button {
            withAnimation(.snappy(duration: 0.16)) { keepMineByField[field] = keepMine }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text(keepMine ? String(localized: "MINE") : String(localized: "SERVER"))
                    .font(.caption2.weight(.semibold))
                    .kerning(0.4)
                    .foregroundStyle(selected ? BBColor.brandAccent : .secondary)
                valueContent(field: field, value: value, selected: selected)
            }
            .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
            .padding(.trailing, selected && typeSize.isAccessibilitySize ? 19 : 0)
            .padding(11)
            .background(selected ? BBColor.brandTint : BBColor.card,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(selected ? BBColor.primary : BBColor.fieldStroke,
                                  lineWidth: selected ? 1.5 : 1)
            }
            .overlay(alignment: .topTrailing) {
                if selected { checkBadge.padding(8) }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(label(field)), \(keepMine ? String(localized: "Mine") : String(localized: "Server")), \(displayValue(field, value))")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var checkBadge: some View {
        Image(systemName: "checkmark")
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 19, height: 19)
            .background(BBColor.primary, in: Circle())
    }

    @ViewBuilder
    private func valueContent(field: String, value: Any?, selected: Bool) -> some View {
        if field == "tags" {
            let names = tagNames(value)
            if names.isEmpty {
                Text("— none").font(.subheadline).foregroundStyle(.tertiary)
            } else {
                FlowLayout(spacing: 5) {
                    ForEach(names, id: \.self) { name in
                        TagDotChip(name: name, colorHex: tagColors[name.lowercased()])
                    }
                }
            }
        } else if isEmptyValue(value) {
            Text("— empty").font(.subheadline).foregroundStyle(.tertiary)
        } else {
            Text(displayValue(field, value))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(selected ? Color.primary : .secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Quiet summary of the fields that matched and were kept automatically.
    @ViewBuilder private var matchInfoRow: some View {
        if let summary = matchSummary {
            HStack(spacing: 8) {
                Image(systemName: "info.circle")
                    .font(.system(size: 16))
                    .foregroundStyle(.secondary)
                Text(summary)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 11)
            .background(BBColor.controlFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    // MARK: Fast-path content

    private var outcomeCard: some View {
        let keepMine = mode == .keepMine
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: keepMine ? "arrow.up.circle.fill" : "arrow.down.circle.fill")
                .font(.system(size: 18))
                .foregroundStyle(keepMine ? BBColor.brandAccent : .secondary)
            Text(keepMine
                 ? String(localized: "Keeps this device's version. The server's copy will be overwritten on the next sync.")
                 : String(localized: "Uses the server's version. Your local changes here will be replaced."))
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(13)
        .background(keepMine ? BBColor.brandTint : BBColor.controlFill,
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var affectsLine: some View {
        Text("Differs in \(listPhrase(differingFields.map(label))).")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 2)
    }

    // MARK: Action

    @ViewBuilder private var actionArea: some View {
        switch mode {
        case .merge:
            Button { saveMerged() } label: {
                Label("Save merged \(conflict.kind.sentenceName)",
                      systemImage: "arrow.triangle.merge")
            }
            .buttonStyle(.bbPrimary)
            Text(tally)
                .font(.caption)
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity)
        case .keepMine:
            Button("Keep my version") { sync.resolveKeepMine(conflict); dismiss() }
                .buttonStyle(.bbPrimary)
        case .keepServer:
            Button("Use server version") { sync.resolveKeepTheirs(conflict); dismiss() }
                .buttonStyle(.bbPrimary)
        }
    }

    private var tally: String {
        let mineCount = differingFields.filter { keepMineByField[$0] ?? true }.count
        let serverCount = differingFields.count - mineCount
        let mine = String(localized: "\(mineCount) fields")
        return String(localized: "\(mine) from this device · \(serverCount) from server")
    }

    // MARK: Actions

    private func setAll(_ keepMine: Bool) {
        withAnimation(.snappy(duration: 0.18)) {
            for field in differingFields { keepMineByField[field] = keepMine }
        }
    }

    private func saveMerged() {
        var merged = theirs // start from server, overlay chosen-mine fields
        for field in differingFields where (keepMineByField[field] ?? true) {
            merged[field] = mine[field] ?? NSNull()
        }
        // Preserve identity + child.
        if let id = conflict.serverID { merged["id"] = id }
        guard let data = try? JSONSerialization.data(withJSONObject: merged) else { return }
        sync.resolveMerge(conflict, merged: data)
        dismiss()
    }

    // MARK: Derived data

    /// Lowercased tag name → server `#RRGGBB` color, for tinting chips in tag diffs.
    private var tagColors: [String: String] {
        Dictionary(
            cachedTags.compactMap { tag in tag.colorHex.map { (tag.name.lowercased(), $0) } },
            uniquingKeysWith: { first, _ in first })
    }

    /// Meaningful fields present and equal on both sides — silently kept (skips identity keys
    /// and empty-equal values, which aren't worth surfacing).
    private var matchingFields: [String] {
        let identity: Set<String> = ["id", "child", "slug", "duration", "user", "url"]
        let shared = Set(mine.keys).intersection(theirs.keys).subtracting(identity)
        return shared.filter { key in
            guard valuesEqual(mine[key], theirs[key]) else { return false }
            return !isEmptyValue(mine[key])
        }.sorted { label($0) < label($1) }
    }

    private var matchSummary: String? {
        let labels = matchingFields.map(label)
        guard !labels.isEmpty else { return nil }
        if labels.count > 3 {
            return String(localized: "\(labels.count) other fields match — kept automatically.")
        }
        return String(localized: "Matching fields: \(listPhrase(labels)). Kept automatically.")
    }

    private var recordTimeText: String {
        let ts = conflict.kind.timestamp(from: mine.isEmpty ? theirs : mine)
        guard ts != .distantPast else { return "—" }
        let time = ts.formatted(date: .omitted, time: .shortened)
        let cal = Calendar.current
        if cal.isDateInToday(ts) { return String(localized: "Today, \(time)") }
        if cal.isDateInYesterday(ts) { return String(localized: "Yesterday, \(time)") }
        return String(localized: "\(ts.formatted(date: .abbreviated, time: .omitted)), \(time)")
    }

    // MARK: Formatting helpers

    private func title(for mode: ResolveMode) -> String {
        switch mode {
        case .keepMine: return String(localized: "Keep mine")
        case .keepServer: return String(localized: "Keep server")
        case .merge: return String(localized: "Merge")
        }
    }

    private func tagNames(_ value: Any?) -> [String] {
        if let strings = value as? [String] { return strings }
        if let any = value as? [Any] { return any.compactMap { $0 as? String } }
        return []
    }

    private func isEmptyValue(_ value: Any?) -> Bool {
        switch value {
        case nil, is NSNull: return true
        case let s as String: return s.isEmpty
        case let arr as [Any]: return arr.isEmpty
        default: return false
        }
    }

    /// Joins labels into a natural list: "A", "A and B", "A, B and C".
    private func listPhrase(_ items: [String]) -> String {
        items.formatted(.list(type: .and))
    }

    private func label(_ field: String) -> String {
        switch field {
        case "start": return String(localized: "Start time")
        case "end": return String(localized: "End time")
        case "time": return String(localized: "Time")
        case "date": return String(localized: "Date")
        case "amount": return String(localized: "Amount")
        case "notes": return String(localized: "Notes")
        case "note": return String(localized: "Note")
        case "tags": return String(localized: "Tags")
        case "type": return String(localized: "Type")
        case "method": return String(localized: "Method")
        case "color": return String(localized: "Color")
        case "wet": return String(localized: "Wet")
        case "solid": return String(localized: "Solid")
        case "nap": return String(localized: "Nap")
        case "milestone": return String(localized: "Milestone")
        case "weight": return String(localized: "Weight")
        case "height": return String(localized: "Height")
        case "head_circumference": return String(localized: "Head circumference")
        case "temperature": return String(localized: "Temperature")
        case "bmi": return String(localized: "BMI")
        case "name": return String(localized: "Name")
        case "dosage": return String(localized: "Dosage")
        case "dosage_unit": return String(localized: "Dosage unit")
        case "child": return String(localized: "Child")
        case "next_dose_interval": return String(localized: "Next dose after")
        case "birth_date": return String(localized: "Date of birth")
        case "first_name": return String(localized: "First name")
        case "last_name": return String(localized: "Last name")
        case "image", "picture": return String(localized: "Photo")
        default: return field.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    /// Field-aware value text: times render as clock times, amount carries its unit; everything
    /// else falls back to the generic `display`.
    private func displayValue(_ field: String, _ value: Any?) -> String {
        switch field {
        case "start", "end", "time":
            if let s = value as? String, let d = APIDate.parse(s) {
                return d.formatted(date: .omitted, time: .shortened)
            }
        case "date":
            if let s = value as? String, let d = APIDate.parse(s) {
                return d.formatted(date: .abbreviated, time: .omitted)
            }
        case "amount":
            if let n = value as? NSNumber {
                return conflict.kind == .change ? EntityFormatting.diaperAmount(n.doubleValue)
                    : EntityFormatting.formatAmount(n.doubleValue)
            }
        case "type":
            if let raw = value as? String { return FeedingType(rawValue: raw)?.label ?? raw }
        case "method":
            if let raw = value as? String { return FeedingMethod(rawValue: raw)?.label ?? raw }
        case "color":
            if let raw = value as? String { return DiaperColor(rawValue: raw)?.label ?? raw }
        default:
            break
        }
        return display(value)
    }

    private func display(_ value: Any?) -> String {
        switch value {
        case nil, is NSNull: return "—"
        case let b as Bool: return b ? String(localized: "Yes") : String(localized: "No")
        case let s as String: return s.isEmpty ? "—" : s
        case let arr as [Any]: return arr.isEmpty ? "—" : arr.map { "\($0)" }.joined(separator: ", ")
        case let n as NSNumber: return n.doubleValue.formatted(.number.grouping(.never))
        default: return "\(value!)"
        }
    }
}

// Shared JSON helpers for conflict views.
func dict(_ data: Data) -> [String: Any] {
    (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
}

func valuesEqual(_ a: Any?, _ b: Any?) -> Bool {
    // JSON values from JSONSerialization are NSObject subclasses (NSString/NSNumber/
    // NSNull/NSArray/NSDictionary) with correct deep `isEqual` semantics.
    let na = (a ?? NSNull()) as AnyObject
    return na.isEqual(b ?? NSNull())
}
