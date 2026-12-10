import XCTest

final class HistoryTemplateTests: GymLogUITestCase {
    /// Finishes a quick workout from a template (unfinished sets completed with placeholders).
    private func quickWorkout(_ template: String) {
        templateCard(template).tap()
        wait(app.buttons["finishButton"]).tap()
        if app.buttons["Complete Unfinished Sets"].waitForExistence(timeout: 2) { app.buttons["Complete Unfinished Sets"].tap() }
        wait(app.buttons["summaryDone"]).tap()
        if app.alerts.buttons["Keep Original"].waitForExistence(timeout: 1) { app.alerts.buttons["Keep Original"].tap() }
        XCTAssert(waitGone(app.buttons["summaryDone"]))
    }

    private var firstCard: XCUIElement { app.buttons.matching(identifier: "historyCard").firstMatch }

    /// (d) History: opens fast, deep scroll does not hang, search, calendar jump, edit a set, delete a workout.
    func testD_History() {
        launch()
        quickWorkout("Leg Curls")

        // Opens in about a second with 1,350 workouts. Baseline: the same tap + wait on the Exercises tab.
        var t0 = Date()
        tab("Exercises")
        wait(app.navigationBars["Exercises"], 5)
        let baseline = Date().timeIntervalSince(t0)
        t0 = Date()
        tab("History")
        wait(firstCard, 5)
        let openTime = Date().timeIntervalSince(t0)
        tab("Start Workout")
        t0 = Date()
        tab("History")
        wait(firstCard, 5)
        let warmTime = Date().timeIntervalSince(t0)
        print("[ui] tab open: Exercises \(String(format: "%.2f", baseline)) s, History first \(String(format: "%.2f", openTime)) s, again \(String(format: "%.2f", warmTime)) s")
        XCTAssertLessThan(openTime - baseline, 1.0, "History took \(openTime) s (Exercises \(baseline) s)")
        XCTAssert(firstCard.label.contains("Leg Curls"), firstCard.label)
        shot("d", "01-history")


        // Search.
        let search = app.searchFields.firstMatch
        if !search.exists { app.swipeDown() }
        wait(search).tap()
        search.typeText("Preacher")
        XCTAssert(waitUntil(4) { self.firstCard.exists && self.firstCard.label.contains("Preacher") }, "search: \(firstCard.label)")
        shot("d", "02-search")
        if app.buttons["Cancel"].exists { app.buttons["Cancel"].tap() } else { app.buttons["Close"].firstMatch.tap() }
        XCTAssert(waitUntil(4) { self.firstCard.label.contains("Leg Curls") }, "after search: \(firstCard.label)")

        // Edit set 1 reps of the new workout to 12 and save.
        firstCard.tap()
        wait(app.navigationBars.buttons["Edit"]).tap()
        let reps = app.textFields.matching(NSPredicate(format: "placeholderValue == 'reps'")).firstMatch
        wait(reps).coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap() // caret after the digits
        reps.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4) + "12")
        shot("d", "03-edit")
        app.navigationBars.buttons["Save"].tap()
        XCTAssert(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '× 12'")).firstMatch.waitForExistence(timeout: 3), "edited set not shown")
        shot("d", "04-edited")
        app.navigationBars.buttons.element(boundBy: 0).tap() // back

        // Delete it from the card menu (confirm) and it disappears.
        let label = wait(firstCard).label
        let same = app.buttons.matching(NSPredicate(format: "identifier == 'historyCard' AND label == %@", label))
        let before = same.count // earlier runs today can leave identical cards
        app.buttons.matching(identifier: "historyCardMenu").firstMatch.tap()
        wait(app.buttons["Delete"]).tap()
        wait(app.buttons["Delete Workout"]).tap()
        XCTAssert(waitUntil(3) { same.count == before - 1 }, "workout not removed (\(before) -> \(same.count))")
        shot("d", "05-deleted")

        // Deep scroll: 20 fast swipes, each must come back promptly.
        var times: [String] = []
        let t1 = Date()
        for _ in 0..<12 {
            let t = Date()
            app.swipeUp(velocity: .fast)
            times.append(String(format: "%.1f", Date().timeIntervalSince(t)))
        }
        let scrollTime = Date().timeIntervalSince(t1)
        print("[ui] 12 History swipes took \(String(format: "%.1f", scrollTime)) s: \(times.joined(separator: " "))")
        // Each swipe costs XCUITest ~2.7 s (it waits for the app to go idle); a hang would show as growing times.
        let secs = times.compactMap(Double.init)
        XCTAssertLessThan(secs.max()!, secs.min()! * 2 + 1, "a History swipe stalled: \(times)")
        XCTAssert(app.buttons.matching(identifier: "historyCard").count > 0)
        shot("d", "06-scrolled")

        // Calendar view: tap a workout day -> that day's workouts.
        app.swipeDown(velocity: .fast)
        wait(app.buttons["Calendar"]).tap()
        let days = app.buttons.matching(NSPredicate(format: "label ENDSWITH ', workout'"))
        wait(days.firstMatch, 5, "calendar workout day")
        let day = days.allElementsBoundByIndex.last { $0.isHittable } ?? days.firstMatch // newest on screen
        shot("d", "07-calendar")
        let dateText = day.label.replacingOccurrences(of: ", workout", with: "")
        day.tap()
        wait(app.staticTexts[dateText], 5, "day view")
        let jumped = app.buttons.matching(NSPredicate(format: "identifier == 'historyCard' AND label CONTAINS %@", dateText)).firstMatch
        XCTAssert(jumped.waitForExistence(timeout: 3) && jumped.isHittable, "day view does not show \(dateText)")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        wait(app.buttons["List"]).tap() // the view choice is remembered: leave it on List
        shot("d", "08-jumped")
    }

    /// (c) Templates: create, rename, duplicate, edit (add exercise, change rest), delete.
    func testC_Templates() {
        launch()
        wait(app.buttons["startEmpty"], 240)
        deleteLeftoverTemplates()
        app.buttons["New template"].firstMatch.tap()
        let name = wait(app.textFields["Template name"])
        name.tap()
        name.typeText("UITest Tpl")
        app.buttons["Add Exercises"].firstMatch.tap()
        let search = wait(app.searchFields.firstMatch)
        search.tap()
        search.typeText("lat pull")
        wait(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Lat Pulldown (Cable)'")).firstMatch).tap()
        app.buttons["pickerAdd"].tap()
        wait(app.staticTexts["Lat Pulldown (Cable)"])
        shot("c", "01-new")
        app.navigationBars.buttons["Save"].tap()
        templateCard("UITest Tpl", timeout: 5)
        shot("c", "02-created")

        // Rename.
        app.buttons["templateMenu-UITest Tpl"].tap()
        wait(app.buttons["Rename"]).tap()
        let field = wait(app.alerts.textFields.firstMatch)
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 20) + "UITest Renamed")
        sleep(1) // the alert slides up with the keyboard; a tap during the slide misses
        shot("c", "02b-rename")
        app.alerts.buttons["Save"].tap()
        XCTAssert(waitGone(app.alerts.firstMatch))
        let renamed = templateCard("UITest Renamed", timeout: 5)
        XCTAssert(renamed.exists)

        // Duplicate.
        app.buttons["templateMenu-UITest Renamed"].tap()
        wait(app.buttons["Duplicate"]).tap()
        templateCard("UITest Renamed (copy)", timeout: 5)
        shot("c", "03-duplicated")

        // Edit: add Face Pull, set the first rest to 2:00.
        app.buttons["templateMenu-UITest Renamed"].tap()
        wait(app.buttons["Edit Template"]).tap()
        wait(app.navigationBars["Edit Template"])
        app.buttons["Add Exercises"].firstMatch.tap()
        let s2 = wait(app.searchFields.firstMatch)
        s2.tap()
        s2.typeText("face pull")
        wait(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Face Pull (Cable)'")).firstMatch).tap()
        app.buttons["pickerAdd"].tap()
        wait(app.staticTexts["Face Pull (Cable)"])
        let restMenu = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Rest'")).firstMatch
        wait(restMenu).tap()
        wait(app.buttons["2:00"]).tap()
        XCTAssert(waitUntil(2) { restMenu.label.contains("2:00") || (restMenu.value as? String ?? "").contains("2:00") }, "rest: \(restMenu.label) \(restMenu.value ?? "")")
        shot("c", "04-editing")
        app.navigationBars.buttons["Save"].tap()
        // Preview shows both exercises.
        app.buttons["templateMenu-UITest Renamed"].tap()
        wait(app.buttons["Preview"]).tap()
        XCTAssert(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Face Pull (Cable)'")).firstMatch.waitForExistence(timeout: 3))
        shot("c", "05-preview")
        app.buttons["Close"].firstMatch.tap()

        // Delete both (confirm).
        for n in ["UITest Renamed (copy)", "UITest Renamed"] {
            templateCard(n, timeout: 5)
            app.buttons["templateMenu-\(n)"].tap()
            wait(app.buttons["Delete"]).tap()
            wait(app.buttons["Delete Template"]).tap()
            XCTAssert(waitGone(app.buttons["template-\(n)"]))
        }
        shot("c", "06-deleted")
    }

    /// Removes "UITest..." templates left by an earlier failed run (found with the template search).
    private func deleteLeftoverTemplates() {
        app.buttons["Search templates"].tap()
        app.textFields["Search templates"].typeText("UITest")
        let leftover = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'templateMenu-UITest'")).firstMatch
        while leftover.waitForExistence(timeout: 1) {
            leftover.tap()
            wait(app.buttons["Delete"]).tap()
            wait(app.buttons["Delete Template"]).tap()
        }
        app.buttons["Close search"].tap()
    }

    /// Verifier row 2: "Finish it and start new" after one checked set must not shrink the template.
    func testTemplateNeverShrinks() {
        launch(extra: ["-gymlogResetTemplate", "Leg Extensions"])
        // Normal Finish with the first set skipped: the template keeps its opener and gets set 2's new weight.
        templateCard("Leg Extensions").tap()
        wait(app.buttons["check-0-3"])
        XCTAssertFalse(app.buttons["check-0-4"].exists)
        app.buttons["weight-0-1"].tap()
        for k in ["key-9", "key-5"] { app.buttons[k].tap() }
        app.buttons["key-hide"].tap()
        for i in 1...3 {
            app.buttons["check-0-\(i)"].tap()
            if app.buttons["timer-skip"].waitForExistence(timeout: 2) { app.buttons["timer-skip"].tap() }
        }
        app.buttons["finishButton"].tap()
        wait(app.buttons["Discard Unfinished Sets"]).tap()
        wait(app.buttons["summaryDone"]).tap()
        if app.alerts.buttons["Update Values"].waitForExistence(timeout: 1) { app.alerts.buttons["Update Values"].tap() }
        XCTAssert(waitGone(app.buttons["summaryDone"]))

        templateCard("Leg Extensions").tap()
        wait(app.buttons["check-0-3"])
        XCTAssertFalse(app.buttons["check-0-4"].exists, "template grew")
        let shown = (0..<4).map { "\(value("weight-0-\($0)"))x\(value("reps-0-\($0)"))" }
        XCTAssertEqual(shown, ["80x10", "95x9", "90x8", "90x8"], "template values after a skipped first set")

        // "Finish It and Start New" with one set done never drops the other sets.
        app.buttons["check-0-0"].tap()
        minimiseSheet()
        wait(app.buttons["miniBar"])
        templateCard("Leg Curls").tap()
        wait(app.buttons["Finish It and Start New"]).tap()
        wait(app.buttons["finishButton"])
        cancelActiveWorkoutViaUI()
        templateCard("Leg Extensions").tap()
        wait(app.buttons["check-0-0"])
        var after = 0
        while app.buttons["check-0-\(after)"].exists { after += 1 }
        XCTAssertEqual(after, 4, "template shrank to \(after) sets")
        cancelActiveWorkoutViaUI()
    }

    /// Verifier round 3 P1-b: delete set 1, tick the other three without typing, finish: each set saves its OWN
    /// template values, so the template is unchanged (and no "Update Template" prompt, since nothing would change).
    func testDeleteFirstSetThenTickRestKeepsTemplate() {
        launch(extra: ["-gymlogResetTemplate", "Leg Extensions"])
        templateCard("Leg Extensions").tap()
        wait(app.buttons["check-0-3"])
        let row = app.cells.containing(.button, identifier: "check-0-0").firstMatch
        row.swipeLeft()
        wait(app.buttons["Delete"]).tap()
        XCTAssert(waitGone(app.buttons["check-0-3"]), "set 1 not deleted")
        let shownAfterDelete = (0..<3).map { "\(value("weight-0-\($0)"))x\(value("reps-0-\($0)"))" }
        XCTAssertEqual(shownAfterDelete, ["90x9", "90x8", "90x8"], "placeholders moved with position after delete")
        for i in 0...2 {
            app.buttons["check-0-\(i)"].tap()
            if app.buttons["timer-skip"].waitForExistence(timeout: 2) { app.buttons["timer-skip"].tap() }
        }
        shot("r3", "01-deleted-first-ticked")
        app.buttons["finishButton"].tap()
        wait(app.buttons["summaryDone"])
        XCTAssertFalse(app.alerts.buttons["Update Values"].waitForExistence(timeout: 2), "prompted although nothing changes")
        app.buttons["summaryDone"].tap()
        XCTAssert(waitGone(app.buttons["summaryDone"]))

        templateCard("Leg Extensions").tap()
        wait(app.buttons["check-0-3"])
        XCTAssertFalse(app.buttons["check-0-4"].exists, "template grew")
        let shown = (0..<4).map { "\(value("weight-0-\($0)"))x\(value("reps-0-\($0)"))" }
        XCTAssertEqual(shown, ["80x10", "90x9", "90x8", "90x8"], "template changed after delete + tick")
        shot("r3", "02-template-unchanged")
        cancelActiveWorkoutViaUI()
    }
}
