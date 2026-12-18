import XCTest
@testable import BabyBuddy

@MainActor
final class ServerURLNormalizationTests: XCTestCase {
    private func norm(_ s: String) -> String { AppSession.normalizedServerURLString(s) }

    func testAddsSchemeToBareHost() {
        XCTAssertEqual(norm("baby.example.com"), "https://baby.example.com")
    }

    func testUpgradeIsCaseInsensitiveAndKeepsPathPortQuery() {
        XCTAssertEqual(norm("HTTP://Baby.Example.com:8000/sub/"), "https://Baby.Example.com:8000/sub/")
    }
}
