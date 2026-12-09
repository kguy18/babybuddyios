import XCTest
@testable import BabyBuddy

final class APIDateTests: XCTestCase {
    func testParsesDateTimeWithOffset() {
        XCTAssertNotNil(APIDate.parse("2024-01-15T10:30:00-05:00"))
    }

    func testParsesDateTimeWithFractionalSeconds() {
        XCTAssertNotNil(APIDate.parse("2024-01-15T10:30:00.123456-05:00"))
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
