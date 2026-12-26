import XCTest

/// Exercise pictures and how-tos: thumbnails, the About tab (steps + tap to flip), template preview "?", credits.
final class MediaTests: GymLogUITestCase {
    private func mediaShot(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = "media-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
        try? screenshot.pngRepresentation.write(to: Self.shotsDir.appendingPathComponent("media-\(name).png"))
    }

    func testAboutStepsAndFlip() {
        launch(extra: ["-gymlogDebugPhoto", "remove"])
        tab("Exercises")
        let search = wait(app.textFields["searchField"], 10)
        search.tap()
        search.typeText("Chest Press (Machine)")
        wait(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Chest Press (Machine)'")).firstMatch).tap()
        wait(app.buttons["seg-About"]).tap()

        // Step text from exercises.json.
        wait(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'bars at chest height'")).firstMatch)
        let picture = wait(el("aboutPicture"))
        XCTAssertEqual(picture.value as? String, "1 of 2")
        XCTAssertEqual(picture.label, "Drawing, start position")
        picture.tap()
        XCTAssert(waitUntil(3) { (picture.value as? String) == "2 of 2" }, "picture did not flip: \(picture.value ?? "")")
        XCTAssertEqual(picture.label, "Drawing, end position")
        sleep(1)
        mediaShot("about-2")
        picture.tap()
        XCTAssert(waitUntil(3) { (picture.value as? String) == "1 of 2" }, "picture did not flip back")
    }

    func testTemplatePreviewThumbnailAndHowTo() {
        launch(cleanStart: false, extra: ["-gymlogScreen", "templatePreview", "-gymlogTemplate", "Tricep Machine"])
        wait(el("previewThumb-diagram"), 10, "template preview thumbnail (muscle figure)")
        let howTo = wait(app.buttons["How to do Triceps Extension (Machine)"])
        howTo.tap()
        wait(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'upper arms and elbows'")).firstMatch)
        wait(el("aboutPicture"))
        app.navigationBars["Triceps Extension (Machine)"].buttons["Close"].tap()
        XCTAssert(waitGone(el("aboutPicture")))
    }

    /// Screenshots of the picker and the credits screen (no logic beyond reaching them).
    func testPickerAndCreditsShots() {
        launch()
        wait(app.buttons["startEmpty"], 10).tap()
        wait(app.buttons["addExercises"]).tap()
        wait(app.searchFields.firstMatch)
        sleep(1)
        mediaShot("picker")
        app.buttons["Cancel"].firstMatch.tap()
        cancelActiveWorkoutViaUI()

        tab("Profile")
        openSettings("About")
        let credits = app.buttons["Credits"]
        scrollTo(credits, maxSwipes: 10)
        credits.tap()
        wait(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'CC BY-SA 4.0'")).firstMatch)
        mediaShot("credits")
    }

    /// Own photo through the real PhotosPicker (needs a photo in the simulator library: `xcrun simctl addmedia`).
    func testAddAndRemoveOwnPhoto() throws {
        launch(cleanStart: false, extra: ["-gymlogScreen", "exerciseAbout", "-gymlogExercise", "Leg Press", "-gymlogDebugPhoto", "remove"])
        wait(el("addPhoto"), 15).tap()
        // The picker runs out of process, but its grid cells show up in the app's tree ("PXGGridLayout-Info").
        let grid = app.images.matching(identifier: "PXGGridLayout-Info")
        guard grid.firstMatch.waitForExistence(timeout: 15) else {
            mediaShot("photo-picker-open")
            throw XCTSkip("PhotosPicker grid not reachable from XCUITest")
        }
        sleep(1)
        mediaShot("photo-picker-open")
        (grid.count > 2 ? grid.element(boundBy: 2) : grid.firstMatch).tap()
        let picture = wait(el("aboutPicture"), 10, "own photo shown")
        XCTAssert(waitUntil(5) { picture.label == "Your photo" }, "label: \(picture.label)")
        wait(el("removePhoto"))
        mediaShot("about-picked-photo")
        el("removePhoto").tap()
        // The confirmation's button, not the "Remove Photo" button on the page.
        wait(app.buttons.matching(NSPredicate(format: "label == 'Remove Photo' AND identifier != 'removePhoto'")).firstMatch).tap()
        XCTAssert(waitGone(el("removePhoto")))
        XCTAssertEqual(wait(el("addPhoto")).label, "Add Photo")
    }

    /// Active workout exercise menu: Machine Settings saves a pinned line under the name; How To opens the About sheet.
    func testWorkoutMenuPinnedNoteAndHowTo() {
        launch(cleanStart: false, extra: ["-gymlogScreen", "active", "-gymlogResetTemplate", "Chest Press Machine", "-gymlogPinnedNote", ""])
        wait(app.buttons["finishButton"], 15)
        XCTAssertFalse(el("pinnedNote-0").exists)
        app.buttons["Exercise options"].firstMatch.tap()
        wait(app.buttons["Machine Settings"]).tap()
        let field = wait(app.textFields.firstMatch)
        field.tap()
        field.typeText("Seat 4, pin 7")
        app.buttons["Save"].firstMatch.tap()
        XCTAssertEqual(wait(el("pinnedNote-0")).label, "Machine settings: Seat 4, pin 7")
        app.buttons["Exercise options"].firstMatch.tap()
        wait(app.buttons["How To"]).tap()
        wait(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'bars at chest height'")).firstMatch)
        app.navigationBars["Chest Press (Machine)"].buttons["Close"].tap()
        XCTAssert(waitGone(el("aboutPicture")))
        cancelActiveWorkoutViaUI()
    }
}
