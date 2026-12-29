import XCTest
@testable import BabyBuddy

/// The stored list of kinds in Home's + menu.
final class QuickLogMenuTests: XCTestCase {
    func testNeverSetIsTheDefaultAndEmptyIsNone() {
        XCTAssertEqual(QuickLogMenu.decode(nil), [.feeding, .change, .sleep, .tummyTime])
        XCTAssertEqual(QuickLogMenu.decode(""), [])
    }

    func testKeepsOrderDropsBadKindsAndStopsAtTheLimit() {
        XCTAssertEqual(QuickLogMenu.decode("pumping,bogus,timer,pumping,medication,feeding,note,sleep"),
                       [.pumping, .medication, .feeding, .note])
    }
}
