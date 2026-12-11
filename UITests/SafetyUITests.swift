import XCTest

/// Pass 4 data-safety fixes (docs/DESIGN-PASS4.md section 2).
final class SafetyUITests: GymLogUITestCase {
    /// S1: a store that can't be opened shows the error screen (no crash loop), and a normal launch afterwards works.
    func testCorruptStoreShowsErrorScreen() {
        launch() // makes sure the test-store snapshot exists
        app.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-gymlogProvisionalNotifications", "YES", "-gymlogTestStore", "fresh", "-gymlogCorruptStore", "YES"]
        app.launch()
        wait(el("storeErrorView"), 30, "store error screen")
        XCTAssert(app.buttons["storeRetry"].exists)
        XCTAssertFalse(value("storeErrorMessage").isEmpty && el("storeErrorMessage").label.isEmpty)
        shot("safety", "01-store-error")
        app.buttons["storeRetry"].tap()
        wait(el("storeErrorView"), 5, "retry keeps the error screen while the file is still bad")
        XCTAssertEqual(app.state, .runningForeground)
    }

    /// S2: a save that fails mid-workout shows a banner that stays (it used to vanish in release builds).
    func testFailedSaveShowsBanner() {
        launch()
        app.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-gymlogProvisionalNotifications", "YES", "-gymlogTestStore", "keep", "-gymlogReadOnlyStore", "YES"]
        app.launch()
        templateCard("Chest Press Machine").tap()
        wait(app.buttons["check-0-0"], 10)
        app.buttons["check-0-0"].tap()
        let banner = wait(el("saveErrorBanner").firstMatch, 5, "save error banner")
        XCTAssert(banner.label.contains("Couldn't save") || app.staticTexts["Couldn't save your last change"].exists)
        shot("safety", "02-save-banner")
        // It stays until closed.
        RunLoop.current.run(until: Date().addingTimeInterval(4))
        XCTAssert(el("saveErrorBanner").firstMatch.exists)
    }

    /// S5: keypad digits are not saved per tap any more, so check they ARE saved when the app leaves the foreground
    /// and when the keypad closes: the value must survive a kill + relaunch.
    func testKeypadValueSurvivesBackgroundAndKill() {
        launch(extra: ["-gymlogResetTemplate", "Chest Press Machine"])
        templateCard("Chest Press Machine").tap()
        wait(app.buttons["weight-0-1"]).tap()
        wait(app.buttons["key-1"]).tap()
        app.buttons["key-2"].tap()
        app.buttons["key-3"].tap()
        XCTAssertEqual(value("weight-0-1"), "123")
        XCUIDevice.shared.press(.home)
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        app.terminate()
        launch(cleanStart: false)
        if !app.buttons["weight-0-1"].waitForExistence(timeout: 3) { app.buttons["miniBar"].tap() }
        XCTAssertEqual(value(wait(app.buttons["weight-0-1"]).identifier), "123", "typed weight lost after background + kill")

        // Keypad closed with Hide: saved too.
        app.buttons["reps-0-2"].tap()
        wait(app.buttons["key-4"]).tap()
        app.buttons["key-hide"].tap()
        XCTAssertEqual(value("reps-0-2"), "4")
        app.terminate()
        launch(cleanStart: false)
        if !app.buttons["reps-0-2"].waitForExistence(timeout: 3) { app.buttons["miniBar"].tap() }
        XCTAssertEqual(value(wait(app.buttons["reps-0-2"]).identifier), "4", "typed reps lost after hide + kill")
        cancelActiveWorkoutViaUI()
    }

    /// Killed in the foreground with the keypad still up (crash, watchdog): every digit must already be saved.
    /// Seen failing ("90" != "123") while keypad digits were held in memory until focus moved.
    func testKeypadValueSurvivesKillWithKeypadUp() {
        launch(extra: ["-gymlogResetTemplate", "Chest Press Machine"])
        templateCard("Chest Press Machine").tap()
        wait(app.buttons["weight-0-1"]).tap()
        wait(app.buttons["key-1"]).tap()
        app.buttons["key-2"].tap()
        app.buttons["key-3"].tap()
        XCTAssertEqual(value("weight-0-1"), "123")
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        app.terminate()
        launch(cleanStart: false)
        if !app.buttons["weight-0-1"].waitForExistence(timeout: 3) { app.buttons["miniBar"].tap() }
        XCTAssertEqual(value(wait(app.buttons["weight-0-1"]).identifier), "123", "typed weight lost after kill with keypad up")
        cancelActiveWorkoutViaUI()
    }
}
