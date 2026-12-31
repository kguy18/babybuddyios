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
        // Temporary: on CI's iPhone Duo these taps are often ignored. Report which input flips them.
        var notes: [String] = []
        diagnoseToggle(app.switches["Tummy time"], to: "0", notes: &notes)
        diagnoseToggle(app.switches["Pumping"], to: "1", notes: &notes)
        if notes.contains(where: { $0.contains("tap inner: ignored") }) {
            XCTFail("Toggle diagnosis: " + notes.joined(separator: " | "))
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

    /// Temporary diagnosis for CI's iPhone Duo: tries a tap, then other inputs, and notes which
    /// one flipped the switch.
    private func diagnoseToggle(_ element: XCUIElement, to value: String, notes: inout [String]) {
        expect(element)
        let inner = element.switches.firstMatch
        var log = ["\(element.label) hittable outer=\(element.isHittable) inner=\(inner.exists && inner.isHittable)"]
        func flipped(_ how: String) -> Bool {
            let done = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: element)
            let ok = XCTWaiter().wait(for: [done], timeout: 4) == .completed
            log.append("\(how): \(ok ? "flipped" : "ignored")")
            return ok
        }
        defer { notes.append(log.joined(separator: ", ")) }
        inner.tap()
        if flipped("tap inner") { return }
        inner.tap()
        if flipped("tap inner again") { return }
        element.press(forDuration: 0.3)
        if flipped("press 0.3 s") { return }
        if value == "1" { element.swipeRight() } else { element.swipeLeft() }
        if flipped("swipe") { return }
        XCTFail("Toggle diagnosis, nothing flipped it: " + (notes + [log.joined(separator: ", ")]).joined(separator: " | "))
    }
}
