import XCTest
import SwiftData
@testable import BabyBuddy

/// Covers the change-detection that gates the `Sync.finished` analytics signal: unchanged
/// server records must not dirty the store on re-pull, and a running timer's volatile
/// `duration` must not register as a change.
@MainActor
final class SyncChangeDetectionTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!

    override func setUp() async throws {
        container = LocalStore.makeContainer(inMemory: true)
        context = container.mainContext
    }

    private func json(_ dict: [String: Any]) -> Data {
        try! JSONSerialization.data(withJSONObject: dict)
    }

    // MARK: payloadsEquivalent

    /// Baby Buddy can write the same unchanged datetime in the user's offset on one request and in
    /// UTC on the next (#176). The same instant is not a change; a different one is.
    func testEquivalentComparesDatesByInstant() {
        let pacific = json(["id": 1, "child": 2, "start": "2026-10-11T21:21:36-07:00"])
        let utc = json(["id": 1, "child": 2, "start": "2026-10-12T04:21:36Z"])
        let moved = json(["id": 1, "child": 2, "start": "2026-10-12T04:21:37Z"])
        XCTAssertTrue(LocalStore.payloadsEquivalent(pacific, utc))
        XCTAssertFalse(LocalStore.payloadsEquivalent(pacific, moved))
    }

    /// Text that starts with a date is text: two notes sharing a date prefix are different notes,
    /// or a server edit to one would be ignored and later overwritten without a conflict.
    func testDatePrefixedTextIsNotEquivalent() {
        let slept = json(["id": 1, "child": 2, "note": "2026-12-13: slept well"])
        let woke = json(["id": 1, "child": 2, "note": "2026-12-13: woke early"])
        let late = json(["id": 1, "child": 2, "note": "2026-12-13T10:30:00Z then fussed"])
        let fussed = json(["id": 1, "child": 2, "note": "2026-12-13T10:30:00Z then slept"])
        XCTAssertFalse(LocalStore.payloadsEquivalent(slept, woke))
        XCTAssertFalse(LocalStore.payloadsEquivalent(late, fussed))
    }

    // MARK: upsertFromServer change behavior

    func testChangedRepullDirtiesStore() throws {
        let original = json(["id": 100, "child": 1, "time": "2024-01-15T10:00:00-05:00", "note": "a"])
        _ = LocalStore.upsertFromServer(original, kind: .note, in: context)
        try context.save()
        XCTAssertFalse(context.hasChanges)

        let edited = json(["id": 100, "child": 1, "time": "2024-01-15T10:00:00-05:00", "note": "edited"])
        _ = LocalStore.upsertFromServer(edited, kind: .note, in: context)
        XCTAssertTrue(context.hasChanges, "a real server change should dirty the store")
    }

    /// A weight cached while date-only days were read in UTC takes the local day on the next
    /// pull, though the server record is unchanged (#326).
    func testUnchangedRecordTakesACorrectedTimestamp() throws {
        let payload = json(["id": 300, "child": 1, "weight": 5.4, "date": "2026-11-16"])
        let entity = try XCTUnwrap(LocalStore.upsertFromServer(payload, kind: .weight, in: context))
        let local = entity.timestamp
        entity.timestamp = local.addingTimeInterval(-5 * 3600) // as UTC midnight read on the East Coast
        try context.save()

        _ = LocalStore.upsertFromServer(payload, kind: .weight, in: context)
        XCTAssertEqual(entity.timestamp, local)
    }

    func testNewRecordDirtiesStore() {
        let payload = json(["id": 200, "child": 1, "time": "2024-01-15T10:00:00-05:00", "note": "new"])
        _ = LocalStore.upsertFromServer(payload, kind: .note, in: context)
        XCTAssertTrue(context.hasChanges, "inserting a new record is a change")
    }

    func testBatchUpsertFromServerMatchesSingleLookupBehavior() throws {
        let first = json(["id": 300, "child": 1, "time": "2024-01-15T10:00:00-05:00", "note": "a"])
        var map: [Int: LocalEntity] = [:]
        let inserted = LocalStore.upsertFromServer(first, kind: .note, existingByServerID: &map, in: context)
        XCTAssertNotNil(inserted)
        XCTAssertEqual(map[300]?.serverID, 300)
        try context.save()
        XCTAssertFalse(context.hasChanges)

        // Identical payload does not dirty the store.
        _ = LocalStore.upsertFromServer(first, kind: .note, existingByServerID: &map, in: context)
        XCTAssertFalse(context.hasChanges)

        // Updated payload dirties the store and updates the existing row in place.
        let edited = json(["id": 300, "child": 1, "time": "2024-01-15T10:00:00-05:00", "note": "b"])
        _ = LocalStore.upsertFromServer(edited, kind: .note, existingByServerID: &map, in: context)
        XCTAssertTrue(context.hasChanges)
        XCTAssertEqual(map[300]?.payloadObject["note"] as? String, "b")
    }

    func testUnchangedTagUpsertDoesNotDirtyStore() throws {
        let dto = TagDTO(slug: "nap", name: "nap", color: "#123456", last_used: nil)
        var map: [String: CachedTag] = [:]
        _ = LocalStore.upsertTag(dto, existingByName: &map, in: context)
        try context.save()
        XCTAssertFalse(context.hasChanges)

        _ = LocalStore.upsertTag(dto, existingByName: &map, in: context)
        XCTAssertFalse(context.hasChanges, "an unchanged tag should not dirty the store")

        let recolored = TagDTO(slug: "nap", name: "nap", color: "#654321", last_used: nil)
        _ = LocalStore.upsertTag(recolored, existingByName: &map, in: context)
        XCTAssertTrue(context.hasChanges, "a changed tag should dirty the store")
    }

    func testSplitPageSerializesDeterministicSortedKeys() throws {
        let page1 = try APIClient.splitPage(Data(#"{"results":[{"b":2,"a":1}]}"#.utf8))
        let page2 = try APIClient.splitPage(Data(#"{"results":[{"a":1,"b":2}]}"#.utf8))
        XCTAssertEqual(page1.objects, page2.objects, "sortedKeys lets unchanged records short-circuit on Data equality")
    }

    func testParallelPullAllMergesAndSkipsMissingEndpoints() async throws {
        final class PullStubProtocol: URLProtocol {
            static let lock = NSLock()
            static var countsByPath: [String: Int] = [:]
            static var notFoundPaths: Set<String> = []

            override class func canInit(with request: URLRequest) -> Bool { true }
            override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
            override func stopLoading() {}

            override func startLoading() {
                let path = (request.url?.path ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                Self.lock.lock()
                Self.countsByPath[path, default: 0] += 1
                let isMissing = Self.notFoundPaths.contains(path)
                Self.lock.unlock()

                let status = isMissing ? 404 : 200
                let body: String
                if isMissing {
                    body = #"{"detail":"Not found."}"#
                } else if path == "api/notes" {
                    body = #"{"results":[{"id":1,"child":1,"time":"2026-12-05T10:00:00Z","note":"hello"}],"next":null}"#
                } else {
                    body = #"{"results":[],"next":null}"#
                }
                let response = HTTPURLResponse(
                    url: request.url!, statusCode: status, httpVersion: "HTTP/1.1",
                    headerFields: ["Content-Type": "application/json"])!
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: Data(body.utf8))
                client?.urlProtocolDidFinishLoading(self)
            }
        }

        PullStubProtocol.lock.withLock {
            PullStubProtocol.countsByPath = [:]
            PullStubProtocol.notFoundPaths = ["api/tags", "api/medication"]
        }

        let sessionConfig = URLSessionConfiguration.ephemeral
        sessionConfig.protocolClasses = [PullStubProtocol.self]
        let session = URLSession(configuration: sessionConfig)
        let serverConfig = ServerConfig(baseURL: URL(string: "https://pull-stub.invalid")!, token: "t")
        let actor = SyncActor(modelContainer: container)

        let first = await actor.pullAll(config: serverConfig, windowDays: 30, session: session)
        XCTAssertNil(first.error)
        XCTAssertTrue(first.changed)

        let second = await actor.pullAll(config: serverConfig, windowDays: 30, session: session)
        XCTAssertNil(second.error)
        XCTAssertFalse(second.changed, "unchanged second pull should report no changes")

        let counts = PullStubProtocol.lock.withLock { PullStubProtocol.countsByPath }
        XCTAssertEqual(counts["api/notes"], 2, "notes endpoint should be pulled on both syncs")
        XCTAssertEqual(counts["api/tags"], 2, "missing endpoints are skipped without failing the pull")
    }
}
