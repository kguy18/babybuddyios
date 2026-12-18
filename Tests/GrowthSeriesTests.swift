import XCTest
@testable import BabyBuddy

final class GrowthSeriesTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }
    private func date(_ raw: String) -> Date { GrowthDate.parse(raw, calendar: calendar)! }
    private func sample(_ raw: String, value: Double = 5, child: Int = 1,
                        metric: GrowthMetric = .weight) -> GrowthSample {
        GrowthSample(id: UUID(), childID: child, metric: metric, date: date(raw), value: value)
    }

    func testSparseHistoryRetainsActualReadingsOnly() {
        let input = [sample("2026-10-27", value: 5.4), sample("2026-08-01", value: 4.5),
                     sample("2026-09-01", value: 5.1)]
        let result = GrowthSeries(calendar: calendar).samples(input, childID: 1, metric: .weight,
                                                            period: .all, now: date("2026-10-27"))
        XCTAssertEqual(result.map(\.value), [4.5, 5.1, 5.4])
        XCTAssertEqual(result.count, 3) // No fake zero-filled or averaged days.
    }

    func testChildKindWindowAndDeletionAreRespected() {
        let input = [sample("2026-09-28"), sample("2026-09-27"), sample("2026-10-27"),
                     sample("2026-10-28"), sample("2026-10-26", child: 2),
                     sample("2026-10-26", metric: .height),
                     sample("2026-10-26", value: .nan), sample("2026-10-26", value: .infinity),
                     sample("2026-10-26", value: 0), sample("2026-10-26", value: -1)]
        let result = GrowthSeries(calendar: calendar).samples(input, childID: 1, metric: .weight,
                                                            period: .month, now: date("2026-10-27"))
        XCTAssertEqual(result.map(\.date), [date("2026-09-28"), date("2026-10-27")])
    }

    func testDateOnlyDoesNotMoveIntoPreviousDayInUS() {
        var pacific = calendar
        pacific.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let parsed = GrowthDate.parse("2026-03-08", calendar: pacific)!
        XCTAssertEqual(pacific.component(.day, from: parsed), 8)
        XCTAssertEqual(GrowthDate.string(parsed, calendar: pacific), "2026-03-08")
    }

    func testDatesAreStrictEvenWithNonGregorianUserCalendar() {
        XCTAssertNil(GrowthDate.parse("2026-02-30", calendar: calendar))
        XCTAssertNil(GrowthDate.parse("2026-1-01", calendar: calendar))
        XCTAssertNil(GrowthDate.parse("2026-01-01T00:00:00Z", calendar: calendar))
        var buddhist = Calendar(identifier: .buddhist)
        buddhist.timeZone = calendar.timeZone
        XCTAssertEqual(GrowthDate.parse("2026-10-27", calendar: buddhist), date("2026-10-27"))
    }

    func testAgeCountsCalendarDaysAcrossDSTAndLeapYear() {
        XCTAssertEqual(GrowthDate.ageDays(birth: date("2026-03-28"), date: date("2026-03-30"), calendar: calendar), 2)
        XCTAssertEqual(GrowthDate.ageDays(birth: date("2024-02-28"), date: date("2024-03-01"), calendar: calendar), 2)
    }

    func testAllSpansAMonthAtLeastAndStartsAtTheFirstRecord() {
        let series = GrowthSeries(calendar: calendar)
        let now = date("2026-10-27")
        let single = series.xDomain([sample("2026-10-27")], period: .all, now: now)
        XCTAssertEqual(single.lowerBound, date("2026-09-28"))
        XCTAssertEqual(single.upperBound, date("2026-10-28"))
        let long = series.xDomain([sample("2026-01-05"), sample("2026-10-27")], period: .all, now: now)
        XCTAssertEqual(long.lowerBound, date("2026-01-05"))
    }

    func testWHOCurvesConvertIntoTheLoggedUnitsAndRecordsDoNot() {
        let imperial = GrowthUnits(weight: .pounds, length: .inches)
        XCTAssertEqual(imperial.reference(10, metric: .weight), 22.0462, accuracy: 0.0001)
        XCTAssertEqual(imperial.reference(76.2, metric: .height), 30, accuracy: 1e-10)
        XCTAssertEqual(imperial.reference(45.72, metric: .headCircumference), 18, accuracy: 1e-10)
        XCTAssertEqual(GrowthUnits(weight: .grams, length: .centimeters).reference(3.3, metric: .weight), 3300, accuracy: 1e-9)
    }

    func testWHOAgeStartsAtTheDueDateOnlyWhenItIsAfterBirth() {
        let birth = date("2026-01-01")
        var profile = GrowthProfile()
        XCTAssertNil(profile.referenceBirthDate(birth: birth, due: nil))
        profile.showWHO = true
        XCTAssertNil(profile.referenceBirthDate(birth: birth, due: nil)) // No standard picked.
        profile.referenceSex = .girls
        XCTAssertEqual(profile.referenceBirthDate(birth: birth, due: nil), birth)
        XCTAssertEqual(profile.referenceBirthDate(birth: birth, due: date("2026-02-01")), date("2026-02-01"))
        XCTAssertEqual(profile.referenceBirthDate(birth: birth, due: date("2025-12-20")), birth)
        XCTAssertNil(profile.referenceBirthDate(birth: nil, due: date("2026-02-01")))
    }

    func testProfilesAreSeparateAndClearOnSignOut() {
        let suite = "GrowthTests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var profile = GrowthProfile()
        profile.showWHO = true
        profile.referenceSex = .boys
        GrowthProfileStore.write(profile, childID: 1, defaults: defaults)
        XCTAssertEqual(GrowthProfileStore.read(childID: 1, defaults: defaults), profile)
        XCTAssertEqual(GrowthProfileStore.read(childID: 2, defaults: defaults), GrowthProfile())
        defaults.set(true, forKey: "unrelated")
        GrowthProfileStore.clear(defaults: defaults)
        XCTAssertEqual(GrowthProfileStore.read(childID: 1, defaults: defaults), GrowthProfile())
        XCTAssertTrue(defaults.bool(forKey: "unrelated"))
    }
}
