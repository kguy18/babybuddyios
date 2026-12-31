import XCTest

/// Settings ▸ Appearance ▸ Trends order puts the cards on Trends in the chosen order.
final class TrendsOrderTests: UITestCase {
    func testDraggedCardLeadsTrends() {
        launch()
        tap(tab("Settings"))
        tap(app.buttons.labeled("Appearance"))
        tap(app.buttons.labeled("Trends order"))
        expect(app.navigationBars["Trends Order"])

        // Onto the second row, not the first: held at the list's top edge, the Duo's list scrolled
        // past its top and the drop snapped back (PR #381).
        app.buttons["Reorder Growth"].press(forDuration: 0.5, thenDragTo: app.buttons["Reorder Daily rhythm"],
                                          withVelocity: .slow, thenHoldForDuration: 0.5)
        back(from: "Trends Order")

        tap(tab("Trends"))
        let growth = expect(app.staticTexts["GROWTH"])
        XCTAssertLessThan(growth.frame.minY, expect(app.staticTexts["Feedings"].firstMatch).frame.minY)
    }
}
