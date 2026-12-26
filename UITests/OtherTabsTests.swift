import XCTest

final class OtherTabsTests: GymLogUITestCase {
    private func row(_ prefix: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    /// Leaves search mode (iOS 26 shows an X next to the field, older systems "Cancel").
    private func endSearch() {
        for label in ["Close", "Cancel"] where app.buttons[label].firstMatch.exists {
            app.buttons[label].firstMatch.tap()
            return
        }
    }

    private func clearSearch(_ field: XCUIElement) {
        // The Exercises search is the app's own field now: its clear button sits next to the text field.
        if app.buttons["Clear search"].exists { app.buttons["Clear search"].tap() }
    }

    /// (e) Exercises: search, filters, detail tabs, custom exercise, delete blocked when it has history.
    func testE_Exercises() {
        launch()
        tab("Exercises")
        sleep(1)
        shot("e", "00-list")
        let search = wait(app.textFields["searchField"], 5)
        search.tap()
        search.typeText("chest press")
        wait(row("Chest Press (Machine)")).tap()
        for name in ["About", "History", "Charts", "Records"] {
            wait(app.buttons["seg-\(name)"]).tap()
            shot("e", "detail-\(name.lowercased())")
        }
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // Equipment order: jumping to Cable leaves Chest Press (Machine) behind; then back to A–Z.
        clearSearch(search)
        endSearch()
        wait(app.buttons["seg-Equipment"]).tap()
        wait(app.buttons["jump-Barbell"])
        let barbell = app.buttons["jump-Barbell"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        barbell.withOffset(CGVector(dx: 200, dy: 0)).press(forDuration: 0.05, thenDragTo: barbell.withOffset(CGVector(dx: 50, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.2)
        app.buttons["jump-Cable"].tap()
        XCTAssert(waitUntil(3) { self.el("section-cable").exists && !self.row("Chest Press (Machine)").exists })
        shot("e", "filter-cable")
        for _ in 0..<8 where !app.buttons["seg-A–Z"].isHittable { app.collectionViews.firstMatch.swipeDown(velocity: XCUIGestureVelocity(4000)) }
        app.buttons["seg-A–Z"].tap()
        wait(el("section-mostUsed"))

        // New custom exercise, then delete it (no history: allowed, confirmed).
        app.buttons["newExercise"].tap()
        let name = wait(app.textFields["Name"])
        name.tap()
        name.typeText("UITest Curl")
        shot("e", "new-exercise")
        app.navigationBars.buttons["Save"].tap()
        search.tap()
        search.typeText("UITest Curl")
        let custom = wait(row("UITest Curl"))
        custom.swipeLeft()
        wait(app.buttons["Delete"]).tap()
        wait(app.buttons["Delete Exercise"]).tap()
        XCTAssert(waitGone(row("UITest Curl")))

        // An exercise with history cannot be deleted, with a reason.
        clearSearch(search)
        search.typeText("Chest Press (Machine)")
        wait(row("Chest Press (Machine)")).swipeLeft()
        wait(app.buttons["Delete"]).tap()
        let alert = wait(app.alerts.firstMatch)
        XCTAssert(alert.label.contains("Can't delete"), alert.label)
        shot("e", "delete-blocked")
        alert.buttons["OK"].tap()
        XCTAssert(row("Chest Press (Machine)").exists)
    }

    /// (f) Profile, settings, Measure: goal changes the chart line, toggles survive relaunch, body weight entry
    /// add/edit/delete, export opens a share sheet.
    func testF_ProfileSettingsMeasure() {
        launch()
        tab("Profile")
        sleep(1)
        shot("f", "00-profile")
        let goalLabel = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Weekly goal'")).firstMatch
        wait(goalLabel, 5)
        let goalText = { (goalLabel.value as? String ?? "").components(separatedBy: " ").first ?? "" }
        let goal = Int(goalText()) ?? 0
        shot("f", "01-profile")

        // Weekly goal +1 moves the chart line.
        openSettings("Workouts")
        let stepper = wait(app.steppers.firstMatch)
        stepper.buttons["Increment"].tap()
        // Haptics off (persistence check after relaunch).
        let haptics = app.switches["Haptics"]
        scrollTo(haptics)
        let hapticsWas = haptics.value as? String
        haptics.switches.firstMatch.tap()
        shot("f", "02-settings")
        closeSettings(from: "Workouts")
        XCTAssert(waitUntil(4) { goalText() == "\(goal == 7 ? 7 : goal + 1)" }, "goal line: \(goalText())")
        shot("f", "03-goal-line")

        // Relaunch: both settings stuck.
        app.terminate()
        launch()
        tab("Profile")
        openSettings("Workouts")
        XCTAssert(wait(app.steppers.firstMatch).label.contains("\(goal == 7 ? 7 : goal + 1) gym"), app.steppers.firstMatch.label)
        scrollTo(app.switches["Haptics"])
        XCTAssertNotEqual(app.switches["Haptics"].value as? String, hapticsWas, "Haptics toggle did not persist")
        // Put both back.
        app.switches["Haptics"].switches.firstMatch.tap()
        for _ in 0..<4 { app.swipeDown(velocity: .slow) }
        if goal < 7 { app.steppers.firstMatch.buttons["Decrement"].tap() }

        // Export -> share sheet -> dismiss.
        backToAccount(from: "Workouts")
        app.buttons["settings-Data"].tap()
        let exportRow = wait(app.buttons["exportData"])
        scrollTo(exportRow)
        exportRow.tap()
        let export = wait(app.buttons["Export CSV"])
        export.tap()
        let sheet = app.otherElements["ActivityListView"]
        XCTAssert(sheet.waitForExistence(timeout: 30) || app.navigationBars["UIActivityContentView"].waitForExistence(timeout: 2), "no share sheet")
        shot("f", "04-share-sheet")
        // The share sheet's own X, not the ones on the sheets under it.
        let shareClose = app.navigationBars["UIActivityContentView"].buttons["Close"]
        if shareClose.exists { shareClose.tap() } else { app.swipeDown(velocity: .fast) }
        XCTAssert(waitGone(sheet), "share sheet did not close")
        app.navigationBars["Export data"].buttons["Close"].tap()
        XCTAssert(waitGone(app.navigationBars["Export data"]))
        closeSettings(from: "Data")

        // Body measurements (in Profile): add, edit, delete a body weight entry.
        let measurements = app.buttons["bodyMeasurements"]
        scrollTo(measurements, maxSwipes: 15)
        measurements.tap()
        wait(row("Body Weight")).tap()
        app.navigationBars.buttons["Add entry"].tap()
        let value = wait(app.textFields["Value"])
        value.tap()
        value.typeText("180.5")
        app.navigationBars.buttons["Save"].tap()
        let entry = app.buttons.matching(NSPredicate(format: "label CONTAINS '180.5'")).firstMatch
        wait(entry, 3, "new entry")
        shot("f", "05-measure-added")
        entry.tap()
        let edit = wait(app.textFields["Value"])
        edit.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        edit.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8) + "181.5")
        app.navigationBars.buttons["Save"].tap()
        let edited = app.buttons.matching(NSPredicate(format: "label CONTAINS '181.5'")).firstMatch
        wait(edited, 3, "edited entry")
        edited.swipeLeft()
        wait(app.buttons["Delete"]).tap()
        wait(app.buttons["Delete"].firstMatch).tap() // confirm
        XCTAssert(waitGone(edited), "entry not deleted")
        shot("f", "06-measure-deleted")
    }
}
