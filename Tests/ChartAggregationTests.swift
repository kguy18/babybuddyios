import XCTest
import SwiftData
@testable import BabyBuddy

@MainActor
final class ChartAggregationTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!
    private var nextID = 1

    /// A UTC calendar so day bucketing is deterministic regardless of the test machine's zone.
    private let aggregator = ChartAggregator(calendar: {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }())

    /// Fixed "now": 2026-06-15T12:00Z. A trailing 7-day window is 2026-06-09 … 2026-06-15.
    private let now = ISO8601DateFormatter().date(from: "2026-06-15T12:00:00Z")!

    override func setUp() async throws {
        container = LocalStore.makeContainer(inMemory: true)
        context = container.mainContext
        nextID = 1
    }

    @discardableResult
    private func add(_ kind: EntityKind, _ payload: [String: Any],
                     child: Int = 1, deleted: Bool = false) -> LocalEntity {
        var p = payload
        p["id"] = nextID; nextID += 1
        p["child"] = child
        let data = try! JSONSerialization.data(withJSONObject: p)
        let entity = LocalStore.upsertFromServer(data, kind: kind, in: context)!
        if deleted { entity.syncState = .pendingDelete }
        return entity
    }

    private func all() -> [LocalEntity] {
        (try? context.fetch(FetchDescriptor<LocalEntity>())) ?? []
    }

    // MARK: Sleep

    func testSleepHoursSummedPerDayFromStartEnd() {
        add(.sleep, ["start": "2026-06-14T01:00:00Z", "end": "2026-06-14T03:00:00Z"]) // 2h
        add(.sleep, ["start": "2026-06-14T10:00:00Z", "end": "2026-06-14T11:30:00Z"]) // 1.5h
        add(.sleep, ["start": "2026-06-10T08:00:00Z", "end": "2026-06-10T12:00:00Z"]) // 4h

        let series = aggregator.sleepHoursByDay(all(), childID: 1, period: .week, now: now)
        XCTAssertEqual(series.count, 7)
        XCTAssertEqual(hours(series, "2026-06-14T00:00:00Z"), 3.5, accuracy: 0.001)
        XCTAssertEqual(hours(series, "2026-06-10T00:00:00Z"), 4.0, accuracy: 0.001)
        XCTAssertEqual(hours(series, "2026-06-12T00:00:00Z"), 0, accuracy: 0.001)
    }

    func testSleepIgnoresOutOfWindowAndMalformed() {
        add(.sleep, ["start": "2026-06-01T01:00:00Z", "end": "2026-06-01T05:00:00Z"]) // before window
        add(.sleep, ["start": "2026-06-13T05:00:00Z", "end": "2026-06-13T04:00:00Z"]) // end < start
        add(.sleep, ["start": "2026-06-13T05:00:00Z"])                                // no end

        let series = aggregator.sleepHoursByDay(all(), childID: 1, period: .week, now: now)
        XCTAssertEqual(series.reduce(0) { $0 + $1.hours }, 0, accuracy: 0.001)
    }

    /// A sleep across midnight is split between the two days, as Baby Buddy's own sleep totals are.
    func testSleepAcrossMidnightSplitsBetweenDays() {
        add(.sleep, ["start": "2026-06-13T21:00:00Z", "end": "2026-06-14T02:00:00Z"]) // 3h + 2h

        let series = aggregator.sleepHoursByDay(all(), childID: 1, period: .week, now: now)
        XCTAssertEqual(hours(series, "2026-06-13T00:00:00Z"), 3, accuracy: 0.001)
        XCTAssertEqual(hours(series, "2026-06-14T00:00:00Z"), 2, accuracy: 0.001)
    }

    /// The night the clocks go forward: midnight is the local one, and the 23-hour day loses no sleep.
    func testSleepSplitsAtLocalMidnightOnClockChangeNight() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        // 22:00 EST on 7 March to 06:00 EDT on 8 March: 7 hours, 2 before midnight.
        add(.sleep, ["start": "2026-03-08T03:00:00Z", "end": "2026-03-08T10:00:00Z"])

        let series = ChartAggregator(calendar: calendar).sleepHoursByDay(
            all(), childID: 1, period: .week, now: ISO8601DateFormatter().date(from: "2026-03-09T17:00:00Z")!)
        let byDay = Dictionary(uniqueKeysWithValues: series.map { (calendar.component(.day, from: $0.day), $0.hours) })
        XCTAssertEqual(byDay[7]!, 2, accuracy: 0.001)
        XCTAssertEqual(byDay[8]!, 5, accuracy: 0.001)
    }

    // MARK: Feedings

    func testFeedingsCountAndAmountPerDay() {
        add(.feeding, ["start": "2026-06-15T08:00:00Z", "end": "2026-06-15T08:15:00Z",
                       "type": "formula", "amount": 100])
        add(.feeding, ["start": "2026-06-15T12:00:00Z", "end": "2026-06-15T12:10:00Z",
                       "type": "breast milk", "amount": NSNull()])
        add(.feeding, ["start": "2026-06-13T09:00:00Z", "end": "2026-06-13T09:10:00Z",
                       "type": "fortified breast milk", "amount": 50])

        let series = aggregator.feedingsByDay(all(), childID: 1, period: .week, now: now)
        let today = bucket(series, "2026-06-15T00:00:00Z")
        XCTAssertEqual(today?.count, 2)
        XCTAssertEqual(today?.totalAmount, 100)          // null amount not summed
        let d13 = bucket(series, "2026-06-13T00:00:00Z")
        XCTAssertEqual(d13?.count, 1)
        XCTAssertEqual(d13?.totalAmount, 50)
        XCTAssertEqual(series.reduce(0) { $0 + $1.count }, 3)
    }

    func testSolidFoodAmountIsLeftOutOfFeedingVolume() {
        add(.feeding, ["start": "2026-06-15T08:00:00Z", "end": "2026-06-15T08:15:00Z",
                       "type": "formula", "amount": 100])
        add(.feeding, ["start": "2026-06-15T12:00:00Z", "end": "2026-06-15T12:10:00Z",
                       "type": "solid food", "amount": 30])

        let today = bucket(aggregator.feedingsByDay(all(), childID: 1, period: .week, now: now),
                           "2026-06-15T00:00:00Z")
        XCTAssertEqual(today?.count, 2)
        XCTAssertEqual(today?.totalAmount, 100)
    }

    // MARK: Diapers

    func testDiaperWetSolidTalliedIndependently() {
        add(.change, ["time": "2026-06-12T06:00:00Z", "wet": true, "solid": false, "amount": 40])
        add(.change, ["time": "2026-06-12T09:00:00Z", "wet": true, "solid": true, "amount": 2.5])   // counts in both
        add(.change, ["time": "2026-06-12T15:00:00Z", "wet": false, "solid": true, "amount": NSNull()])

        let series = aggregator.diaperChangesByDay(all(), childID: 1, period: .week, now: now)
        let day = series.first { iso($0.day) == "2026-06-12T00:00:00Z" }
        XCTAssertEqual(day?.wet, 2)
        XCTAssertEqual(day?.solid, 2)
        XCTAssertEqual(day?.total, 4)
        XCTAssertEqual(day?.totalAmount, 42.5)
    }

    // MARK: Tummy time

    func testTummyTimeMinutesSummedPerDay() {
        add(.tummyTime, ["start": "2026-06-14T10:00:00Z", "end": "2026-06-14T10:05:00Z"]) // 5 min
        add(.tummyTime, ["start": "2026-06-14T16:00:00Z", "end": "2026-06-14T16:07:30Z"]) // 7.5 min
        add(.tummyTime, ["start": "2026-06-14T18:00:00Z"])                                // no end

        let series = aggregator.tummyTimeMinutesByDay(all(), childID: 1, period: .week, now: now)
        XCTAssertEqual(series.count, 7)
        let day = series.first { iso($0.day) == "2026-06-14T00:00:00Z" }
        XCTAssertEqual(day?.minutes ?? -1, 12.5, accuracy: 0.001)
        XCTAssertEqual(series.reduce(0) { $0 + $1.minutes }, 12.5, accuracy: 0.001)
    }

    // MARK: Pumping

    func testPumpingCountAndAmountPerDay() {
        add(.pumping, ["start": "2026-06-15T08:00:00Z", "end": "2026-06-15T08:20:00Z", "amount": 120])
        add(.pumping, ["start": "2026-06-15T14:00:00Z", "end": "2026-06-15T14:15:00Z", "amount": 90.5])
        add(.feeding, ["start": "2026-06-15T09:00:00Z", "end": "2026-06-15T09:10:00Z", "amount": 100]) // not pumping

        let series = aggregator.pumpingByDay(all(), childID: 1, period: .week, now: now)
        let today = bucket(series, "2026-06-15T00:00:00Z")
        XCTAssertEqual(today?.count, 2)
        XCTAssertEqual(today?.totalAmount ?? -1, 210.5, accuracy: 0.001)
        XCTAssertEqual(series.reduce(0) { $0 + $1.count }, 2)
    }

    // MARK: Scoping & empty

    func testExcludesOtherChildrenAndDeleted() {
        add(.feeding, ["start": "2026-06-15T08:00:00Z", "end": "2026-06-15T08:15:00Z", "amount": 90], child: 2)
        add(.feeding, ["start": "2026-06-15T09:00:00Z", "end": "2026-06-15T09:15:00Z", "amount": 90], deleted: true)
        add(.change, ["time": "2026-06-15T10:00:00Z", "wet": true, "solid": false], child: 2)

        XCTAssertEqual(aggregator.feedingsByDay(all(), childID: 1, period: .week, now: now)
            .reduce(0) { $0 + $1.count }, 0)
        XCTAssertEqual(aggregator.diaperChangesByDay(all(), childID: 1, period: .week, now: now)
            .reduce(0) { $0 + $1.total }, 0)
    }

    // MARK: Temperature (#79)

    func testSingleInstantTemperatureDomain() {
        let earlier = now.addingTimeInterval(-3600)
        let later = now.addingTimeInterval(3600)

        XCTAssertNil(ChartAggregator.temperatureDomainForSingleInstant([]))
        XCTAssertEqual(ChartAggregator.temperatureDomainForSingleInstant([now]), earlier...later)
        XCTAssertEqual(ChartAggregator.temperatureDomainForSingleInstant([now, now]), earlier...later)
        XCTAssertNil(ChartAggregator.temperatureDomainForSingleInstant([now, later]))
    }

    /// Readings come back oldest first, only for this child, and only from the window.
    func testTemperaturesInWindowOldestFirst() {
        add(.temperature, ["time": "2026-06-14T09:00:00Z", "temperature": 101.2])
        add(.temperature, ["time": "2026-06-12T21:00:00Z", "temperature": 99.4])
        add(.temperature, ["time": "2026-06-01T09:00:00Z", "temperature": 103.0]) // before the window
        add(.temperature, ["time": "2026-06-16T09:00:00Z", "temperature": 104.0]) // after now
        add(.temperature, ["time": "2026-06-13T09:00:00Z", "temperature": 100.1], child: 2)
        add(.temperature, ["time": "2026-06-13T10:00:00Z", "temperature": 100.2], deleted: true)

        let readings = aggregator.temperatures(all(), childID: 1, period: .week,
                                               unit: .fahrenheit, now: now)
        XCTAssertEqual(readings.map(\.value), [99.4, 101.2])

        // The 30-day window reaches back to the 1st; "after now" stays out of both.
        XCTAssertEqual(aggregator.temperatures(all(), childID: 1, period: .month,
                                               unit: .fahrenheit, now: now).map(\.value),
                       [103.0, 99.4, 101.2])
    }

    /// A stored number is read by its range, so a °F server reads correctly on a °C phone.
    func testTemperaturesConvertToThePhonesUnit() {
        add(.temperature, ["time": "2026-06-14T09:00:00Z", "temperature": 101.2])
        XCTAssertEqual(aggregator.temperatures(all(), childID: 1, period: .week,
                                               unit: .celsius, now: now).map(\.value), [38.4])
    }

    /// One medicine per name however it was spelled, in the order its first dose appears.
    func testDoseTalliesGroupByNormalizedName() {
        add(.medication, ["time": "2026-06-13T09:00:00Z", "name": "Acetaminophen"])
        add(.medication, ["time": "2026-06-13T15:00:00Z", "name": "Ibuprofen"])
        add(.medication, ["time": "2026-06-14T09:00:00Z", "name": "acetaminophen "])
        add(.medication, ["time": "2026-06-14T15:00:00Z", "name": ""])

        let tallies = aggregator.doseTallies(aggregator.doses(all(), childID: 1, period: .week, now: now))
        XCTAssertEqual(tallies.map(\.name), ["Acetaminophen", "Ibuprofen", "Medication"])
        XCTAssertEqual(tallies.map(\.count), [2, 1, 1])
        XCTAssertEqual(tallies.map(\.id), ["acetaminophen", "ibuprofen", ""])
    }

    // MARK: Daily average

    func testDailyAverageExcludesInProgressCurrentDay() {
        let avg = ChartAggregator.dailyAverage([10, 10, 10, 10, 10, 10, 2])
        XCTAssertEqual(avg ?? -1, 10.0, accuracy: 0.001)
    }

    func testDailyAverageIncludesZeroCompletedDaysInWindow() {
        let avg = ChartAggregator.dailyAverage([0, 0, 12, 12, 12, 0, 3])
        XCTAssertEqual(avg ?? -1, 6.0, accuracy: 0.001)
    }

    func testDailyAverageIsNilUntilACompletedDayHasData() {
        XCTAssertNil(ChartAggregator.dailyAverage([0, 0, 0, 0, 0, 0, 5]))
        XCTAssertNil(ChartAggregator.dailyAverage([5]))
    }

    func testDailyAverageReturnsNilWhenEmptyOrAllZero() {
        XCTAssertNil(ChartAggregator.dailyAverage([]))
        XCTAssertNil(ChartAggregator.dailyAverage([0, 0, 0, 0, 0, 0, 0]))
    }

    // MARK: Helpers

    private func iso(_ date: Date) -> String { ISO8601DateFormatter().string(from: date) }
    private func hours(_ series: [DailySleep], _ dayISO: String) -> Double {
        series.first { iso($0.day) == dayISO }?.hours ?? -1
    }
    private func bucket(_ series: [DailyTally], _ dayISO: String) -> DailyTally? {
        series.first { iso($0.day) == dayISO }
    }
}
