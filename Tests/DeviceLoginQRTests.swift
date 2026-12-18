import XCTest
@testable import BabyBuddy

final class DeviceLoginQRTests: XCTestCase {
    func testParsesValidPayload() {
        let raw = #"BABYBUDDY-LOGIN:{"url":"https://baby.example.com/","api_key":"abc123","session_cookies":{}}"#
        let creds = DeviceLoginQR.parse(raw)
        XCTAssertEqual(creds?.serverURL, "https://baby.example.com/")
        XCTAssertEqual(creds?.token, "abc123")
    }

    func testRejectsMissingPrefix() {
        let raw = #"{"url":"https://b.net","api_key":"tok"}"#
        XCTAssertNil(DeviceLoginQR.parse(raw))
    }

    func testRejectsEmptyToken() {
        let raw = #"BABYBUDDY-LOGIN:{"url":"https://b.net","api_key":""}"#
        XCTAssertNil(DeviceLoginQR.parse(raw))
    }
}
