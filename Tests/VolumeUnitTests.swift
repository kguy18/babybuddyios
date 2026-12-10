import XCTest
@testable import BabyBuddy

final class VolumeUnitTests: XCTestCase {
    /// The stored number is shown as is; only the label follows the setting.
    func testAmountKeepsTheNumberAndTakesTheUnitsLabel() {
        XCTAssertEqual(VolumeUnit.ml.format(90), "90 ml")
        XCTAssertEqual(VolumeUnit.oz.format(90), "90 oz")
        XCTAssertEqual(EntityFormatting.formatAmount(4.5, unit: .oz), "4.5 oz")
    }

    func testAtMostOneDecimalAndNoTrailingZero() {
        XCTAssertEqual(VolumeUnit.oz.format(3.0), "3 oz")
        XCTAssertEqual(VolumeUnit.oz.format(3.04), "3 oz")
        XCTAssertEqual(VolumeUnit.oz.format(2.26), "2.3 oz")
        XCTAssertEqual(VolumeUnit.ml.format(1250), "1250 ml")
    }

    /// Amounts logged before the setting existed are millilitres, whatever the region.
    func testDefaultsToMillilitersWhenNothingIsPicked() {
        let saved = SharedDefaults.suite.object(forKey: VolumeUnit.key)
        defer { SharedDefaults.suite.set(saved, forKey: VolumeUnit.key) }
        SharedDefaults.suite.removeObject(forKey: VolumeUnit.key)
        XCTAssertEqual(VolumeUnit.current, .ml)
        SharedDefaults.suite.set("oz", forKey: VolumeUnit.key)
        XCTAssertEqual(VolumeUnit.current, .oz)
    }
}
