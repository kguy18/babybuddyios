import XCTest
@testable import BabyBuddy

/// The stored Today tiles list (#188) and tile value formatting.
final class TodayTilesTests: XCTestCase {
    func testKeepsOrderAndDropsUnknownRepeatedAndIneligibleKinds() {
        XCTAssertEqual(TodayTiles.decode("pumping,bogus,feeding,weight,pumping,note"), [.pumping, .feeding, .note])
    }

    func testFeedingValueAndDetailWhenEmpty() {
        XCTAssertEqual(TodayTiles.value(.feeding, today: [], unit: .celsius), "0")
        XCTAssertNil(TodayTiles.detail(.feeding, today: []))
    }

    func testFeedingDetailNilWithoutAmounts() {
        let today = [entity(.feeding, amount: nil), entity(.feeding, amount: 0)]
        XCTAssertEqual(TodayTiles.value(.feeding, today: today, unit: .celsius), "2")
        XCTAssertNil(TodayTiles.detail(.feeding, today: today))
    }

    func testFeedingDetailSumsLoggedAmountsAndIgnoresOtherKinds() {
        let today = [
            entity(.feeding, amount: nil),
            entity(.feeding, amount: 90),
            entity(.feeding, amount: 120),
            entity(.pumping, amount: 100),
        ]
        XCTAssertEqual(TodayTiles.value(.feeding, today: today, unit: .celsius), "3")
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
        XCTAssertEqual(TodayTiles.value(.feeding, today: today, unit: .celsius), "3")
        XCTAssertEqual(TodayTiles.detail(.feeding, today: today), EntityFormatting.formatAmount(90))
    }

    func testFeedingDetailNilWhenOnlySolidFoodHasAmount() {
        let today = [entity(.feeding, amount: nil, type: .breastMilk), entity(.feeding, amount: 30, type: .solidFood)]
        XCTAssertNil(TodayTiles.detail(.feeding, today: today))
    }

    private func entity(_ kind: EntityKind, amount: Double?, type: FeedingType = .formula) -> LocalEntity {
        var payload: [String: Any] = kind == .feeding ? ["type": type.rawValue, "method": "bottle"] : [:]
        payload["amount"] = amount ?? NSNull()
        let data = try! JSONSerialization.data(withJSONObject: payload)
        return LocalEntity(kind: kind, serverID: nil, childID: 1, timestamp: .now, payload: data, syncState: .synced)
    }
}
