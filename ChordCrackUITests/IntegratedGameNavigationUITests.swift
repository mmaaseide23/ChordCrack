import XCTest

/// One process crosses the merged presentation boundaries. Ear/jam audio uses
/// the silent test player; Daily Riff is advanced with Skip, never Listen.
final class IntegratedGameNavigationUITests: XCTestCase {
    @MainActor override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    @MainActor func testSameLaunchDailyRiffEarAndJamNavigation() {
        checkNavigation(largeText: false)
    }

    @MainActor func testSameLaunchDailyRiffEarAndJamNavigationLargestText() {
        checkNavigation(largeText: true)
    }

    @MainActor private func tapContent(_ id: String, in app: XCUIApplication) {
        let button = app.buttons[id]
        let viewport = CGRect(x: app.frame.minX, y: app.frame.minY + 110,
                              width: app.frame.width, height: app.frame.height - 150)
        for _ in 0..<40 {
            let visible = button.frame.intersection(viewport)
            // Text-style actions such as Skip have frames shorter than 44pt.
            // Require the whole short action, or 44pt of a larger card, visible.
            if button.exists && button.isHittable && visible.height >= min(44, button.frame.height) && visible.height > 0 {
                button.coordinate(withNormalizedOffset: CGVector(
                    dx: 0.5, dy: (visible.midY - button.frame.minY) / button.frame.height)).tap()
                return
            }
            let above = button.exists && button.frame.midY < viewport.minY
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: above ? 0.50 : 0.65))
            let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: above ? 0.65 : 0.50))
            from.press(forDuration: 0.05, thenDragTo: to)
        }
        XCTFail("Could not reveal \(id)\n\(app.debugDescription)")
    }

    @MainActor private func backToEarHub(_ app: XCUIApplication) {
        // Matches the existing PlayByEar suite: the first navigation-bar button
        // is the system Back button, while Pause is trailing.
        let back = app.navigationBars.buttons.element(boundBy: 0)
        XCTAssertTrue(back.waitForExistence(timeout: 3))
        back.tap()
        XCTAssertTrue(app.buttons["ear.close"].waitForExistence(timeout: 4))
    }

    @MainActor private func checkNavigation(largeText: Bool) {
        let app = XCUIApplication()
        app.launchArguments = ["--design-demo", "--ear-silent-preview"]
        if largeText {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        }
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.buttons["home.daily-riff"].waitForExistence(timeout: 8))
        tapContent("home.daily-riff", in: app)
        XCTAssertTrue(app.buttons["riff.close"].waitForExistence(timeout: 5))
        tapContent("riff.skip", in: app)
        XCTAssertTrue(app.staticTexts["riff.feedback"].waitForExistence(timeout: 3))
        app.buttons["riff.close"].tap()

        tapContent("home.play-by-ear", in: app)
        XCTAssertTrue(app.buttons["ear.open-path"].waitForExistence(timeout: 4))
        tapContent("ear.open-path", in: app)
        tapContent("ear.listen", in: app)
        let root = app.buttons["ear.root.G"]
        XCTAssertTrue(root.waitForExistence(timeout: 6))
        let rootReady = expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: root)
        wait(for: [rootReady], timeout: 8)
        tapContent("ear.root.G", in: app)
        backToEarHub(app)

        tapContent("ear.open-jam", in: app)
        tapContent("jam.mode.ear", in: app)
        tapContent("jam.start", in: app)
        let answer = app.buttons["jam.answer.A7"]
        XCTAssertTrue(answer.waitForExistence(timeout: 6))
        let jamReady = expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: answer)
        wait(for: [jamReady], timeout: 8)
        tapContent("jam.answer.A7", in: app)
        // Exit while the jam is active, exercising disappearance cleanup.
        backToEarHub(app)
        app.buttons["ear.close"].tap()

        tapContent("home.daily-riff", in: app)
        XCTAssertTrue(app.staticTexts["riff.feedback"].waitForExistence(timeout: 4),
                      "Daily Riff progress must survive visiting both ear modes")
        tapContent("riff.next", in: app)
        for (number, name) in [(2, "Match"), (3, "Switch"), (4, "Compare"), (5, "Find")] {
            XCTAssertEqual(app.staticTexts["riff.round"].label, "Puzzle \(number) of 5 · \(name)")
            XCTAssertFalse(app.staticTexts["Riff recall"].exists)
            tapContent("riff.skip", in: app)
            tapContent("riff.next", in: app)
        }
        XCTAssertTrue(app.buttons["riff.share"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["riff.score"].label, "0 of 5 correct")
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = largeText ? "integrated-navigation-AX5" : "integrated-navigation"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
