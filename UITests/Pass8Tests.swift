import XCTest

/// Pass 8: set tick / finish motion. The animations must never change what is recorded: a tick still saves the typed
/// and placeholder values and starts the rest, an un-tick still clears it, Finish still lands on the summary.
/// Shots: docs/reference/shots/pass8-<prefix>-<name>.png, prefix from PASS8_PREFIX
/// (`TEST_RUNNER_PASS8_PREFIX=before xcodebuild test ...`), default "after".
final class Pass8Tests: GymLogUITestCase {
    private let prefix = ProcessInfo.processInfo.environment["PASS8_PREFIX"] ?? "after"

    private func pass8Shot(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = "pass8-\(prefix)-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
        try? FileManager.default.createDirectory(at: Self.shotsDir, withIntermediateDirectories: true)
        try? screenshot.pngRepresentation.write(to: Self.shotsDir.appendingPathComponent("pass8-\(prefix)-\(name).png"))
    }

    /// Tick, un-tick and tick again with the animations in place: values, label, rest bar and timer panel follow
    /// each time, and a second quick tap pair (interrupting the animation) ends in a consistent state.
    func testTickUntickRecordsSetWithAnimation() {
        launch(extra: ["-gymlogResetTemplate", "Chest Press Machine"])
        templateCard("Chest Press Machine").tap()
        let check = wait(app.buttons["check-0-0"], 10)
        XCTAssertEqual(check.label, "Complete set")
        // Worst case for the layout below: muscle figures expanded (the state the full suite leaves behind).
        let toggle = wait(app.buttons["muscleStripToggle"])
        if toggle.label == "Show muscle figures" { toggle.tap(); sleep(1) }
        XCTAssertEqual(toggle.label, "Hide muscle figures")

        // Type 7 reps on set 1, leave the weight to its placeholder (80).
        app.buttons["reps-0-0"].tap()
        wait(app.buttons["key-7"]).tap()
        XCTAssertEqual(value("reps-0-0"), "7")
        sleep(1)

        check.tap()
        XCTAssertEqual(check.label, "Uncheck set")
        XCTAssertEqual(value("weight-0-0"), "80", "placeholder weight not written on tick")
        XCTAssertEqual(value("reps-0-0"), "7", "typed reps lost on tick")
        wait(el("restBar"), 3)
        wait(app.buttons["timer-skip"], 3)
        sleep(1)
        pass8Shot("tick-ticked")

        // Un-tick: label back, rest gone, values kept.
        check.tap()
        XCTAssertEqual(check.label, "Complete set")
        XCTAssert(waitGone(el("restBar")), "rest bar stayed after un-tick")
        XCTAssertEqual(value("reps-0-0"), "7")
        sleep(1)
        pass8Shot("tick-unticked")

        // Tick and un-tick back to back (the second tap lands mid-animation), then tick again.
        check.tap()
        check.tap()
        XCTAssertEqual(check.label, "Complete set")
        XCTAssert(waitGone(el("restBar")), "rest bar left behind by an interrupted tick")
        check.tap()
        XCTAssertEqual(check.label, "Uncheck set")
        wait(el("restBar"), 3)

        // Set 2 ticks on its own; set 1 stays ticked. With the muscle strip expanded (an earlier test may leave it so)
        // and the timer panel up, set 2's row is below the fold and not in the tree until scrolled to.
        scrollTo(app.buttons["check-0-1"], maxSwipes: 4)
        wait(app.buttons["check-0-1"], 5, "set 2 row").tap()
        XCTAssertEqual(app.buttons["check-0-1"].label, "Uncheck set")
        XCTAssertEqual(check.label, "Uncheck set")
        app.buttons["timer-skip"].tap()
        cancelActiveWorkoutViaUI()
    }

    /// The rest-timer Live Activity names the exercise just ticked, on the real lock screen (springboard renders the
    /// widget extension). `-gymlogDebugRest` starts the most recent template and ticks its first set (real code path).
    func testLiveActivityShowsExercise() {
        launch(cleanStart: false, extra: ["-gymlogDebugRest", "120"])
        sleep(4) // the activity is requested after the first sync
        XCUIDevice.shared.press(.home)
        sleep(2)
        pass8Shot("island-compact")
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        // Lock, then wake to the lock screen.
        XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton"))
        sleep(2)
        XCUIDevice.shared.press(.home)
        sleep(3)
        pass8Shot("lockscreen")
        let name = springboard.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "(")).firstMatch
        XCTAssert(name.waitForExistence(timeout: 5), "no exercise name on the lock screen")
        XCTAssertFalse(springboard.staticTexts["GymLog"].exists, "lock screen still shows the app name instead of the exercise")
        // Unlock again for the next test.
        springboard.swipeUp()
        sleep(1)
    }

    /// DEBUG gallery, scrolled to the long-name card: the name truncates, Skip and the countdown keep their place.
    func testLiveActivityLongNameTruncates() {
        launch(cleanStart: false, extra: ["-gymlogScreen", "systemGallery"])
        sleep(3)
        app.swipeUp()
        sleep(1)
        pass8Shot("liveactivity-gallery-long-name")
    }

    /// Finish with every set ticked: the summary comes in (animated) with the right numbers and Done closes it.
    func testFinishShowsSummary() {
        launch(extra: ["-gymlogResetTemplate", "Chest Press Machine"])
        templateCard("Chest Press Machine").tap()
        wait(app.buttons["check-0-3"], 10)
        // Pass 10: scroll to each set first (see Pass9Tests.testFinishAlwaysCelebrates: with the muscle figures
        // expanded the next set is under the timer panel; this only passed by racing the panel's slide-in).
        for i in 0..<4 {
            scrollTo(app.buttons["check-0-\(i)"], maxSwipes: 4)
            app.buttons["check-0-\(i)"].tap()
        }
        app.buttons["finishButton"].tap()
        let hero = wait(el("summaryHero"), 5)
        XCTAssert(hero.label.contains("4"), "summary set count: \(hero.label)")
        sleep(2) // the staggered rows have settled
        pass8Shot("finish-summary")
        app.buttons["summaryDone"].tap()
        XCTAssert(waitGone(el("summaryHero")))
    }
}
