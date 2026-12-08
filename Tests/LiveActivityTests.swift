import XCTest
import SwiftData
@testable import BabyBuddy

/// Building the running-timer Live Activity's attributes and content from a timer entity.
/// The Live Activity presentation itself and `Activity.request`/reconcile need a signed device.
@MainActor
final class LiveActivityTests: XCTestCase {
    private let iso = "2024-01-15T10:00:00-05:00"
    private var container: ModelContainer!
    private var context: ModelContext!

    override func setUp() async throws {
        // Hold the container for the test's lifetime — its `mainContext` dangles if it deallocates.
        container = LocalStore.makeContainer(inMemory: true)
        context = container.mainContext
    }

    // MARK: Attribute construction

    func testAttributesFromHintedTimerCarryActivityNameAndStart() {
        // A sleep timer the user named "Afternoon nap" — the hint must win over the custom name.
        let timer = LocalRepository(context: context).create(
            kind: .timer, payload: ["child": 1, "start": iso, "name": "Afternoon nap"],
            timerActivity: .sleep)!
        let built = RunningTimerAttributes.from(timer: timer)
        XCTAssertEqual(built?.attributes.timerLocalID, timer.localID.uuidString)
        XCTAssertEqual(built?.state.timerName, "Afternoon nap")
        XCTAssertEqual(built?.state.activityRaw, "sleep")
        XCTAssertEqual(built?.state.activity, .sleep)
        XCTAssertEqual(built?.state.start, timer.timestamp)
    }
}
