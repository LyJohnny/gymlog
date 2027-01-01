import XCTest

/// The Account sheet: every row opens its screen, the profile saves only on Save, the backup card leads to Data.
/// `TEST_RUNNER_SETTINGS_SHOTS=after` also writes docs/reference/shots/refine2-C-<prefix>-*.png.
final class SettingsUITests: GymLogUITestCase {
    private func save(_ name: String) {
        guard let prefix = ProcessInfo.processInfo.environment["SETTINGS_SHOTS"] else { return }
        sleep(1)
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: Self.shotsDir.appendingPathComponent("refine2-C-\(prefix)-\(name).png"))
    }

    func testEveryRowOpensItsScreen() {
        launch()
        tab("Profile")
        openSettings("Personal")
        for text in ["Name and photo", "Height", "Body weight", "Body measurements"] {
            XCTAssert(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", text)).firstMatch.exists, text)
        }
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Body weight'")).firstMatch.tap()
        wait(app.navigationBars["Body Weight"]).buttons.firstMatch.tap()
        wait(app.navigationBars["Personal"])
        backToAccount(from: "Personal")

        app.buttons["settings-Workouts"].tap()
        for name in ["Start templates with one tap", "Always update template values", "Sound", "Haptics"] {
            XCTAssert(wait(app.switches[name]).exists)
        }
        XCTAssert(app.steppers.firstMatch.exists)
        XCTAssert(app.textFields["videoChannelField"].exists)
        backToAccount(from: "Workouts")

        app.buttons["settings-Apple Watch & alerts"].tap()
        wait(app.navigationBars["Apple Watch & alerts"])
        wait(app.buttons["openIOSSettings"])
        backToAccount(from: "Apple Watch & alerts")

        app.buttons["settings-About"].tap()
        wait(app.navigationBars["About"])
        wait(app.buttons["Credits"]).tap()
        wait(app.navigationBars["Credits"])
        save("credits")
        app.navigationBars["Credits"].buttons.firstMatch.tap()
        backToAccount(from: "About")
        app.swipeUp()
        save("settings-end")
        app.swipeDown()

        wait(app.buttons["backupStatus"]).tap()
        wait(app.navigationBars["Data"])
        let export = app.buttons["exportData"]
        scrollTo(export)
        export.tap()
        wait(app.buttons["Export CSV"])
        save("export")
        app.navigationBars["Export data"].buttons["Close"].tap()
        XCTAssert(waitGone(app.navigationBars["Export data"]))
        // Delete stays behind its typed confirmation.
        let delete = app.buttons["Delete all data"]
        scrollTo(delete)
        let stored = el("dataCount-Workouts").label
        delete.tap()
        let confirm = wait(app.alerts.buttons["Delete everything"])
        XCTAssertFalse(confirm.isEnabled, "delete is possible without typing DELETE")
        app.alerts.buttons["Cancel"].tap()
        XCTAssertEqual(el("dataCount-Workouts").label, stored)
        closeSettings(from: "Data")
    }

    /// The exercise screen over a workout closes with the X opposite Edit, back to the workout.
    func testExerciseSheetOverTheWorkoutCloses() {
        launch(cleanStart: false, extra: ["-gymlogScreen", "active"])
        wait(app.buttons["finishButton"], 15)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Chest Press (Machine)'")).firstMatch.tap()
        let bar = wait(app.navigationBars["Chest Press (Machine)"])
        XCTAssert(bar.buttons["Edit"].exists)
        save("workout-exercise-sheet")
        bar.buttons["Close"].tap()
        XCTAssert(waitGone(bar))
        XCTAssert(app.buttons["finishButton"].exists)
        cancelActiveWorkoutViaUI()
    }

    func testProfileNameChangesOnlyOnSave() {
        launch()
        tab("Profile")
        app.buttons["settingsButton"].tap()
        wait(app.navigationBars["Settings"])
        let shown = wait(el("profileName"))
        let before = shown.label

        app.buttons["editProfile"].tap()
        let field = wait(app.textFields["profileNameField"])
        XCTAssertFalse(app.buttons["saveProfile"].isEnabled, "Save with nothing changed")
        field.tap()
        field.typeText("Zed")
        save("edit-profile")
        app.navigationBars["Edit Profile"].buttons["Cancel"].tap()
        XCTAssert(waitGone(field))
        XCTAssertEqual(shown.label, before, "Cancel changed the name")

        app.buttons["editProfile"].tap()
        wait(field).tap()
        field.typeText("Zed")
        app.buttons["saveProfile"].tap()
        XCTAssert(waitGone(field))
        XCTAssert(shown.label.contains("Zed"), shown.label)

        app.terminate()
        launch()
        tab("Profile")
        app.buttons["settingsButton"].tap()
        XCTAssert(wait(el("profileName")).label.contains("Zed"), "the name was lost on relaunch")
        // Put it back.
        app.buttons["editProfile"].tap()
        wait(field).tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 3))
        app.buttons["saveProfile"].tap()
        XCTAssert(waitGone(field))
        XCTAssertEqual(el("profileName").label, before)
    }
}
