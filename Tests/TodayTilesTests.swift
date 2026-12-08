import XCTest
@testable import BabyBuddy

/// The stored Today tiles list (#188).
final class TodayTilesTests: XCTestCase {
    func testKeepsOrderAndDropsUnknownRepeatedAndIneligibleKinds() {
        XCTAssertEqual(TodayTiles.decode("pumping,bogus,feeding,weight,pumping,note"), [.pumping, .feeding, .note])
    }
}
