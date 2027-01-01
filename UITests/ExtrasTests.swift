import XCTest

/// Launch extras: plate calculator (barbell exercise menu), Hevy import in Settings > Data, neutral video default.
final class ExtrasTests: GymLogUITestCase {
    /// Also to /tmp/launch-extras/<name>.png when that folder exists (before/after review shots).
    private func snap(_ name: String) {
        let png = XCUIScreen.main.screenshot().pngRepresentation
        let dir = URL(fileURLWithPath: "/tmp/launch-extras")
        if FileManager.default.fileExists(atPath: dir.path) {
            try? png.write(to: dir.appendingPathComponent("\(ProcessInfo.processInfo.environment["SHOT_PREFIX"] ?? "shot")-\(name).png"))
        }
    }

    func testPlateCalculatorFromBarbellMenu() {
        launch()
        templateCard("Bench Press").tap()
        wait(app.buttons["finishButton"], 15)
        app.buttons["Exercise options"].firstMatch.tap()
        sleep(1)
        snap("exercise-menu")
        wait(app.buttons["Plate Calculator"]).tap()
        let field = wait(el("plateTarget"))
        snap("plate-sheet")
        field.tap()
        field.doubleTap() // selects the prefilled weight, so typing replaces it
        field.typeText("227.5")
        XCTAssertEqual(wait(el("platePerSide")).label, "Each side: 45 × 2 lb")
        snap("plate-227")
        XCTAssert(app.staticTexts["Closest you can load: 225 lb, 2.5 lb short."].exists)
        app.buttons["Done"].firstMatch.tap()
        XCTAssert(waitGone(el("plateTarget")))
        cancelActiveWorkoutViaUI()
    }

    func testDataImportNamesStrongAndHevy() {
        launch()
        tab("Profile")
        openSettings("Data")
        snap("settings-data")
        XCTAssert(app.buttons["Import Strong or Hevy CSV"].exists)
    }

    func testVideoChannelStartsEmpty() {
        launch()
        tab("Profile")
        openSettings("Workouts")
        let field = el("videoChannelField")
        scrollTo(field)
        snap("settings-video")
        XCTAssertEqual(field.value as? String, "Channel name (optional)")
    }
}
