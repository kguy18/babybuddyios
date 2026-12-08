import XCTest
@testable import BabyBuddy

/// That the notes shipped in this build parse and cover the version being shipped.
final class ReleaseNotesTests: XCTestCase {
    /// Fails the day a release goes out with notes the card cannot show: the resource missing from
    /// the bundle, a mislabelled fence, or simply no block written for the new version.
    func testShippedNotesCoverTheCurrentVersion() throws {
        let version = ReleaseNotes.currentVersion
        XCTAssertFalse(version.isEmpty, "CFBundleShortVersionString is missing from the app bundle")

        let note = try XCTUnwrap(ReleaseNotes.note(for: version),
                                 "Docs/release-notes.md has no ```whatsnew block for \(version)")
        XCTAssertFalse(note.isEmpty)
        XCTAssertTrue(note.new.allSatisfy { !$0.title.isEmpty })
    }
}
