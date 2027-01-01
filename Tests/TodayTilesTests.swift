import XCTest
@testable import BabyBuddy

/// The stored Today tiles list (#188) and tile value formatting.
final class TodayTilesTests: XCTestCase {
    func testKeepsOrderAndDropsUnknownRepeatedAndIneligibleKinds() {
        XCTAssertEqual(TodayTiles.decode("pumping,bogus,feeding,weight,pumping,note"), [.pumping, .feeding, .note])
    }

    func testFeedingValueAndDetailWhenEmpty() {
        XCTAssertEqual(TodayTiles.value(.feeding, today: [], day: day, unit: .celsius), "0")
        XCTAssertNil(TodayTiles.detail(.feeding, today: []))
    }

    func testFeedingDetailNilWithoutAmounts() {
        let today = [entity(.feeding, amount: nil), entity(.feeding, amount: 0)]
        XCTAssertEqual(TodayTiles.value(.feeding, today: today, day: day, unit: .celsius), "2")
        XCTAssertNil(TodayTiles.detail(.feeding, today: today))
    }

    func testFeedingDetailSumsLoggedAmountsAndIgnoresOtherKinds() {
        let today = [
            entity(.feeding, amount: nil),
            entity(.feeding, amount: 90),
            entity(.feeding, amount: 120),
            entity(.pumping, amount: 100),
        ]
        XCTAssertEqual(TodayTiles.value(.feeding, today: today, day: day, unit: .celsius), "3")
        XCTAssertEqual(TodayTiles.detail(.feeding, today: today), EntityFormatting.formatAmount(210))
        XCTAssertNil(TodayTiles.detail(.pumping, today: today))
    }

    func testFeedingDetailFormatsDecimalTotal() {
        let today = [entity(.feeding, amount: 75.5), entity(.feeding, amount: 75)]
        XCTAssertEqual(TodayTiles.detail(.feeding, today: today), EntityFormatting.formatAmount(150.5))
    }

    func testFeedingDetailLeavesOutSolidFood() {
        let today = [
            entity(.feeding, amount: 90),
            entity(.feeding, amount: nil, type: .breastMilk),
            entity(.feeding, amount: 30, type: .solidFood),
        ]
        XCTAssertEqual(TodayTiles.value(.feeding, today: today, day: day, unit: .celsius), "3")
        XCTAssertEqual(TodayTiles.detail(.feeding, today: today), EntityFormatting.formatAmount(90))
    }

    func testFeedingDetailNilWhenOnlySolidFoodHasAmount() {
        let today = [entity(.feeding, amount: nil, type: .breastMilk), entity(.feeding, amount: 30, type: .solidFood)]
        XCTAssertNil(TodayTiles.detail(.feeding, today: today))
    }

    /// Last night's sleep from 21:00 to 02:00 counts its 2 hours after midnight today, as Baby Buddy's
    /// own reports count it, and tonight's unfinished one counts nothing yet.
    func testSleepCountsOnlyItsPartInsideToday() {
        let today = [
            sleep("2026-06-14T21:00:00Z", "2026-06-15T02:00:00Z"),
            sleep("2026-06-15T13:00:00Z", "2026-06-15T14:30:00Z"),
            sleep("2026-06-15T23:00:00Z", nil),
        ]
        XCTAssertEqual(TodayTiles.value(.sleep, today: today, day: day, unit: .celsius),
                       EntityFormatting.formatInterval(3.5 * 3600))
    }

    /// 2026-06-15 in UTC.
    private let day = DateInterval(start: ISO8601DateFormatter().date(from: "2026-06-15T00:00:00Z")!, duration: 86_400)

    private func sleep(_ start: String, _ end: String?) -> LocalEntity {
        let payload: [String: Any] = ["start": start, "end": end ?? NSNull()]
        let data = try! JSONSerialization.data(withJSONObject: payload)
        return LocalEntity(kind: .sleep, serverID: nil, childID: 1, timestamp: .now, payload: data, syncState: .synced)
    }

    private func entity(_ kind: EntityKind, amount: Double?, type: FeedingType = .formula) -> LocalEntity {
        var payload: [String: Any] = kind == .feeding ? ["type": type.rawValue, "method": "bottle"] : [:]
        payload["amount"] = amount ?? NSNull()
        let data = try! JSONSerialization.data(withJSONObject: payload)
        return LocalEntity(kind: kind, serverID: nil, childID: 1, timestamp: .now, payload: data, syncState: .synced)
    }
}
