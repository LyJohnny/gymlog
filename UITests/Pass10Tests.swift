import XCTest

/// Pass 10: tick and finish matched to the reference, Start tab icon. Self-contained (own launch and tab tapping), so
/// the same file runs against build 5 for the "before" shots.
/// Shots: docs/reference/shots/pass10-<prefix>-<name>.png, prefix from PASS10_PREFIX
/// (`TEST_RUNNER_PASS10_PREFIX=before xcodebuild test ...`), default "after".
/// `testRecordTick` / `testRecordFinish` are also what the comparison strips were recorded from
/// (`xcrun simctl io <id> recordVideo` running while they play).
final class Pass10Tests: XCTestCase {
    private var app: XCUIApplication!
    private let prefix = ProcessInfo.processInfo.environment["PASS10_PREFIX"] ?? "after"
    private static let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("docs/reference/shots")

    override func setUp() {
        continueAfterFailure = false
    }

    private func open(_ screen: String, extra: [String] = [], wait: UInt32 = 3) {
        app?.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-gymlogProvisionalNotifications", "YES", "-gymlogTestStore", "fresh", "-gymlogScreen", screen] + extra
        app.launch()
        let up = NSPredicate { _, _ in
            self.app.buttons["tab-start"].exists || self.app.buttons["finishButton"].exists || self.app.buttons["summaryDone"].exists
        }
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: up, object: nil)], timeout: 240), .completed,
                       "app did not come up")
        sleep(wait)
    }

    private func shot(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = "pass10-\(prefix)-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
        try? FileManager.default.createDirectory(at: Self.dir, withIntermediateDirectories: true)
        try? screenshot.pngRepresentation.write(to: Self.dir.appendingPathComponent("pass10-\(prefix)-\(name).png"))
    }

    /// Same layout every time: muscle figures collapsed (another test may leave them expanded).
    private func collapseMuscleStrip() {
        let toggle = app.buttons["muscleStripToggle"]
        if toggle.waitForExistence(timeout: 5), toggle.label == "Hide muscle figures" { toggle.tap(); sleep(1) }
    }

    private func button(_ id: String, _ timeout: TimeInterval = 10) -> XCUIElement {
        let b = app.buttons[id]
        XCTAssert(b.waitForExistence(timeout: timeout), "\(id) missing")
        return b
    }

    /// Set 1: type 7 reps, tick (the reference's state: reps field focused), wait, un-tick. Values and rest follow.
    func testRecordTick() {
        open("active", extra: ["-gymlogResetTemplate", "Chest Press Machine"])
        collapseMuscleStrip()
        button("reps-0-0").tap()
        button("key-7").tap()
        sleep(2)
        let check = button("check-0-0")
        // Tap by coordinate and query nothing for 2 s: an element query right after the tap makes XCTest take an
        // accessibility snapshot on the app's main thread (~150 ms in the simulator), which froze the animation in
        // the first recordings. The asserts come after the animation.
        let point = check.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        point.tap()
        sleep(2)
        XCTAssertEqual(check.label, "Uncheck set")
        XCTAssert(app.descendants(matching: .any)["restBar"].exists, "no rest bar after tick")
        XCTAssertEqual(app.buttons["reps-0-0"].value as? String, "7", "typed reps lost on tick")
        point.tap()
        sleep(2)
        XCTAssertEqual(check.label, "Complete set")
        app.terminate()
    }

    /// The last set of the exercise is ticked, then Finish: the summary appears with the celebration, Done works at
    /// once (the stars never block it).
    func testRecordFinish() {
        open("activeLastSet", extra: ["-gymlogResetTemplate", "Chest Press Machine"])
        collapseMuscleStrip()
        button("check-0-3").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        sleep(2)
        // Same as the tick: nothing queried during the first seconds of the transition (see testRecordTick).
        button("finishButton").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        sleep(3)
        let done = button("summaryDone", 5)
        XCTAssert(app.descendants(matching: .any)["summaryCelebration"].exists, "no celebration header")
        XCTAssert(done.isHittable, "Done not tappable during the celebration")
        sleep(2)
        done.tap()
        XCTAssert(app.buttons["tab-start"].waitForExistence(timeout: 5), "Done did not close the summary")
        app.terminate()
    }

    /// Done is tappable in the first moments of the celebration and closes the summary.
    func testDoneDuringCelebration() {
        open("summary", wait: 0)
        let done = button("summaryDone", 30)
        XCTAssert(done.isHittable)
        done.tap()
        XCTAssert(app.buttons["tab-start"].waitForExistence(timeout: 5), "Done did not close the summary mid-celebration")
        app.terminate()
    }

    func testShots() {
        // Ticked row (rest bar up), as left by a real tick.
        open("active", extra: ["-gymlogResetTemplate", "Chest Press Machine"])
        collapseMuscleStrip()
        button("check-0-0").tap()
        sleep(2)
        shot("tick-ticked")
        // Mid-celebration and settled.
        open("summary", wait: 0)
        _ = button("summaryDone", 30)
        usleep(700_000)
        shot("finish-mid")
        sleep(3)
        shot("finish-settled")
        // Each tab's bar.
        open("start")
        shot("tab-start")
        for id in ["history", "profile", "exercises"] {
            button("tab-\(id)").tap()
            sleep(2)
            shot("tab-\(id)")
        }
        app.terminate()
    }

    /// The four Start-icon candidates in the real bar (DEBUG `-gymlogIconSet`): Start selected and Start idle
    /// (History selected). pass10-iconset-<set>-<start|idle>.png, stacked into pass10-start-icon-options.png on the Mac.
    func testIconOptions() {
        for set in ["pass9", "A", "A2", "B", "C", "D", "D2"] {
            open("start", extra: ["-gymlogIconSet", set], wait: 2)
            XCTAssertEqual(app.buttons["tab-start"].label, "Start workout")
            try? XCUIScreen.main.screenshot().pngRepresentation
                .write(to: Self.dir.appendingPathComponent("pass10-iconset-\(set)-start.png"))
            app.buttons["tab-history"].tap()
            sleep(2)
            try? XCUIScreen.main.screenshot().pngRepresentation
                .write(to: Self.dir.appendingPathComponent("pass10-iconset-\(set)-idle.png"))
        }
        app.terminate()
    }
}
