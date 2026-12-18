import Foundation

/// JSON encoder/decoder configured for Baby Buddy's Django REST Framework output.
///
/// DRF renders datetimes as ISO-8601 with a timezone offset and *optional* fractional
/// seconds (e.g. `2024-01-15T10:30:00.123456-05:00` or `2024-01-15T10:30:00-05:00`),
/// and plain dates as `YYYY-MM-DD`. We register tolerant strategies that round-trip both.
///
/// Note: Baby Buddy's `tags` field is a plain `[String]` on both read and write
/// (DRF `TagListSerializerField`), and `child` foreign keys are integer PKs — so no
/// custom container types are needed beyond date handling.
enum APICoders {
    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let raw = try container.decode(String.self)
            if let date = APIDate.parse(raw) { return date }
            throw DecodingError.dataCorruptedError(
                in: container, debugDescription: String(localized: "Unrecognized date format: \(raw)"))
        }
        return d
    }()

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(APIDate.isoDateTime.string(from: date))
        }
        return e
    }()
}

/// Date parsing/formatting helpers shared across DTOs.
enum APIDate {
    /// Full datetime with timezone, no fractional seconds (used for encoding writes).
    static let isoDateTime: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    /// `YYYY-MM-DD` (birth_date and measurement dates can be date-only). A calendar day on the
    /// phone's clock, not UTC: in UTC a weight logged after 7 PM on the US East Coast went up as
    /// tomorrow, and one read back showed at 7 PM the day before (#326).
    static let dateOnly: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .autoupdatingCurrent
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// Thread-safe value-type styles for concurrent parsing in `TaskGroup` pulls.
    private static let isoStyle = Date.ISO8601FormatStyle()
    private static let isoFractionalStyle = Date.ISO8601FormatStyle(includingFractionalSeconds: true)

    /// `wholeMatch`, not `parse`: `parse` stops after a date prefix, so a note reading
    /// "2026-12-13: slept well" would parse as a date and compare equal to any other note
    /// with that prefix in `LocalStore.payloadsEquivalent`.
    static func parse(_ raw: String) -> Date? {
        if let m = raw.wholeMatch(of: isoFractionalStyle) { return m.output }
        if let m = raw.wholeMatch(of: isoStyle) { return m.output }
        let dateOnlyStyle = Date.ISO8601FormatStyle(timeZone: dateOnly.timeZone ?? .autoupdatingCurrent)
            .year().month().day()
        if let m = raw.wholeMatch(of: dateOnlyStyle) { return m.output }
        return nil
    }
}

/// Django `DurationField` strings, as Django REST Framework writes them: `HH:MM:SS[.ffffff]` with a
/// `"D "` day prefix past 24 hours (`"04:00:00"`, `"1 00:00:00"`). Used for `next_dose_interval`.
enum APIDuration {
    static func parse(_ raw: String) -> TimeInterval? {
        let dayParts = raw.split(separator: " ")
        guard dayParts.count <= 2 else { return nil }
        let days = dayParts.count == 2 ? Double(dayParts[0]) : 0
        let clock = dayParts.last?.split(separator: ":").map { Double($0) } ?? []
        guard let days, clock.count == 3, let h = clock[0], let m = clock[1], let s = clock[2] else { return nil }
        return days * 86_400 + h * 3600 + m * 60 + s
    }

    static func string(from seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        let clock = String(format: "%02d:%02d:%02d", total % 86_400 / 3600, total % 3600 / 60, total % 60)
        return total >= 86_400 ? "\(total / 86_400) \(clock)" : clock
    }
}
