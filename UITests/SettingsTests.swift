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
        let amount = app.textFields["0"]
        tap(amount)
        amount.typeText("120")
        tap(bar.buttons["Save"])
        expectGone(bar)
        openEditor("Feeding")
        bar = expect(app.navigationBars["New Feeding"])
        XCTAssertTrue(app.buttons["Breast"].isSelected)
        XCTAssertEqual(expect(app.textFields["0"]).value as? String, "120")
        tap(app.buttons["Formula"])
        tap(bar.buttons["Cancel"])
        expectGone(bar)
        openEditor("Feeding")
        expect(app.navigationBars["New Feeding"])
        XCTAssertTrue(app.buttons["Breast"].isSelected, "Cancel must not replace remembered choices")
    }

    /// UI tests and demo mode never reach the App Store, so a restore must not be offered there.
    func testRestorePurchasesIsDisabledWithoutPurchases() {
        launch(["BB_START_TAB": "settings", "BB_SUPPORTER": "1"])
        tap(app.buttons.labeled("You're a Supporter"))
        XCTAssertFalse(expect(app.buttons["Restore Purchases"]).isEnabled)
    }

    // MARK: Helpers

    private func openFeedingPreferences(title: String = "Feeding preferences") {
        let identifier = "feeding-preferences-settings"
        let link = app.buttons[identifier]
        // Settings ▸ Logging, unless a test is already on it.
        if !link.waitForExistence(timeout: 2) { tap(app.buttons.labeled("Logging")) }
        reveal(link, in: app.scrollViews.containing(.button, identifier: identifier).firstMatch)
        tap(link)
        expect(app.navigationBars[title])
    }
}
