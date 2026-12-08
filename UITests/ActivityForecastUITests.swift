import XCTest

/// Estimates on the Today tiles (a footer on the Feedings, Sleep, and Diapers tiles) and in What's
/// next below them, off by default.
/// `BB_SEED_FORECAST=1` turns them on and seeds a routine that makes all three ready at any hour.
final class ActivityForecastUITests: UITestCase {
    private func tile(_ kind: String) -> XCUIElement {
        app.descendants(matching: .any)["today-\(kind)"]
    }

    private func expectLabel(of element: XCUIElement, contains text: String, line: UInt = #line) {
        expect(element, line: line)
        expect(element, matching: NSPredicate(format: "label CONTAINS %@", text), timeout: 10,
               describedAs: "to mention \(text)", line: line)
    }

    func testChildSwitchDoesNotReuseEstimates() {
        launch(["BB_SEED_FORECAST": "1", "BB_SEED_SECOND_CHILD": "1"])
        expectLabel(of: tile("feeding"), contains: ", next around ")
        // A tap can land before the avatar's menu is ready; once in a suite run it opened nothing.
        // An open menu covers the avatar, so a slow one isn't tapped again.
        let avatar = app.buttons.labeled("Current child, Maya")
        let leo = app.buttons.labeled("Leo")
        tap(avatar)
        if !leo.waitForExistence(timeout: 3), avatar.isHittable { avatar.tap() }
        tap(leo)
        expect(app.buttons.labeled("Current child, Leo"))
        XCTAssertFalse(expect(tile("feeding")).label.contains("around"))
    }
}
