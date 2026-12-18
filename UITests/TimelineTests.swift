import XCTest

/// Finding and changing history on the Timeline tab. Repeat and its undo live in LoggingTests.
final class TimelineTests: UITestCase {
    // #18
    func testSearchAndFilters() {
        launch(["BB_START_TAB": "timeline"])
        let feedings = elements("label BEGINSWITH 'Feeding, '")
        let changes = elements("label BEGINSWITH 'Diaper Change, '")
        expect(feedings.firstMatch)

        let search = app.searchFields.firstMatch
        tap(search)
        search.typeText("garden") // the seeded note's text
        expect(element(labeled: "Note, Looking out at the garden."))
        XCTAssertEqual(feedings.count, 0)

        tap(search.buttons["Clear text"])
        search.typeText("zzqx")
        expect(app.staticTexts["No Results"])
        tap(app.buttons["Clear Search & Filters"])
        expect(feedings.firstMatch)
        tap(app.navigationBars["Timeline"].buttons["Close"]) // an active search hides the toolbar

        tap(app.buttons["Filters"])
        let filters = expect(app.navigationBars["Filters"])
        tap(app.buttons.labeled("Type"))
        tap(app.buttons["Feeding"])
        tap(filters.buttons["Done"])
        expectGone(filters)
        expect(feedings.firstMatch)
        XCTAssertEqual(changes.count, 0, "Only feedings should pass the type filter")

        tap(app.buttons["Filters"])
        tap(app.buttons["Clear Filters"])
        tap(app.navigationBars["Filters"].buttons["Done"])
        expect(changes.firstMatch)
    }

    func testEmptySearchOffersToSearchOlderActivity() {
        launch(["BB_START_TAB": "timeline", "BB_DEMO_SPARSE_HISTORY": "1"])
        let search = app.searchFields.firstMatch
        tap(search)
        search.typeText("travel") // The oldest seeded record is outside the first two chunks.

        let noResults = expect(app.staticTexts["No Results"])
        let keyboard = expect(app.keyboards.firstMatch)
        let searchOlder = expect(app.buttons["Search older activity"])
        let match = elements("label BEGINSWITH 'Diaper Change, ' AND label CONTAINS 'tags: travel'").firstMatch
        XCTAssertFalse(match.exists)

        revealTimelineSearchAction(searchOlder, above: keyboard)
        searchOlder.tap()
        let searchAll = expect(app.buttons["Search all older activity"])
        XCTAssertFalse(match.exists)
        XCTAssertTrue(keyboard.exists)
        revealTimelineSearchAction(searchAll, above: keyboard)
        searchAll.tap()

        expect(match)
        expectGone(noResults)
    }

    // #12
    func testSwipeToEditAndDelete() {
        launch(["BB_START_TAB": "timeline"])
        let row = elements("label BEGINSWITH 'Feeding, ' AND label CONTAINS 'tags: hungry, night'").firstMatch

        // A short drag shows the actions; a full swipe would run Delete.
        expect(row).coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: row.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.5)))
        tap(app.buttons["Edit"])
        let editor = expect(app.navigationBars["Edit Feeding"])
        tap(editor.buttons["Cancel"])
        expectGone(editor)

        // Delete asks nothing: the row just goes.
        expect(row).swipeLeft()
        let delete = app.buttons["Delete"]
        if delete.waitForExistence(timeout: 2) { delete.tap() } // unless the full swipe ran it
        expectGone(row)
    }

    func revealTimelineSearchAction(_ action: XCUIElement, above keyboard: XCUIElement) {
        let results = app.scrollViews.containing(.button, identifier: action.label).firstMatch
        let resultsTop = expect(results).frame.minY
        // On iPhone Duo the keyboard's frame leaves out its 44-point suggestions bar.
        let keyboardTop = keyboard.frame.minY - (hasRail ? 44 : 0)
        func shows() -> Bool { action.frame.minY >= resultsTop && action.frame.minY + 30 <= keyboardTop }
        for _ in 0..<8 where !shows() {
            // From the top of the results: a swipe starts at their centre, which the keyboard
            // covers on iPhone Duo.
            let from = results.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0))
                .withOffset(CGVector(dx: 0, dy: 20))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -50)),
                       withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        XCTAssertTrue(keyboard.exists, "The keyboard should stay open while scrolling")
        XCTAssertTrue(shows(), "\(action.label) should scroll above the keyboard")
    }
}

extension UITestCase {
}
