import XCTest

final class GrowthChartsTests: UITestCase {
    private func reveal(_ element: XCUIElement) {
        for _ in 0..<14 {
            if element.isHittable { return }
            app.swipeUp()
        }
        XCTAssertTrue(element.isHittable, "Growth element never became visible")
    }

    /// Turn on the WHO curves for a child, then read the measurements behind the weight chart.
    func testTurnOnWHOCurvesAndReadMeasurements() {
        launch(["BB_START_TAB": "trends", "BB_SEED_GROWTH": "1"])
        let settings = app.buttons["Growth settings"]
        reveal(settings)
        tap(settings)
        toggle(app.switches["Show WHO curves"], to: "1")
        tap(app.buttons["Choose"])
        tap(app.buttons["Boys"])
        back(from: "Growth settings")
        expect(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "(Boys)")).firstMatch)

        let weight = app.buttons["growth-details-weight"]
        reveal(weight)
        tap(weight)
        expect(app.navigationBars["Weight"])
        expect(app.staticTexts["5.3 kg"])
        expect(app.staticTexts["4.8 kg"])
    }
}
