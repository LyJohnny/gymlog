import XCTest

/// Profile/History/video features: 4 tabs + measurements in Profile, History views and filter, video link.
final class FeatTests: GymLogUITestCase {
    private func shotFeat(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        try? screenshot.pngRepresentation.write(to: Self.shotsDir.appendingPathComponent("feat-\(name).png"))
    }

    func testTabsAndMeasurementsInProfile() {
        launch()
        let tabs = app.tabBars.firstMatch.buttons
        XCTAssertEqual(tabs.count, 4, "tab count")
        for name in ["Profile", "History", "Start Workout", "Exercises"] { XCTAssert(tabs[name].exists, name) }
        XCTAssertFalse(tabs["Measure"].exists)
        shotFeat("tabbar")
        tab("Profile")
        wait(app.staticTexts["This week"], 20)
        let measurements = app.buttons["bodyMeasurements"]
        scrollTo(measurements, maxSwipes: 15)
        measurements.tap()
        wait(app.navigationBars["Body Measurements"])
        wait(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Body Weight'")).firstMatch)
    }

    func testHistoryViewsAndFilter() {
        launch()
        tab("History")
        let card = app.buttons.matching(identifier: "historyCard").firstMatch
        wait(app.buttons["List"], 10).tap() // the last view choice is remembered
        wait(card, 10)
        // Calendar.
        app.buttons["Calendar"].tap()
        wait(app.buttons.matching(NSPredicate(format: "label ENDSWITH ', workout'")).firstMatch, 5, "calendar")
        // Weeks: expand the newest week with workouts, a day row appears.
        app.buttons["Weeks"].tap()
        let week = app.buttons.matching(identifier: "historyWeek").matching(NSPredicate(format: "enabled == true")).firstMatch
        wait(week, 10, "week row").tap()
        wait(app.buttons.matching(identifier: "weekDay").firstMatch, 3, "expanded day")
        shotFeat("ui-weeks-expanded")
        // Relaunch remembers Weeks.
        app.terminate()
        launch(cleanStart: false) // `-gymlogScreen start` resets the view choice for other tests
        tab("History")
        wait(app.buttons.matching(identifier: "historyWeek").firstMatch, 10, "weeks remembered")
        app.buttons["List"].tap()
        wait(card, 5)

        // Filter by body part Cardio: nothing matches; clear restores the list.
        app.buttons["historyFilterBodyPart"].tap()
        wait(app.buttons["Cardio"]).tap()
        wait(app.staticTexts["No workouts match"], 5)
        XCTAssertFalse(card.exists)
        app.buttons["clearHistoryFilter"].tap()
        wait(card, 5)
        // Filter by an exercise: every card shown contains it.
        app.buttons["historyFilterExercise"].tap()
        wait(app.buttons["Leg Extension (Machine)"]).tap()
        wait(app.buttons["clearHistoryFilter"])
        XCTAssert(waitUntil(5) { card.exists && card.label.contains("Leg Extension") }, card.label)
        let labels = (0..<min(4, app.buttons.matching(identifier: "historyCard").count))
            .map { app.buttons.matching(identifier: "historyCard").element(boundBy: $0).label }
        XCTAssert(labels.allSatisfy { $0.contains("Leg Extension") }, "\(labels)")
        shotFeat("ui-filtered")
        app.buttons["clearHistoryFilter"].tap()
        XCTAssert(waitGone(app.buttons["clearHistoryFilter"]))
    }

    /// The "Set Video Link" item inside the open menu (the menu's own label has the same text).
    private var setLinkItem: XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == 'Set Video Link' AND identifier != 'setVideoLink'")).firstMatch
    }

    func testVideoLinkOnAboutTab() {
        launch()
        tab("Exercises")
        let search = wait(app.searchFields.firstMatch, 5)
        search.tap()
        search.typeText("Hip Abductor")
        wait(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Hip Abductor (Machine)'")).firstMatch).tap()
        let watch = app.buttons["watchVideo"]
        scrollTo(watch)
        XCTAssert(watch.exists)
        let linkMenu = app.buttons["setVideoLink"]
        // Clean state from an earlier run.
        linkMenu.tap()
        if app.buttons["Remove Video Link"].waitForExistence(timeout: 2) { app.buttons["Remove Video Link"].tap(); linkMenu.tap() }
        shotFeat("about-video")

        // A bad link is refused with a plain message.
        wait(setLinkItem).tap()
        let field = wait(app.alerts.textFields.firstMatch)
        field.tap()
        field.typeText("https://vimeo.com/123456")
        sleep(1) // the alert slides up with the keyboard; a tap during the slide misses
        app.alerts.buttons["Save"].tap()
        wait(el("videoLinkError"), 3, "refused link message")
        shotFeat("about-video-refused")
        XCTAssert(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Searches YouTube'")).firstMatch.exists)

        // A good Shorts link is saved: the caption says it plays in the app.
        linkMenu.tap()
        wait(setLinkItem).tap()
        let field2 = wait(app.alerts.textFields.firstMatch)
        field2.tap()
        field2.typeText("https://youtube.com/shorts/M7lc1UVf-VE?feature=share")
        sleep(1) // the alert slides up with the keyboard; a tap during the slide misses
        app.alerts.buttons["Save"].tap()
        wait(app.staticTexts["Plays your pinned video in the app."], 3)
        XCTAssertFalse(el("videoLinkError").exists)
        shotFeat("about-video-pinned")

        // Watch Video opens the in-app sheet; Open in YouTube is there whether or not the embed loads.
        watch.tap()
        wait(app.buttons["openInYouTube"], 5)
        sleep(8)
        shotFeat("player")
        app.buttons["Remove Video Link"].tap()
        wait(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Searches YouTube'")).firstMatch, 3)
    }
}
