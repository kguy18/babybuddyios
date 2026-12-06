import XCTest

/// Home and the Timeline after midnight, without a relaunch. The app launches in a time zone where
/// it is 23:58:45 (`TZ=GMT±hhmm`, which iOS honors to the minute), so a real midnight passes about
/// 75 seconds in, on the real clock. Demo data seeds relative to launch, so everything it holds is
/// from the day before once midnight passes.
@MainActor
final class DayRolloverTests: UITestCase {
    /// When local midnight arrives, for the zone ``launchBeforeMidnight()`` picked.
    private var midnight = Date.distantFuture
    private var zone = TimeZone.current

    /// Launch with the local clock `lead` seconds before midnight.
    private func launchBeforeMidnight(lead: TimeInterval = 75) {
        let now = Date()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let secondsIntoUTCDay = now.timeIntervalSince(calendar.startOfDay(for: now))
        // The offset that makes local time 24:00 - lead, whole minutes, inside -12h...+14h.
        var offset = (86_400 - lead - secondsIntoUTCDay).truncatingRemainder(dividingBy: 86_400)
        offset = (offset / 60).rounded(.down) * 60
        if offset > 14 * 3600 { offset -= 86_400 }
        if offset < -12 * 3600 { offset += 86_400 }
        zone = TimeZone(secondsFromGMT: Int(offset))!
        let sign = offset < 0 ? "-" : "+"
        let minutes = Int(abs(offset)) / 60
        let tz = String(format: "GMT%@%02d%02d", sign, minutes / 60, minutes % 60)
        calendar.timeZone = zone
        midnight = calendar.startOfDay(for: now.addingTimeInterval(lead + 120))
        launch(["TZ": tz])
    }

    private func waitPastMidnight(by margin: TimeInterval = 15) {
        let wait = midnight.timeIntervalSinceNow + margin
        if wait > 0 { Thread.sleep(forTimeInterval: wait) }
    }

    private func dayHeader(_ date: Date) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US")
        format.timeZone = zone
        format.setLocalizedDateFormatFromTemplate("EEEEMMMd")
        return format.string(from: date)
    }

    /// The Feedings tile's value, read from its accessibility label ("Feedings, 7").
    private var feedingsToday: String {
        let tile = app.descendants(matching: .any)["today-feeding"]
        return tile.waitForExistence(timeout: 10) ? tile.label : "missing"
    }

    /// Latest's diaper row once its time carries "Yesterday", read from its accessibility label.
    /// Demo data logs that diaper 45 minutes before launch, so it is from before midnight.
    private var latestFromYesterday: XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(
            format: "label BEGINSWITH %@ AND label CONTAINS %@", "Diaper Change", "Yesterday, ")).firstMatch
    }

    /// Left open across midnight, Home moves to the new day: the date, the Today tiles, and
    /// Latest's times, which say Yesterday. (Latest's "3 minutes ago" can't be read here;
    /// `EventRowAgeTests` covers it.)
    func testHomeTurnsOverAtMidnightWhileOpen() {
        launchBeforeMidnight()
        let before = midnight.addingTimeInterval(-60)
        XCTAssertTrue(app.staticTexts[dayHeader(before)].waitForExistence(timeout: 15))
        XCTAssertNotEqual(feedingsToday, "Feedings, 0", "demo data has feedings before midnight")
        XCTAssertFalse(latestFromYesterday.exists, "the diaper is from today before midnight")

        waitPastMidnight()
        XCTAssertTrue(app.staticTexts[dayHeader(midnight)].waitForExistence(timeout: 5),
                      "Home still shows \(dayHeader(before)) after midnight")
        XCTAssertEqual(feedingsToday, "Feedings, 0", "yesterday's feedings still count as today")
        XCTAssertTrue(latestFromYesterday.waitForExistence(timeout: 5),
                      "Latest still shows last evening's times as today's")
    }

    /// The Timeline's day headers move too: what was Today reads Yesterday.
    func testTimelineDayHeadersTurnOverAtMidnight() {
        launchBeforeMidnight()
        tab("Timeline").tap()
        XCTAssertTrue(app.staticTexts["Today"].waitForExistence(timeout: 10))
        waitPastMidnight()
        XCTAssertTrue(app.staticTexts["Yesterday"].waitForExistence(timeout: 5),
                      "the Timeline still heads yesterday's records Today")
        XCTAssertFalse(app.staticTexts["Today"].exists)
    }
}
