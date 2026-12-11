import XCTest

/// Pass 5 before/after screenshots: docs/reference/shots/pass5-<prefix>-<name>.png, prefix from the PASS5_PREFIX
/// environment variable (`TEST_RUNNER_PASS5_PREFIX=before xcodebuild test ...`), default "after".
/// Reaches every state by tapping (no new DEBUG hooks), so the same file runs against the old and the new UI.
final class Pass5ShotsTests: GymLogUITestCase {
    private let prefix = ProcessInfo.processInfo.environment["PASS5_PREFIX"] ?? "after"

    private func pass5Shot(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = "pass5-\(prefix)-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
        try? FileManager.default.createDirectory(at: Self.shotsDir, withIntermediateDirectories: true)
        try? screenshot.pngRepresentation.write(to: Self.shotsDir.appendingPathComponent("pass5-\(prefix)-\(name).png"))
    }

    /// Opens the strip if an earlier run left it collapsed (collapsed = one line).
    private func expandStrip() {
        let strip = wait(el("muscleStrip"), 5, "muscle strip")
        if strip.frame.height < 52 { app.buttons["muscleStripToggle"].tap(); sleep(1) }
    }

    private func finishWithAllSets() {
        wait(app.buttons["finishButton"]).tap()
        if app.buttons["Complete Unfinished Sets"].waitForExistence(timeout: 2) { app.buttons["Complete Unfinished Sets"].tap() }
        wait(app.buttons["summaryDone"], 10).tap()
        if app.alerts.buttons["Keep Original"].waitForExistence(timeout: 1) { app.alerts.buttons["Keep Original"].tap() }
        XCTAssert(waitGone(app.buttons["summaryDone"]))
    }

    func testShots() {
        launch()
        // Root screen titles.
        sleep(2)
        pass5Shot("title-start")
        for (name, label) in [("history", "History"), ("profile", "Profile"), ("exercises", "Exercises")] {
            tab(label)
            sleep(2)
            pass5Shot("title-\(name)")
        }
        tab("Start Workout")

        // Active workout strip: nothing done, then one set done.
        templateCard("Chest Press Machine").tap()
        expandStrip()
        sleep(1)
        pass5Shot("strip-0done")
        app.buttons["check-0-0"].tap()
        if app.buttons["timer-skip"].waitForExistence(timeout: 2) { app.buttons["timer-skip"].tap() }
        sleep(1)
        pass5Shot("strip-somedone")
        finishWithAllSets()

        // A second workout today: chest is "earlier today", triceps still to do.
        templateCard("Tricep Rope Pulldown").tap()
        expandStrip()
        sleep(1)
        pass5Shot("strip-earlier")
        cancelActiveWorkoutViaUI()

        // History list (today's day header with the chest workout), Weeks, workout detail.
        tab("History")
        wait(app.buttons.matching(identifier: "historyCard").firstMatch, 10)
        sleep(2)
        pass5Shot("history-list")
        let weeks = app.buttons["seg-Weeks"].exists ? app.buttons["seg-Weeks"] : app.buttons["Weeks"].firstMatch
        weeks.tap()
        sleep(3)
        pass5Shot("history-weeks")
        let list = app.buttons["seg-List"].exists ? app.buttons["seg-List"] : app.buttons["List"].firstMatch
        list.tap()
        wait(app.buttons.matching(identifier: "historyCard").firstMatch, 10).tap()
        sleep(2)
        pass5Shot("workout-detail")

        // Accessibility XL strip.
        app.terminate()
        launch(extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"])
        templateCard("Chest Press Machine").tap()
        expandStrip()
        sleep(1)
        pass5Shot("strip-axl")
        cancelActiveWorkoutViaUI()
        // History day figures and workout detail at the same size.
        tab("History")
        wait(app.buttons.matching(identifier: "historyCard").firstMatch, 10)
        sleep(2)
        pass5Shot("history-axl")
        app.buttons.matching(identifier: "historyCard").firstMatch.tap()
        sleep(2)
        pass5Shot("detail-axl")
    }
}
