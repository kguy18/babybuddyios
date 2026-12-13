import XCTest
@testable import BabyBuddy

final class APIDateTests: XCTestCase {
    func testParsesDateTimeWithOffset() {
        XCTAssertNotNil(APIDate.parse("2024-01-15T10:30:00-05:00"))
    }

    func testParsesDateTimeWithFractionalSeconds() {
        XCTAssertNotNil(APIDate.parse("2024-01-15T10:30:00.123456-05:00"))
    }

    func testParsesEveryServerFormatToItsInstant() {
        let instant = Date(timeIntervalSince1970: 1_705_332_600) // 2024-01-15T15:30:00Z
        XCTAssertEqual(APIDate.parse("2024-01-15T15:30:00Z"), instant)
        XCTAssertEqual(APIDate.parse("2024-01-15T10:30:00-05:00"), instant)
        XCTAssertEqual(APIDate.parse("2024-01-15T10:30:00.500000-05:00")?.timeIntervalSince1970 ?? 0,
                       instant.timeIntervalSince1970 + 0.5, accuracy: 0.001)
    }

    func testParsesDateOnly() {
        XCTAssertNotNil(APIDate.parse("2024-01-15"))
    }

    /// A date-only day is the phone's day, west of UTC near midnight included (#326).
    func testDateOnlyIsTheLocalDay() throws {
        let newYork = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        APIDate.dateOnly.timeZone = newYork
        defer { APIDate.dateOnly.timeZone = .autoupdatingCurrent }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = newYork

        let evening = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 11, day: 16, hour: 21, minute: 30)))
        XCTAssertEqual(APIDate.dateOnly.string(from: evening), "2026-11-16")

        let read = try XCTUnwrap(APIDate.parse("2026-11-16"))
        XCTAssertEqual(read, calendar.startOfDay(for: evening))
    }

    func testRejectsGarbage() {
        XCTAssertNil(APIDate.parse("not-a-date"))
        XCTAssertNil(APIDate.parse(""))
        XCTAssertNil(APIDate.parse("00:20:00"))
        XCTAssertNil(APIDate.parse("2024/01/15"))
        XCTAssertNil(APIDate.parse("formula"))
        XCTAssertNil(APIDate.parse("2026-12-13: slept well"))
        XCTAssertNil(APIDate.parse("2026-12-13T10:30:00Z woke early"))
    }

    func testConcurrentParsingIsThreadSafe() async {
        let samples = [
            "2024-01-15T10:30:00-05:00",
            "2024-01-15T10:30:00.123456Z",
            "2024-01-15",
            "not-a-date",
        ]
        await withTaskGroup(of: Int.self) { group in
            for _ in 0..<8 {
                group.addTask {
                    var parsed = 0
                    for _ in 0..<50 {
                        for s in samples where APIDate.parse(s) != nil { parsed += 1 }
                    }
                    return parsed
                }
            }
            for await count in group {
                XCTAssertEqual(count, 150)
            }
        }
    }

    func testFeedingDecodesFromServerJSON() throws {
        let json = """
        {"id": 5, "child": 1, "start": "2024-01-15T10:00:00-05:00",
         "end": "2024-01-15T10:20:00-05:00", "duration": "00:20:00",
         "type": "breast milk", "method": "left breast", "amount": null,
         "notes": "", "tags": []}
        """.data(using: .utf8)!
        let feeding = try APICoders.decoder.decode(FeedingDTO.self, from: json)
        XCTAssertEqual(feeding.id, 5)
        XCTAssertEqual(feeding.type, .breastMilk)
        XCTAssertEqual(feeding.method, .leftBreast)
    }
}
