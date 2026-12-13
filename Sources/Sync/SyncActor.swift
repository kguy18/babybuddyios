import Foundation
import SwiftData

/// Performs the bulk pull (server → cache) on a background context so parsing and
/// inserting large datasets never blocks the main thread. It shares the app's
/// `ModelContainer`, so records it saves are merged into the main context that drives
/// the UI's `@Query`s.
///
/// Push, conflict detection, and conflict resolution stay on the main context in
/// ``SyncEngine`` — they're network-bound, low-volume, and user-initiated.
@ModelActor
actor SyncActor {
    /// Sentinel returned when the server rejects the token, so the caller can sign out.
    static let unauthorized = "##unauthorized##"

    /// Outcome of a bulk pull: an error message (or `nil` on success), and whether any cached
    /// record was actually inserted, updated, or deleted (so the caller can tell a meaningful
    /// sync from a no-op one).
    struct PullOutcome {
        let error: String?
        let changed: Bool
    }

    private enum PullJob {
        case tags
        case kind(EntityKind, windowStart: Date?, dateMax: Date?)
    }

    private enum PullFetchResult {
        case tags(Result<[Data], Error>)
        case kind(EntityKind, windowStart: Date?, Result<[Data], Error>)
    }

    private static func execute(_ job: PullJob, client: APIClient) async -> PullFetchResult {
        switch job {
        case .tags:
            do {
                let records = try await client.listAllRaw(path: "tags", allowsUnpaginatedArray: true)
                return .tags(.success(records))
            } catch {
                return .tags(.failure(error))
            }
        case .kind(let kind, let windowStart, let dateMax):
            do {
                var query = ListQuery(ordering: "-\(kind.timeField)")
                if let windowStart {
                    query.timeParam = kind.rangeFilterParam
                    query.timeMin = windowStart
                }
                if let dateMax {
                    query.timeParam = kind.rangeFilterParam
                    query.timeMax = dateMax
                }
                let records = try await client.listAllRaw(path: kind.path, query: query)
                return .kind(kind, windowStart: windowStart, .success(records))
            } catch {
                return .kind(kind, windowStart: windowStart, .failure(error))
            }
        }
    }

    /// Pull every kind into the store using parallel HTTP requests and batch SwiftData merges.
    func pullAll(config: ServerConfig, windowDays: Int, session: URLSession = .shared) async -> PullOutcome {
        let client = APIClient(config: config, session: session)
        let now = Date.now

        var jobs: [PullJob] = [.tags]
        for kind in EntityKind.allCases {
            // Only high-volume event kinds are windowed; children, timers, and growth
            // measurements are pulled in full (measurements expose no range filter on the API).
            let windowStart = kind.isWindowed
                ? Calendar.current.date(byAdding: .day, value: -windowDays, to: now)
                : nil
            jobs.append(.kind(kind, windowStart: windowStart, dateMax: nil))
        }

        var changed = false
        var serverError: APIError?   // last 5xx seen; surfaced only if *every* kind fails this way
        var pulledAnyKind = false

        let earlyOutcome: PullOutcome? = await withTaskGroup(of: PullFetchResult.self) { group in
            for job in jobs {
                group.addTask { await Self.execute(job, client: client) }
            }

            for await result in group {
                switch result {
                case .tags(.success(let records)):
                    do {
                        mergeTags(records)
                        if modelContext.hasChanges { try modelContext.save() }
                    } catch {
                        modelContext.rollback()
                        Analytics.error(network: "pull-unknown")
                        group.cancelAll()
                        return PullOutcome(error: error.localizedDescription, changed: changed)
                    }

                case .tags(.failure(APIError.notFound)):
                    Analytics.serverEndpointMissing("tags")

                case .tags(.failure(APIError.unauthorized)):
                    group.cancelAll()
                    return PullOutcome(error: Self.unauthorized, changed: changed)

                case .tags(.failure(let error as APIError)):
                    group.cancelAll()
                    return Self.fail(error, endpoint: "tags", changed: changed)

                case .tags(.failure(let error)):
                    Analytics.error(network: "pull-unknown")
                    group.cancelAll()
                    return PullOutcome(error: error.localizedDescription, changed: changed)

                case .kind(let kind, let windowStart, .success(let records)):
                    do {
                        mergeKind(kind, records: records, windowStart: windowStart, reconcileDeletions: true)
                        // Save only when the pull actually changed something: an unchanged kind's save
                        // would still fan out change notifications that re-run every observing @Query.
                        if modelContext.hasChanges {
                            changed = true               // real insert/update/delete this kind
                            try modelContext.save()      // commit per kind so the UI fills in progressively
                        }
                        pulledAnyKind = true
                    } catch {
                        modelContext.rollback()
                        Analytics.error(network: "pull-unknown")
                        group.cancelAll()
                        return PullOutcome(error: error.localizedDescription, changed: changed)
                    }

                case .kind(let kind, _, .failure(APIError.notFound)):
                    Analytics.serverEndpointMissing(kind.rawValue)

                case .kind(_, _, .failure(APIError.unauthorized)):
                    group.cancelAll()
                    return PullOutcome(error: Self.unauthorized, changed: changed)

                case .kind(_, _, .failure(let error as APIError)) where error.isServer:
                    // A 5xx on one kind is transient and must not abort the whole pull — skip this
                    // kind so the others still sync, and let the next sync retry it. Only if *every*
                    // kind 5xxes (server broadly unhealthy) is the error surfaced, after the loop.
                    serverError = error

                case .kind(let kind, _, .failure(let error as APIError)):
                    group.cancelAll()
                    return Self.fail(error, endpoint: kind.rawValue, changed: changed)

                case .kind(_, _, .failure(let error)):
                    Analytics.error(network: "pull-unknown")
                    group.cancelAll()
                    return PullOutcome(error: error.localizedDescription, changed: changed)
                }
            }
            return nil
        }

        if let earlyOutcome { return earlyOutcome }

        // Surface a server error only when nothing synced at all; a partial pull keeps its data.
        if !pulledAnyKind, let serverError {
            return Self.fail(serverError, endpoint: "all", changed: changed)
        }
        return PullOutcome(error: nil, changed: changed)
    }

    /// Refresh only the tag list, after a push delivered a write carrying tags, so a tag created
    /// with it shows in autocomplete without waiting for a full pull. Best effort: a failure here
    /// leaves the cache as it was, and the next full pull fetches the tags anyway.
    func pullTags(client: APIClient) async {
        guard case .tags(.success(let records)) = await Self.execute(.tags, client: client) else { return }
        mergeTags(records)
        do {
            if modelContext.hasChanges { try modelContext.save() }
        } catch {
            modelContext.rollback()
        }
    }

    /// Report a pull failure and turn it into the outcome the caller surfaces. `endpoint` is the
    /// kind that failed (or `all` when every kind did), so a pull error says *what* couldn't be
    /// fetched rather than only that a pull failed.
    private static func fail(_ error: APIError, endpoint: String, changed: Bool) -> PullOutcome {
        Analytics.report(error, context: "pull-\(endpoint)")
        return PullOutcome(error: error.userMessage, changed: changed)
    }

    /// Merge the server's global tag list into the cache using a single upfront fetch.
    private func mergeTags(_ records: [Data]) {
        let cached = (try? modelContext.fetch(FetchDescriptor<CachedTag>())) ?? []
        var existingByName: [String: CachedTag] = Dictionary(
            cached.map { ($0.name, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        var names = Set<String>()
        for record in records {
            guard let dto = try? APICoders.decoder.decode(TagDTO.self, from: record) else { continue }
            LocalStore.upsertTag(dto, existingByName: &existingByName, in: modelContext)
            names.insert(dto.name)
        }
        for tag in cached where !names.contains(tag.name) {
            modelContext.delete(tag)
        }
    }

    /// Merge pulled records for one `EntityKind` using a single upfront fetch for both
    /// upserts and optional deletion reconciliation (eliminates N+1 SwiftData lookups).
    private func mergeKind(_ kind: EntityKind, records: [Data], windowStart: Date?,
                           reconcileDeletions shouldReconcile: Bool) {
        let kindRaw = kind.rawValue
        let existingRows = (try? modelContext.fetch(FetchDescriptor<LocalEntity>(
            predicate: #Predicate { $0.kindRaw == kindRaw && $0.serverID != nil }
        ))) ?? []
        var existingByServerID: [Int: LocalEntity] = Dictionary(
            existingRows.compactMap { row in row.serverID.map { ($0, row) } },
            uniquingKeysWith: { first, _ in first }
        )

        var serverIDs = Set<Int>()
        serverIDs.reserveCapacity(records.count)
        for record in records {
            if let entity = LocalStore.upsertFromServer(
                record, kind: kind, existingByServerID: &existingByServerID, in: modelContext
            ), let id = entity.serverID {
                serverIDs.insert(id)
            }
        }

        if shouldReconcile {
            for local in existingRows where Self.shouldPurge(
                syncState: local.syncState, timestamp: local.timestamp, serverID: local.serverID,
                serverIDs: serverIDs, windowStart: windowStart) {
                modelContext.delete(local)
            }
        }
    }

    /// Pull a historic date window `[dateMin, dateMax]` across every windowed kind, merging
    /// the results into the cache for on-demand "load older" history. Unlike
    /// ``pullAll(config:windowDays:session:)`` this **only ever upserts and never reconciles
    /// deletions**, so records already cached — by this call, an earlier history page, or the
    /// rolling window — are never dropped. Returns `nil` on success, or an error message.
    func pullOlderWindow(config: ServerConfig, dateMin: Date, dateMax: Date,
                         session: URLSession = .shared) async -> String? {
        let client = APIClient(config: config, session: session)
        let jobs: [PullJob] = EntityKind.allCases
            .filter(\.isWindowed)
            .map { .kind($0, windowStart: dateMin, dateMax: dateMax) }

        var serverError: String?     // last 5xx seen; surfaced only if *every* kind fails this way
        var pulledAnyKind = false

        let earlyError: String? = await withTaskGroup(of: PullFetchResult.self) { group in
            for job in jobs {
                group.addTask { await Self.execute(job, client: client) }
            }

            for await result in group {
                guard case .kind(let kind, _, let fetchResult) = result else { continue }
                switch fetchResult {
                case .success(let records):
                    do {
                        mergeKind(kind, records: records, windowStart: dateMin, reconcileDeletions: false)
                        if modelContext.hasChanges {
                            try modelContext.save()   // commit per kind so the UI fills in progressively
                        }
                        pulledAnyKind = true
                    } catch {
                        modelContext.rollback()
                        group.cancelAll()
                        return error.localizedDescription
                    }

                case .failure(APIError.notFound):
                    continue

                case .failure(APIError.unauthorized):
                    group.cancelAll()
                    return Self.unauthorized

                case .failure(let error as APIError) where error.isServer:
                    serverError = error.userMessage

                case .failure(let error as APIError):
                    group.cancelAll()
                    return error.userMessage

                case .failure(let error):
                    group.cancelAll()
                    return error.localizedDescription
                }
            }
            return nil
        }

        if let earlyError { return earlyError }
        // Fail the load only if nothing loaded at all; a partial window keeps what it fetched.
        if !pulledAnyKind, let serverError { return serverError }
        return nil
    }

    /// Whether a cached record should be purged as a server-side deletion. Only *synced*
    /// records the windowed pull no longer returned are candidates, and only those at or
    /// after `windowStart`: records older than the rolling window — fetched by "load older"
    /// history paging — are preserved so a narrower pull never drops them. Pending/conflicted
    /// local edits are never purged. Pure, so the window invariant is unit-testable.
    static func shouldPurge(syncState: SyncState, timestamp: Date, serverID: Int?,
                            serverIDs: Set<Int>, windowStart: Date?) -> Bool {
        guard syncState == .synced, let serverID else { return false }
        if let windowStart, timestamp < windowStart { return false } // outside pulled window — keep
        return !serverIDs.contains(serverID)
    }
}
