import XCTest

/// Stopping the seeded "Tummy time" timer: every way out of the Stop Timer sheet.
final class TimerTests: UITestCase {
    /// Feeding needs details, so the sheet closes and the convert editor opens after it — a sheet
    /// presented while another is still dismissing is silently dropped.
    func testStopFeedingTimerConvertsInEditor() {
        launch(["BB_TOAST_SECONDS": "30"])
        tap(app.buttons["Stop"])
        expect(app.navigationBars["Stop Timer"])

        // Full height first: on iPhone Duo's short front display the half-height sheet's buttons
        // cover the tiles, and a tap on Feeding lands on "Log tummy time".
        expandSheet()
        tap(app.buttons["Feeding"])
        tap(app.buttons["Log feeding…"])

        let editor = expect(app.navigationBars["Convert to Feeding"])
        tap(editor.buttons["Save"])
        expectGone(editor)
        expect(app.otherElements["Logged Feeding"])
        expect(app.buttons.labeled("Start a timer"))
        XCTAssertFalse(app.buttons["Stop"].exists)
    }

    /// Both sides of one feeding are timed, and the form opens with them filled in.
    func testFeedingSidesFillInTheFeeding() {
        launch(["BB_TOAST_SECONDS": "30"])
        tap(app.buttons["Add"])
        tap(app.buttons["Start timer"])
        tap(app.buttons["Feeding"])
        tap(app.buttons["Start feeding timer"])
        expect(element(labeled: "Feeding running"))

        tap(app.buttons["Left"])
        XCTAssertTrue(app.buttons["Left"].wait(for: \.isSelected, toEqual: true, timeout: 10))
        sleep(2) // a side counts once it has run a second
        tap(app.buttons["Right"])
        XCTAssertTrue(app.buttons["Right"].wait(for: \.isSelected, toEqual: true, timeout: 10))
        sleep(2)

        tap(app.buttons["Stop Feeding running"])
        tap(app.buttons["Log feeding…"])
        let editor = expect(app.navigationBars["Convert to Feeding"])
        expect(app.staticTexts["Both Breasts"])
        tap(editor.buttons["Save"])
        expectGone(editor)
        expect(app.otherElements["Logged Feeding"])
    }

    func testStopTimerOneTapLogAndDiscard() {
        launch(["BB_TOAST_SECONDS": "30"])
        let tummy = expect(element(labeled: "Tummy time, "))
        var before = tummy.label

        // Tummy time is preselected from the timer's name and logs in one tap.
        tap(app.buttons["Stop"])
        tap(app.buttons["Log tummy time"])
        expect(app.otherElements["Logged Tummy Time"])
        expect(app.buttons.labeled("Start a timer"))
        XCTAssertNotEqual(tummy.label, before, "The logged tummy time should count toward today")

        // Discarding (on a fresh install, so the timer is back) files nothing.
        launch(["BB_TOAST_SECONDS": "30"])
        before = expect(tummy).label
        tap(app.buttons["Stop"])
        tap(app.buttons["Discard timer"])
        expect(app.buttons.labeled("Start a timer"))
        XCTAssertEqual(tummy.label, before)
        XCTAssertFalse(app.otherElements["Logged Tummy Time"].exists)
    }

    /// A running timer's type and start change without stopping it (#382).
    func testEditRunningTimerKeepsItRunning() {
        launch()
        let before = expect(element(labeled: "Tummy time running")).label

        tap(app.buttons["Edit Tummy time running"])
        let sheet = expect(app.navigationBars["Edit Timer"])
        tap(app.buttons["Sleep"])
        // Each tap moves the start again, and Reset puts it back.
        tap(app.buttons["Start 15 minutes earlier"])
        expect(app.staticTexts.labeled("15m earlier than"))
        tap(app.buttons["Reset"])
        expectGone(app.staticTexts.labeled("15m earlier than"))
        tap(app.buttons["Start 15 minutes earlier"])
        tap(app.buttons["Start 5 minutes earlier"])
        expect(app.staticTexts.labeled("20m earlier than"))
        tap(app.buttons["Save"])
        expectGone(sheet)

        let after = expect(element(labeled: "Sleep running")).label
        XCTAssertNotEqual(after.components(separatedBy: "started ").last,
                          before.components(separatedBy: "started ").last, "the start should have moved")
        XCTAssertTrue(app.buttons["Stop Sleep running"].exists, "still running")
        XCTAssertFalse(element(labeled: "Tummy time running").exists)
    }

    /// Timers run side by side: a typed one names itself after its activity, an untyped one doesn't.
    func testStartTypedAndUntypedTimers() {
        launch()
        let startSheet = app.navigationBars["Start Timer"]

        tap(app.buttons["Add"])
        tap(app.buttons["Start timer"])
        expect(startSheet)
        tap(app.buttons["Sleep"])
        let starts = expect(app.staticTexts["Starts"])
        XCTAssertGreaterThan(starts.frame.width, starts.frame.height, "\"Starts\" should fit on one line")
        tap(app.buttons["Start sleep timer"])
        expectGone(startSheet)
        expect(element(labeled: "Sleep running"))

        tap(app.buttons["Add"])
        tap(app.buttons["Start timer"])
        expect(startSheet)
        tap(app.buttons["Feeding"])
        tap(app.buttons["Start without a type"]) // offered once a type is picked
        expectGone(startSheet)
        expect(element(labeled: "Timer running"))
        XCTAssertTrue(element(labeled: "Tummy time running").exists)
        XCTAssertTrue(element(labeled: "Sleep running").exists)
    }
}
