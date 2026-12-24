import XCTest

/// Settings ▸ Appearance ▸ Today tiles picks the tiles under TODAY on Home (#188).
final class TodayTilesTests: UITestCase {
    /// A Home tile by kind. Latest repeats the tiles' labels, so tiles carry an identifier.
    private func tile(_ kind: String) -> XCUIElement {
        app.descendants(matching: .any)["today-\(kind)"]
    }

    func testChosenTilesShowOnHome() {
        launch()
        expect(tile("tummyTime"))
        XCTAssertFalse(tile("pumping").exists)

        tap(tab("Settings"))
        tap(app.buttons.labeled("Appearance"))
        tap(app.buttons.labeled("Today tiles, 4 on"))
        expect(app.navigationBars["Today Tiles"])
        toggle(app.switches["Pumping"], to: "1")
        toggle(app.switches["Tummy time"], to: "0")
        back(from: "Today Tiles")
        expect(app.buttons.labeled("Today tiles, 4 on"))

        tap(tab("Home"))
        XCTAssertTrue(expect(tile("pumping")).label.hasPrefix("Pumping, "))
        XCTAssertFalse(tile("tummyTime").exists)
        expect(tile("feeding"))
    }
}
