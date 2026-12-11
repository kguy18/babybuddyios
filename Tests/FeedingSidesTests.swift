import XCTest
import SwiftData
@testable import BabyBuddy

/// The left/right split of one feeding: the arithmetic, and what a tap on a widget's side does.
@MainActor
final class FeedingSidesTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)
    private func at(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }

    /// Left at 1 min (counts from the start), right at 8, left again at 10, stopped at 15.
    private var sides: FeedingSides {
        var sides = FeedingSides()
        sides.select(.left, at: at(1))
        sides.select(.left, at: at(3)) // already on it
        sides.select(.right, at: at(8))
        sides.select(.left, at: at(10))
        return sides
    }

    func testSwitchingBackAndForthAddsUpToTheFeeding() {
        XCTAssertEqual(sides.total(.left, start: start, end: at(15)), 13 * 60)
        XCTAssertEqual(sides.total(.right, start: start, end: at(15)), 2 * 60)
        let summary = sides.summary(start: start, end: at(15))
        XCTAssertEqual(summary?.method, .bothBreasts)
        XCTAssertEqual(summary?.note, "Left 13 min, Right 2 min")
    }

    /// The Stop sheet can move the start either way; the sides still add up.
    func testCorrectedStartStillAddsUp() {
        for newStart in [at(-5), at(9), at(12)] {
            let left = sides.total(.left, start: newStart, end: at(15))
            let right = sides.total(.right, start: newStart, end: at(15))
            XCTAssertEqual(left + right, at(15).timeIntervalSince(newStart))
        }
        XCTAssertEqual(sides.summary(start: at(12), end: at(15))?.method, .leftBreast)
    }

    func testOneSideAndNoSide() {
        var right = FeedingSides()
        XCTAssertNil(right.summary(start: start, end: at(5)))
        right.select(.right, at: at(1))
        XCTAssertEqual(right.summary(start: start, end: at(5))?.method, .rightBreast)
    }

    func testWidgetTapSwitchesARunningFeedingOnly() async throws {
        let container = LocalStore.makeContainer(inMemory: true)
        let previous = LocalStore.appContainer
        LocalStore.appContainer = container
        defer { LocalStore.appContainer = previous }
        let repo = LocalRepository(context: container.mainContext)
        func timer(_ kind: EntityKind) -> LocalEntity {
            repo.create(kind: .timer, payload: ["child": 1, "start": "2024-01-15T10:00:00-05:00"], timerActivity: kind)!
        }
        func tap(_ side: FeedingSides.Side, _ timer: LocalEntity) async throws {
            _ = try await SwitchFeedingSideIntent(timerLocalID: timer.localID.uuidString, side: side).perform()
        }

        let feeding = timer(.feeding), sleep = timer(.sleep)
        try await tap(.left, feeding)
        try await tap(.right, feeding)
        XCTAssertEqual(feeding.feedingSides.turns.map(\.side), [.left, .right])
        XCTAssertEqual(RunningTimerAttributes.from(timer: feeding)?.state.sides, feeding.feedingSides)

        // A stale widget can still show buttons for a timer that has stopped.
        repo.stopTimer(feeding)
        try await tap(.left, feeding)
        XCTAssertEqual(feeding.feedingSides.current, .right)

        try await tap(.left, sleep)
        XCTAssertNil(sleep.feedingSides.current)
    }
}
