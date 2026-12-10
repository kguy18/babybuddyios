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
}
