import XCTest

/// Silent clock for interaction tests; one explicit muted test exercises real AVAudioPlayer.
final class PlayByEarUITests: XCTestCase {
    @MainActor private func launch(large: Bool = false, realAudio: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--design-demo", realAudio ? "--ear-muted-audio-check" : "--ear-silent-preview"]
        if large { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
        app.launch()
        let entry = app.buttons["home.play-by-ear"]
        XCTAssertTrue(entry.waitForExistence(timeout: 8)); tap("home.play-by-ear", app)
        XCTAssertTrue(app.buttons["ear.open-path"].waitForExistence(timeout: 4))
        return app
    }
    @MainActor private func reveal(_ element: XCUIElement, _ app: XCUIApplication) {
        for _ in 0..<24 {
            if element.exists && element.isHittable && visibleFrame(element, app).height >= 44 { return }
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: element.exists && element.frame.midY < 100 ? 0.35 : 0.70))
            let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: element.exists && element.frame.midY < 100 ? 0.70 : 0.35))
            from.press(forDuration: 0.05, thenDragTo: to)
        }
        XCTFail("Control not visible: \(element), frame \(element.frame), hittable \(element.isHittable), visible \(visibleFrame(element, app))\n\(app.debugDescription)")
    }
    @MainActor private func top(_ app: XCUIApplication) { for _ in 0..<8 { app.swipeDown(velocity: .fast) } }
    @MainActor private func visibleFrame(_ element: XCUIElement, _ app: XCUIApplication) -> CGRect {
        element.frame.intersection(CGRect(x: 0, y: 110, width: app.frame.width, height: app.frame.height - 150))
    }
    @MainActor private func tap(_ id: String, _ app: XCUIApplication) {
        let button = app.buttons[id]; reveal(button, app)
        let visible = visibleFrame(button, app)
        button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: (visible.midY - button.frame.minY) / button.frame.height)).tap()
    }
    @MainActor private func enabled(_ button: XCUIElement) {
        let ready = expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: button)
        wait(for: [ready], timeout: 8)
    }
    @MainActor private func snapshot(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot()); attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
    @MainActor func testGuidedProgressionFeedbackRecapAndTransferEntrySilently() {
        let app = launch(); snapshot("ear-hub", app); tap("ear.open-path", app)
        snapshot("ear-lesson-intro", app); tap("ear.listen", app)
        let root = app.buttons["ear.root.G"]; XCTAssertTrue(root.waitForExistence(timeout: 6)); enabled(root)
        tap("ear.root.G", app); tap("ear.quality.Minor", app); tap("ear.check", app)
        XCTAssertTrue(app.staticTexts["ear.feedback"].waitForExistence(timeout: 3))
        top(app); snapshot("ear-specific-feedback", app)
        tap("ear.feedback.third", app); enabled(app.buttons["ear.replay.guess"])
        tap("ear.replay.guess", app); enabled(app.buttons["ear.replay.answer"]); tap("ear.replay.answer", app)
        tap("ear.next", app)
        for (root, quality) in [("D", "Major"), ("E", "Minor"), ("C", "Major")] {
            top(app); tap("ear.root.\(root)", app); tap("ear.quality.\(quality)", app); tap("ear.check", app); tap("ear.next", app)
        }
        top(app); XCTAssertTrue(app.staticTexts["ear.recap"].exists); snapshot("ear-progression-recap", app)
        XCTAssertTrue(app.staticTexts["3 of 4 first choices matched · 3 without hints or references"].exists)
        tap("ear.next-lesson", app); top(app)
        XCTAssertTrue(app.staticTexts["Hear the color"].exists)
        app.terminate()
    }
    @MainActor func testJamByEarCountInRecoveryAndInterruptionSilently() {
        let app = launch(); tap("ear.open-jam", app)
        tap("jam.mode.ear", app); tap("jam.tempo.60", app); snapshot("jam-setup", app); tap("jam.start", app)
        top(app)
        let a = app.buttons["jam.answer.A7"]; enabled(a); a.tap()
        tap("jam.recover", app); snapshot("jam-recovery", app)
        app.buttons["jam.pause"].tap(); XCTAssertTrue(app.staticTexts["jam.paused"].waitForExistence(timeout: 3))
        snapshot("jam-paused", app); tap("jam.resume", app)
        XCUIDevice.shared.press(.home); app.activate()
        XCTAssertTrue(app.staticTexts["jam.paused"].waitForExistence(timeout: 4))
        tap("jam.reset", app); XCTAssertTrue(app.buttons["jam.mode.ear"].exists)
        app.terminate()
    }
    @MainActor func testRealAudioPipelineMutedAndLifecycleStops() {
        let app = launch(realAudio: true); tap("ear.open-path", app); tap("ear.listen", app)
        let root = app.buttons["ear.root.G"]
        XCTAssertTrue(root.waitForExistence(timeout: 14)); tap("ear.root.G", app)
        tap("ear.compare-quality", app)
        XCTAssertFalse(app.buttons["ear.quality.Major"].isEnabled)
        enabled(app.buttons["ear.quality.Major"])
        tap("ear.quality.Major", app); tap("ear.check", app)
        XCTAssertTrue(app.staticTexts["ear.feedback"].exists)
        tap("ear.replay.answer", app); app.buttons["ear.pause"].tap()
        XCTAssertTrue(app.buttons["ear.resume"].waitForExistence(timeout: 3))
        tap("ear.resume", app)
        app.navigationBars.buttons.element(boundBy: 0).tap(); tap("ear.open-jam", app)
        tap("jam.mode.ear", app); tap("jam.start", app)
        enabled(app.buttons["jam.answer.A7"]); tap("jam.answer.A7", app)
        app.buttons["jam.pause"].tap()
        XCTAssertTrue(app.staticTexts["jam.paused"].waitForExistence(timeout: 3))
        tap("jam.resume", app); XCUIDevice.shared.press(.home); app.activate()
        XCTAssertTrue(app.staticTexts["jam.paused"].waitForExistence(timeout: 4))
        app.terminate()
    }
    @MainActor func testHeldChordFullChorusAndHonestRecapSilently() {
        let app = launch(); tap("ear.open-jam", app)
        tap("jam.mode.ear", app); tap("jam.tempo.100", app); tap("jam.start", app)
        let a = app.buttons["jam.answer.A7"]; enabled(a); tap("jam.answer.A7", app)
        XCTAssertTrue(a.isSelected); snapshot("jam-held-choice", app)
        XCTAssertTrue(app.staticTexts["jam.recap"].waitForExistence(timeout: 38))
        XCTAssertTrue(app.staticTexts["0 of 6 changes caught"].exists)
        snapshot("jam-honest-recap", app)
        tap("jam.again", app); XCTAssertTrue(app.buttons["jam.mode.ear"].exists)
        app.terminate()
    }
    @MainActor func testLargeTextPathAndJamNavigationSilently() {
        let app = launch(large: true); snapshot("ear-hub-large", app); tap("ear.open-path", app)
        tap("ear.listen", app); let root = app.buttons["ear.root.G"]; XCTAssertTrue(root.waitForExistence(timeout: 6))
        reveal(root, app); snapshot("ear-root-large", app)
        XCTAssertGreaterThanOrEqual(root.frame.minX, 0); XCTAssertLessThanOrEqual(root.frame.maxX, app.frame.width)
        tap("ear.root.G", app)
        let change = app.buttons["ear.change-root"]; reveal(change, app); snapshot("ear-change-root-large", app)
        XCTAssertGreaterThanOrEqual(change.frame.minX, 0); XCTAssertLessThanOrEqual(change.frame.maxX, app.frame.width)
        let quality = app.buttons["ear.quality.Major"]; reveal(quality, app); snapshot("ear-quality-large", app)
        XCTAssertGreaterThanOrEqual(quality.frame.minX, 0); XCTAssertLessThanOrEqual(quality.frame.maxX, app.frame.width)
        tap("ear.quality.Major", app); tap("ear.check", app)
        snapshot("ear-feedback-large", app); tap("ear.next", app)
        app.buttons["ear.pause"].tap(); top(app); tap("ear.resume", app)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        tap("ear.open-jam", app); tap("jam.mode.ear", app); tap("jam.tempo.60", app)
        snapshot("jam-setup-large", app)
        tap("jam.start", app); enabled(app.buttons["jam.answer.A7"]); tap("jam.answer.A7", app)
        for id in ["jam.answer.A7", "jam.answer.D7", "jam.answer.E7"] {
            let button = app.buttons[id]; reveal(button, app)
            XCTAssertGreaterThanOrEqual(button.frame.minX, 0)
            XCTAssertLessThanOrEqual(button.frame.maxX, app.frame.width)
        }
        snapshot("jam-playing-large", app); app.buttons["jam.pause"].tap()
        app.terminate()
    }
}
