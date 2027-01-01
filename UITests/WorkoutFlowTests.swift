import XCTest

final class WorkoutFlowTests: GymLogUITestCase {
    /// (a) Johnny's main loop: template -> sets -> rest timer -> finish -> Start/History -> Perform Again -> cancel.
    func testA_MainLoop() {
        launch(extra: ["-gymlogResetTemplate", "Chest Press Machine"])
        let card = templateCard("Chest Press Machine")
        shot("a", "01-start")
        card.tap()

        // Active workout with 4 sets and placeholders.
        wait(app.buttons["check-0-0"])
        XCTAssert(app.buttons["check-0-3"].exists)
        XCTAssertFalse(app.buttons["check-0-4"].exists)
        // Placeholders are the reset template's values (80x10, 90x9, 90x8, 90x8).
        XCTAssertEqual(value("weight-0-0"), "80")
        XCTAssertEqual(value("reps-0-0"), "10")
        XCTAssertEqual(value("reps-0-3"), "8")
        shot("a", "02-active")

        // Check set 1: row done, rest bar counts down, timer panel up.
        app.buttons["check-0-0"].tap()
        XCTAssertEqual(app.buttons["check-0-0"].label, "Uncheck set")
        let bar = wait(el("restBar"), 3)
        let first = seconds(bar.value as? String ?? "")
        XCTAssertGreaterThan(first, 0)
        XCTAssert(waitUntil(4) { self.seconds(self.el("restBar").value as? String ?? "") < first }, "countdown did not move")
        wait(app.buttons["timer-skip"])
        shot("a", "03-resting")

        // Skip from the timer panel.
        app.buttons["timer-skip"].tap()
        XCTAssert(waitGone(el("restBar")))

        // Set 2 reps = 7 on the keypad; Next ticks it and starts its rest, like the check.
        app.buttons["reps-0-1"].tap()
        wait(app.buttons["key-9"])
        app.buttons["key-7"].tap()
        XCTAssertEqual(value("reps-0-1"), "7")
        shot("a", "04-keypad")
        app.buttons["key-next"].tap()
        XCTAssertEqual(app.buttons["check-0-1"].label, "Uncheck set")
        XCTAssert(app.buttons["key-dot"].waitForExistence(timeout: 2), "Next did not move on to set 3's weight")
        app.buttons["key-hide"].tap()
        XCTAssertEqual(value("reps-0-1"), "7")
        let before = seconds(wait(el("restBar"), 3).value as? String ?? "")
        app.buttons["timer-plus15"].tap()
        let after = seconds(el("restBar").value as? String ?? "")
        XCTAssertGreaterThanOrEqual(after, before + 13, "+15 did not add time (\(before) -> \(after))")
        shot("a", "05-plus15")
        app.buttons["timer-skip"].tap()

        // 5 s rest on set 3 via the rest-line editor, check it, toast shows.
        app.buttons["rest-0-2"].tap()
        let wheel = wait(app.pickerWheels.firstMatch)
        wheel.adjust(toPickerWheelValue: "0:05")
        app.navigationBars.buttons["Save"].firstMatch.tap()
        XCTAssert(waitUntil(3) { self.app.buttons["rest-0-2"].label.contains("0:05") }, "rest not 0:05: \(app.buttons["rest-0-2"].label)")
        app.buttons["check-0-2"].tap()
        let toast = wait(el("toast").firstMatch, 10)
        XCTAssert(toast.label.hasPrefix("Rest Complete"), toast.label)
        shot("a", "06-toast")

        // Add a set, delete it by swipe.
        app.buttons["addSet-0"].tap()
        wait(app.buttons["check-0-4"])
        let row = app.cells.containing(.button, identifier: "check-0-4").firstMatch
        row.swipeLeft()
        wait(app.buttons["Delete"]).tap()
        XCTAssert(waitGone(app.buttons["check-0-4"]))

        // Set 4 -> warm-up.
        app.buttons["setType-0-3"].tap()
        wait(app.buttons["Warm-up (W)"]).tap()
        XCTAssert(waitUntil(3) { self.value("setType-0-3") == "W" }, "type not W: \(value("setType-0-3"))")
        shot("a", "07-warmup")

        // Minimise, mini bar above the tab bar, expand.
        minimiseSheet()
        let mini = wait(app.buttons["miniBar"], 5)
        XCTAssert(waitGone(app.buttons["finishButton"]))
        shot("a", "08-minimised")
        XCTAssertLessThan(mini.frame.maxY, tabBar.frame.maxY)
        mini.tap()
        wait(app.buttons["finishButton"])

        // Finish with an unfinished set -> prompt -> complete -> summary.
        app.buttons["finishButton"].tap()
        wait(app.buttons["Complete Unfinished Sets"])
        shot("a", "09-finish-prompt")
        app.buttons["Complete Unfinished Sets"].tap()
        wait(el("summaryHero"))
        shot("a", "10-summary")
        app.buttons["summaryDone"].tap()
        if app.alerts.buttons["Keep Original"].waitForExistence(timeout: 1) { app.alerts.buttons["Keep Original"].tap() }
        XCTAssert(waitGone(app.buttons["summaryDone"]))

        // Start: green check + Today chip.
        for _ in 0..<4 { app.swipeDown() } // the tap scrolled the grid; back to the top
        wait(app.staticTexts["Today"], 3)
        XCTAssert(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Chest Press' AND label CONTAINS 'set'")).firstMatch.exists)
        shot("a", "11-start-today")
        // Done-today templates move to the end of the grid (default "Recent" sort).
        let doneCard = app.buttons["template-Chest Press Machine"]
        scrollTo(doneCard, maxSwipes: 12)
        XCTAssert(waitUntil(3) { doneCard.label.contains("done today") }, doneCard.label)
        shot("a", "11b-start-done-card")

        // History: first card is this workout, 4 sets.
        tab("History")
        let historyCard = wait(app.buttons.matching(identifier: "historyCard").firstMatch, 5)
        XCTAssert(historyCard.label.contains("Chest Press Machine"), historyCard.label)
        XCTAssert(historyCard.label.contains("4 × Chest Press"), historyCard.label)
        shot("a", "12-history")
        historyCard.tap()
        let again = wait(app.buttons["Perform Again"])
        let set2 = wait(app.staticTexts["detailSet-0-1"])
        XCTAssertEqual(set2.label, "90 lb × 7", "set 2 in detail")
        shot("a", "13-detail")
        scrollTo(again)
        again.tap()
        wait(app.buttons["finishButton"])
        XCTAssertEqual(value("reps-0-1"), "7")
        shot("a", "14-perform-again")
        cancelActiveWorkoutViaUI()
        XCTAssertFalse(app.buttons["miniBar"].exists)
    }

    /// (g) Kill and relaunch mid-rest: workout and countdown come back.
    func testG_RelaunchMidRest() {
        launch()
        templateCard("Chest Press Machine").tap()
        wait(app.buttons["check-0-0"])
        app.buttons["rest-0-0"].tap()
        wait(app.pickerWheels.firstMatch).adjust(toPickerWheelValue: "2:00")
        app.navigationBars.buttons["Save"].firstMatch.tap()
        app.buttons["check-0-0"].tap()
        let start = seconds(wait(el("restBar"), 3).value as? String ?? "")
        XCTAssertGreaterThan(start, 100)
        app.terminate()
        sleep(3)
        launch(cleanStart: false)
        wait(app.buttons["finishButton"], 10, "workout sheet not restored")
        let bar = wait(el("restBar"), 5, "rest bar not restored")
        let left = seconds(bar.value as? String ?? "")
        XCTAssert(left < start && left > start - 30, "countdown \(start) -> \(left)")
        XCTAssertEqual(app.buttons["check-0-0"].label, "Uncheck set")
        shot("g", "01-relaunched")
        cancelActiveWorkoutViaUI()
    }

    /// (b) Empty workout -> add Lat Pulldown -> keypad entry -> finish -> save as template.
    func testB_EmptyWorkout() {
        launch()
        wait(app.buttons["startEmpty"], 240).tap()
        wait(app.buttons["addExercises"]).tap()
        let search = wait(app.searchFields.firstMatch)
        search.tap()
        search.typeText("lat")
        wait(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Lat Pulldown (Cable)'")).firstMatch).tap()
        shot("b", "00-picker")
        wait(app.buttons["pickerAdd"], 3, "picker add button").tap()
        wait(app.buttons["check-0-0"])
        if !app.buttons["check-0-1"].exists { app.buttons["addSet-0"].tap() }
        wait(app.buttons["check-0-1"])
        shot("b", "01-added")

        // Set 1: weight 102.5 via "1 0 3 . 5", backspace twice -> "10", then "2 . 5" -> 102.5; reps 10 then + -> 11, - -> 10.
        app.buttons["weight-0-0"].tap()
        for k in ["key-1", "key-0", "key-3", "key-dot", "key-5"] { app.buttons[k].tap() }
        XCTAssertEqual(value("weight-0-0"), "103.5")
        app.buttons["key-back"].tap(); app.buttons["key-back"].tap(); app.buttons["key-back"].tap()
        for k in ["key-2", "key-dot", "key-5"] { app.buttons[k].tap() }
        XCTAssertEqual(value("weight-0-0"), "102.5")
        app.buttons["key-plus"].tap()
        XCTAssertEqual(value("weight-0-0"), "107.5")
        app.buttons["key-minus"].tap()
        XCTAssertEqual(value("weight-0-0"), "102.5")
        app.buttons["key-next"].tap()
        app.buttons["key-1"].tap(); app.buttons["key-0"].tap()
        app.buttons["key-plus"].tap()
        XCTAssertEqual(value("reps-0-0"), "11")
        app.buttons["key-minus"].tap()
        XCTAssertEqual(value("reps-0-0"), "10")
        shot("b", "02-keypad")
        app.buttons["key-next"].tap() // -> set 2 weight
        app.buttons["key-1"].tap(); app.buttons["key-0"].tap(); app.buttons["key-0"].tap()
        app.buttons["key-next"].tap()
        app.buttons["key-8"].tap()
        XCTAssertEqual(value("weight-0-1"), "100")
        XCTAssertEqual(value("reps-0-1"), "8")
        // Field must stay visible above the keypad.
        XCTAssert(app.buttons["reps-0-1"].isHittable, "focused field hidden behind the keypad")
        app.buttons["key-hide"].tap()
        // Next after set 1's reps ticked it; set 2 (Next after its weight only) is ticked here.
        XCTAssertEqual(app.buttons["check-0-0"].label, "Uncheck set")
        app.buttons["check-0-1"].tap()
        if app.buttons["timer-skip"].waitForExistence(timeout: 2) { app.buttons["timer-skip"].tap() }
        app.buttons["finishButton"].tap()
        if app.buttons["Discard Unfinished Sets"].waitForExistence(timeout: 2) { app.buttons["Discard Unfinished Sets"].tap() }
        wait(el("summaryHero"))
        shot("b", "03-summary")
        app.buttons["summaryDone"].tap()

        // History "Save as Template".
        tab("History")
        let card = wait(app.buttons.matching(identifier: "historyCard").firstMatch)
        XCTAssert(card.label.contains("Lat Pulldown"), card.label)
        let name = card.label.components(separatedBy: ",").first ?? ""
        app.buttons.matching(identifier: "historyCardMenu").firstMatch.tap()
        wait(app.buttons["Save as Template"]).tap()
        wait(app.alerts.buttons["OK"]).tap()
        tab("Start Workout")
        _ = templateCard(name, timeout: 5)
        shot("b", "04-template-on-start")
        // Clean up the extra template so reruns stay tidy.
        app.buttons["templateMenu-\(name)"].firstMatch.tap()
        wait(app.buttons["Delete"]).tap()
        wait(app.buttons["Delete Template"]).tap()
    }

    /// The keypad must never hide the field it is typing into: 9 sets, walk every field with Next.
    func testKeypadKeepsFocusedFieldVisible() {
        launch()
        templateCard("Chest Press Machine").tap()
        wait(app.buttons["check-0-0"])
        var count = 0
        while app.buttons["check-0-\(count)"].exists { count += 1 }
        for _ in count..<9 {
            let add = app.buttons["addSet-0"]
            scrollTo(add, in: app.collectionViews.firstMatch)
            add.tap()
        }
        XCTAssertNotEqual(value("weight-0-8"), "empty", "an added set came up blank")
        app.swipeDown(velocity: .slow) // back to the top of the list (not enough to minimise)
        if !app.buttons["weight-0-0"].isHittable { app.collectionViews.firstMatch.swipeDown() }
        app.buttons["weight-0-0"].tap()
        for set in 0..<9 {
            for kind in ["weight", "reps"] {
                let field = app.buttons["\(kind)-0-\(set)"]
                XCTAssert(waitUntil(2) { field.exists && field.isHittable }, "\(kind) of set \(set + 1) hidden behind the keypad")
                if set == 8 && kind == "reps" { shot("a", "15-keypad-last-set") } else { app.buttons["key-next"].tap() }
            }
        }
        XCTAssertEqual(app.buttons["key-next"].label, "Done")
        app.buttons["key-next"].tap()
        XCTAssert(waitGone(app.buttons["key-1"]))
        XCTAssertEqual(app.buttons["check-0-0"].label, "Complete set", "Next ticked a set nothing was typed into")
        cancelActiveWorkoutViaUI()
    }
}
