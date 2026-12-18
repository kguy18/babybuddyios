import XCTest

/// Settings ▸ Send Feedback and signing in to the feedback site. A class apart from SettingsTests
/// so each CI shard stays short enough for the iPhone Duo lane's 30 minutes.
///
/// The stub (`BB_FEEDBACK_STUB`) stands in for Quackback: any email gets a code except one
/// starting `busy@`, which hits the rate limit; the code `000000` and the password `wrong` are
/// refused; anything else signs in. Its widget is signed in when the app holds the session the
/// sign-in wrote, so these tests cover the hand-off too. The stub keeps that session in memory;
/// `FeedbackAccountTests.testSignInSurvivesARelaunchThroughWebKitsCookieStore` is the one test on
/// WebKit's cookie store.
final class FeedbackTests: UITestCase {
    /// Signed out, Get Help shows the sign-in in place of the chat, with Get Help's reason, and
    /// a code lands in the chat.
    func testGetHelpSignsInWithACodeAndOpensTheChat() {
        openGetHelpSignedOut()
        let sheet = app.navigationBars["Get Help"]
        expect(app.staticTexts["Sign in with your email so I can reply to you."])
        XCTAssertFalse(sheet.buttons["Sign In"].exists, "The sign-in is already on screen")
        XCTAssertFalse(app.buttons["Send Code"].isEnabled, "No email yet")

        signInWithCode()
        expect(app.webViews.staticTexts["Stub widget: chat"], timeout: 30)
        XCTAssertFalse(app.staticTexts["Sign in with your email so I can reply to you."].exists)
        tap(sheet.buttons["Close"])
        expectGone(sheet)
        expect(app.buttons.labeled("Feedback Account"))
    }

    /// The widget's own sign-in link opens the native sign-in. A wrong password shows its error, "Use
    /// an email code instead" goes back, and the right one lands on the board signed in.
    func testPasswordSignIn() {
        launch(["BB_START_TAB": "settings", "BB_FEEDBACK_STUB": "signed-out"])
        openSendFeedback()
        tap(app.buttons.labeled("Request a Feature"))
        let board = expect(app.navigationBars["Request a Feature"])
        // The stub page can take a while to render on CI's iPhone Duo: once it failed twice in a row
        // with the sheet's spinner still up after the default 10 s.
        expect(app.webViews.staticTexts["Stub widget: new-post"], timeout: 30)
        tap(app.webViews.links["Sign in to post"])
        tap(app.buttons["Use a password instead"])
        tap(app.textFields["Email"])
        app.textFields["Email"].typeText("parent@example.com")
        let password = app.secureTextFields["Password"]
        tap(password)
        password.typeText("wrong\n")
        expect(app.staticTexts["That email and password don't match."])
        XCTAssertTrue(app.buttons["Forgot password?"].exists)

        tap(app.buttons["Use an email code instead"])
        expect(app.buttons["Send Code"])
        XCTAssertFalse(app.secureTextFields["Password"].exists)

        tap(app.buttons["Use a password instead"])
        tap(password)
        password.typeText("correct horse\n")
        expect(app.webViews.staticTexts["Stub widget: new-post"], timeout: 30)
        XCTAssertFalse(board.buttons["Sign In"].exists, "Signed in now")
    }

}

/// Ways into the feedback sheets that FeedbackTests and FeedbackAccountTests share.
extension UITestCase {
    func openGetHelpSignedOut(largestText: Bool = false) {
        launch(["BB_START_TAB": "settings", "BB_FEEDBACK_STUB": "signed-out"], largestText: largestText)
        openSendFeedback()
        tap(app.buttons.labeled("Get Help"))
        expect(app.navigationBars["Get Help"])
        // The sign-in shows once WebKit has loaded the stub page, which can take over 10 s on CI's Duo.
        expect(app.textFields["Email"], timeout: widgetTimeout)
    }

    func enterEmailAndSendCode() {
        tap(app.textFields["Email"])
        app.textFields["Email"].typeText("parent@example.com")
        tap(app.buttons["Send Code"])
        expect(app.staticTexts["Enter the 6-digit code we sent to parent@example.com."])
    }

    /// Email, Send Code, then a code that the field submits on its sixth digit.
    func signInWithCode() {
        enterEmailAndSendCode()
        tap(app.textFields["Code"])
        app.textFields["Code"].typeText("123456")
    }

    /// How long the Feedback Account row can take to show when the stub keeps its session in
    /// WebKit's cookie store (`BB_FEEDBACK_COOKIE_STORE=1`): the store's first read after launch
    /// took from 8 to over 40 seconds in a full local run, and over a minute on a cold iPhone Duo
    /// simulator in CI. Every other stubbed launch keeps the session in memory, and the row shows
    /// at once.
    var cookieStoreTimeout: TimeInterval { 120 }

    /// How long a feedback sheet's first page can take to show under the stub. Nothing waits on a
    /// server, but WebKit starts its first page of the launch then, which took 5 seconds on a cold
    /// iPhone Duo simulator locally and over 8 in CI.
    var widgetTimeout: TimeInterval { 30 }

    /// Send Feedback ▸ Feedback Account, from its row.
    func openFeedbackAccount() {
        tap(app.buttons.labeled("Feedback Account"))
        expect(app.navigationBars["Feedback Account"])
    }
}
