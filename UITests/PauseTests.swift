import XCTest

/// Pause a workout, do another one, come back to it (or finish / discard it from the Start screen).
final class PauseTests: GymLogUITestCase {
    let first = "Chest Press Machine"
    let second = "Shoulder Press Machine"

    /// Saves docs/reference/shots/pause-<name>.png (and an attachment).
    func pauseShot(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = "pause-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
        try? screenshot.pngRepresentation.write(to: Self.shotsDir.appendingPathComponent("pause-\(name).png"))
    }

    func pausedCard(_ name: String) -> XCUIElement { app.buttons["paused-\(name)"] }

    func backToTop() { for _ in 0..<4 { app.swipeDown() } }

    /// Finishes the open workout from the sheet, discarding unchecked sets, and closes the summary.
    func finishOpenWorkout() {
        wait(app.buttons["finishButton"]).tap()
        if app.buttons["Discard Unfinished Sets"].waitForExistence(timeout: 2) { app.buttons["Discard Unfinished Sets"].tap() }
        wait(app.staticTexts["Great Job!"], 5)
        app.buttons["summaryDone"].tap()
        if app.alerts.buttons["Keep Original"].waitForExistence(timeout: 1) { app.alerts.buttons["Keep Original"].tap() }
        XCTAssert(waitGone(app.buttons["summaryDone"]))
    }

    /// Seconds from a history card's duration ("25s", "3m", "1h 2m").
    func durationSeconds(_ label: String) -> Int? {
        let regex = try! NSRegularExpression(pattern: #"(?:(\d+)h ?)?(?:(\d+)m)?(?:(\d+)s)?(?=,|$| )"#)
        for m in regex.matches(in: label, range: NSRange(label.startIndex..., in: label)) where m.range.length > 0 {
            func g(_ i: Int) -> Int { Range(m.range(at: i), in: label).flatMap { Int(label[$0]) } ?? 0 }
            return g(1) * 3600 + g(2) * 60 + g(3)
        }
        return nil
    }

    /// Pause A -> Start shows it -> start B -> "Pause It and Start New" -> two paused -> resume B, finish it ->
    /// resume A over an active workout ("Pause Current and Resume") -> A's values intact, no rest timer -> finish ->
    /// discard the leftover paused one -> History shows A and B with durations that leave out the paused time.
    func testPauseStartAnotherResumeFinish() {
        launch(extra: ["-gymlogResetTemplate", first])
        let aStart = Date()
        templateCard(first).tap()

        // A: set 1 at 85 lb, checked (starts its rest timer).
        app.buttons["weight-0-0"].tap()
        wait(app.buttons["key-8"]).tap()
        app.buttons["key-5"].tap()
        app.buttons["key-hide"].tap()
        app.buttons["check-0-0"].tap()
        wait(el("restBar"), 3)
        wait(app.buttons["pauseButton"])
        pauseShot("active")

        // Pause: sheet, mini bar and rest timer gone; A waits on Start.
        app.buttons["pauseButton"].tap()
        let aPaused = Date()
        XCTAssert(waitGone(app.buttons["finishButton"]))
        XCTAssertFalse(app.buttons["miniBar"].exists)
        backToTop()
        let cardA = wait(pausedCard(first))
        XCTAssert(cardA.label.contains("1 of 4 sets"), cardA.label)
        pauseShot("start-one")

        // B starts normally while A is paused.
        templateCard(second).tap()
        wait(app.buttons["check-0-0"]).tap()
        if app.buttons["timer-skip"].waitForExistence(timeout: 2) { app.buttons["timer-skip"].tap() }
        minimiseSheet()
        wait(app.buttons["miniBar"])

        // Starting something else while B is active offers "Pause It and Start New" first.
        backToTop()
        wait(app.buttons["startEmpty"]).tap()
        let pauseAndStart = wait(app.buttons["Pause It and Start New"])
        pauseShot("start-prompt")
        pauseAndStart.tap()
        wait(app.buttons["finishButton"])
        cancelActiveWorkoutViaUI() // the empty workout
        backToTop()
        wait(pausedCard(second))
        XCTAssert(pausedCard(first).exists)
        XCTAssertLessThan(pausedCard(second).frame.minY, pausedCard(first).frame.minY, "most recently paused first")
        pauseShot("start-two")

        // Resume B (nothing active: no prompt) and finish it.
        pausedCard(second).tap()
        wait(app.buttons["finishButton"])
        XCTAssertEqual(app.buttons["check-0-0"].label, "Uncheck set")
        finishOpenWorkout()

        // An empty workout is active; resuming A asks first.
        backToTop()
        wait(app.buttons["startEmpty"]).tap()
        wait(app.buttons["finishButton"])
        minimiseSheet()
        wait(app.buttons["miniBar"])
        backToTop()
        wait(pausedCard(first)).tap()
        let pauseAndResume = wait(app.buttons["Pause Current and Resume"])
        XCTAssert(app.buttons["Finish Current and Resume"].exists)
        pauseShot("resume-prompt")
        pauseAndResume.tap()
        let aResumed = Date()

        // A is back with its values and checked set; resuming did not restart a rest timer.
        wait(app.buttons["finishButton"])
        XCTAssertEqual(value("weight-0-0"), "85")
        XCTAssertEqual(app.buttons["check-0-0"].label, "Uncheck set")
        XCTAssertFalse(el("restBar").exists, "resume restarted the rest timer")
        app.buttons["check-0-1"].tap()
        if app.buttons["timer-skip"].waitForExistence(timeout: 2) { app.buttons["timer-skip"].tap() }
        finishOpenWorkout()
        let aEnd = Date()

        // The empty workout paused by "Pause Current and Resume": discard it (confirm first).
        backToTop()
        let menu = wait(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'pausedMenu-'")).firstMatch)
        menu.tap()
        wait(app.buttons["Discard"]).tap()
        wait(app.buttons["Discard Workout"]).tap()
        XCTAssert(waitGone(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'paused-'")).firstMatch))
        XCTAssertFalse(app.staticTexts["Paused"].exists)

        // History: B (started later) then A; A's duration leaves out the paused stretch.
        tab("History")
        let cards = app.buttons.matching(identifier: "historyCard")
        wait(cards.firstMatch)
        let bLabel = cards.element(boundBy: 0).label, aLabel = cards.element(boundBy: 1).label
        XCTAssert(bLabel.hasPrefix(second), bLabel)
        XCTAssert(aLabel.hasPrefix(first), aLabel)
        let wall = aEnd.timeIntervalSince(aStart), pausedWall = aResumed.timeIntervalSince(aPaused)
        guard let aDuration = durationSeconds(aLabel) else { return XCTFail("no duration in \(aLabel)") }
        XCTAssertLessThanOrEqual(Double(aDuration), wall - pausedWall + 5, "A \(aDuration)s, wall \(wall)s, paused \(pausedWall)s: \(aLabel)")
        XCTAssertGreaterThan(pausedWall, 20)
        pauseShot("history")
    }

    /// A paused workout survives a kill (still paused, nothing active) and can be discarded after confirming.
    func testPausedSurvivesRelaunchAndDiscard() {
        launch()
        templateCard(first).tap()
        wait(app.buttons["check-0-0"]).tap()
        wait(app.buttons["pauseButton"]).tap()
        XCTAssert(waitGone(app.buttons["finishButton"]))

        app.terminate()
        launch(cleanStart: false)
        XCTAssertFalse(app.buttons["finishButton"].waitForExistence(timeout: 3), "paused workout came back as active")
        XCTAssertFalse(app.buttons["miniBar"].exists)
        let card = wait(pausedCard(first), 5)
        XCTAssert(card.label.contains("1 of 4 sets"), card.label)

        app.buttons["pausedMenu-\(first)"].tap()
        wait(app.buttons["Discard"]).tap()
        let confirm = wait(app.buttons["Discard Workout"])
        // Dismissing the dialog (tap outside it; iOS 26 shows no Cancel row) keeps it.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        XCTAssert(waitGone(confirm))
        XCTAssert(card.waitForExistence(timeout: 2))
        app.buttons["pausedMenu-\(first)"].tap()
        wait(app.buttons["Discard"]).tap()
        XCTAssert(confirm.waitForExistence(timeout: 3))
        app.buttons["Discard Workout"].tap()
        XCTAssert(waitGone(card))
    }

    // MARK: Session flows (WorkoutSession.finish / pause / resume driven through the UI)

    /// Finish a paused workout from Start without resuming: the same finish prompt, summary and History card.
    func testFinishPausedFromStartWithoutResuming() {
        launch(extra: ["-gymlogResetTemplate", first])
        templateCard(first).tap()
        wait(app.buttons["check-0-0"]).tap()
        wait(app.buttons["pauseButton"]).tap()
        XCTAssert(waitGone(app.buttons["finishButton"]))
        backToTop()
        wait(app.buttons["pausedMenu-\(first)"]).tap()
        wait(app.buttons["Finish"]).tap()
        wait(app.buttons["Discard Unfinished Sets"]).tap() // 3 unchecked sets: same prompt as the sheet
        wait(app.staticTexts["Great Job!"], 5)
        app.buttons["summaryDone"].tap()
        if app.alerts.buttons["Keep Original"].waitForExistence(timeout: 1) { app.alerts.buttons["Keep Original"].tap() }
        XCTAssert(waitGone(pausedCard(first)))
        XCTAssertFalse(app.buttons["miniBar"].exists, "finishing a paused workout must not leave anything active")
        XCTAssert(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Chest Press' AND label CONTAINS '1 set'")).firstMatch
            .waitForExistence(timeout: 3) || app.staticTexts["Today"].exists)
        tab("History")
        let card = wait(app.buttons.matching(identifier: "historyCard").firstMatch)
        XCTAssert(card.label.hasPrefix(first) && card.label.contains("1 × Chest"), card.label)
    }

    /// "Finish Current and Resume": the active workout lands in History, the paused one comes back intact.
    func testFinishCurrentAndResume() {
        launch(extra: ["-gymlogResetTemplate", first])
        templateCard(first).tap()
        wait(app.buttons["check-0-0"]).tap()
        if app.buttons["timer-skip"].waitForExistence(timeout: 2) { app.buttons["timer-skip"].tap() }
        app.buttons["pauseButton"].tap()
        XCTAssert(waitGone(app.buttons["finishButton"]))
        templateCard(second).tap()
        wait(app.buttons["check-0-0"]).tap()
        if app.buttons["timer-skip"].waitForExistence(timeout: 2) { app.buttons["timer-skip"].tap() }
        minimiseSheet()
        wait(app.buttons["miniBar"])
        backToTop()
        wait(pausedCard(first)).tap()
        wait(app.buttons["Finish Current and Resume"]).tap()
        if app.alerts.buttons["Keep Original"].waitForExistence(timeout: 2) { app.alerts.buttons["Keep Original"].tap() }
        wait(app.buttons["finishButton"], 5)
        XCTAssertEqual(app.buttons["check-0-0"].label, "Uncheck set") // A's checked set survived
        XCTAssertFalse(el("restBar").exists)
        minimiseSheet()
        tab("History")
        let card = wait(app.buttons.matching(identifier: "historyCard").firstMatch)
        XCTAssert(card.label.hasPrefix(second), card.label)
        cancelActiveWorkoutViaUI()
    }

    /// Tapping another template while one is active: "Pause It and Start New" pauses the current one.
    func testPauseItAndStartNewFromATemplate() {
        launch()
        templateCard(first).tap()
        wait(app.buttons["check-0-0"]).tap()
        if app.buttons["timer-skip"].waitForExistence(timeout: 2) { app.buttons["timer-skip"].tap() }
        minimiseSheet()
        wait(app.buttons["miniBar"])
        templateCard(second).tap()
        wait(app.buttons["Pause It and Start New"]).tap()
        wait(app.buttons["finishButton"], 5)
        XCTAssert(app.staticTexts[second].exists || app.staticTexts.matching(NSPredicate(format: "label == %@", second)).count > 0)
        minimiseSheet()
        backToTop()
        let card = wait(pausedCard(first))
        XCTAssert(card.label.contains("1 of 4 sets"), card.label)
        cancelActiveWorkoutViaUI()
        app.buttons["pausedMenu-\(first)"].tap()
        wait(app.buttons["Discard"]).tap()
        wait(app.buttons["Discard Workout"]).tap()
        XCTAssert(waitGone(card))
    }
}
