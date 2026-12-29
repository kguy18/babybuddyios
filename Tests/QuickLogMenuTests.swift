import XCTest
@testable import BabyBuddy

/// The stored list of rows in Home's + menu.
final class QuickLogMenuTests: XCTestCase {
    func testNeverSetIsTheDefault() {
        XCTAssertEqual(QuickLogMenu.decode(nil), [.timer, .feeding, .change, .sleep, .tummyTime])
    }

    func testKeepsOrderDropsBadKindsAndStopsAtTheLimit() {
        XCTAssertEqual(QuickLogMenu.decode("pumping,bogus,child,pumping,medication,feeding,timer,note,sleep"),
                       [.pumping, .medication, .feeding, .timer, .note])
    }

    func testStartTimerCanGoOffWhileATimedKindIsOn() {
        XCTAssertEqual(QuickLogMenu.decode("change,pumping"), [.change, .pumping])
    }

    /// Turning off everything that can start a timer must not leave the menu without one.
    func testStartTimerComesBackFirstWithoutATimedKind() {
        XCTAssertEqual(QuickLogMenu.decode(""), [.timer])
        XCTAssertEqual(QuickLogMenu.decode("change,note,weight,height,bmi,temperature"),
                       [.timer, .change, .note, .weight, .height])
    }
}
