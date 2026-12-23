import XCTest

/// Sweep 1, workout screen: walks every state of the active workout with pauses (nothing is queried for 1.5 s after each
/// tap, so a `simctl io recordVideo` running meanwhile shows the real motion) and saves screenshots.
/// docs/reference/shots/sweep1fix-C-<SWEEP1C_PREFIX>-<name>.png.
final class Sweep1ShotsTests: GymLogUITestCase {
    private let prefix = ProcessInfo.processInfo.environment["SWEEP1C_PREFIX"] ?? "after"
    private let template = "Chest Press Machine"

    /// ~6 minutes and ~75 pictures: only when asked for (`TEST_RUNNER_SWEEP1C_PREFIX=after xcodebuild test ...`).
    override func setUpWithError() throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["SWEEP1C_PREFIX"] == nil, "screenshot tour, set SWEEP1C_PREFIX")
    }

    private func snap(_ name: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: Self.shotsDir.appendingPathComponent("sweep1fix-C-\(prefix)-\(name).png"))
    }

    /// Taps the middle of a button, then leaves the app alone while it animates.
    private func tapQuietly(_ id: String, _ seconds: UInt32 = 2) {
        let b = app.buttons[id].firstMatch
        XCTAssert(b.waitForExistence(timeout: 5), "missing \(id)")
        b.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        sleep(seconds)
    }

    func testTourWorkout() { tour([], "") }

    func testTourLargestText() {
        tour(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"], "axxxl-")
    }

    private func tour(_ extra: [String], _ tag: String) {
        launch(cleanStart: false, extra: ["-gymlogResetTemplate", template, "-workoutMusclesCollapsed", "NO", "-gymlogScreen", "active"] + extra)
        let list = app.collectionViews.firstMatch
        func reach(_ id: String) { scrollTo(app.buttons[id], in: list, maxSwipes: 6) }
        XCTAssert(app.buttons["finishButton"].waitForExistence(timeout: 20))
        sleep(2)
        snap(tag + "idle")
        reach("check-0-0")
        tapQuietly("check-0-0", 3)
        snap(tag + "resting-1")
        reach("check-0-1")
        tapQuietly("check-0-1", 3)
        snap(tag + "resting-2")
        tapQuietly("timer-pause")
        snap(tag + "rest-paused")
        tapQuietly("timer-skip")
        reach("weight-0-2")
        tapQuietly("weight-0-2")
        snap(tag + "keypad-weight")
        tapQuietly("key-next")
        snap(tag + "keypad-reps")
        tapQuietly("key-rpe")
        snap(tag + "rpe")
        tapQuietly("Back")
        tapQuietly("key-hide")
        reach("addSet-0")
        tapQuietly("addSet-0")
        snap(tag + "set-added")
        reach("setType-0-3")
        tapQuietly("setType-0-3")
        snap(tag + "settype-menu")
        app.buttons["Warm-up (W)"].firstMatch.tap()
        sleep(1)
        tapQuietly("timerButton")
        snap(tag + "presets")
        tapQuietly("timer-hide")
        reach("addExercises")
        snap(tag + "footer")
        tapQuietly("addExercises", 3)
        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("lat")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Lat Pulldown (Cable)'")).firstMatch.tap()
        tapQuietly("pickerAdd", 3)
        snap(tag + "two-exercises")
        reach("cancelWorkout")
        tapQuietly("cancelWorkout")
        snap(tag + "cancel-prompt")
        let keep = app.buttons["Keep Going"].exists ? "Keep Going" : "Resume"
        if !app.buttons[keep].isHittable { app.swipeUp() } // largest text on a small phone: the card scrolls
        tapQuietly(keep)
        // From inside the header (`minimiseSheet` starts above the sheet: on a small phone that is the status bar and
        // pulls down Notification Center instead).
        let grip = app.buttons["finishButton"].coordinate(withNormalizedOffset: CGVector(dx: -1.4, dy: 0.5))
        grip.press(forDuration: 0.1, thenDragTo: grip.withOffset(CGVector(dx: 0, dy: 560)))
        sleep(2)
        snap(tag + "minimised")
        tapQuietly("miniBar")
        snap(tag + "expanded-again")
        tapQuietly("finishButton")
        snap(tag + "finish-prompt")
        app.buttons["Complete Unfinished Sets"].tap()
        sleep(4)
        snap(tag + "summary")
    }

    /// The celebration over the summary numbers: 0.7, 2 and 5 s in.
    func testSummaryStars() {
        launch(cleanStart: false, extra: ["-gymlogScreen", "activeLastSet", "-gymlogResetTemplate", template])
        XCTAssert(app.buttons["finishButton"].waitForExistence(timeout: 20))
        scrollTo(app.buttons["check-0-3"], in: app.collectionViews.firstMatch, maxSwipes: 4)
        tapQuietly("check-0-3")
        let finish = app.buttons["finishButton"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        finish.tap()
        let start = Date()
        for (name, at) in [("07", 0.7), ("2", 2.0), ("5", 5.0)] {
            Thread.sleep(forTimeInterval: max(0, at - Date().timeIntervalSince(start)))
            snap("stars-\(name)s")
        }
    }

    /// Recording only: first tick, then the keypad, with the figures expanded (they fold on a small phone).
    func testRecordFold() {
        for first in ["check-0-0", "weight-0-0"] {
            launch(cleanStart: false, extra: ["-gymlogResetTemplate", template, "-workoutMusclesCollapsed", "NO", "-gymlogScreen", "active"])
            XCTAssert(app.buttons["finishButton"].waitForExistence(timeout: 20))
            sleep(2)
            tapQuietly(first, 3)
            app.terminate()
        }
    }

    /// Notes, deleting a set, removing an exercise, the rest-ended card, pause.
    func testTourEdits() {
        launch(cleanStart: false, extra: ["-gymlogScreen", "restToast", "-gymlogResetTemplate", template, "-workoutMusclesCollapsed", "NO"])
        // The card is up for 1.5 s about 4 s after launch: a slow launch can miss it (WorkoutFlowTests asserts it).
        if app.descendants(matching: .any)["toast"].firstMatch.waitForExistence(timeout: 5) { snap("rest-ended") }
        XCTAssert(app.buttons["finishButton"].waitForExistence(timeout: 20))
        sleep(3)
        // Opened resting: the list has scrolled to the next set, so the title may be above the fold.
        if !app.buttons["Workout options"].isHittable { app.collectionViews.firstMatch.swipeDown(velocity: .slow); sleep(1) }
        tapQuietly("Workout options", 1)
        app.buttons.matching(NSPredicate(format: "label IN {'Add Note', 'Edit Note'}")).firstMatch.tap()
        sleep(2)
        app.typeText("Felt good")
        snap("workout-note")
        app.typeText("\n")
        sleep(1)
        let list = app.collectionViews.firstMatch
        // Dragging the list (above the keyboard) puts the keyboard away.
        let from = app.buttons["muscleStripToggle"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 2.5))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -150)))
        XCTAssert(waitGone(app.keyboards.firstMatch, timeout: 3), "keyboard stayed up while scrolling")
        scrollTo(app.buttons["setType-0-3"], in: list, maxSwipes: 6)
        tapQuietly("setType-0-3", 1)
        app.buttons["Delete Set"].firstMatch.tap()
        sleep(2)
        XCTAssertFalse(app.buttons["check-0-3"].exists, "set not deleted")
        snap("set-deleted")
        tapQuietly("Exercise options", 1)
        app.buttons["Remove Exercise"].firstMatch.tap()
        sleep(1)
        snap("remove-confirm")
        app.buttons["Remove Exercise"].firstMatch.tap()
        sleep(2)
        XCTAssertFalse(app.buttons["check-0-0"].exists, "exercise not removed")
        snap("no-exercises")
        tapQuietly("pauseButton")
        snap("paused")
    }
}
