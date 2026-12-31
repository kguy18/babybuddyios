import XCTest

/// Settings ▸ Appearance ▸ Quick log picks the kinds in Home's + menu, and their order.
final class QuickLogMenuTests: UITestCase {
    func testChosenKindLeadsThePlusMenu() {
        launch()
        tap(tab("Settings"))
        tap(app.buttons.labeled("Appearance"))
        tap(app.buttons.labeled("Quick log, 5 on"))
        let opened = Date()
        expect(app.navigationBars["Quick Log"])

        // Five are on, so the rest wait until one goes off.
        XCTAssertFalse(app.switches["Pumping"].isEnabled)
        // Temporary (PR #381): on CI's iPhone Duo this screen can ignore taps on its switches for
        // many seconds after it opens. Tap until one takes, noting when, and whether the list
        // scrolls while the switch ignores taps.
        probeSwitch(app.switches["Tummy time"], to: "0", since: opened)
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

    /// Temporary diagnosis for CI's iPhone Duo: taps the switch's center every few seconds for up
    /// to a minute. After each ignored tap, swipes the list up and back and notes whether it
    /// moved. Fails with the log if any tap was ignored.
    private func probeSwitch(_ element: XCUIElement, to value: String, since opened: Date) {
        expect(element)
        let inner = element.switches.firstMatch.exists ? element.switches.firstMatch : element
        let list = app.collectionViews.firstMatch
        let top = app.switches["Start timer"]
        var log: [String] = []
        var ignored = false
        for _ in 0..<12 {
            let at = String(format: "%.1f s", Date().timeIntervalSince(opened))
            inner.tap()
            let done = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: element)
            if XCTWaiter().wait(for: [done], timeout: 3) == .completed {
                log.append("tap at \(at): flipped")
                break
            }
            ignored = true
            let before = top.frame.minY
            list.swipeUp(velocity: .slow)
            let after = top.exists ? top.frame.minY : -1
            list.swipeDown(velocity: .slow)
            log.append("tap at \(at): ignored, list \(before == after ? "didn't scroll" : "scrolled")")
        }
        if ignored { XCTFail("Switch probe: " + log.joined(separator: " | ")) }
    }
}
