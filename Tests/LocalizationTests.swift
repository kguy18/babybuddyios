import XCTest
@testable import BabyBuddy

final class LocalizationTests: XCTestCase {
    func testDisplayTranslationDoesNotChangePayloadValuesOrTimerIdentity() {
        XCTAssertEqual(FeedingType.breastMilk.rawValue, "breast milk")
        XCTAssertEqual(FeedingMethod.leftBreast.rawValue, "left breast")
        XCTAssertEqual(DiaperColor.brown.rawValue, "brown")
        XCTAssertEqual(TimerActivity.tummyTime.timerName, "Tummy time")
        XCTAssertEqual(TimerActivity(timerName: "Tummy time"), .tummyTime)
        XCTAssertEqual(EntityFormatting.timerName("My custom timer"), "My custom timer")
    }
}
