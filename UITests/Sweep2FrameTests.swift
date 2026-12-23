import XCTest

/// Sweep 2, History and Exercises: slow frames of one gesture at a time (`-gymlogFrameStats`, `FrameProbe`). Nothing is
/// queried between the probe taps except the gestures themselves. Simulator numbers: compare two builds back to back.
/// Only when asked for: `TEST_RUNNER_SWEEP2_FRAMES=before xcodebuild test ...`; lines start with `[sweep2]`.
final class Sweep2FrameTests: GymLogUITestCase {
    private let tag = ProcessInfo.processInfo.environment["SWEEP2_FRAMES"] ?? ""

    override func setUpWithError() throws {
        try XCTSkipIf(tag.isEmpty, "frame measurements, set SWEEP2_FRAMES")
    }

    private func pause(_ s: TimeInterval) { RunLoop.current.run(until: Date().addingTimeInterval(s)) }

    private func measure(_ name: String, probe: String, _ action: () -> Void) {
        let button = wait(app.buttons["frameProbe-\(probe)"], 10)
        let f = button.frame
        let spot = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: f.midX, dy: f.midY))
        pause(1)
        spot.tap()
        pause(0.5)
        action()
        spot.tap()
        pause(0.5)
        print("[sweep2] \(tag) | \(name) | \((button.value as? String) ?? "?")")
    }

    /// Finger moves by `dy` (negative = content scrolls down), then the scroll runs out on its own.
    private func flick(_ dy: CGFloat, times: Int) {
        for _ in 0..<times {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: dy < 0 ? 0.75 : 0.4))
            from.press(forDuration: 0.02, thenDragTo: from.withOffset(CGVector(dx: 0, dy: dy)), withVelocity: 2500, thenHoldForDuration: 0)
            pause(1.6)
        }
    }

    private func start(_ tabName: String) {
        launch(extra: ["-gymlogFrameStats", "YES"])
        pause(3)
        tab(tabName)
        pause(2)
    }

    func testHistoryListScroll() {
        start("History")
        measure("history list down x6", probe: "history") { flick(-330, times: 6) }
        measure("history list up x6", probe: "history") { flick(330, times: 6) }
    }

    func testHistorySearch() {
        start("History")
        let field = wait(app.textFields["historySearch"])
        field.tap()
        pause(2)
        for text in ["ches", "zzz"] {
            measure("history search \"\(text)\"", probe: "history") { app.typeText(text); pause(2.5) }
            app.buttons["Clear search"].tap()
            pause(2)
        }
        measure("history search c-h-e-s, a key at a time", probe: "history") {
            for c in "ches" { app.typeText(String(c)); pause(0.4) }
            pause(2)
        }
    }

    func testWeeksToggle() {
        start("History")
        app.buttons["seg-Weeks"].tap()
        let weeks = app.buttons.matching(identifier: "historyWeek")
        wait(weeks.firstMatch, 15)
        pause(2)
        let week = weeks.allElementsBoundByIndex.prefix(3).first { !$0.label.contains("No workouts") }!
        let spot = week.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        measure("weeks open + close", probe: "history") {
            spot.tap(); pause(1.2); spot.tap(); pause(1.2)
        }
        measure("weeks open + close again", probe: "history") {
            spot.tap(); pause(1.2); spot.tap(); pause(1.2)
        }
    }

    func testExerciseHistoryScroll() {
        start("Exercises")
        wait(app.textFields["searchField"]).tap()
        app.typeText("Chest Press")
        pause(1)
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Chest Press (Machine)'")).firstMatch
        wait(row).tap()
        pause(1.5)
        measure("exercise detail: open History tab", probe: "exercises") { app.buttons["seg-History"].tap(); pause(1.5) }
        measure("exercise history down x6", probe: "exercises") { flick(-330, times: 6) }
    }

    func testExercisesList() {
        start("Exercises")
        measure("exercises list down x6", probe: "exercises") { flick(-330, times: 6) }
        measure("exercises list up x6", probe: "exercises") { flick(330, times: 6) }
    }

    func testExercisesSearch() {
        start("Exercises")
        let spot = wait(app.textFields["searchField"]).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        measure("exercises search focus + \"pre\"", probe: "exercises") { spot.tap(); pause(1.5); app.typeText("pre"); pause(2) }
    }
}
