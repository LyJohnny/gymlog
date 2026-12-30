import XCTest

/// Recording on the watch must never be felt on the phone. The simulator has no watch: `-gymlogHealthFake hang` is a
/// watch start that never answers, the default is no watch at all.
final class HealthTests: GymLogUITestCase {
    private func shoot(_ name: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: Self.shotsDir.appendingPathComponent("health1-\(name).png"))
    }

    private var healthSwitch: XCUIElement { app.switches["Record on Apple Watch"] }

    /// Start, tick twice (the second try happens at the first tick), pause, resume and finish as if nothing hung.
    func testWorkoutRunsWhileTheWatchStartHangs() {
        let name = "Chest Press Machine"
        launch(extra: ["-gymlogHealthFake", "hang"])
        templateCard(name).tap()
        wait(app.buttons["check-0-0"], 3).tap()
        wait(el("restBar"), 3)
        app.buttons["check-0-1"].tap()
        wait(app.buttons["pauseButton"]).tap()
        XCTAssert(waitGone(app.buttons["finishButton"]))
        for _ in 0..<4 { app.swipeDown() }
        XCTAssert(wait(app.buttons["paused-\(name)"]).label.contains("2 of 4 sets"))
        app.buttons["paused-\(name)"].tap()
        if app.buttons["Resume"].waitForExistence(timeout: 2) { app.buttons["Resume"].tap() }
        wait(app.buttons["finishButton"]).tap()
        wait(app.buttons["Discard Unfinished Sets"]).tap()
        wait(el("summaryHero"), 5)
        app.buttons["summaryDone"].tap()
        XCTAssert(waitGone(app.buttons["summaryDone"]))
    }

    /// The health service is frozen and blocks every thread that asks it anything: nothing on the phone waits for it.
    func testFrozenHealthServiceIsNeverFelt() {
        let name = "Chest Press Machine", frozen = ["-gymlogHealthFake", "freeze"]
        launch(extra: frozen + ["-gymlogResetTemplate", name])
        templateCard(name).tap()
        wait(app.buttons["check-0-0"], 3).tap()
        XCTAssert(waitUntil { self.app.buttons["check-0-0"].label == "Uncheck set" })
        sleep(1) // a tick is saved within 0.35 s
        app.terminate()
        launch(cleanStart: false, extra: frozen)
        if !app.buttons["finishButton"].waitForExistence(timeout: 5) { wait(app.buttons["miniBar"]).tap() }
        XCTAssertEqual(wait(app.buttons["check-0-0"], 3).label, "Uncheck set", "the ticked set was lost")
        app.buttons["check-0-1"].tap()
        wait(app.buttons["pauseButton"]).tap()
        XCTAssert(waitGone(app.buttons["finishButton"]))
        for _ in 0..<4 { app.swipeDown() }
        XCTAssert(wait(app.buttons["paused-\(name)"]).label.contains("2 of 4 sets"))
        app.buttons["paused-\(name)"].tap()
        if app.buttons["Resume"].waitForExistence(timeout: 2) { app.buttons["Resume"].tap() }
        wait(app.buttons["finishButton"]).tap()
        wait(app.buttons["Discard Unfinished Sets"]).tap()
        wait(el("summaryHero"), 5)
        app.buttons["summaryDone"].tap()
        // Discard, and Settings, which asks Health for the switch.
        templateCard(name).tap()
        wait(app.buttons["check-0-0"], 3).tap()
        cancelActiveWorkoutViaUI()
        tab("Profile")
        openSettings("Workouts")
        scrollTo(healthSwitch)
        healthSwitch.switches.firstMatch.tap()
        backToAccount(from: "Workouts")
    }

    func testSwitchIsOffWithoutPermission() {
        launch()
        tab("Profile")
        openSettings("Workouts")
        scrollTo(healthSwitch)
        XCTAssertEqual(wait(healthSwitch).value as? String, "0")
        shoot("settings-off")
    }

    func testSwitchIsOnOnceAllowedAndRemembersOff() {
        launch(extra: ["-gymlogHealthFake", "ok"])
        tab("Profile")
        openSettings("Workouts")
        scrollTo(healthSwitch)
        XCTAssertEqual(wait(healthSwitch).value as? String, "1")
        shoot("settings-on")
        healthSwitch.switches.firstMatch.tap()
        XCTAssert(waitUntil { self.healthSwitch.value as? String == "0" })
        launch(extra: ["-gymlogHealthFake", "ok"])
        tab("Profile")
        openSettings("Workouts")
        scrollTo(healthSwitch)
        XCTAssertEqual(wait(healthSwitch).value as? String, "0")
        healthSwitch.switches.firstMatch.tap() // as it was, for the next run
        XCTAssert(waitUntil { self.healthSwitch.value as? String == "1" })
    }
}
