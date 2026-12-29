import XCTest

/// Settings ▸ Appearance ▸ Quick log picks the kinds in Home's + menu, and their order.
final class QuickLogMenuTests: UITestCase {
    func testChosenKindLeadsThePlusMenu() {
        launch()
        tap(tab("Settings"))
        tap(app.buttons.labeled("Appearance"))
        tap(app.buttons.labeled("Quick log, 4 on"))
        expect(app.navigationBars["Quick Log"])

        // Four are on, so the rest wait until one goes off.
        XCTAssertFalse(app.switches["Pumping"].isEnabled)
        toggle(app.switches["Tummy time"], to: "0")
        toggle(app.switches["Pumping"], to: "1")
        // Pumping went on last; drag it to the top.
        let handle = app.buttons["Reorder Pumping"]
        handle.press(forDuration: 0.5, thenDragTo: app.buttons["Reorder Feeding"])
        back(from: "Quick Log")
        expect(app.buttons.labeled("Quick log, 4 on"))

        tap(tab("Home"))
        tap(app.buttons["Add"])
        let pumping = expect(app.buttons["Pumping"])
        XCTAssertLessThan(pumping.frame.minY, expect(app.buttons["Feeding"]).frame.minY)
        XCTAssertFalse(app.buttons["Tummy time"].exists)
        tap(pumping)
        expect(app.navigationBars["New Pumping"])
    }
}
