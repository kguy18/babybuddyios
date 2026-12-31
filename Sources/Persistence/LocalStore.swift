import Foundation
import SwiftData

/// The app's SwiftData container.
enum LocalStore {
    static let schema = Schema([
        LocalEntity.self, CachedTag.self, PendingMutation.self, PendingImageUpload.self, ConflictRecord.self,
    ])

    /// App Group shared between the app and its widget/intents extension. The store lives
    /// here so a widget can read active timers and the App Intents can enqueue mutations.
    static let appGroupID = "group.com.kurtisguy.BabyBuddy"

    /// The running app's container, for an intent that runs in its process. `nil` in the extension.
    @MainActor static var appContainer: ModelContainer?

    /// On-disk location of the SwiftData store. Prefers the App Group container so the
    /// extension shares it; falls back to the app's Application Support directory when the
    /// App Group is unavailable — e.g. unsigned simulator builds (`CODE_SIGNING_ALLOWED=NO`),
    /// where the entitlement isn't applied — so development builds still run.
    static var storeURL: URL {
        let directory = FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: appGroupID)
            ?? URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appending(path: "BabyBuddy.sqlite")
    }

    @MainActor
    static func makeContainer(inMemory: Bool = false) -> ModelContainer {
        let config = inMemory
            ? ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            : ModelConfiguration(schema: schema, url: storeURL)
        do {
            return try ModelContainer(for: schema, configurations: config)
        } catch {
            fatalError("Failed to create ModelContainer: \(error)")
        }
    }

    // MARK: Wipe

    /// Erase everything cached for a server: records, queued writes, conflicts, and the image
    /// bytes those writes point at.
    ///
    /// Called when the app leaves a server — a deliberate sign-out, or a sign-in to a *different*
    /// server. The cache only means anything alongside the server it was pulled from: leaving it
    /// in place would show one family's activities to the next, and would replay a queued write
    /// against a server that never saw the record.
    @MainActor
    static func wipe(in context: ModelContext) {
        try? context.delete(model: LocalEntity.self)
        try? context.delete(model: CachedTag.self)
        try? context.delete(model: PendingMutation.self)
        try? context.delete(model: PendingImageUpload.self)
        try? context.delete(model: ConflictRecord.self)
        try? context.save()
        try? FileManager.default.removeItem(at: ImageUploadStore.directory)
        // A server-assigned child id points at nothing once the records are gone.
        QuickLogFeedback.clear()
        SharedDefaults.selectedChildID = nil
        SharedDefaults.lastSyncDate = nil
        FeedingDefaults.clear()
        // Growth references include a child's documented due date. Clear them on sign-out or
        // server changes too, so an unrelated child with the same API id cannot inherit them.
        GrowthProfileStore.clear()
    }

    // MARK: Upsert (pull side)

    /// Insert or refresh a cached record from a server payload. Records with unsynced
    /// local state (pending*/conflicted) are left untouched so pulls never clobber edits
    /// that haven't been pushed yet.
    @discardableResult
    static func upsertFromServer(_ payload: Data, kind: EntityKind, in context: ModelContext) -> LocalEntity? {
        guard let obj = try? JSONSerialization.jsonObject(with: payload) as? [String: Any],
              let serverID = obj["id"] as? Int else { return nil }
        let existing = fetch(kind: kind, serverID: serverID, in: context)
        return applyUpsert(payload: payload, object: obj, serverID: serverID,
                           kind: kind, existing: existing, in: context)
    }

    /// Batch variant of ``upsertFromServer(_:kind:in:)`` backed by a pre-fetched
    /// `[serverID: LocalEntity]` map so bulk pulls do O(1) in-memory lookups instead of
    /// one SQLite query per record.
    @discardableResult
    static func upsertFromServer(_ payload: Data, kind: EntityKind,
                                 existingByServerID: inout [Int: LocalEntity],
                                 in context: ModelContext) -> LocalEntity? {
        guard let obj = try? JSONSerialization.jsonObject(with: payload) as? [String: Any],
              let serverID = obj["id"] as? Int else { return nil }
        let existing = existingByServerID[serverID]
        let entity = applyUpsert(payload: payload, object: obj, serverID: serverID,
                                 kind: kind, existing: existing, in: context)
        if existing == nil { existingByServerID[serverID] = entity }
        return entity
    }

    private static func applyUpsert(payload: Data, object obj: [String: Any], serverID: Int,
                                    kind: EntityKind, existing: LocalEntity?,
                                    in context: ModelContext) -> LocalEntity {
        if let existing {
            guard existing.syncState == .synced else { return existing } // don't clobber local edits
            // Skip writes when the server record is unchanged, so an unchanged pull doesn't dirty
            // the whole store every time (avoids write churn and keeps `hasChanges` meaningful for
            // "did this sync actually change anything"). Volatile fields are ignored so a running
            // timer's ever-advancing `duration` doesn't count as a change.
            if payloadsEquivalent(existing.payload, payload) {
                // An unchanged record still takes a new timestamp when the rule that derives it
                // changed: date-only days were read in UTC before #326.
                let timestamp = kind.timestamp(from: obj)
                if existing.timestamp != timestamp { existing.timestamp = timestamp }
                return existing
            }
            // Another device's Edit Timer renames a timer to its new type (#382). The type kept
            // here outranks the name in `TimerActivity(timer:)`, so it follows the name.
            if kind == .timer, let raw = existing.timerActivityRaw, let name = obj["name"] as? String,
               let activity = TimerActivity(timerName: name), activity.convertKind.rawValue != raw {
                existing.timerActivityRaw = activity.convertKind.rawValue
                existing.feedingSidesData = nil
            }
            existing.payload = payload
            existing.baseSnapshot = payload
            existing.timestamp = kind.timestamp(from: obj)
            existing.childID = kind.childID(from: obj)
            existing.updatedAt = .now
            return existing
        }

        let entity = LocalEntity(
            kind: kind, serverID: serverID, childID: kind.childID(from: obj),
            timestamp: kind.timestamp(from: obj), payload: payload,
            syncState: .synced, baseSnapshot: payload)
        context.insert(entity)
        return entity
    }

    static func fetch(kind: EntityKind, serverID: Int, in context: ModelContext) -> LocalEntity? {
        let kindRaw = kind.rawValue
        var descriptor = FetchDescriptor<LocalEntity>(
            predicate: #Predicate { $0.kindRaw == kindRaw && $0.serverID == serverID })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    static func fetch(localID: UUID, in context: ModelContext) -> LocalEntity? {
        var descriptor = FetchDescriptor<LocalEntity>(
            predicate: #Predicate { $0.localID == localID })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    // MARK: Tags

    /// Insert or refresh a cached tag from a server ``TagDTO``. Keyed by name.
    @discardableResult
    static func upsertTag(_ dto: TagDTO, in context: ModelContext) -> CachedTag {
        let name = dto.name
        var descriptor = FetchDescriptor<CachedTag>(predicate: #Predicate { $0.name == name })
        descriptor.fetchLimit = 1
        let existing = try? context.fetch(descriptor).first
        return applyTagUpsert(dto, existing: existing, in: context)
    }

    /// Batch variant of ``upsertTag(_:in:)`` backed by a pre-fetched `[name: CachedTag]` map.
    @discardableResult
    static func upsertTag(_ dto: TagDTO, existingByName: inout [String: CachedTag],
                          in context: ModelContext) -> CachedTag {
        let existing = existingByName[dto.name]
        let tag = applyTagUpsert(dto, existing: existing, in: context)
        if existing == nil { existingByName[dto.name] = tag }
        return tag
    }

    private static func applyTagUpsert(_ dto: TagDTO, existing: CachedTag?,
                                       in context: ModelContext) -> CachedTag {
        if let existing {
            // Only mutate when a value actually changed so unchanged pulls don't dirty the context.
            if existing.colorHex != dto.color { existing.colorHex = dto.color }
            if existing.slug != dto.slug { existing.slug = dto.slug }
            if existing.lastUsed != dto.last_used { existing.lastUsed = dto.last_used }
            return existing
        }
        let tag = CachedTag(name: dto.name, colorHex: dto.color, slug: dto.slug, lastUsed: dto.last_used)
        context.insert(tag)
        return tag
    }

    // MARK: Change detection

    /// Server-computed fields that drift without any real edit and so must be ignored when
    /// deciding whether a pulled record changed, or whether the server changed a record under a
    /// queued edit (a running timer's `duration` advances on every GET).
    static let volatilePayloadFields: Set<String> = ["duration"]

    /// Order-independent JSON equality of two payloads, ignoring volatile server-computed fields
    /// and comparing dates by instant. Shared with `SyncEngine.unchangedSinceBase`.
    static func payloadsEquivalent(_ a: Data, _ b: Data) -> Bool {
        if a == b { return true }
        guard let oa = comparable(a), let ob = comparable(b) else { return false }
        return NSDictionary(dictionary: oa).isEqual(to: ob)
    }

    /// The conflict check for a timer's DELETE, which is how Stop and Discard reach the server, from the app
    /// (`SyncEngine`) and from the widget and Live Activity (`TimerPush`).
    /// Only a moved `start` counts: another device restarted the timer or corrected its start, and
    /// deleting it would lose that. Any other server change is no reason to keep a timer the user
    /// has stopped running (#176).
    static func timerStartUnchanged(_ current: Data, _ base: Data?) -> Bool {
        func start(_ data: Data?) -> Date? {
            guard let data, let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else { return nil }
            return (obj["start"] as? String).flatMap(APIDate.parse)
        }
        guard let now = start(current), let then = start(base) else { return false }
        return now == then
    }

    /// A payload reduced to what a change means: volatile fields dropped, and each date string
    /// replaced by its instant. Baby Buddy may write one unchanged datetime as `…-07:00` on one
    /// request and `…Z` on the next, depending on which server thread answers (#176).
    private static func comparable(_ data: Data) -> [String: Any]? {
        guard var obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        for key in volatilePayloadFields { obj.removeValue(forKey: key) }
        for (key, value) in obj {
            if let raw = value as? String, let date = APIDate.parse(raw) {
                obj[key] = date.timeIntervalSince1970
            }
        }
        return obj
    }
}
