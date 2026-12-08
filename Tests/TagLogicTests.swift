import XCTest
@testable import BabyBuddy

final class TagLogicTests: XCTestCase {
    func testAddDeduplicatesCaseInsensitively() {
        XCTAssertEqual(TagLogic.add("Hungry", to: ["hungry"]), ["hungry"])
        XCTAssertEqual(TagLogic.add("night", to: ["day"]), ["day", "night"])
    }
}
