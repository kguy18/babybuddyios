import XCTest
import SwiftData
@testable import BabyBuddy

/// Exercises the pure ``ChildStatus.compute`` behind the status widget — last-event-of-kind,
/// today counts, child scoping, and the no-child fallback.
@MainActor
final class StatusWidgetTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!
    private var repo: LocalRepository!

    override func setUp() async throws {
        container = LocalStore.makeContainer(inMemory: true)
        context = container.mainContext
        repo = LocalRepository(context: context)
    }

    private func entities() throws -> [LocalEntity] {
        try context.fetch(FetchDescriptor<LocalEntity>())
    }

    private func iso(_ date: Date) -> String { APIDate.isoDateTime.string(from: date) }

    /// Insert a child record so `childName` resolves.
    private func seedChild(id: Int, first: String) {
        let e = repo.create(kind: .child, payload: ["first_name": first])!
        e.serverID = id
        // A child record's own FK isn't itself; clear it so it isn't counted as an event.
        e.childID = nil
    }

    func testNoSelectedChildIsUnavailable() throws {
        let status = ChildStatus.compute(from: try entities(), childID: nil)
        XCTAssertFalse(status.hasChild)
        XCTAssertNil(status.childName)
        XCTAssertNil(status.feeding.last)
        XCTAssertEqual(status.feeding.todayCount, 0)
    }

    func testLastEventAndTodayCount() throws {
        let now = Date(timeIntervalSince1970: 1_720_000_000) // fixed "now"
        let earlierToday = now.addingTimeInterval(-2 * 3600)
        let alsoToday = now.addingTimeInterval(-30 * 60)
        let yesterday = now.addingTimeInterval(-26 * 3600)

        seedChild(id: 1, first: "Ada")
        _ = repo.create(kind: .feeding, payload: ["child": 1, "start": iso(yesterday), "end": iso(yesterday)])
        _ = repo.create(kind: .feeding, payload: ["child": 1, "start": iso(earlierToday), "end": iso(earlierToday)])
        _ = repo.create(kind: .feeding, payload: ["child": 1, "start": iso(alsoToday), "end": iso(alsoToday)])

        let status = ChildStatus.compute(from: try entities(), childID: 1, now: now)
        XCTAssertTrue(status.hasChild)
        XCTAssertEqual(status.childName, "Ada")
        // Most recent feeding wins.
        XCTAssertEqual(status.feeding.last.map { Int($0.timeIntervalSince1970) },
                       Int(alsoToday.timeIntervalSince1970))
        // Two of the three feedings are "today".
        XCTAssertEqual(status.feeding.todayCount, 2)
        // Kinds with no events read empty.
        XCTAssertNil(status.sleep.last)
        XCTAssertEqual(status.change.todayCount, 0)
    }

    func testScopedToSelectedChild() throws {
        let now = Date(timeIntervalSince1970: 1_720_000_000)
        seedChild(id: 1, first: "Ada")
        seedChild(id: 2, first: "Bo")
        _ = repo.create(kind: .change, payload: ["child": 1, "time": iso(now), "wet": true])
        _ = repo.create(kind: .change, payload: ["child": 2, "time": iso(now), "wet": true])
        _ = repo.create(kind: .change, payload: ["child": 2, "time": iso(now), "solid": true])

        let child1 = ChildStatus.compute(from: try entities(), childID: 1, now: now)
        let child2 = ChildStatus.compute(from: try entities(), childID: 2, now: now)
        XCTAssertEqual(child1.change.todayCount, 1)
        XCTAssertEqual(child2.change.todayCount, 2)
        XCTAssertEqual(child2.childName, "Bo")
    }

    /// The widget fetches only the selected child's rows; the status and estimate match those
    /// computed from every row in the store.
    func testScopedFetchMatchesFullFetch() throws {
        let now = Date()
        func ago(_ hours: Double) -> String { iso(now.addingTimeInterval(-hours * 3600)) }
        seedChild(id: 1, first: "Ada")
        seedChild(id: 2, first: "Bo")
        for child in [1, 2] {
            for hour in stride(from: 1.0, through: 24 * 40, by: 3) {
                _ = repo.create(kind: .feeding, payload: ["child": child, "start": ago(hour), "end": ago(hour - 0.3)])
                _ = repo.create(kind: .change, payload: ["child": child, "time": ago(hour + 1), "wet": true])
            }
            _ = repo.create(kind: .sleep, payload: ["child": child, "start": ago(2000), "end": ago(1990)])
            // Started later, ended sooner: the last sleep is still the one above.
            _ = repo.create(kind: .sleep, payload: ["child": child, "start": ago(1995), "end": ago(1994)])
        }
        let timer = repo.create(kind: .timer, payload: ["child": 1, "name": "Sleep", "start": ago(0.5)])!
        repo.stopTimer(timer, at: now.addingTimeInterval(-60))
        _ = repo.create(kind: .timer, payload: ["child": 2, "name": "Feeding", "start": ago(0.2)])
        let gone = repo.create(kind: .feeding, payload: ["child": 1, "start": ago(0.1), "end": ago(0.05)])!
        repo.delete(gone)
        try context.save()

        for child in [1, 2] {
            let scoped = ChildStatus.fetch(childID: child, in: context, now: now)
            XCTAssertLessThan(scoped.count, try entities().count)
            XCTAssertEqual(ChildStatus.compute(from: scoped, childID: child, now: now),
                           ChildStatus.compute(from: try entities(), childID: child, now: now))
            XCTAssertEqual(ForecastCache.snapshot(scoped, childID: child, lastSync: now, now: now),
                           ForecastCache.snapshot(try entities(), childID: child, lastSync: now, now: now))
        }
    }

    /// Home reads these: an old note is still there, and Latest finds a pumping from months ago.
    func testRecentRowsKeepRareKindsAndFindKindsNotLoggedLately() throws {
        let now = Date(timeIntervalSince1970: 1_720_000_000)
        func ago(_ days: Double) -> String { iso(now.addingTimeInterval(-days * 86_400)) }
        _ = repo.create(kind: .feeding, payload: ["child": 1, "start": ago(1), "end": ago(0.99)])
        _ = repo.create(kind: .feeding, payload: ["child": 1, "start": ago(90), "end": ago(89.99)])
        _ = repo.create(kind: .pumping, payload: ["child": 1, "start": ago(90), "end": ago(89.99)])
        _ = repo.create(kind: .pumping, payload: ["child": 2, "start": ago(80), "end": ago(79.99)])
        _ = repo.create(kind: .note, payload: ["child": 1, "time": ago(300), "note": "First smile"])
        // A synced record deleted here stays cached until the server hears: it mustn't hide the older one.
        let deleted = repo.create(kind: .pumping, payload: ["child": 1, "start": ago(2), "end": ago(1.99)])!
        deleted.serverID = 7
        repo.delete(deleted)

        let cutoff = RecentRows.cutoff(now: now)
        let recent = try context.fetch(RecentRows.descriptor(childID: 1, cutoff: cutoff))
        XCTAssertEqual(recent.map(\.kind), [.feeding, .pumping, .note])
        let missing = RecentRows.missing(RecentRows.bulkyKinds, from: recent)
        XCTAssertEqual(missing, [.change, .sleep, .tummyTime, .pumping])
        let older = try context.fetch(RecentRows.older(childID: 1, kinds: missing, before: cutoff))
        XCTAssertEqual(older.map(\.kind), [.pumping])
        XCTAssertEqual(older.first?.childID, 1)
        XCTAssertTrue(try context.fetch(RecentRows.older(childID: 1, kinds: [], before: cutoff)).isEmpty)
    }

    func testRunningTimerSurfaced() throws {
        let now = Date(timeIntervalSince1970: 1_720_000_000)
        seedChild(id: 1, first: "Patrick")
        XCTAssertNil(ChildStatus.compute(from: try entities(), childID: 1, now: now).runningTimer)

        let started = now.addingTimeInterval(-22 * 60)
        _ = repo.create(kind: .timer, payload: ["child": 1, "name": "Sleep", "start": iso(started)])
        let running = ChildStatus.compute(from: try entities(), childID: 1, now: now).runningTimer
        XCTAssertEqual(running?.name, "Sleep")
        XCTAssertEqual(running.map { Int($0.start.timeIntervalSince1970) },
                       Int(started.timeIntervalSince1970))
    }

    func testCompactAgeFormatting() {
        let now = Date(timeIntervalSince1970: 1_720_000_000)
        func age(_ seconds: TimeInterval) -> String {
            ChildStatus.compactAge(from: now.addingTimeInterval(-seconds), to: now)
        }

        XCTAssertEqual(age(30), "now")
        XCTAssertEqual(age(20 * 60), "20m")
        XCTAssertEqual(age(2 * 3600), "2h")
        XCTAssertEqual(age(2 * 3600 + 15 * 60), "2h 15m")
        XCTAssertEqual(age(44 * 3600), "1d 20h")
        XCTAssertEqual(age(48 * 3600), "2d")
    }

    func testPendingDeleteExcluded() throws {
        let now = Date(timeIntervalSince1970: 1_720_000_000)
        seedChild(id: 1, first: "Ada")
        let a = repo.create(kind: .sleep, payload: ["child": 1, "start": iso(now), "end": iso(now)])!
        repo.delete(a) // marks pendingDelete (or removes if never synced)

        let status = ChildStatus.compute(from: try entities(), childID: 1, now: now)
        XCTAssertNil(status.sleep.last)
        XCTAssertEqual(status.sleep.todayCount, 0)
    }
}

@MainActor
final class CompletedActivityStatusTests: XCTestCase {
    private func entity(_ kind: EntityKind, child: Int = 1, start: Date, end: Date? = nil) -> LocalEntity {
        var payload: [String: Any] = ["child": child, kind.timeField: APIDate.isoDateTime.string(from: start)]
        if let end { payload["end"] = APIDate.isoDateTime.string(from: end) }
        return LocalEntity(kind: kind, serverID: nil, childID: child, timestamp: start,
                           payload: try! JSONSerialization.data(withJSONObject: payload), syncState: .synced)
    }

    func testSleepUsesWakeTimeAndFeedingUsesFinishTime() {
        let now = Date(), start = now.addingTimeInterval(-5400), end = now.addingTimeInterval(-1800)
        let sleep = entity(.sleep, start: start, end: end), feed = entity(.feeding, start: start, end: end)
        let payload = sleep.payload
        let result = ChildStatus.compute(from: [sleep, feed], childID: 1, now: now)
        XCTAssertEqual(result.sleep.last!.timeIntervalSince1970, end.timeIntervalSince1970, accuracy: 1)
        XCTAssertEqual(result.feeding.last!.timeIntervalSince1970, end.timeIntervalSince1970, accuracy: 1)
        XCTAssertEqual(result.sleep.timing?.basis, .woke)
        XCTAssertEqual(result.feeding.timing?.basis, .feedEnded)
        XCTAssertEqual(sleep.timestamp, start)
        XCTAssertEqual(sleep.payload, payload)
    }

    func testLatestEndWinsEvenIfAnotherSessionStartedLater() {
        let now = Date()
        let long = entity(.sleep, start: now.addingTimeInterval(-7200), end: now.addingTimeInterval(-600))
        let short = entity(.sleep, start: now.addingTimeInterval(-3600), end: now.addingTimeInterval(-1800))
        XCTAssertEqual(ChildStatus.compute(from: [long, short], childID: 1, now: now).sleep.last!,
                       long.startEndDates.end!)
    }

    func testOvernightSessionKeepsItsOriginalDayCountAndChildScope() {
        let today = Calendar.current.startOfDay(for: Date()).addingTimeInterval(1800)
        let start = today.addingTimeInterval(-7200), end = today.addingTimeInterval(-600)
        let mine = entity(.sleep, start: start, end: end)
        let other = entity(.sleep, child: 2, start: today.addingTimeInterval(-120), end: today)
        let result = ChildStatus.compute(from: [mine, other], childID: 1, now: today)
        XCTAssertEqual(result.sleep.last!, mine.startEndDates.end!)
        XCTAssertEqual(result.sleep.todayCount, 0)
    }

    func testRunningSleepReplacesAwakeStatusAndStoppedDraftRemainsExplicit() {
        // Midday, so the sleep two hours earlier starts today whenever this runs.
        let now = Calendar.current.startOfDay(for: Date()).addingTimeInterval(12 * 3600)
        let earlier = now.addingTimeInterval(-7200)
        let sleep = entity(.sleep, start: earlier, end: earlier.addingTimeInterval(1800))
        let timer = entity(.timer, start: now.addingTimeInterval(-1200))
        timer.timerActivityRaw = EntityKind.sleep.rawValue
        var result = ChildStatus.compute(from: [sleep, timer], childID: 1, now: now)
        XCTAssertEqual(result.sleep.timing?.basis, .sleeping)
        XCTAssertEqual(result.sleep.last!, timer.timestamp)
        timer.stoppedAt = now.addingTimeInterval(-30)
        timer.syncState = .pendingDelete
        result = ChildStatus.compute(from: [sleep, timer], childID: 1, now: now)
        XCTAssertEqual(result.sleep.timing?.basis, .sleepStopped)
        XCTAssertEqual(result.sleep.last!, timer.stoppedAt!)
        XCTAssertEqual(result.sleep.todayCount, 1)
    }

    func testInvalidEndAndDeletedRecordsDoNotClaimTheChildWoke() {
        let now = Date(), start = now.addingTimeInterval(-600)
        let invalid = entity(.sleep, start: start, end: start.addingTimeInterval(-30))
        let deleted = entity(.sleep, start: start, end: now)
        deleted.syncState = .pendingDelete
        let result = ChildStatus.compute(from: [invalid, deleted], childID: 1, now: now)
        XCTAssertEqual(result.sleep.timing?.basis, .sleepStarted)
        XCTAssertEqual(result.sleep.last!, invalid.timestamp)
    }
}

@MainActor
final class StatusTimelinePlanTests: XCTestCase {
    private func entity(_ kind: EntityKind, child: Int = 1, start: Date, end: Date? = nil) -> LocalEntity {
        var payload: [String: Any] = ["child": child, kind.timeField: APIDate.isoDateTime.string(from: start)]
        if let end { payload["end"] = APIDate.isoDateTime.string(from: end) }
        return LocalEntity(kind: kind, serverID: nil, childID: child, timestamp: start,
                           payload: try! JSONSerialization.data(withJSONObject: payload), syncState: .synced)
    }

    private func readyForecast(generatedAt: Date, windowEnd: Date) -> ForecastSnapshot {
        let estimate = ForecastEstimate(
            kind: .feeding,
            window: ForecastWindow(start: generatedAt.addingTimeInterval(60), end: windowEnd),
            anchor: generatedAt.addingTimeInterval(-3600),
            observations: [10_800, 10_800, 10_800, 10_800],
            distinctDays: 4,
            medianSeconds: 10_800)
        return ForecastSnapshot(
            generatedAt: generatedAt,
            cues: [ForecastCue(kind: .feeding, state: .ready, estimate: estimate)])
    }

    func testNoChildEmitsSingleEntryWithStandardReloadInterval() {
        let now = Date(timeIntervalSince1970: 1_720_000_000)
        let plan = StatusTimelinePlan.build(entities: [], childID: nil, lastSync: now, forecast: nil, now: now)
        XCTAssertEqual(plan.steps.count, 1)
        XCTAssertEqual(plan.steps.first?.date, now)
        XCTAssertEqual(plan.reloadAfter, now.addingTimeInterval(StatusTimelinePlan.reloadInterval))
    }

    func testPreGeneratesMinuteEntriesAcrossHorizon() {
        let calendar = Calendar.current
        let now = calendar.startOfDay(for: Date()).addingTimeInterval(12 * 3600)
        let feed = entity(.feeding, start: now.addingTimeInterval(-1200), end: now.addingTimeInterval(-600))
        let plan = StatusTimelinePlan.build(entities: [feed], childID: 1, lastSync: now, forecast: nil, now: now, calendar: calendar)

        XCTAssertEqual(plan.steps.count, 61)
        XCTAssertEqual(plan.steps.first?.date, now)
        XCTAssertEqual(plan.steps.last?.date, now.addingTimeInterval(StatusTimelinePlan.horizon))
        XCTAssertEqual(plan.reloadAfter, now.addingTimeInterval(StatusTimelinePlan.reloadInterval))
        // Compact age advances across pre-generated entries without needing a provider reload.
        let firstAge = ChildStatus.compactAge(from: feed.startEndDates.end!, to: plan.steps[0].date)
        let laterAge = ChildStatus.compactAge(from: feed.startEndDates.end!, to: plan.steps[15].date)
        XCTAssertEqual(firstAge, "10m")
        XCTAssertEqual(laterAge, "25m")
    }

    func testMidnightRolloverResetsTodayCountsAtMidnight() {
        let calendar = Calendar.current
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: Date()))!
        let now = midnight.addingTimeInterval(-10 * 60 - 30) // 23:49:30
        let feed = entity(.feeding, start: now.addingTimeInterval(-3600), end: now.addingTimeInterval(-3000))
        let plan = StatusTimelinePlan.build(entities: [feed], childID: 1, lastSync: now, forecast: nil, now: now, calendar: calendar)

        let beforeMidnight = plan.steps.filter { $0.date < midnight }
        let atAndAfterMidnight = plan.steps.filter { $0.date >= midnight }
        XCTAssertFalse(beforeMidnight.isEmpty)
        XCTAssertFalse(atAndAfterMidnight.isEmpty)
        XCTAssertTrue(atAndAfterMidnight.contains { $0.date == midnight })
        XCTAssertTrue(beforeMidnight.allSatisfy { $0.status.feeding.todayCount == 1 })
        XCTAssertTrue(atAndAfterMidnight.allSatisfy { $0.status.feeding.todayCount == 0 })
    }

    func testForecastClearsAtWindowEndWithoutShorteningReloadPolicy() {
        let calendar = Calendar.current
        let now = calendar.startOfDay(for: Date()).addingTimeInterval(12 * 3600)
        let windowEnd = now.addingTimeInterval(12 * 60 + 30)
        let forecast = readyForecast(generatedAt: now, windowEnd: windowEnd)
        let plan = StatusTimelinePlan.build(entities: [], childID: 1, lastSync: now, forecast: forecast, now: now, calendar: calendar)

        // Reload policy stays at 30 minutes rather than throttling at <= 15 minutes.
        XCTAssertEqual(plan.reloadAfter, now.addingTimeInterval(StatusTimelinePlan.reloadInterval))
        let before = plan.steps.filter { $0.date < windowEnd }
        let atAndAfter = plan.steps.filter { $0.date >= windowEnd }
        XCTAssertTrue(atAndAfter.contains { $0.date == windowEnd })
        XCTAssertTrue(before.allSatisfy { $0.forecast == forecast })
        XCTAssertTrue(atAndAfter.allSatisfy { $0.forecast == nil })
    }

    func testForecastStaysVisiblePastFifteenMinutesUntilCacheAgeOrWindowEnd() {
        let calendar = Calendar.current
        let now = calendar.startOfDay(for: Date()).addingTimeInterval(12 * 3600)
        let lastSync = now.addingTimeInterval(-95 * 60) // cache expires in 25 min (2h max age)
        let cacheExpiry = lastSync.addingTimeInterval(ForecastEngine.maximumCacheAge)
        let forecast = readyForecast(generatedAt: now, windowEnd: now.addingTimeInterval(50 * 60))
        let plan = StatusTimelinePlan.build(entities: [], childID: 1, lastSync: lastSync, forecast: forecast, now: now, calendar: calendar)

        let at20Min = plan.steps.first { $0.date == now.addingTimeInterval(20 * 60) }
        let atExpiry = plan.steps.first { $0.date == cacheExpiry }
        XCTAssertEqual(at20Min?.forecast, forecast)
        XCTAssertNotNil(atExpiry)
        XCTAssertNil(atExpiry?.forecast)
    }

    func testForecastClearsAtExpiryBeyondHorizon() {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = utc.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 9))!
        let windowEnd = now.addingTimeInterval(90 * 60)
        let forecast = readyForecast(generatedAt: now, windowEnd: windowEnd)
        let plan = StatusTimelinePlan.build(entities: [], childID: 1, lastSync: now, forecast: forecast, now: now, calendar: utc)

        XCTAssertEqual(plan.steps.last?.date, windowEnd)
        XCTAssertNil(plan.steps.last?.forecast)
        XCTAssertTrue(plan.steps.dropLast().allSatisfy { $0.forecast == forecast })
        XCTAssertEqual(plan.reloadAfter, now.addingTimeInterval(StatusTimelinePlan.reloadInterval))
    }

    func testCustomCalendarMidnightRolloverMatchesTodayCount() {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let midnight = utc.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 0, minute: 0, second: 0))!
        let now = midnight.addingTimeInterval(-10 * 60)
        let feed = entity(.feeding, start: now.addingTimeInterval(-1800), end: now.addingTimeInterval(-1200))
        let plan = StatusTimelinePlan.build(entities: [feed], childID: 1, lastSync: now, forecast: nil, now: now, calendar: utc)

        let before = plan.steps.first { $0.date == now }
        let atMidnight = plan.steps.first { $0.date == midnight }
        XCTAssertEqual(before?.status.feeding.todayCount, 1)
        XCTAssertEqual(atMidnight?.status.feeding.todayCount, 0)
    }

    func testDisplayedForecastIsNotHiddenByEarlierSecondaryCue() {
        let calendar = Calendar.current
        let now = calendar.startOfDay(for: Date()).addingTimeInterval(12 * 3600)
        let feedEnd = now.addingTimeInterval(40 * 60)
        let changeEnd = now.addingTimeInterval(10 * 60)
        let feedEstimate = ForecastEstimate(
            kind: .feeding,
            window: ForecastWindow(start: now.addingTimeInterval(60), end: feedEnd),
            anchor: now.addingTimeInterval(-3600),
            observations: [10_800, 10_800, 10_800, 10_800],
            distinctDays: 4,
            medianSeconds: 10_800)
        let changeEstimate = ForecastEstimate(
            kind: .change,
            window: ForecastWindow(start: now.addingTimeInterval(60), end: changeEnd),
            anchor: now.addingTimeInterval(-3600),
            observations: [7_200, 7_200, 7_200, 7_200],
            distinctDays: 4,
            medianSeconds: 7_200)
        let forecast = ForecastSnapshot(
            generatedAt: now,
            cues: [
                ForecastCue(kind: .feeding, state: .ready, estimate: feedEstimate),
                ForecastCue(kind: .change, state: .ready, estimate: changeEstimate),
            ])
        let plan = StatusTimelinePlan.build(entities: [], childID: 1, lastSync: now, forecast: forecast, now: now, calendar: calendar)

        let at20Min = plan.steps.first { $0.date == now.addingTimeInterval(20 * 60) }
        let atFeedEnd = plan.steps.first { $0.date == feedEnd }
        XCTAssertEqual(at20Min?.forecast, forecast)
        XCTAssertNil(atFeedEnd?.forecast)
    }

    func testAccessoryModeOmitsMinuteTicksButKeepsMidnightRollover() {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let midday = utc.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 12, minute: 0, second: 0))!
        let middayPlan = StatusTimelinePlan.build(
            entities: [], childID: 1, lastSync: midday, forecast: nil, now: midday, calendar: utc, needsMinuteTicks: false)
        XCTAssertEqual(middayPlan.steps.map(\.date), [midday])

        let midnight = utc.date(from: DateComponents(year: 2026, month: 6, day: 16, hour: 0, minute: 0, second: 0))!
        let nearMidnight = midnight.addingTimeInterval(-15 * 60)
        let feed = entity(.feeding, start: nearMidnight.addingTimeInterval(-600), end: nearMidnight.addingTimeInterval(-300))
        let midnightPlan = StatusTimelinePlan.build(
            entities: [feed], childID: 1, lastSync: nearMidnight, forecast: nil, now: nearMidnight, calendar: utc, needsMinuteTicks: false)
        XCTAssertEqual(midnightPlan.steps.map(\.date), [nearMidnight, midnight])
        XCTAssertEqual(midnightPlan.steps[0].status.feeding.todayCount, 1)
        XCTAssertEqual(midnightPlan.steps[1].status.feeding.todayCount, 0)
    }

    func testUnauthenticatedPullDoesNotReloadWidgets() async {
        let container = LocalStore.makeContainer(inMemory: true)
        let session = AppSession(context: container.mainContext)
        session.signOut(clearLocalData: false)
        var reloadCount = 0
        let engine = SyncEngine(session: session, context: container.mainContext, reloadWidgets: { reloadCount += 1 })
        let changed = await engine.pullAll()
        XCTAssertFalse(changed)
        XCTAssertEqual(reloadCount, 0)
    }
}
