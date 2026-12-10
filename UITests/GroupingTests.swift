import XCTest

/// Body-part sections on Start (collapsible, remembered) and Exercises (jump chips, search flattens).
final class GroupingTests: GymLogUITestCase {
    private func groupShot(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = "group-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
        try? screenshot.pngRepresentation.write(to: Self.shotsDir.appendingPathComponent("group-\(name).png"))
    }

    private var groupHeaders: XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'group-'"))
    }

    private func setTemplateGrouping(_ title: String) {
        let options = app.buttons["Template options"]
        scrollTo(options, maxSwipes: 4)
        var n = 0
        while !options.isHittable && n < 6 { app.swipeDown(velocity: .slow); n += 1 }
        options.tap()
        wait(app.buttons[title].firstMatch, 3, "grouping option \(title)").tap()
    }

    func testStartGroupsCollapseAndRecent() {
        launch()
        wait(app.buttons["startEmpty"], 240)
        let legs = wait(app.buttons["group-Legs"], 5, "Legs header")
        XCTAssert(legs.label.hasPrefix("Legs, "), legs.label)
        XCTAssert(legs.label.hasSuffix(" templates, expanded"), legs.label)
        // Report every group, in order, for the hand-off.
        let headers = groupHeaders.allElementsBoundByIndex.map(\.label)
        print("[ui] template groups: \(headers)")
        XCTAssertEqual(headers.first.map { String($0.prefix(4)) }, "Legs", "Legs comes first: \(headers)")
        let legCurls = app.buttons["template-Leg Curls"]
        XCTAssert(legCurls.exists, "Leg Curls is under Legs")
        XCTAssertGreaterThan(legCurls.frame.minY, legs.frame.maxY)
        groupShot("start-top")
        app.swipeUp(velocity: .slow)
        app.swipeUp(velocity: .slow)
        sleep(1)
        groupShot("start-scrolled")
        for name in groupHeaders.allElementsBoundByIndex.map(\.label) { print("[ui] header after scroll: \(name)") }

        // Collapse Legs: its cards go, the choice survives a relaunch (no `-gymlogScreen start` reset).
        var n = 0
        while !(legs.exists && legs.isHittable) && n < 8 { app.swipeDown(velocity: .fast); n += 1 }
        legs.tap()
        XCTAssert(waitGone(legCurls, timeout: 3), "collapsing Legs hides its cards")
        XCTAssert(legs.label.hasSuffix("collapsed"), legs.label)
        groupShot("collapsed")
        app.terminate()
        launch(cleanStart: false)
        wait(app.buttons["startEmpty"], 30)
        let legsAgain = wait(app.buttons["group-Legs"], 5)
        XCTAssert(legsAgain.label.hasSuffix("collapsed"), "collapse not remembered: \(legsAgain.label)")
        XCTAssertFalse(app.buttons["template-Leg Curls"].exists)
        legsAgain.tap()
        wait(app.buttons["template-Leg Curls"], 3, "expanding shows the cards again")

        // Recent: flat grid, no headers.
        setTemplateGrouping("Recent")
        XCTAssert(waitGone(app.buttons["group-Legs"], timeout: 3), "Recent mode has no headers")
        XCTAssertEqual(groupHeaders.count, 0)
        XCTAssert(templateCard("Leg Curls").exists)
        app.swipeDown(velocity: .fast)
        app.swipeDown(velocity: .fast)
        sleep(1)
        groupShot("start-recent")
        setTemplateGrouping("By Body Part")
        wait(app.buttons["group-Legs"], 3)
    }

    func testExercisesSectionsJumpAndSearch() {
        launch()
        tab("Exercises")
        let legs = wait(el("section-legs"), 10, "Legs section header")
        XCTAssert(legs.label.hasPrefix("Legs"), legs.label)
        wait(app.buttons["jump-Chest"])
        groupShot("exercises-top")

        // A chip scrolls its section into view.
        let cardio = el("section-cardio")
        XCTAssertFalse(cardio.exists && cardio.isHittable, "Cardio should start off screen")
        let chip = app.buttons["jump-Cardio"]
        let screen = app.windows.firstMatch.frame
        var swipes = 0
        while !screen.contains(chip.frame) && swipes < 4 {
            app.scrollViews.containing(.button, identifier: "jump-Legs").firstMatch.swipeLeft()
            swipes += 1
        }
        chip.tap()
        XCTAssert(waitUntil(3) { cardio.exists && cardio.isHittable }, "Cardio chip did not jump")
        sleep(1)
        groupShot("exercises-scrolled")

        // Search: one flat list, no body-part headers, no chips.
        app.collectionViews.firstMatch.swipeDown(velocity: .fast)
        app.collectionViews.firstMatch.swipeDown(velocity: .fast)
        let search = wait(app.searchFields.firstMatch, 5)
        search.tap()
        search.typeText("press")
        wait(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Chest Press (Machine)'")).firstMatch)
        XCTAssertEqual(app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'section-'")).count, 0,
                       "search shows no section headers")
        XCTAssertFalse(app.buttons["jump-Chest"].exists)
        app.keyboards.buttons["search"].firstMatch.tap()
        sleep(1)
        groupShot("search")
    }

    func testChipsRowAndOrderSwitch() {
        launch()
        tab("Exercises")
        wait(el("section-legs"), 10)
        // "Used First" brings back the Used section and A-Z letters.
        wait(app.buttons["exerciseOrder"]).tap()
        wait(app.buttons["Used First"].firstMatch, 3).tap()
        XCTAssert(waitGone(el("section-legs"), timeout: 3))
        XCTAssert(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Used ('")).firstMatch.waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["jump-Chest"].exists)
        groupShot("exercises-used-first")
        app.buttons["exerciseOrder"].tap()
        wait(app.buttons["By Body Part"].firstMatch, 3).tap()
        wait(el("section-legs"), 3)
        // The body-part filter shows only that group (no chips: one section).
        wait(app.buttons["Any Body Part"]).tap()
        wait(app.buttons["Arms"].firstMatch).tap()
        XCTAssert(waitUntil(3) { self.el("section-arms").exists && !self.el("section-legs").exists })
        XCTAssertFalse(app.buttons["jump-Arms"].exists)
        groupShot("filter-arms")
        app.buttons["Arms"].firstMatch.tap()
        wait(app.buttons["Any body part"]).tap()
        wait(el("section-legs"), 3)
        wait(app.buttons["jump-Legs"])
        let row = app.scrollViews.containing(.button, identifier: "jump-Chest").firstMatch
        row.swipeLeft()
        sleep(1)
        groupShot("chips")
    }

    /// Accessibility XL text: Start headers and the Exercises chips row.
    func testLargeText() {
        launch(extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"])
        let legs = app.buttons["group-Legs"]
        scrollTo(legs, maxSwipes: 6)
        wait(legs, 5)
        groupShot("start-axl")
        tab("Exercises")
        wait(el("section-legs"), 10)
        groupShot("exercises-axl")
    }

    /// The add-exercise picker (its own list, unchanged), for the record.
    func testPickerShot() {
        launch()
        wait(app.buttons["startEmpty"], 240).tap()
        wait(app.buttons["addExercises"], 10).tap()
        wait(app.searchFields.firstMatch, 5)
        sleep(1)
        groupShot("picker")
        app.buttons["Cancel"].firstMatch.tap()
        cancelActiveWorkoutViaUI()
    }
}
