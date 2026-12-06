import XCTest

final class SettingsTests: UITestCase {
    func testFeedingDefaultsAndRememberedChoices() {
        launch(["BB_START_TAB": "settings"])
        openFeedingPreferences()
        let mode = app.buttons["feeding-defaults-mode"]
        let type = app.buttons["feeding-defaults-type"]
        let method = app.buttons["feeding-defaults-method"]
        XCTAssertFalse(type.exists)
        XCTAssertFalse(method.exists)
        tap(mode)
        tap(app.buttons["My defaults"])
        tap(type)
        tap(app.buttons["Formula"])
        XCTAssertEqual(expect(method).label, "Bottle")
        tap(method)
        expect(app.buttons["Parent Fed"])
        XCTAssertFalse(app.buttons["Left Breast"].exists)
        tap(app.buttons["Parent Fed"])
        back(from: "Feeding preferences")
        tap(tab("Home"))
        openEditor("Feeding")
        var bar = expect(app.navigationBars["New Feeding"])
        XCTAssertTrue(app.buttons["Formula"].isSelected)
        expect(app.buttons.labeled("Parent Fed"))
        tap(bar.buttons["Cancel"])
        expectGone(bar)

        tap(tab("Settings"))
        openFeedingPreferences()
        tap(mode)
        tap(app.buttons["Last saved choices"])
        back(from: "Feeding preferences")
        tap(tab("Home"))
        openEditor("Feeding")
        bar = expect(app.navigationBars["New Feeding"])
        tap(app.buttons["Breast"])
        tap(bar.buttons["Save"])
        expectGone(bar)
        openEditor("Feeding")
        bar = expect(app.navigationBars["New Feeding"])
        XCTAssertTrue(app.buttons["Breast"].isSelected)
        tap(app.buttons["Formula"])
        tap(bar.buttons["Cancel"])
        expectGone(bar)
        openEditor("Feeding")
        expect(app.navigationBars["New Feeding"])
        XCTAssertTrue(app.buttons["Breast"].isSelected, "Cancel must not replace remembered choices")
    }

    func testGermanFeedingDefaults() {
        launch(["BB_START_TAB": "settings"], language: "de", locale: "de_DE")
        openFeedingPreferences(title: "Fütterungseinstellungen")
        let mode = app.buttons["feeding-defaults-mode"]
        let type = app.buttons["feeding-defaults-type"]
        let method = app.buttons["feeding-defaults-method"]
        tap(mode)
        expect(app.buttons["Zuletzt gespeicherte Auswahl"])
        tap(app.buttons["Meine Vorgaben"])
        expect(type)
        expect(method)
        tap(mode)
        tap(app.buttons["App-Vorgaben"])
        expectGone(type)
        expectGone(method)
        back(from: "Fütterungseinstellungen")
    }

    func testQuickLogFeedingChoicesPersist() {
        launch(["BB_START_TAB": "settings"])
        openFeedingPreferences()
        let type = app.buttons["quick-feed-type"]
        let method = app.buttons["quick-feed-method"]
        tap(type)
        tap(app.buttons["Formula"])
        XCTAssertEqual(expect(method).label, "Bottle")
        tap(method)
        expect(app.buttons["Parent Fed"])
        XCTAssertFalse(app.buttons["Both Breasts"].exists)
        tap(app.buttons["Parent Fed"])
        back(from: "Feeding preferences")

        openFeedingPreferences()
        XCTAssertEqual(expect(type).label, "Formula")
        XCTAssertEqual(expect(method).label, "Parent Fed")
        back(from: "Feeding preferences")
    }

    /// Nothing is for sale without a purchase backend, and the sheet says so rather than offering
    /// amounts that can't be bought (#58). Supporters see their status (#57).
    func testSupporterSheet() {
        launch(["BB_START_TAB": "settings"])
        tap(app.buttons.labeled("Baby Buddy App Supporter"))
        expect(app.staticTexts["Purchases aren't available in this build."])
        XCTAssertFalse(app.buttons.labeled("Tip").exists)
        // Centred in the sheet, not in the room iPhone Duo's front display leaves beside its rail.
        let grabber = expect(app.buttons["Sheet Grabber"])
        XCTAssertEqual(app.buttons["Maybe later"].frame.midX, grabber.frame.midX, accuracy: 2,
                       "The sheet's content should be centred in the sheet")
        tap(app.buttons["Maybe later"])
        expectGone(app.staticTexts["Purchases aren't available in this build."])

        // The nudges' and widgets' link opens the same sheet.
        app.open(URL(string: "babybuddy://supporter")!)
        expect(app.buttons["Maybe later"])

        launch(["BB_START_TAB": "settings", "BB_SUPPORTER": "1"])
        expect(app.buttons.labeled("Baby Buddy App Supporter, Active"))
    }

    /// Settings ▸ App Icon offers all six icons with none of them locked, marks the one in use, and
    /// names it on the row that opens it (#62).
    ///
    /// It stops short of tapping one. Switching is a `UIApplication.setAlternateIconName` round
    /// trip, and the simulator doesn't honour it reliably: over repeated runs the change took
    /// sometimes and the switch *back* to the primary icon never did, with no error from the API —
    /// the same reason ``AppIconOption/matching(alternateIconName:)`` is the part covered by unit
    /// tests. The manual checklist keeps the tap.
    func testAppIconPicker() {
        launch(["BB_START_TAB": "settings"])
        tap(app.buttons.labeled("App Icon, Center Peek")) // the row names the icon in use
        expect(app.navigationBars["App Icon"])

        let centerPeek = iconTile("Center Peek")
        expect(centerPeek)
        XCTAssertTrue(centerPeek.isSelected, "The primary icon is the one on the Home Screen")
        for icon in ["Happy Low Peek", "Low Peek", "Peek Wave", "Side Peek Left", "Side Peek Right"] {
            let tile = iconTile(icon)
            XCTAssertTrue(tile.exists, "\(icon) is missing from the grid")
            XCTAssertFalse(tile.isSelected, "\(icon) shouldn't be marked as the current icon")
            XCTAssertTrue(tile.isHittable, "\(icon) should be pickable — every icon is free")
        }

        back(from: "App Icon")
        expect(app.buttons.labeled("App Icon, Center Peek"))
    }

    func testAppIconPickerUsesOneColumnAtLargestText() {
        launch(["BB_START_TAB": "settings"], largestText: true)
        tap(app.buttons.labeled("App Icon, Center Peek"))
        expect(app.navigationBars["App Icon"])

        let current = expect(iconTile("Center Peek"))
        let next = expect(iconTile("Happy Low Peek"))
        XCTAssertTrue(current.isSelected)
        XCTAssertGreaterThanOrEqual(next.frame.minY, current.frame.maxY - 1)
        let last = iconTile("Side Peek Right")
        reveal(last, in: app.scrollViews.firstMatch)
        XCTAssertFalse(last.isSelected)
    }

    /// What's New sits with the supporter row, above the fold, and opens the same card Settings
    /// always had — with Done, since nothing is being continued.
    func testWhatsNewRowUnderSupporter() {
        launch(["BB_START_TAB": "settings"])
        let supporter = expect(app.buttons.labeled("Baby Buddy App Supporter"))
        let whatsNew = expect(app.buttons.labeled("What's New"))
        XCTAssertGreaterThan(whatsNew.frame.minY, supporter.frame.minY, "What's New is under the supporter row")
        XCTAssertLessThan(whatsNew.frame.minY, app.staticTexts["SERVER"].frame.minY, "What's New is in Support the app")

        tap(whatsNew)
        expect(app.staticTexts["What's New"])
        attachScreen("settings-whats-new-default")
        tap(app.buttons["Done"])
        expectGone(app.staticTexts["Version 1.1.0"])
    }

    func testWhatsNewMastheadScrollsAtTheLargestText() {
        launch(["BB_START_TAB": "settings"], largestText: true)
        allowNotificationsIfAsked()
        let entry = expect(app.buttons.labeled("What's New"))
        if !entry.isHittable {
            let containingEntry = app.scrollViews.containing(NSPredicate(format: "label BEGINSWITH %@", "What's New"))
            reveal(entry, in: containingEntry.firstMatch)
        }
        tap(entry)

        let notes = expect(app.scrollViews["whats-new-releases"])
        let heading = expect(notes.staticTexts["What's New"])
        let firstItem = expect(notes.staticTexts.matching(NSPredicate(
            format: "NOT (label BEGINSWITH %@ OR label BEGINSWITH %@)", "What's New", "Version ")).firstMatch)
        let done = expect(app.buttons["Done"])
        XCTAssertLessThanOrEqual(firstItem.frame.maxY, notes.frame.maxY)
        let initialTop = heading.frame.minY
        notes.swipeUp()
        XCTAssertLessThan(heading.frame.minY, initialTop)
        tap(done)
        expectGone(done)
    }

    /// Settings ▸ Feedback: Send Feedback, the source code and the App Store review, in that order.
    /// Contact Support and Request a Feature moved onto the Send Feedback screen.
    func testFeedbackSection() {
        launch(["BB_START_TAB": "settings"])
        expect(app.staticTexts["FEEDBACK"])
        XCTAssertFalse(app.staticTexts["HELP"].exists)
        let rows = ["Send Feedback", "Source Code on GitHub", "Rate on the App Store"].map { element(labeled: $0) }
        for row in rows { expect(row) }
        XCTAssertLessThan(rows[0].frame.minY, rows[1].frame.minY)
        XCTAssertLessThan(rows[1].frame.minY, rows[2].frame.minY)
        XCTAssertFalse(app.buttons.labeled("Contact Support").exists)
        XCTAssertFalse(app.buttons.labeled("Request a Feature").exists)
    }

    /// Get Help's Copy App Details confirms in the sheet, with nothing to undo. Signed in, so the
    /// button sits over the chat.
    func testGetHelpCopiesAppDetails() {
        launch(["BB_START_TAB": "settings", "BB_FEEDBACK_STUB": "signed-in"])
        openSendFeedback()
        XCTAssertFalse(app.buttons["Copy App Details"].exists, "Only in Get Help")
        tap(app.buttons.labeled("Get Help"))
        let sheet = expect(app.navigationBars["Get Help"])
        expect(app.webViews.staticTexts["Stub widget: chat"])
        tap(sheetButton("Copy App Details", in: "Get Help"))
        expect(app.staticTexts["App details copied"])
        XCTAssertFalse(app.buttons["Undo"].exists, "A confirmation has nothing to undo")
        tap(sheet.buttons["Close"])
        expectGone(sheet)
    }

    /// The footer credit for upstream Baby Buddy — a licence obligation, not decoration (#46).
    func testAcknowledgements() {
        launch(["BB_START_TAB": "settings"])
        tap(app.buttons["Acknowledgements"])
        let sheet = expect(app.navigationBars["Acknowledgements"])
        expect(app.staticTexts["Based on Baby Buddy"])
        expect(app.buttons.labeled("github.com/babybuddy/babybuddy"))
        attachScreen("settings-acknowledgements-default")
        tap(sheet.buttons["Done"])
        expectGone(sheet)
    }

    /// The Dashboard says how fresh its numbers are, and Settings decides when "fresh" runs out
    /// (#117). The demo pull stamps a sync, so the stamp is there from launch.
    func testFreshnessStampAndStaleAfter() {
        launch()
        expect(element(labeled: "Updated "))

        tap(tab("Settings"))
        expect(app.staticTexts["Stale after"])
        tap(app.buttons["30 min"]) // the row's menu, showing the default
        tap(app.buttons["15 min"])
        expect(app.buttons["15 min"])

        tap(app.buttons["15 min"])
        tap(app.buttons["Off"]) // never stale
        expect(app.buttons["Off"])

        tap(tab("Home"))
        expect(element(labeled: "Updated ")) // still stamped, just never stale
    }

    /// Settings ▸ Undo after logging turns the toast off (#115).
    func testUndoAfterLoggingOff() {
        launch(["BB_START_TAB": "settings"])
        let undo = app.switches["Undo after logging"]
        expect(undo)
        XCTAssertEqual(undo.value as? String, "1")
        toggle(undo, to: "0")

        tap(tab("Home"))
        openEditor("Diaper")
        let bar = expect(app.navigationBars["New Diaper Change"])
        tap(app.buttons["Save Diaper Change"])
        expectGone(bar)
        XCTAssertFalse(app.otherElements["Logged Diaper Change"].waitForExistence(timeout: 3))
    }

    /// At the largest text size a row's title grows with the text, and a value that doesn't fit
    /// beside it goes under it rather than truncating. The child's name and age get the card's
    /// width, under the photo.
    func testRowsStackAtTheLargestText() {
        launch(["BB_START_TAB": "settings", "BB_SEED_PENDING": "1"], largestText: true)
        let photo = expect(app.buttons["Child photo"])
        XCTAssertGreaterThan(expect(app.staticTexts["Maya"]).frame.minY, photo.frame.maxY - 1,
                             "The name should sit under the photo")

        let server = expect(app.staticTexts["Server"])
        XCTAssertGreaterThan(server.frame.height, 40, "The row title should grow with the text")
        XCTAssertGreaterThan(expect(app.staticTexts["demo.local"]).frame.minY, server.frame.maxY - 1,
                             "The server's address should sit under its title")
        let stale = expect(app.staticTexts["Stale after"])
        XCTAssertGreaterThan(expect(app.buttons["30 min"]).frame.minY, stale.frame.maxY - 1,
                             "The menu should sit under its title")
        let unit = expect(app.staticTexts["Temperature unit"])
        XCTAssertGreaterThan(expect(app.buttons["°F"]).frame.minY, unit.frame.maxY - 1,
                             "The unit control should sit under its title")
    }

    func testQuickLogConfirmationSetting() {
        launch(["BB_START_TAB": "settings"])
        let confirmation = app.switches["Quick log confirmation"]
        expectValue(confirmation, "1")
        toggle(confirmation, to: "0")
        tap(tab("Home"))
        tap(tab("Settings"))
        expectValue(confirmation, "0")
    }

    // MARK: Helpers

    private func openFeedingPreferences(title: String = "Feeding preferences") {
        let identifier = "feeding-preferences-settings"
        let link = app.buttons[identifier]
        reveal(link, in: app.scrollViews.containing(.button, identifier: identifier).firstMatch)
        tap(link)
        expect(app.navigationBars[title])
    }

    /// A tile in the icon grid. Each one is a button inside a button, so the query has to pick the
    /// outer one — and by index rather than with `firstMatch`, which caches the snapshot it
    /// resolved and would answer `isSelected` from before the grid drew.
    private func iconTile(_ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@", name)).element(boundBy: 0)
    }

    /// At the largest text the Settings sheets still open and close, with their headings and
    /// licence text scaled along with the rest.
    func testSheetsAtTheLargestText() {
        launch(["BB_START_TAB": "settings"], largestText: true)

        tap(app.buttons.labeled("What's New"))
        let done = expect(app.buttons["Done"]) // the Settings row reads "What's New" as well
        attachScreen("settings-whats-new")
        tap(done)
        expectGone(done)

        tap(app.buttons["Acknowledgements"])
        let sheet = expect(app.navigationBars["Acknowledgements"])
        expect(app.staticTexts["Based on Baby Buddy"])
        attachScreen("settings-acknowledgements")
        tap(sheet.buttons["Done"])
        expectGone(sheet)

        tap(app.buttons.labeled("Baby Buddy App Supporter"))
        expect(app.staticTexts["Support Baby Buddy Companion"])
        attachScreen("settings-supporter-sheet")
        reveal(app.buttons["Maybe later"], in: app.scrollViews.firstMatch)
        tap(app.buttons["Maybe later"])
        expectGone(app.staticTexts["Support Baby Buddy Companion"])
    }
}
