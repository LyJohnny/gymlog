import XCTest

/// Refine pass 3: History scrolling, the in-app workout prompt, the workout muscle strip.
final class Refine3Tests: GymLogUITestCase {
    private func refineShot(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = "refine3-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
        try? screenshot.pngRepresentation.write(to: Self.shotsDir.appendingPathComponent("refine3-\(name).png"))
    }

    /// Frames of the things that should never jump, for the log.
    private func historyFrames(_ step: String) {
        let picker = app.descendants(matching: .any)["historyMode"].firstMatch
        let search = app.searchFields.firstMatch.exists ? app.searchFields.firstMatch : app.textFields["historySearch"]
        let title = app.descendants(matching: .any)["screenTitle-History"].firstMatch
        let card = app.buttons.matching(identifier: "historyCard").firstMatch
        func y(_ e: XCUIElement) -> String { e.exists ? String(format: "%.0f-%.0f", e.frame.minY, e.frame.maxY) : "gone" }
        print("[hist] \(step): nav \(y(title)) search \(y(search)) picker \(y(picker)) firstCard \(y(card))")
    }

    /// Slow drags of a fixed distance in the List, then mode switches, with screenshots and frame logs at each step.
    /// `REFINE3_PREFIX` names the screenshot set (before / after).
    func testHistoryScrollShots() {
        let prefix = ProcessInfo.processInfo.environment["REFINE3_PREFIX"] ?? "after"
        launch()
        tab("History")
        wait(app.buttons.matching(identifier: "historyCard").firstMatch, 10)
        sleep(1)
        historyFrames("0 top")
        refineShot("\(prefix)-history-0")
        let mid = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
        // Small steps first (where the search drawer and large title collapse), then bigger ones.
        for (i, dy) in [-40.0, -40, -80, -160, -300].enumerated() {
            mid.press(forDuration: 0.05, thenDragTo: mid.withOffset(CGVector(dx: 0, dy: dy)), withVelocity: 150, thenHoldForDuration: 0.3)
            sleep(1)
            historyFrames("\(i + 1) down \(Int(-dy))")
            refineShot("\(prefix)-history-\(i + 1)")
        }
        // Back up in small steps.
        for (i, dy) in [120.0, 120, 200, 400].enumerated() {
            mid.press(forDuration: 0.05, thenDragTo: mid.withOffset(CGVector(dx: 0, dy: dy)), withVelocity: 150, thenHoldForDuration: 0.3)
            sleep(1)
            historyFrames("\(i + 6) up \(Int(dy))")
            refineShot("\(prefix)-history-\(i + 6)")
        }
        // Mode switches from the top.
        app.buttons["Calendar"].firstMatch.tap()
        sleep(1)
        historyFrames("calendar")
        refineShot("\(prefix)-history-mode-calendar")
        app.buttons["Weeks"].firstMatch.tap()
        sleep(1)
        historyFrames("weeks")
        refineShot("\(prefix)-history-mode-weeks")
        app.buttons["List"].firstMatch.tap()
        sleep(1)
        historyFrames("list again")
        refineShot("\(prefix)-history-mode-list")
    }

    // MARK: Workout prompt

    private let template = "Chest Press Machine"
    private var prompt: XCUIElement { el("appPrompt") }

    private func openCancelPrompt() {
        let cancel = app.buttons["cancelWorkout"]
        scrollTo(cancel, in: app.collectionViews.firstMatch)
        cancel.tap()
        wait(prompt, 3, "cancel prompt")
    }

    /// Cancel Workout: backdrop and Keep Going keep the workout, the red button cancels it.
    func testCancelPromptButtonsAndBackdrop() {
        launch()
        templateCard(template).tap()
        wait(app.buttons["check-0-0"]).tap()
        if app.buttons["timer-skip"].waitForExistence(timeout: 2) { app.buttons["timer-skip"].tap() }
        openCancelPrompt()
        XCTAssert(app.staticTexts["Cancel Workout?"].exists)
        XCTAssert(app.staticTexts["Are you sure you want to cancel this workout? All progress will be lost."].exists)
        refineShot("prompt-cancel")
        // Backdrop (above the card) = the safe choice.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap()
        XCTAssert(waitGone(prompt), "backdrop did not close the prompt")
        XCTAssert(app.buttons["finishButton"].exists, "backdrop cancelled the workout")
        XCTAssertEqual(app.buttons["check-0-0"].label, "Uncheck set", "backdrop lost the ticked set")
        openCancelPrompt()
        app.buttons["Keep Going"].tap()
        XCTAssert(waitGone(prompt))
        XCTAssert(app.buttons["finishButton"].exists, "Keep Going cancelled the workout")
        openCancelPrompt()
        app.buttons["confirmCancelWorkout"].tap()
        XCTAssert(waitGone(app.buttons["finishButton"]), "Discard Workout did not cancel")
        XCTAssertFalse(app.buttons["miniBar"].exists)
    }

    /// Finish with unticked sets and discarding a paused workout use the same card.
    func testFinishAndDiscardPausedPrompts() {
        launch()
        templateCard(template).tap()
        wait(app.buttons["check-0-0"]).tap()
        if app.buttons["timer-skip"].waitForExistence(timeout: 2) { app.buttons["timer-skip"].tap() }
        app.buttons["finishButton"].tap()
        wait(prompt, 3, "finish prompt")
        XCTAssert(app.staticTexts["Finish Workout?"].exists)
        XCTAssert(app.buttons["Complete Unfinished Sets"].exists && app.buttons["Discard Unfinished Sets"].exists)
        refineShot("prompt-finish")
        app.buttons["Cancel"].tap()
        XCTAssert(waitGone(prompt))
        XCTAssert(app.buttons["finishButton"].exists, "Cancel finished the workout")

        app.buttons["pauseButton"].tap()
        XCTAssert(waitGone(app.buttons["finishButton"]))
        for _ in 0..<4 { app.swipeDown() }
        let card = wait(app.buttons["paused-\(template)"])
        app.buttons["pausedMenu-\(template)"].tap()
        wait(app.buttons["Discard"]).tap()
        wait(prompt, 3, "discard prompt")
        XCTAssert(app.staticTexts["Discard Workout?"].exists)
        refineShot("prompt-discard-paused")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap()
        XCTAssert(waitGone(prompt))
        XCTAssert(card.exists, "backdrop discarded the paused workout")
        app.buttons["pausedMenu-\(template)"].tap()
        wait(app.buttons["Discard"]).tap()
        wait(app.buttons["Discard Workout"]).tap()
        XCTAssert(waitGone(card))
    }

    /// The prompt at accessibility XL text: card fits or scrolls, every button reachable.
    func testPromptAccessibilityXL() {
        launch(extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"])
        templateCard(template).tap()
        // The finish prompt is the tallest (three buttons); the footer's Cancel Workout is many swipes down here.
        wait(app.buttons["finishButton"]).tap()
        wait(prompt, 3, "finish prompt")
        sleep(1)
        refineShot("prompt-finish-axl")
        let cancel = app.buttons["Cancel"]
        scrollTo(cancel, in: prompt, maxSwipes: 3)
        XCTAssert(cancel.isHittable)
        cancel.tap()
        XCTAssert(waitGone(prompt))
        XCTAssert(app.buttons["finishButton"].exists)
    }

    // MARK: Workout muscle strip

    /// Adds Lat Pulldown to the Chest Press workout: nothing done and chest + lats to do, then chest done (and no
    /// longer to do) after ticking a chest set. Pass 5: the strip counts the whole day, read from its spoken value.
    func testMuscleStripCountsTickedSets() {
        launch()
        templateCard(template).tap()
        let strip = wait(el("muscleStrip"), 5, "muscle strip")
        if strip.frame.height < 52 { app.buttons["muscleStripToggle"].tap() } // an earlier run left it collapsed
        func spoken() -> String { (strip.value as? String) ?? "" }
        func toDo() -> String { spoken().components(separatedBy: "To do:").dropFirst().first ?? "" }
        XCTAssert(spoken().hasPrefix("Nothing worked yet today."), spoken())
        XCTAssert(toDo().contains("chest"), spoken())
        // The strip's figures are taller since pass 5: "Add Exercises" starts below the fold.
        scrollTo(app.buttons["addExercises"], in: app.collectionViews.firstMatch)
        wait(app.buttons["addExercises"]).tap()
        let search = wait(app.searchFields.firstMatch)
        search.tap()
        search.typeText("lat")
        wait(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Lat Pulldown (Cable)'")).firstMatch).tap()
        wait(app.buttons["pickerAdd"], 3).tap()
        XCTAssert(waitGone(app.buttons["pickerAdd"]))
        XCTAssert(waitUntil(3) { toDo().contains("lats") && toDo().contains("chest") }, "after adding: \(spoken())")
        var up = 0 // back to the top of the list (one swipe at a time: a swipe at the top would minimise the sheet)
        while !(app.buttons["check-0-0"].exists && app.buttons["check-0-0"].isHittable && strip.isHittable) && up < 4 {
            app.collectionViews.firstMatch.swipeDown(velocity: .slow); up += 1
        }
        refineShot("strip-expanded-0done")
        app.buttons["check-0-0"].tap()
        if app.buttons["timer-skip"].waitForExistence(timeout: 2) { app.buttons["timer-skip"].tap() }
        XCTAssert(waitUntil(3) { spoken().hasPrefix("Worked today: chest.") && !toDo().contains("chest") && toDo().contains("lats") },
                  "after ticking: \(spoken())")
        refineShot("strip-expanded-1done")
        app.buttons["muscleStripToggle"].tap()
        sleep(1)
        XCTAssertLessThan(strip.frame.height, 52, "collapsed strip is not one line")
        refineShot("strip-collapsed-1done")
        strip.tap()
        wait(app.navigationBars["Muscles Today"], 3, "muscle sheet")
        sleep(1)
        refineShot("strip-sheet")
        app.navigationBars["Muscles Today"].buttons["Close"].tap()
        app.buttons["muscleStripToggle"].tap() // leave it expanded
        cancelActiveWorkoutViaUI()
    }

    func testMuscleStripAccessibilityXL() {
        launch(extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"])
        templateCard(template).tap()
        wait(el("muscleStrip"), 5)
        sleep(1)
        refineShot("strip-axl")
        // The next test's launch cancels the workout (the footer is many swipes down at this text size).
    }

    // MARK: Profile

    func testProfileBodyAndWeekDiagram() {
        launch(extra: ["-gymlogSeedMeasurements", "YES"])
        tab("Profile")
        let height = wait(app.buttons["bodyHeight"], 10)
        sleep(1)
        refineShot("profile-body")
        height.tap()
        wait(app.buttons["saveHeight"]).tap()
        XCTAssert(waitUntil(3) { self.app.buttons["bodyHeight"].label.contains("′") }, app.buttons["bodyHeight"].label)
        app.buttons["bodyWeight"].tap()
        wait(app.navigationBars["Body Weight"], 3)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        sleep(1)
        refineShot("profile-body-filled")
        // `-gymlogScreen muscles` scrolls Profile to the muscles card.
        app.terminate()
        launch(cleanStart: false, extra: ["-gymlogScreen", "muscles"])
        let diagram = wait(el("weekMuscleDiagram"), 10)
        XCTAssert(waitUntil(5) { diagram.isHittable })
        XCTAssert(el("weekNotHit").label.hasPrefix("Not hit yet") || el("weekNotHit").label.hasPrefix("Every"))
        sleep(2)
        refineShot("profile-week-diagram")
    }
}
