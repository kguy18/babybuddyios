import XCTest
@testable import BabyBuddy

/// The stored order of the Trends cards: a bad or old value must never hide a card.
final class TrendsOrderTests: XCTestCase {
    func testUnsetIsTheOriginalOrder() {
        XCTAssertEqual(TrendsOrder.decode(nil),
                       [.sleep, .dailyRhythm, .feeding, .diaper, .tummyTime, .pumping, .temperature, .growth])
    }

    func testKeepsOrderDropsUnknownAndRepeatedAndAppendsMissing() {
        XCTAssertEqual(TrendsOrder.decode("growth,bogus,diaper,growth"),
                       [.growth, .diaper, .sleep, .dailyRhythm, .feeding, .tummyTime, .pumping, .temperature])
    }
}
