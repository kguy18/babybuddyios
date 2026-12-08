import XCTest
import UIKit
@testable import BabyBuddy

/// Covers the part of the app-icon feature that *can* be tested without changing the Home Screen.
///
/// ``AppIconManager/select(_:)`` itself calls `UIApplication.setAlternateIconName`, which needs a
/// real app process and puts a system alert on screen, so the switch is verified by hand in the
/// simulator rather than here.
final class AppIconTests: XCTestCase {
    /// Each alternate must also be declared in the build settings, or `setAlternateIconName` throws
    /// at runtime for a name that looks perfectly valid in Swift. Xcode turns that list into
    /// `CFBundleAlternateIcons`, so the built Info.plist is where the two can be compared.
    func testEveryAlternateIsDeclaredInTheBundle() throws {
        let icons = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any])
        let alternates = try XCTUnwrap(icons["CFBundleAlternateIcons"] as? [String: Any])
        for option in AppIconOption.allCases {
            guard let name = option.alternateIconName else { continue }
            XCTAssertNotNil(alternates[name],
                            "\(name) is missing from ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES")
        }
        XCTAssertEqual(alternates.count, AppIconOption.allCases.count - 1,
                       "the build declares alternates that AppIconOption doesn't offer")
    }
}
