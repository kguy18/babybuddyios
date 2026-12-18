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

    /// 5 ml keeps today's step; ounces start at 0.5, and quarter steps land on clean values.
    func testAmountStepDefaultsPerUnitAndStaysClean() {
        let saved = VolumeUnit.allCases.map { SharedDefaults.suite.object(forKey: $0.stepKey) }
        defer { for (unit, value) in zip(VolumeUnit.allCases, saved) { SharedDefaults.suite.set(value, forKey: unit.stepKey) } }
        for unit in VolumeUnit.allCases { SharedDefaults.suite.removeObject(forKey: unit.stepKey) }
        XCTAssertEqual(VolumeUnit.ml.step, 5)
        XCTAssertEqual(VolumeUnit.oz.step, 0.5)

        SharedDefaults.suite.set(0.25, forKey: VolumeUnit.oz.stepKey)
        var value = 0.1
        for _ in 0..<12 { value = VolumeUnit.oz.stepped(value, up: true) }
        XCTAssertEqual(value, 3.1)
        XCTAssertEqual(VolumeUnit.oz.stepped(0.1, up: false), 0)
        XCTAssertEqual(VolumeUnit.oz.stepLabel(0.25), "0.25 oz")
    }
}
