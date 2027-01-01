import XCTest

/// Every exercise has a picture of some kind: exact drawing, "Similar" drawing with a caption, or a muscle diagram.
/// Also the Settings debug shortcut. Screenshots go to docs/reference/shots/cover-<name>.png.
final class CoverageTests: GymLogUITestCase {
    private func coverShot(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = "cover-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
        try? screenshot.pngRepresentation.write(to: Self.shotsDir.appendingPathComponent("cover-\(name).png"))
    }

    private func openAbout(_ exercise: String, extra: [String] = []) {
        launch(cleanStart: false, extra: ["-gymlogScreen", "exerciseAbout", "-gymlogExercise", exercise, "-gymlogDebugPhoto", "remove"] + extra)
        wait(app.buttons["seg-About"], 15)
    }

    private func scrollToDiagram() -> XCUIElement {
        let diagram = el("muscleDiagram")
        scrollTo(diagram, maxSwipes: 10)
        XCTAssert(diagram.exists && diagram.isHittable, "muscle diagram not reachable")
        return diagram
    }

    /// Tier 3: a related movement's drawing carries a "Similar:" caption; About also has the muscle diagram.
    func testSimilarPictureShowsCaptionAndDiagram() {
        openAbout("Lat Pulldown (Cable)")
        wait(el("aboutPicture"))
        XCTAssertEqual(wait(el("similarCaption")).label, "Similar: Lat Pulldown (V-bar)")
        sleep(1)
        coverShot("about-tier3-lat-pulldown")
        let diagram = scrollToDiagram()
        XCTAssertEqual(diagram.label, "Muscle diagram")
        XCTAssert((diagram.value as? String)?.contains("Primary: Lats") == true, "\(diagram.value ?? "")")
        coverShot("muscle-diagram-lat-pulldown")
    }

    /// An exact drawing has no caption (non-vacuous partner of the test above).
    func testExactPictureHasNoCaption() {
        openAbout("Shoulder Press (Machine)")
        XCTAssertEqual(wait(el("aboutPicture")).value as? String, "1 of 2")
        XCTAssertFalse(el("similarCaption").exists)
        sleep(1)
        coverShot("about-tier2-shoulder-press-machine")
        _ = scrollToDiagram()
    }

    /// Tier 4: no picture at all, so the muscle diagram is at the top instead.
    func testDiagramOnlyExercise() {
        openAbout("Face Pull (Cable)")
        let diagram = wait(el("muscleDiagram"))
        XCTAssert((diagram.value as? String)?.contains("Primary: Shoulders") == true, "\(diagram.value ?? "")")
        XCTAssertFalse(el("aboutPicture").exists)
        XCTAssertFalse(el("similarCaption").exists)
        wait(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'splitting the ends apart'")).firstMatch)
        sleep(1)
        coverShot("about-tier4-face-pull")
    }

    /// The list thumbnail is the muscle figure whatever drawing the About page has: none, a "Similar" one or an exact
    /// one. An own photo takes its place; an exercise with no known muscles shows its initial.
    func testListThumbnailsPerTier() {
        launch(extra: ["-gymlogThumbIDs", "YES", "-gymlogDebugPhoto", "add"]) // photo on Chest Press (Machine)
        defer {
            app.terminate()
            launch(extra: ["-gymlogDebugPhoto", "remove"])
        }
        tab("Exercises")
        let search = wait(app.textFields["searchField"], 10)
        search.tap()
        for name in ["Face Pull", "Lat Pulldown (Cable)", "Leg Extension (Machine)"] {
            search.typeText(name)
            wait(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch, 5)
            wait(el("exerciseThumb-diagram"), 5, "\(name) should show the muscle figure")
            XCTAssertFalse(el("exerciseThumb-picture").exists, name)
            XCTAssertFalse(el("exerciseThumb-letter").exists, name)
            app.buttons["Clear search"].firstMatch.tap()
        }
        search.typeText("Chest Press (Machine)")
        wait(el("exerciseThumb-picture"), 5, "an own photo should replace the figure")
    }

    /// `-gymlogScreen settings` opens Settings even when a restored workout sheet is up at launch.
    func testSettingsShortcutWithActiveWorkout() {
        launch(cleanStart: false, extra: ["-gymlogScreen", "active"])
        wait(app.buttons["finishButton"], 15)
        app.terminate()
        launch(cleanStart: false, extra: ["-gymlogScreen", "settings"])
        wait(app.navigationBars["Settings"], 15, "Settings sheet")
        sleep(1)
        coverShot("settings-shortcut")
        app.navigationBars["Settings"].buttons["Close"].tap()
        cancelActiveWorkoutViaUI()
    }

    /// Screenshot sweep (no logic beyond reaching the screens): About for one exercise per tier and the
    /// owner's priority exercises, and the Exercises list scrolled through.
    func testCoverShots() {
        for (exercise, name) in [("Chest Press (Machine)", "about-tier1-chest-press-machine"),
                                 ("Triceps Extension", "about-triceps-extension"),
                                 ("Pull Up (Assisted)", "about-pull-up-assisted"),
                                 ("Lateral Raise (Cable)", "about-lateral-raise-cable"),
                                 ("Wrist Roller", "about-wrist-roller")] {
            openAbout(exercise)
            sleep(2)
            coverShot(name)
            if exercise == "Triceps Extension" {
                let tip = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Not a pushdown'")).firstMatch
                scrollTo(tip, maxSwipes: 8)
                XCTAssert(tip.exists)
                coverShot("about-triceps-extension-tip")
            }
            app.terminate()
        }
        launch(extra: ["-gymlogThumbIDs", "YES"])
        tab("Exercises")
        wait(app.textFields["searchField"], 10)
        sleep(2)
        let list = app.collectionViews.firstMatch
        for i in 1...4 {
            coverShot("list-\(i)")
            list.swipeUp(velocity: .fast)
            list.swipeUp(velocity: .fast)
            sleep(1)
        }
        // One screen of exercises with an exact, a "similar" and no drawing: all muscle figures.
        let search = app.textFields["searchField"]
        // The search field is the list's first row since pass 4 (it scrolls away): back to the top.
        var up = 0
        while !(search.exists && search.isHittable) && up < 10 { list.swipeDown(velocity: .fast); up += 1 }
        search.tap()
        search.typeText("Raise")
        wait(el("exerciseThumb-diagram"))
        XCTAssertFalse(el("exerciseThumb-picture").exists)
        app.keyboards.buttons["search"].firstMatch.tap()
        sleep(1)
        coverShot("list-raise")
    }
}
