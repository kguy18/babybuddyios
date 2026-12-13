import XCTest
@testable import BabyBuddy

final class ActivityRecencyTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_730_000_000)

    func testCompletedSessionsUseTheirEnd() {
        let start = now.addingTimeInterval(-5400), end = now.addingTimeInterval(-1800)
        for (kind, basis) in [("sleep", ActivityRecency.Basis.woke), ("feeding", .feedEnded)] {
            let time = ActivityRecency.event(kind: kind, timestamp: start, start: start, end: end, now: now)
            XCTAssertEqual(time.date, end)
            XCTAssertEqual(time.basis, basis)
            XCTAssertFalse(time.isRunning)
        }
    }

    /// The Settings choice shows a finished feeding or sleep by its start, and labels it Started.
    func testShowsStartUsesTheStartOfACompletedSession() {
        let start = now.addingTimeInterval(-5400), end = now.addingTimeInterval(-1800)
        for (kind, basis) in [("sleep", ActivityRecency.Basis.sleepStarted), ("feeding", .feedStarted)] {
            let time = ActivityRecency.event(kind: kind, timestamp: start, start: start, end: end, now: now,
                                             showsStart: true)
            XCTAssertEqual(time.date, start)
            XCTAssertEqual(time.basis, basis)
        }
    }

    func testMissingReversedAndFutureEndsExplicitlyFallBackToStart() {
        let start = now.addingTimeInterval(-1200)
        for end in [nil, start.addingTimeInterval(-1), now.addingTimeInterval(1)] as [Date?] {
            for (kind, basis) in [("sleep", ActivityRecency.Basis.sleepStarted), ("feeding", .feedStarted)] {
                let time = ActivityRecency.event(kind: kind, timestamp: start, start: start, end: end, now: now)
                XCTAssertEqual(time.date, start)
                XCTAssertEqual(time.basis, basis)
            }
        }
    }

    func testMissingStartDoesNotInventCompletion() {
        let fallback = now.addingTimeInterval(-600)
        let time = ActivityRecency.event(kind: "sleep", timestamp: fallback, start: nil, end: now, now: now)
        XCTAssertEqual(time.date, fallback)
        XCTAssertEqual(time.basis, .sleepStarted)
    }

    func testOtherKindsRetainTheirCanonicalTimestamp() {
        for kind in ["change", "tummyTime", "pumping", "note", "weight"] {
            let time = ActivityRecency.event(kind: kind, timestamp: now, start: .distantPast,
                                             end: .distantPast, now: now)
            XCTAssertEqual(time.date, now)
            XCTAssertEqual(time.basis, .event)
            XCTAssertNil(time.rowLabel)
        }
    }

    func testRunningAndStoppedTimersAreDistinctFromSavedSessions() {
        let start = now.addingTimeInterval(-1200)
        for (kind, running, stopped) in [("sleep", ActivityRecency.Basis.sleeping, ActivityRecency.Basis.sleepStopped),
                                         ("feeding", .feeding, .feedStopped)] {
            let timer = ActivityRecency.timer(kind: kind, start: start, stoppedAt: nil, now: now)
            XCTAssertEqual(timer?.basis, running)
            XCTAssertEqual(timer?.isRunning, true)
            let frozen = ActivityRecency.timer(kind: kind, start: start, stoppedAt: now, now: now)
            XCTAssertEqual(frozen?.basis, stopped)
            XCTAssertEqual(frozen?.isRunning, false)
            XCTAssertEqual(frozen?.date, now)
        }
    }

    func testInvalidAndUnrelatedTimersAreIgnored() {
        XCTAssertNil(ActivityRecency.timer(kind: "sleep", start: now.addingTimeInterval(1), stoppedAt: nil, now: now))
        XCTAssertNil(ActivityRecency.timer(kind: "sleep", start: now, stoppedAt: now.addingTimeInterval(-1), now: now))
        XCTAssertNil(ActivityRecency.timer(kind: "sleep", start: now, stoppedAt: now.addingTimeInterval(1), now: now))
        XCTAssertNil(ActivityRecency.timer(kind: "pumping", start: now, stoppedAt: nil, now: now))
    }

    /// Latest reads hours and minutes under a day, and the system's phrase outside it (#330).
    func testAgeIsPreciseUnderADay() {
        func age(_ seconds: TimeInterval, spoken: Bool = false) -> String {
            ActivityRecency.age(now.addingTimeInterval(-seconds), now: now, spoken: spoken)
        }
        let system = RelativeDateTimeFormatter()
        system.dateTimeStyle = .named
        XCTAssertEqual(age(59), system.localizedString(for: now.addingTimeInterval(-59), relativeTo: now))
        XCTAssertEqual(age(59 * 60 + 59), "59m ago")
        XCTAssertEqual(age(102 * 60 + 30), "1h 42m ago")
        XCTAssertEqual(age(2 * 3600), "2h ago")
        XCTAssertEqual(age(23 * 3600 + 59 * 60 + 59), "23h 59m ago")
        XCTAssertEqual(age(86_400), system.localizedString(for: now.addingTimeInterval(-86_400), relativeTo: now))
        XCTAssertEqual(age(102 * 60, spoken: true), "1 hour, 42 minutes ago")
        XCTAssertEqual(ActivityRecency(date: now.addingTimeInterval(-102 * 60), basis: .woke).spokenTime(now: now),
                       "Woke 1 hour, 42 minutes ago")
    }
}
