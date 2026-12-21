import XCTest

/// Logging from Home: the chained sheets, the editor's save rules, and the undo toast.
final class LoggingTests: UITestCase {
    /// Undo actually undoes on each screen that hosts the toast (#115), and never opens the row under
    /// it. It does not guard the toast's placement: moved back onto the root `TabView`, where real
    /// touches fall through on iOS 26, XCUITest's synthesized taps still reach it and this passes.
    func testUndoToastTakesTaps() {
        launch(["BB_TOAST_SECONDS": "30"])

        // Home: log through the editor.
        let diapers = expect(element(labeled: "Diapers, "))
        let before = diapers.label
        openEditor("Diaper")
        expect(app.navigationBars["New Diaper Change"])
        tap(app.buttons["Save Diaper Change"])

        var toast = expect(app.otherElements["Logged Diaper Change"])
        XCTAssertNotEqual(diapers.label, before, "The new diaper should count toward today")
        XCTAssertTrue(app.buttons["Add"].isHittable, "The toast must sit above the + button (#22)")
        tap(app.buttons["Undo"])
        expectGone(toast)
        XCTAssertEqual(diapers.label, before)

        // Timeline: repeat the seeded tagged feeding, then undo it — over the list's own rows.
        tap(tab("Timeline"))
        let tagged = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Feeding, ' AND label CONTAINS 'tags: hungry, night'"))
        expect(tagged.firstMatch).swipeRight()
        let repeatAction = app.buttons["Repeat"]
        if repeatAction.waitForExistence(timeout: 2) { repeatAction.tap() } // unless the full swipe ran it
        toast = expect(app.otherElements["Logged Feeding"])
        XCTAssertEqual(tagged.count, 2)
        tap(app.buttons["Undo"])
        expectGone(toast)
        XCTAssertEqual(tagged.count, 1)
        XCTAssertFalse(app.navigationBars["Edit Feeding"].exists, "Undo opened the row underneath")
    }

    // Regression: #100 — Save looked tappable while a pumping without an amount was silently dropped.
    func testPumpingSaveBlockedUntilAmount() {
        launch(["BB_TOAST_SECONDS": "30"])
        openEditor("Pumping")
        let bar = expect(app.navigationBars["New Pumping"])
        let save = bar.buttons["Save"]
        let saveBottom = app.buttons["Save Pumping"]

        XCTAssertTrue(app.staticTexts["Enter how much was pumped — Baby Buddy needs an amount."].exists)
        XCTAssertFalse(save.isEnabled)
        XCTAssertFalse(saveBottom.isEnabled)

        let amount = app.textFields["0"]
        amount.tap()
        amount.typeText("75")
        XCTAssertTrue(save.isEnabled)
        XCTAssertTrue(saveBottom.isEnabled)

        save.tap()
        expectGone(bar)
        expect(app.otherElements["Logged Pumping"])
    }

    func testLogDiaperUpdatesHomeAndTimeline() {
        launch()
        let diapers = expect(element(labeled: "Diapers, "))
        let before = diapers.label

        openEditor("Diaper")
        let bar = expect(app.navigationBars["New Diaper Change"])
        let solid = app.switches["Solid"]
        XCTAssertEqual(solid.value as? String, "0")
        solid.tap()
        XCTAssertEqual(solid.value as? String, "1")
        let amount = app.textFields["Amount"]
        amount.tap()
        amount.typeText("45")
        tap(bar.buttons["Save"])
        expectGone(bar)

        // Counted today, first in Latest, and queued for the server until a sync delivers it.
        XCTAssertNotEqual(diapers.label, before)
        let queued = "label BEGINSWITH 'Diaper Change, Wet, Solid, Amount 45' AND label CONTAINS 'waiting to sync'"
        expect(elements(queued).firstMatch)
        tap(tab("Timeline"))
        expect(elements(queued).firstMatch)
    }

    /// A dose with a next-dose interval waits on Home and on its timeline row, and a second dose of
    /// the same medication warns without blocking (#118).
    func testMedicationNextDose() {
        launch()
        openEditor("Medication")
        var bar = expect(app.navigationBars["New Medication"])
        XCTAssertFalse(bar.buttons["Save"].isEnabled, "A dose needs a name")
        XCTAssertFalse(app.buttons["Use previous medication"].exists)
        let name = app.textFields["Name"]
        name.tap()
        name.typeText("Tylenol")
        let amount = app.textFields["0"]
        tap(amount)
        amount.typeText("2.5")
        tap(app.buttons.labeled("None")) // "Next dose after"
        tap(app.buttons["4h"])
        tap(bar.buttons["Save"])
        expectGone(bar)

        let waiting = element(labeled: "Tylenol, next dose OK at")
        expect(waiting)
        tap(tab("Timeline"))
        expect(elements("label BEGINSWITH 'Medication, Tylenol' AND label CONTAINS 'next dose OK at'").firstMatch)
        tap(tab("Home"))

        openEditor("Medication")
        bar = expect(app.navigationBars["New Medication"])
        tap(app.buttons["Use previous medication"])
        tap(app.buttons["Tylenol"])
        expectValue(app.textFields["Name"], "Tylenol")
        expectValue(app.textFields["0"], "2.5")
        expectValue(app.textFields["Unit"], "mg")
        expect(app.buttons.labeled("4h"))
        expect(element(labeled: "Warning. Tylenol was last given at"))
        XCTAssertTrue(bar.buttons["Save"].isEnabled, "The warning mustn't block the dose")
        tap(bar.buttons["Cancel"])
        expectGone(bar)

        tap(waiting)
        expect(app.navigationBars["Edit Medication"])
        XCTAssertTrue(app.buttons.labeled("4h").exists, "The dose should reopen with its interval")
    }

    func testMedicationReuseFollowsSelectedChild() {
        launch(["BB_SEED_SICK": "1", "BB_SEED_SECOND_CHILD": "1"])
        allowNotificationsIfAsked()
        openEditor("Medication")
        let editor = expect(app.navigationBars["New Medication"])
        expect(app.buttons["Use previous medication"])
        tap(editor.buttons["Cancel"])
        expectGone(editor)

        tap(app.buttons.labeled("Current child, Maya"))
        tap(app.buttons["Leo Rivers"])
        expect(app.buttons.labeled("Current child, Leo"))
        openEditor("Medication")
        expect(app.navigationBars["New Medication"])
        XCTAssertFalse(app.buttons["Use previous medication"].exists)
        XCTAssertFalse(app.buttons.labeled("Ibuprofen").exists)
    }
}
