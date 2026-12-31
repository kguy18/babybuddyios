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
        // Temporary (PR #381): on CI's iPhone Duo, taps on these switches are often lost. Flip each
        // a few times, trying the center first and then other points, and report what took.
        var notes: [String] = []
        for value in ["0", "1", "0"] { diagnoseFlip(app.switches["Tummy time"], to: value, notes: &notes) }
        for value in ["1", "0", "1"] { diagnoseFlip(app.switches["Pumping"], to: value, notes: &notes) }
        if notes.contains(where: { $0.contains("center: ignored") }) {
            XCTFail("Switch diagnosis: " + notes.joined(separator: " | "))
        }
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

    /// Temporary diagnosis for CI's iPhone Duo: taps the switch's center, then a point inside the
    /// track near its left end, then the frame's corner outside the rounded track, then the center
    /// again, until it reads `value`, and notes which tap took.
    private func diagnoseFlip(_ element: XCUIElement, to value: String, notes: inout [String]) {
        expect(element)
        let inner = element.switches.firstMatch.exists ? element.switches.firstMatch : element
        let points: [(String, XCUICoordinate)] = [
            ("center", inner.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))),
            ("left end", inner.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))),
            ("corner", element.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 1, dy: 1))),
            ("center again", inner.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))),
        ]
        var log = ["\(element.label) to \(value)"]
        defer { notes.append(log.joined(separator: ", ")) }
        for (name, point) in points {
            point.tap()
            let done = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: element)
            let took = XCTWaiter().wait(for: [done], timeout: 3) == .completed
            log.append("\(name): \(took ? "flipped" : "ignored")")
            if took { return }
        }
        XCTFail("Switch diagnosis, nothing flipped it: " + (notes + [log.joined(separator: ", ")]).joined(separator: " | "))
    }
}
