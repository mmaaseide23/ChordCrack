import XCTest

final class FirstLaunchUITests: XCTestCase {
    @MainActor func testFirstLaunchAndSignInAfterRestart() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["Create Your Account"].waitForExistence(timeout: 15))
        XCTAssertEqual(app.buttons["Accept Terms of Service"].value as? String, "Unchecked")
        XCTAssertEqual(app.buttons["Accept Privacy Policy"].value as? String, "Unchecked")
        XCTAssertFalse(app.buttons["Create Account"].isEnabled)
        let signIn = app.buttons["Already have an account? Sign In"]
        if !signIn.isHittable { app.swipeUp() }
        signIn.tap()
        XCTAssertTrue(app.staticTexts["Welcome back"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Sign In"].isEnabled)
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["Create Your Account"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Create Account"].isEnabled)
    }
}
