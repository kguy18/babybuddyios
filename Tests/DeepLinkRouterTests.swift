import XCTest
@testable import BabyBuddy

@MainActor
final class DeepLinkRouterTests: XCTestCase {
    /// The Active Timer widget builds `babybuddy://convert/<localID>/<kindRaw>` for feeding/
    /// pumping Stop; the router must parse it back into a convert target.
    func testConvertLinkParsesTimerAndKind() {
        let router = DeepLinkRouter()
        let id = UUID()
        XCTAssertTrue(router.handle(URL(string: "babybuddy://convert/\(id.uuidString)/feeding")!))
        XCTAssertEqual(router.convertTarget, .init(localID: id, kind: .feeding))
    }

    /// Stop on a widget for an untyped timer; a body tap (`timer/`) must not stop it.
    func testStopLinkParsesLocalID() {
        let router = DeepLinkRouter()
        let id = UUID()
        XCTAssertTrue(router.handle(URL(string: "babybuddy://stop/\(id.uuidString)")!))
        XCTAssertEqual(router.stopTimerLocalID, id)
        XCTAssertNil(router.openTimerLocalID)
    }

    /// A tapped medication reminder links `babybuddy://dose/<localID>` to log the next dose.
    func testDoseLinkParsesLocalID() {
        let router = DeepLinkRouter()
        let id = UUID()
        XCTAssertTrue(router.handle(URL(string: "babybuddy://dose/\(id.uuidString)")!))
        XCTAssertEqual(router.repeatDoseLocalID, id)
    }
}
