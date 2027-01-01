import XCTest

/// Sweep 1, workout screen: the set being worked on is never hidden by the keypad or the timer panel, every control
/// has a name and a 44 pt target, and the cancel prompt says what its buttons do. Runs on a large and a small phone.
final class Sweep1WorkoutTests: GymLogUITestCase {
    private let template = "Chest Press Machine"

    /// Muscle figures expanded through the launch-argument defaults, whatever an earlier test left behind.
    private func openWorkout(_ extra: [String] = []) {
        launch(extra: ["-gymlogResetTemplate", template, "-workoutMusclesCollapsed", "NO"] + extra)
        templateCard(template).tap()
        wait(app.buttons["finishButton"], 10)
        wait(el("muscleStrip"))
        sleep(1)
    }

    /// Fully between the header and the bottom panel (whose top button is `panelButton`), and tappable.
    private func assertClear(_ id: String, above panelButton: String, _ message: String, line: UInt = #line) {
        let e = app.buttons[id]
        XCTAssert(e.exists && e.isHittable, "\(id) hidden \(message)", line: line)
        guard e.exists else { return }
        // The panel's first row of keys sits 12 pt under its top edge.
        XCTAssertLessThanOrEqual(e.frame.maxY, app.buttons[panelButton].frame.minY - 11.5, "\(id) under the panel \(message)", line: line)
        XCTAssertGreaterThanOrEqual(e.frame.minY, app.buttons["finishButton"].frame.maxY - 1, "\(id) under the header \(message)", line: line)
    }

    func testNextSetStaysVisibleWhileResting() {
        openWorkout()
        // Set 1 starts below the fold on a small phone with the figures expanded.
        scrollTo(app.buttons["check-0-0"], in: app.collectionViews.firstMatch, maxSwipes: 4)
        for set in 0..<3 {
            app.buttons["check-0-\(set)"].tap()
            wait(app.buttons["timer-skip"], 3)
            sleep(1)
            assertClear("check-0-\(set + 1)", above: "timer-hide", "after ticking set \(set + 1)")
        }
        // Same when the panel is closed and opened again with the header button.
        app.buttons["timer-hide"].tap()
        XCTAssert(waitGone(app.buttons["timer-hide"]))
        app.collectionViews.firstMatch.swipeDown(velocity: .slow)
        app.buttons["timerButton"].tap()
        wait(app.buttons["timer-hide"], 3)
        sleep(1)
        assertClear("check-0-3", above: "timer-hide", "after reopening the timer panel")
    }

    /// The sheet comes up with a rest already running (relaunch, or expanded from the mini row): same promise.
    func testNextSetVisibleWhenSheetOpensWhileResting() {
        launch(cleanStart: false, extra: ["-gymlogScreen", "activeResting", "-gymlogResetTemplate", template, "-workoutMusclesCollapsed", "NO"])
        wait(app.buttons["timer-hide"], 20)
        sleep(2)
        assertClear("check-0-2", above: "timer-hide", "when the sheet opens resting")
        let grip = app.buttons["finishButton"].coordinate(withNormalizedOffset: CGVector(dx: -1.4, dy: 0.5))
        grip.press(forDuration: 0.1, thenDragTo: grip.withOffset(CGVector(dx: 0, dy: 560)))
        XCTAssert(waitGone(app.buttons["finishButton"]))
        wait(app.buttons["miniBar"]).tap()
        wait(app.buttons["timer-hide"], 5)
        sleep(2)
        assertClear("check-0-2", above: "timer-hide", "when expanded from the mini row")
    }

    func testFocusedRowVisibleWhenKeypadOpens() {
        openWorkout()
        for set in [3, 0] {
            let field = app.buttons["weight-0-\(set)"]
            var n = 0
            while !(field.exists && field.isHittable) && n < 4 {
                if set == 3 { app.collectionViews.firstMatch.swipeUp(velocity: .slow) } else { app.collectionViews.firstMatch.swipeDown(velocity: .slow) }
                n += 1
            }
            field.tap()
            wait(app.buttons["key-hide"], 3)
            sleep(1)
            assertClear("weight-0-\(set)", above: "key-hide", "with the keypad up")
            assertClear("check-0-\(set)", above: "key-hide", "with the keypad up")
            app.buttons["key-hide"].tap()
            XCTAssert(waitGone(app.buttons["key-hide"]))
        }
    }

    /// The figures fold to one line only while they are in the way, and the chevron still wins.
    func testFiguresCanBeOpenedAgain() {
        openWorkout()
        scrollTo(app.buttons["check-0-0"], in: app.collectionViews.firstMatch, maxSwipes: 4)
        app.buttons["check-0-0"].tap()
        wait(app.buttons["timer-skip"], 3).tap()
        XCTAssert(waitGone(app.buttons["timer-skip"]))
        let toggle = app.buttons["muscleStripToggle"]
        var n = 0
        while !(toggle.exists && toggle.isHittable) && n < 4 { app.collectionViews.firstMatch.swipeDown(velocity: .slow); n += 1 }
        if toggle.label == "Show muscle figures" { toggle.tap(); sleep(1) }
        XCTAssertEqual(toggle.label, "Hide muscle figures")
        XCTAssertGreaterThan(el("muscleStrip").frame.height, 43)
    }

    // MARK: Every control named and big enough

    /// The rest line under a set is the one deliberate exception: a 20 pt strip between two 44 pt rows of buttons, so a
    /// taller target would take taps meant for the check above it. "Set Rest Timer for All Sets" is the large way in.
    private func audit(_ state: String) {
        guard let root = try? app.snapshot() else { return XCTFail("no snapshot") }
        let screen = root.frame
        var problems: [String] = [], count = 0
        func walk(_ e: XCUIElementSnapshot, inside parent: XCUIElementSnapshot?) {
            // A Menu is one labelled button with UIKit's own unlabelled button of the same size inside it.
            let isMenuInner = parent.map {
                $0.elementType == .button && !$0.label.isEmpty && $0.frame.insetBy(dx: -12, dy: -12).contains(e.frame)
            } ?? false
            // "Sheet Grabber" is the system's.
            if !isMenuInner, e.label != "Sheet Grabber", e.elementType == .button || e.elementType == .popUpButton, !e.frame.isEmpty, screen.contains(CGPoint(x: e.frame.midX, y: e.frame.midY)) {
                count += 1
                let name = e.identifier.isEmpty ? "'\(e.label)'" : e.identifier
                if e.label.trimmingCharacters(in: .whitespaces).isEmpty { problems.append("\(name): no label at \(e.frame) in \(parent?.elementType.rawValue ?? 0) '\(parent?.label ?? "")' \(parent?.frame ?? .zero)") }
                let needed: CGFloat = e.identifier.hasPrefix("rest-") ? 20 : 44
                if e.frame.width < 43.5 || e.frame.height < needed - 0.5 {
                    problems.append("\(name): \(Int(e.frame.width))x\(Int(e.frame.height))")
                }
            }
            e.children.forEach { walk($0, inside: e) }
        }
        walk(root, inside: nil)
        XCTAssertGreaterThan(count, 8, "\(state): too few buttons, the audit saw the wrong screen")
        XCTAssert(problems.isEmpty, "\(state): " + problems.joined(separator: ", "))
    }

    func testEveryControlIsNamedAndBigEnough() {
        continueAfterFailure = true
        openWorkout()
        audit("idle")
        scrollTo(app.buttons["check-0-0"], in: app.collectionViews.firstMatch, maxSwipes: 4)
        app.buttons["weight-0-0"].tap()
        wait(app.buttons["key-dot"], 3); sleep(1)
        audit("weight keypad")
        app.buttons["key-next"].tap()
        wait(app.buttons["key-rpe"], 3)
        audit("reps keypad")
        app.buttons["key-rpe"].tap()
        sleep(1)
        audit("RPE")
        app.buttons["8"].firstMatch.tap()
        app.buttons["check-0-0"].tap()
        wait(app.buttons["timer-skip"], 3); sleep(1)
        audit("resting")
        XCTAssertEqual(app.buttons["check-0-0"].value as? String, "Set 1")
        XCTAssertEqual(app.buttons["setType-0-0"].label, "Set 1 type: normal")
        XCTAssert((app.buttons["timerButton"].value as? String ?? "").hasSuffix("remaining"), "timer value: \(app.buttons["timerButton"].value ?? "")")
        app.buttons["timer-skip"].tap()
        XCTAssert(waitGone(app.buttons["timer-skip"]))
        app.buttons["timerButton"].tap()
        wait(app.buttons["timer-hide"], 3); sleep(1)
        audit("timer presets")
    }

    /// The whole key answers, not just the glyph in its middle (tapped near a corner).
    func testKeysAnswerNearTheirEdges() {
        continueAfterFailure = true
        openWorkout()
        scrollTo(app.buttons["reps-0-0"], in: app.collectionViews.firstMatch, maxSwipes: 4)
        app.buttons["reps-0-0"].tap()
        wait(app.buttons["key-7"], 3); sleep(1)
        let corner = CGVector(dx: 0.12, dy: 0.15)
        app.buttons["key-7"].coordinate(withNormalizedOffset: corner).tap()
        XCTAssertEqual(value("reps-0-0"), "7", "digit key corner")
        app.buttons["key-next"].coordinate(withNormalizedOffset: corner).tap()
        XCTAssert(app.buttons["key-dot"].waitForExistence(timeout: 2), "Next key corner")
        app.buttons["key-hide"].tap()
        XCTAssert(waitGone(app.buttons["key-hide"]))
        // Next after the reps ticked set 1 and started its rest: skip it to reach the presets.
        if app.buttons["timer-skip"].waitForExistence(timeout: 2) { app.buttons["timer-skip"].tap() }
        XCTAssert(waitGone(app.buttons["timer-skip"]))
        app.buttons["timerButton"].tap()
        let preset = wait(app.buttons["1:30"], 3)
        sleep(1)
        // Measured from the label's middle: the capsule is ~70 x 50 pt or wider on every phone.
        preset.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: 26, dy: 16)).tap()
        XCTAssert(app.buttons["timer-skip"].waitForExistence(timeout: 2), "preset capsule edge")
        if app.buttons["timer-skip"].exists { app.buttons["timer-skip"].tap() }
        app.buttons["finishButton"].coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5)).tap()
        XCTAssert(app.buttons["Complete Unfinished Sets"].waitForExistence(timeout: 2), "Finish capsule edge")
    }

    /// A second tap ~0.8 s after Finish lands on Share. The share sheet can open seconds later, so look late.
    func testSecondTapOnFinishNeverShares() {
        launch(cleanStart: false, extra: ["-gymlogScreen", "activeLastSet", "-gymlogResetTemplate", template])
        wait(app.buttons["finishButton"], 20)
        sleep(1)
        scrollTo(app.buttons["check-0-3"], in: app.collectionViews.firstMatch, maxSwipes: 4)
        app.buttons["check-0-3"].tap()
        sleep(1)
        let f = app.buttons["finishButton"].frame
        let point = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: f.midX, dy: f.midY))
        point.tap()
        let first = Date()
        Thread.sleep(forTimeInterval: 0.2)
        point.tap()
        print("SECOND TAP done \(Date().timeIntervalSince(first)) s after the first")
        sleep(6)
        XCTAssertFalse(app.otherElements["ActivityListView"].exists, "share sheet opened by the second tap")
        XCTAssert(app.buttons["summaryDone"].isHittable)
    }

    /// The summary's top row ignores the second tap of a double tap on Finish, then works.
    func testSummaryCloseWorksOnceSettled() {
        launch(cleanStart: false, extra: ["-gymlogScreen", "activeLastSet", "-gymlogResetTemplate", template])
        wait(app.buttons["finishButton"], 20)
        sleep(1)
        scrollTo(app.buttons["check-0-3"], in: app.collectionViews.firstMatch, maxSwipes: 4)
        app.buttons["check-0-3"].tap()
        sleep(1)
        app.buttons["finishButton"].tap()
        wait(app.buttons["summaryDone"])
        sleep(3)
        app.buttons["Close"].firstMatch.tap()
        XCTAssert(waitGone(app.buttons["summaryDone"]), "Close does nothing after the transition")
    }

    func testCancelPromptSaysWhatItDoes() {
        openWorkout()
        scrollTo(app.buttons["cancelWorkout"], in: app.collectionViews.firstMatch)
        app.buttons["cancelWorkout"].tap()
        XCTAssertEqual(wait(app.buttons["confirmCancelWorkout"], 3).label, "Discard Workout")
        wait(app.buttons["Keep Going"], 1).tap()
        XCTAssert(waitGone(app.buttons["confirmCancelWorkout"]))
        XCTAssert(app.buttons["finishButton"].exists, "Keep Going lost the workout")
    }
}
