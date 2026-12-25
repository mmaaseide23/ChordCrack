import XCTest

/// Most journeys remain silent; the explicit real-playback regression exercises
/// actual AVAudioPlayer and AVAudioSession in a local preview without accounts.
final class DailyRiffUITests: XCTestCase {
    @MainActor override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    @MainActor private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<40 {
            if element.exists && element.isHittable && element.frame.midY < app.frame.maxY - 70 && element.frame.midY > 100 { return }
            // Short drags avoid repeatedly overshooting small captions such as
            // the community fixture label with full-screen inertial swipes.
            let above = element.exists && element.frame.midY < 100
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: above ? 0.50 : 0.65))
            let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: above ? 0.65 : 0.50))
            from.press(forDuration: 0.05, thenDragTo: to)
        }
        XCTFail("Could not reveal \(element), frame \(element.frame)\n\(app.debugDescription)")
    }
    @MainActor private func tap(_ id: String, in app: XCUIApplication) {
        let button = app.buttons[id]
        reveal(button, in: app); button.tap()
    }
    @MainActor private func attach(_ name: String, _ app: XCUIApplication) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = name; image.lifetime = .keepAlways; add(image)
    }
    @MainActor private func assertFitsWidth(_ element: XCUIElement, in app: XCUIApplication) {
        XCTAssertGreaterThanOrEqual(element.frame.minX, app.frame.minX, "Content overflows the left edge")
        XCTAssertLessThanOrEqual(element.frame.maxX, app.frame.maxX, "Content overflows the right edge")
    }
    @MainActor private func open(largeText: Bool = false, recap: Bool = false, community: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--design-demo"]
        if largeText { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
        if recap { app.launchArguments += ["--daily-riff-recap"] }
        if let community { app.launchArguments += [community] }
        app.launch()
        XCTAssertTrue(app.buttons["home.daily-listening"].waitForExistence(timeout: 8))
        attach(largeText ? "riff-home-AX5" : "riff-home", app)
        tap("home.daily-listening", in: app)
        XCTAssertTrue(app.buttons["riff.close"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Riff recall"].exists)
        return app
    }

    @MainActor func testSilentJourneyResumeAndShare() { checkJourney(largeText: false) }
    @MainActor func testLargeTextSilentJourney() { checkJourney(largeText: true) }

    @MainActor private func checkJourney(largeText: Bool) {
        let app = open(largeText: largeText)
        let suffix = largeText ? "-AX5" : ""
        XCTAssertFalse(app.buttons["riff.answer.0"].isEnabled)
        attach("riff-quality" + suffix, app)
        tap("riff.skip", in: app)
        XCTAssertTrue(app.staticTexts["riff.feedback"].waitForExistence(timeout: 3))
        app.buttons["riff.close"].tap()
        tap("home.daily-listening", in: app)
        XCTAssertTrue(app.staticTexts["riff.feedback"].waitForExistence(timeout: 3))
        attach("riff-feedback" + suffix, app)
        tap("riff.next", in: app)
        XCTAssertEqual(app.staticTexts["riff.round"].label, "Puzzle 2 of 5 · Match")
        XCTAssertFalse(app.buttons["riff.answer.0"].isEnabled)
        XCTAssertTrue(app.buttons["riff.reference.0"].exists)
        attach("riff-match" + suffix, app)
        XCUIDevice.shared.press(.home); app.activate()
        XCTAssertTrue(app.buttons["riff.resume"].waitForExistence(timeout: 5))
        tap("riff.resume", in: app)
        XCTAssertFalse(app.buttons["riff.answer.0"].isEnabled)
        tap("riff.skip", in: app); tap("riff.next", in: app)
        XCTAssertEqual(app.staticTexts["riff.round"].label, "Puzzle 3 of 5 · Switch")
        attach("riff-switch" + suffix, app)
        tap("riff.skip", in: app); tap("riff.next", in: app)
        for (number, name) in [(4, "Compare"), (5, "Find")] {
            XCTAssertEqual(app.staticTexts["riff.round"].label, "Puzzle \(number) of 5 · \(name)")
            XCTAssertFalse(app.buttons["riff.answer.0"].isEnabled)
            attach("riff-\(name)" + suffix, app)
            tap("riff.skip", in: app); tap("riff.next", in: app)
        }
        XCTAssertTrue(app.buttons["riff.share"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["riff.score"].label, "0 of 5 correct")
        assertFitsWidth(app.staticTexts["riff.date"], in: app)
        assertFitsWidth(app.staticTexts["riff.score"], in: app)
        assertFitsWidth(app.buttons["riff.share"], in: app)
        XCTAssertTrue(app.staticTexts["riff.community.unavailable"].exists)
        XCTAssertFalse(app.staticTexts["riff.community.sample"].exists)
        attach("riff-recap" + suffix, app)
        app.buttons["riff.close"].tap()
        tap("home.daily-listening", in: app)
        XCTAssertTrue(app.buttons["riff.share"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["riff.listen"].exists)
        tap("riff.share", in: app)
        XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.cells["Copy"].exists)
        attach("riff-share-sheet" + suffix, app)
        if app.buttons["header.closeButton"].exists {
            app.buttons["header.closeButton"].tap()
        } else {
            // iPad presents a popover with an outside dismissal region.
            app.otherElements["PopoverDismissRegion"]
                .coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.1)).tap()
        }
        XCTAssertTrue(app.buttons["riff.share"].waitForExistence(timeout: 3))
        app.terminate()
    }

    @MainActor func testColorfulResultFixtureStaysSilent() {
        let app = open(recap: true)
        XCTAssertTrue(app.buttons["riff.share"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["riff.score"].label, "4 of 5 correct")
        attach("riff-four-of-five", app)
        app.terminate()
    }

    @MainActor func testCommunityPreviewAndWaitingAreClearlyLabeled() {
        let app = open(recap: true, community: "--daily-riff-community-fixture")
        reveal(app.staticTexts["riff.community.sample"], in: app)
        XCTAssertEqual(app.staticTexts["riff.community.sample"].label, "SAMPLE LAYOUT · FICTIONAL DATA")
        XCTAssertTrue(app.staticTexts["120–129 players"].exists)
        attach("riff-community-synthetic", app)
        app.terminate()
        let waiting = open(largeText: true, recap: true, community: "--daily-riff-community-empty")
        reveal(waiting.staticTexts["riff.community.waiting"], in: waiting)
        XCTAssertTrue(waiting.staticTexts["riff.community.sample"].exists)
        attach("riff-community-waiting-AX5", waiting)
        waiting.terminate()
    }

    @MainActor func testLegacySavedResultKeepsThreeRoundScore() {
        let app = open(community: "--daily-riff-legacy-recap")
        XCTAssertEqual(app.staticTexts["riff.score"].label, "2 of 3 correct")
        XCTAssertTrue(app.buttons["riff.share"].exists)
        XCTAssertFalse(app.buttons["riff.listen"].exists)
        attach("riff-legacy-result", app)
        app.buttons["riff.close"].tap()
        tap("home.daily-listening", in: app)
        XCTAssertEqual(app.staticTexts["riff.score"].label, "2 of 3 correct")
        app.terminate()
    }

    @MainActor func testHomeKeepsBothPracticeModes() {
        let app = open()
        app.buttons["riff.close"].tap()
        XCTAssertTrue(app.buttons["home.daily"].exists)
        tap("practice.five-round", in: app)
        XCTAssertTrue(app.buttons["prototype.listen"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["prototype.answer.Major"].isEnabled)
        app.terminate()
    }
    @MainActor func testRealDailyRiffPlaybackUnlocksAnswers() {
        let app = open()
        tap("riff.listen", in: app)
        let choice = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "riff.answer.")).firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 15), app.debugDescription)
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: choice)
        waitForExpectations(timeout: 20)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Couldn't play the full chord")).firstMatch.exists)
        app.terminate()
    }

    @MainActor func testRealAudioAllFiveRoundsReferencesAndReplays() {
        let app = open()
        func ready(_ button: XCUIElement) {
            XCTAssertTrue(button.waitForExistence(timeout: 8))
            expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: button)
            waitForExpectations(timeout: 20)
        }
        for _ in 0..<5 {
            let choice = app.buttons["riff.answer.0"]
            if app.buttons["riff.reference.0"].exists {
                tap("riff.reference.0", in: app)
                ready(app.buttons["riff.reference.0"])
                XCTAssertFalse(choice.isEnabled, "A reference must not unlock the mystery")
            }
            tap("riff.listen", in: app); ready(choice)
            tap("riff.listen", in: app); ready(choice)
            tap("riff.answer.0", in: app)
            XCTAssertTrue(app.staticTexts["riff.feedback"].waitForExistence(timeout: 5))
            tap("riff.replay", in: app); ready(app.buttons["riff.replay"])
            XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Couldn't play the full chord")).firstMatch.exists)
            tap("riff.next", in: app)
        }
        XCTAssertTrue(app.staticTexts["riff.score"].waitForExistence(timeout: 5))
        app.terminate()
    }

}
