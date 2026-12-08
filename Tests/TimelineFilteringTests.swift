import XCTest
@testable import BabyBuddy

/// Covers the pure timeline search + date-range matching used to filter the local cache.
final class TimelineFilteringTests: XCTestCase {
    // A UTC calendar so day-boundary assertions don't depend on the test machine's timezone.
    private var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }
    private func entity(_ kind: EntityKind, _ payload: [String: Any], childID: Int = 1) -> LocalEntity {
        let data = try! JSONSerialization.data(withJSONObject: payload)
        return LocalEntity(kind: kind, serverID: payload["id"] as? Int, childID: childID,
                           timestamp: .now, payload: data, syncState: .synced)
    }

    private func date(_ y: Int, _ m: Int, _ d: Int, _ hh: Int = 12) -> Date {
        utc.date(from: DateComponents(year: y, month: m, day: d, hour: hh))!
    }

    func testEditingPayloadRefreshesSearchHaystack() throws {
        let note = entity(.note, ["id": 1, "note": "Playing in the garden"])
        let garden = TimelineFiltering.Search(query: "garden", childName: nil)
        let park = TimelineFiltering.Search(query: "park", childName: nil)
        XCTAssertTrue(garden.matches(note))
        XCTAssertFalse(park.matches(note))

        note.payload = try JSONSerialization.data(withJSONObject: ["id": 1, "note": "Playing in the park"])

        XCTAssertFalse(garden.matches(note))
        XCTAssertTrue(park.matches(note))
    }

    // MARK: Date range

    func testToBoundIncludesWholeDay() {
        let to = date(2024, 1, 20)
        XCTAssertTrue(TimelineFiltering.inDateRange(date(2024, 1, 20, 23), from: nil, to: to, calendar: utc))
        XCTAssertFalse(TimelineFiltering.inDateRange(date(2024, 1, 21, 0), from: nil, to: to, calendar: utc))
    }

    func testCombinedRangeIncludingSingleDay() {
        let day = date(2024, 3, 5)
        XCTAssertTrue(TimelineFiltering.inDateRange(date(2024, 3, 5, 8), from: day, to: day, calendar: utc))
        XCTAssertFalse(TimelineFiltering.inDateRange(date(2024, 3, 4, 23), from: day, to: day, calendar: utc))
        XCTAssertFalse(TimelineFiltering.inDateRange(date(2024, 3, 6, 1), from: day, to: day, calendar: utc))
    }
}
