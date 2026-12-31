import XCTest

/// Settings ▸ Appearance ▸ Quick log picks the kinds in Home's + menu, and their order.
final class QuickLogMenuTests: UITestCase {
    func testChosenKindLeadsThePlusMenu() {
        launch()
        tap(tab("Settings"))
        tap(app.buttons.labeled("Appearance"))
        tap(app.buttons.labeled("Quick log, 5 on"))
        expect(app.navigationBars["Quick Log"])

        // Five are on, so the rest wait until one goes off.
        XCTAssertFalse(app.switches["Pumping"].isEnabled)
        toggle(app.switches["Tummy time"], to: "0")
        toggle(app.switches["Pumping"], to: "1")
        // Pumping went on last; drag it above Feeding.
        let handle = app.buttons["Reorder Pumping"]
        // Slow, with a hold before release: a fast drop on the Duo let the row snap back.
        handle.press(forDuration: 0.5, thenDragTo: app.buttons["Reorder Feeding"], withVelocity: .slow, thenHoldForDuration: 0.5)
        back(from: "Quick Log")
        expect(app.buttons.labeled("Quick log, 5 on"))

        tap(tab("Home"))
        tap(app.buttons["Add"])
        let pumping = expect(app.buttons["Pumping"])
        XCTAssertLessThan(pumping.frame.minY, expect(app.buttons["Feeding"]).frame.minY)
        XCTAssertFalse(app.buttons["Tummy time"].exists)
        tap(app.buttons["Close"])

        // Start timer can leave the menu only because each timed kind's editor starts one too.
        openEditor("Pumping")
        expect(app.buttons["Start timer instead"])
    }
}
