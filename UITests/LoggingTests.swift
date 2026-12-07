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
        tap(app.buttons["Save Diaper Change"])
        expectGone(bar)

        // Counted today, first in Latest, and queued for the server until a sync delivers it.
        XCTAssertNotEqual(diapers.label, before)
        let queued = "label BEGINSWITH 'Diaper Change, Wet, Solid' AND label CONTAINS 'waiting to sync'"
        expect(elements(queued).firstMatch)
        tap(tab("Timeline"))
        expect(elements(queued).firstMatch)
    }

    func testFeedingTagAutocomplete() {
        launch()
        openEditor("Feeding")
        let bar = expect(app.navigationBars["New Feeding"])

        let tags = app.textFields["Add a tag"]
        tags.tap()
        tags.typeText("hu")
        tap(app.buttons["hungry"]) // a cached server tag, suggested as you type
        expect(app.buttons["Remove tag hungry"])

        tags.tap()
        tags.typeText("newtag")
        expect(elements("label CONTAINS 'Create “newtag”'").firstMatch)
        tags.typeText("\n") // Return creates it, like the row
        expect(app.buttons["Remove tag newtag"])

        revealSheetBar("New Feeding")
        tap(bar.buttons["Save"])
        expectGone(bar)
        tap(tab("Timeline"))
        expect(elements("label BEGINSWITH 'Feeding, ' AND label CONTAINS 'tags: hungry, newtag'").firstMatch)
    }

    /// New records can switch kind and start a timer instead; existing ones can only be deleted.
    func testEditorModes() {
        launch()
        openEditor("Feeding")
        var bar = expect(app.navigationBars["New Feeding"])
        XCTAssertTrue(app.staticTexts["Pump"].exists, "A new entry offers the kind pills")
        XCTAssertTrue(app.buttons["Start timer instead"].exists)
        XCTAssertFalse(app.buttons["Delete Feeding"].exists)
        tap(bar.buttons["Cancel"])
        expectGone(bar)

        openEditor("Diaper")
        bar = expect(app.navigationBars["New Diaper Change"])
        XCTAssertFalse(app.buttons["Start timer instead"].exists, "Only feeding, sleep and tummy time can start a timer")
        tap(bar.buttons["Cancel"])
        expectGone(bar)

        // The seeded latest feeding: breast milk, left breast (#25). A Latest row opens the
        // Timeline filtered to feedings; the record's row there opens the editor.
        tap(app.buttons.labeled("Feeding, Breast Milk"))
        expect(app.navigationBars["Timeline"])
        tap(elements("label BEGINSWITH 'Feeding, Breast Milk'").firstMatch)
        expect(app.navigationBars["Edit Feeding"])
        XCTAssertTrue(app.buttons["Breast"].isSelected, "The editor should open pre-filled")
        XCTAssertTrue(app.buttons.labeled("Left Breast").exists)
        XCTAssertTrue(app.buttons["Delete Feeding"].exists)
        XCTAssertFalse(app.staticTexts["Pump"].exists, "An existing record can't change kind")
        XCTAssertFalse(app.buttons["Start timer instead"].exists)
    }

    /// The "+" stack (#26). Update this when #78 makes its rows log in one tap.
    func testQuickAddMenu() {
        launch()
        tap(app.buttons["Add"])
        expect(app.buttons["Close"])
        for row in ["Start timer", "Feeding", "Diaper", "Sleep", "Tummy time"] {
            XCTAssertTrue(app.buttons[row].exists, "No quick-add row \(row)")
        }
        let more = app.buttons.labeled("More…")
        XCTAssertTrue(more.exists)

        // The dim closes the stack.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.3)).tap()
        expectGone(more)
        expect(app.buttons["Add"])

        tap(app.buttons["Add"])
        tap(app.buttons["Feeding"])
        expect(app.navigationBars["New Feeding"])
    }

    /// At the largest text size the quick-add rows all show, and the Add Activity sheet opens full
    /// height with one tile to a row: at half height it showed one row, its labels cut to "Fee…".
    func testAddActivityFitsTheLargestText() {
        launch(largestText: true)
        tap(app.buttons["Add"])
        let window = app.windows.firstMatch.frame
        for row in ["Start timer", "Tummy time"] {
            XCTAssertTrue(window.contains(expect(app.buttons[row]).frame), "\(row) should be on screen")
        }
        tap(app.buttons.labeled("More…"))
        expect(app.navigationBars["Add Activity"])
        expectValue(expect(app.buttons["Sheet Grabber"]), "Expanded")
        let feeding = expect(app.buttons["Feeding"]), diaper = expect(app.buttons["Diaper"])
        XCTAssertEqual(diaper.frame.midX, feeding.frame.midX, accuracy: 1, "Diaper should sit under Feeding")
        XCTAssertGreaterThan(diaper.frame.minY, feeding.frame.maxY - 1, "Diaper should sit under Feeding")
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
        tap(app.buttons["Dosage unit"])
        tap(app.buttons["mg"])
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
        expectValue(app.buttons["Dosage unit"], "mg")
        expect(app.buttons.labeled("4h"))
        expect(element(labeled: "Warning. Tylenol was last given at"))
        XCTAssertTrue(bar.buttons["Save"].isEnabled, "The warning mustn't block the dose")
        tap(bar.buttons["Cancel"])
        expectGone(bar)

        tap(waiting)
        expect(app.navigationBars["Edit Medication"])
        XCTAssertTrue(app.buttons.labeled("4h").exists, "The dose should reopen with its interval")
    }

    func testMedicationReuseInGerman() {
        launch(["BB_SEED_SICK": "1"], language: "de", locale: "de_DE")
        let allow = springboard.buttons.matching(NSPredicate(format: "label IN %@", ["Allow", "Erlauben"])).firstMatch
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        tap(app.buttons["Hinzufügen"])
        tap(app.buttons.labeled("Mehr …"))
        expect(app.navigationBars["Aktivität hinzufügen"])
        let medication = app.buttons["Medikament"]
        if !medication.waitForExistence(timeout: 2) { app.buttons["Mahlzeit"].swipeUp() }
        tap(medication)
        let editor = expect(app.navigationBars["Medikament hinzufügen"])
        tap(app.buttons["Vorheriges Medikament übernehmen"])
        tap(app.buttons["Ibuprofen"])
        expectValue(app.textFields["Name"], "Ibuprofen")
        expectValue(app.textFields["0"], "5")
        expectValue(app.buttons["Dosiseinheit"], "mL")
        expect(app.buttons.labeled("6 Std."))
        revealSheetBar("Medikament hinzufügen")
        tap(editor.buttons["Speichern"])
        expectGone(editor)
        tap(tab("Verlauf"))
        expect(elements("label BEGINSWITH 'Medikament, Ibuprofen'").firstMatch)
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

    /// Baby Buddy refuses a record dated in the future, and the editor says so before the save
    /// rather than showing the server's rejection afterwards (#100).
    func testFutureTimeIsRefusedWithAReason() {
        launch()
        openEditor("Diaper")
        let bar = expect(app.navigationBars["New Diaper Change"])
        XCTAssertTrue(bar.buttons["Save"].isEnabled)

        // The compact picker holds three buttons: the pair, then the date, then the time.
        let dateButton = app.datePickers.firstMatch.buttons.element(boundBy: 1)
        tap(dateButton)
        tap(app.buttons["DatePicker.NextMonth"])
        // Day cells are the only labels ending in a day number while the calendar is up, and the
        // 15th of next month is in the future whatever today is.
        tap(app.buttons.matching(NSPredicate(format: "label ENDSWITH ' 15'")).firstMatch)
        // Close the calendar, so the notice underneath can be read, and wait for it to go: on
        // iPhone Duo a Cancel tapped while it was still closing only finished closing it.
        let calendar = app.buttons["PopoverDismissRegion"]
        tap(calendar)
        expectGone(calendar)

        expect(element(labeled: "Can\u{2019}t save yet. That time is in the future"))
        XCTAssertFalse(bar.buttons["Save"].isEnabled, "A future change mustn't be sendable")
        XCTAssertFalse(app.buttons["Save Diaper Change"].isEnabled)
        tap(bar.buttons["Cancel"])
        expectGone(bar)
    }

    /// At the largest text size Undo has a line of its own under the message and still undoes:
    /// beside the message it squeezed to a letter per line.
    func testUndoToastFitsTheLargestText() {
        launch(["BB_TOAST_SECONDS": "30"], largestText: true)
        openEditor("Diaper")
        let sheet = expect(app.navigationBars["New Diaper Change"])
        tap(sheet.buttons["Save"])
        expectGone(sheet)
        let toast = expect(element(labeled: "Logged Diaper Change"))
        let undo = expect(app.buttons["Undo"])
        XCTAssertGreaterThan(undo.frame.width, undo.frame.height, "Undo should fit on one line")
        XCTAssertGreaterThan(undo.frame.width, toast.frame.width * 0.8, "Undo should fill the toast's width")
        tap(undo)
        expectGone(undo)
    }

    /// Home's last rows scroll clear of the toast instead of sitting under it: at the largest text
    /// it covered the Today tiles on iPhone Duo's front display. The open display is in FoldTests.
    func testUndoToastLeavesHomeRowsUncoveredAtLargestText() {
        launch(["BB_TOAST_SECONDS": "90"], largestText: true)
        openEditor("Diaper")
        let sheet = expect(app.navigationBars["New Diaper Change"])
        tap(sheet.buttons["Save"])
        expectGone(sheet)
        let toast = expect(element(labeled: "Logged Diaper Change"))
        let home = app.scrollViews["screen-home"]
        home.swipeUp()
        attachScreen("undo-home")
        XCTAssertLessThanOrEqual(home.frame.maxY, toast.frame.minY + 1, "Home should end above the toast")
        tap(app.buttons["Undo"])
        expectGone(toast)
    }

    /// Baby Buddy refuses a feeding that overlaps another, so the editor names the cached one it
    /// would overlap. Only a warning: Save stays enabled. The seeded feeding ran 90 to 70 minutes
    /// before launch; a new one started 80 minutes ago and ending now overlaps it.
    func testOverlappingFeedingWarnsButSaves() throws {
        let target = Date().addingTimeInterval(-80 * 60)
        try XCTSkipUnless(Calendar.current.isDateInToday(target), "Start would land on yesterday's date")
        launch()
        openEditor("Feeding")
        let bar = expect(app.navigationBars["New Feeding"])
        XCTAssertFalse(element(labeled: "Warning. Overlaps").exists, "start and end are both now")

        setStartTime(target)

        expect(element(labeled: "Warning. Overlaps the"))
        XCTAssertTrue(bar.buttons["Save"].isEnabled, "An overlap warns, it doesn't block")
        tap(bar.buttons["Cancel"])
        expectGone(bar)

        // The seeded feeding itself, opened for editing, doesn't overlap with itself.
        tap(app.buttons.labeled("Feeding, Breast Milk"))
        tap(elements("label BEGINSWITH 'Feeding, Breast Milk'").firstMatch)
        expect(app.navigationBars["Edit Feeding"])
        XCTAssertFalse(element(labeled: "Warning. Overlaps").exists)
    }

    func testFeedingMethodsFollowTheSelectedType() {
        launch()
        openEditor("Feeding")
        expect(app.navigationBars["New Feeding"])
        expect(app.buttons.labeled("Left Breast"))
        tap(app.buttons["Formula"])
        tap(app.buttons.labeled("Bottle"))
        expect(app.buttons["Parent Fed"])
        expect(app.buttons["Self Fed"])
        for name in ["Left Breast", "Right Breast", "Both Breasts"] {
            XCTAssertFalse(app.buttons.labeled(name).exists)
        }
    }

    func testFeedingTypeMenuAtTheLargestText() {
        launch(largestText: true)
        openEditor("Feeding")
        expect(app.navigationBars["New Feeding"])
        let picker = app.buttons["Breast Milk"]
        reveal(picker, in: app.scrollViews["screen-editor"])
        tap(picker)
        tap(app.buttons["Fortified Breast Milk"])
        XCTAssertTrue(app.buttons["Fortified Breast Milk"].exists)
        let save = app.buttons["Save Feeding"]
        reveal(save, in: app.scrollViews["screen-editor"])
        tap(save)
        expectGone(app.navigationBars["New Feeding"])
        expect(elements("label BEGINSWITH 'Feeding, Fortified Breast Milk'").firstMatch)
    }

    func testMedicationDosageStacksAtTheLargestText() {
        launch(largestText: true)
        openEditor("Medication")
        expect(app.navigationBars["New Medication"])
        let scroll = app.scrollViews["screen-editor"]
        let name = app.textFields["Name"]
        reveal(name, in: scroll)
        tap(name)
        name.typeText("Test medicine\n")
        let dosage = app.textFields["0"]
        reveal(dosage, in: scroll)
        let unit = app.buttons["Dosage unit"]
        reveal(unit, in: scroll)
        XCTAssertGreaterThan(unit.frame.minY, dosage.frame.maxY, "The dosage unit should sit below its value")
        XCTAssertGreaterThan(unit.frame.width, scroll.frame.width * 0.6, "The unit should use the card width")
        tap(unit)
        tap(app.buttons["mL"])
        expectValue(unit, "mL")
        let save = app.buttons["Save Medication"]
        reveal(save, in: scroll)
        if hasRail, app.windows.firstMatch.frame.width < 900 {
            XCTAssertGreaterThan(save.frame.height, 100, "Save Medication should have room for two lines")
        }
        tap(save)
        expectGone(app.navigationBars["New Medication"])
        expect(elements("label BEGINSWITH 'Medication, Test medicine'").firstMatch)
    }

    /// At the largest text size a label sits above its date pills, where beside them it squeezed to
    /// a letter per line, and the warning above Save grows with the text, where it stayed at 14 pt.
    func testEditorFitsTheLargestText() {
        launch(largestText: true)
        openEditor("Pumping")
        expect(app.navigationBars["New Pumping"])
        XCTAssertTrue(expect(app.scrollViews["screen-editor"].staticTexts["Pump"]).isHittable, "The row should start at the selected kind")
        let start = expect(app.staticTexts["Start"])
        let end = expect(app.staticTexts["End"])
        XCTAssertGreaterThan(start.frame.width, start.frame.height, "\"Start\" should fit on one line")
        XCTAssertGreaterThan(end.frame.width, end.frame.height, "\"End\" should fit on one line")
        XCTAssertGreaterThan(app.datePickers.element(boundBy: 0).frame.minY, start.frame.maxY - 1,
                             "The date pills should sit below their label")
        XCTAssertGreaterThan(expect(element(labeled: "Can\u{2019}t save yet.")).frame.height, 100,
                             "The warning should grow with the text")
    }

    /// Cancel and Save stay put while the form scrolls under them. On iPhone Duo's folded display
    /// the bar used to scroll away with the form (#278).
    func testEditorBarStaysWhileScrolling() {
        launch()
        var hidden: [String] = []
        for (kind, title) in [("Feeding", "New Feeding"), ("Medication", "New Medication"),
                              ("Diaper", "New Diaper Change"), ("Sleep", "New Sleep")] {
            openEditor(kind)
            let bar = expect(app.navigationBars[title])
            let scroll = app.scrollViews["screen-editor"]
            scroll.swipeUp()
            scroll.swipeUp()
            attachScreen("editor-\(kind.lowercased())-scrolled")
            let cancel = bar.buttons["Cancel"]
            if !cancel.isHittable || !bar.buttons["Save"].isHittable {
                hidden.append(title)
                // Scrolling back brings a minimized bar back, so the sheet can still close.
                scroll.swipeDown()
                scroll.swipeDown()
            }
            tap(cancel)
            expectGone(bar)
        }
        XCTAssertEqual(hidden, [], "Cancel and Save should stay in reach while the form scrolls")
    }

    /// The kind pills start at the selected kind. On iPhone Duo's front display Pump and Note sat
    /// off the end of the row, so the selection didn't show.
    func testEditorPillsShowTheSelectedKind() {
        launch()
        for (kind, pill) in [("Pumping", "Pump"), ("Note", "Note")] {
            openEditor(kind)
            let bar = expect(app.navigationBars["New \(kind)"])
            XCTAssertTrue(expect(app.scrollViews["screen-editor"].staticTexts[pill]).isHittable, "\(pill) should be in view")
            tap(bar.buttons["Cancel"])
            expectGone(bar)
        }
    }

    /// Long titles wrap between Cancel and Save. On iPhone Duo's front display, where the rail
    /// takes a column of the bar, "New Head Circumference" truncated.
    func testEditorTitlesFit() {
        launch()
        checkEditorTitles()
    }

    func testEditorTitlesFitTheLargestText() {
        launch(largestText: true)
        checkEditorTitles()
    }

    private func checkEditorTitles() {
        for (kind, title) in [("Head", "New Head Circumference"), ("Temperature", "New Temperature"),
                              ("Diaper", "New Diaper Change")] {
            openEditor(kind)
            let bar = expect(app.navigationBars[title])
            // The bar wraps the title view in a text element of its own, so two elements match.
            let heading = expect(bar.staticTexts[title].firstMatch)
            let cancel = expect(bar.buttons["Cancel"])
            let save = expect(bar.buttons["Save"])
            XCTAssertFalse(heading.frame.intersects(cancel.frame), "\(title) should clear Cancel")
            XCTAssertFalse(heading.frame.intersects(save.frame), "\(title) should clear Save")
            tap(cancel)
            expectGone(bar)
        }
    }
}
