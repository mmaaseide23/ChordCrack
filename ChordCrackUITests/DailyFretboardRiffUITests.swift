import XCTest

final class DailyFretboardRiffUITests: XCTestCase {
    @MainActor func testFeaturedHomeOpensVisualSixGuessRiffAndPlays() {
        let app = XCUIApplication()
        app.launchArguments = ["--design-demo"]
        app.launch()
        XCTAssertTrue(app.buttons["home.daily-riff"].waitForExistence(timeout: 8))
        app.buttons["home.daily-riff"].tap()
        XCTAssertTrue(app.staticTexts["fretboard.attempt"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["fretboard.attempt"].label, "Guess 1 of 6")
        XCTAssertTrue(app.buttons["fretboard.listen"].exists)
        XCTAssertFalse(app.buttons["fretboard.guess.A"].isEnabled)
        let initial = XCTAttachment(screenshot: app.screenshot()); initial.name = "daily-riff-fretboard"; initial.lifetime = .keepAlways; add(initial)
        app.buttons["fretboard.listen"].tap()
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: app.buttons["fretboard.guess.A"])
        waitForExpectations(timeout: 20)
        if !app.buttons["fretboard.guess.A"].isHittable { app.swipeUp() }
        app.buttons["fretboard.guess.A"].tap()
        let outcome = app.staticTexts["fretboard.attempt"].label
        XCTAssertTrue(outcome == "Guess 2 of 6" || outcome == "Solved in 1 of 6")
    }
    @MainActor func testFifthGuessShowsFretboardClue() {
        let app = XCUIApplication()
        app.launchArguments = ["--design-demo", "--daily-fretboard-hint"]
        app.launch()
        app.buttons["home.daily-riff"].tap()
        XCTAssertEqual(app.staticTexts["fretboard.attempt"].label, "Guess 5 of 6")
        XCTAssertTrue(app.staticTexts["fretboard.hint"].label.contains("fret numbers"))
        let screenshot = XCTAttachment(screenshot: app.screenshot()); screenshot.name = "daily-riff-fretboard-clue"; screenshot.lifetime = .keepAlways; add(screenshot)
    }
}
