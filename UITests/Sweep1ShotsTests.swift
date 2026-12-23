import XCTest

/// Sweep 1, workout screen: walks every state of the active workout with pauses (nothing is queried for 1.5 s after each
/// tap, so a `simctl io recordVideo` running meanwhile shows the real motion) and saves screenshots.
/// docs/reference/shots/sweep1fix-C-<SWEEP1C_PREFIX, default "after">-<name>.png.
final class Sweep1ShotsTests: GymLogUITestCase {
    private let prefix = ProcessInfo.processInfo.environment["SWEEP1C_PREFIX"] ?? "after"
    private let template = "Chest Press Machine"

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
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        sleep(1)
        minimiseSheet()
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
}
