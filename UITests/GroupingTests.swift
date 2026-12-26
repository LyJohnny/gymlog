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
        // "Hittable" is also true under the inline nav bar (the tap then lands on the bar): scroll until it is clear.
        var n = 0
        // No navigation bar on Start since pass 4 (own header): the status bar is the top edge.
        let navBottom = app.navigationBars.firstMatch.exists ? app.navigationBars.firstMatch.frame.maxY : 60
        while !(legs.exists && legs.isHittable && legs.frame.minY > navBottom) && n < 8 { app.swipeDown(velocity: .fast); n += 1 }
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

        // One List: flat grid, no headers.
        setTemplateGrouping("One List")
        XCTAssert(waitGone(app.buttons["group-Legs"], timeout: 3), "One List mode has no headers")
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
        wait(app.buttons["seg-Body Part"], 10).tap() // A–Z is the default since refine 2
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

        // Search: one flat list, no body-part headers, no chips; rows name their body part again.
        // The search field is the list's first row since pass 4 (it scrolls away): back to the top.
        var up = 0
        while !(app.textFields["searchField"].exists && app.textFields["searchField"].isHittable) && up < 25 {
            app.collectionViews.firstMatch.swipeDown(velocity: XCUIGestureVelocity(4000)); up += 1
        }
        let search = wait(app.textFields["searchField"], 5)
        search.tap()
        search.typeText("press")
        wait(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Chest Press (Machine)'")).firstMatch)
        XCTAssertEqual(app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'section-'")).count, 0,
                       "search shows no section headers")
        XCTAssertFalse(app.buttons["jump-Chest"].exists)
        let chestPress = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Chest Press (Machine)'")).firstMatch
        XCTAssert(chestPress.label.contains("Chest"), chestPress.label)
        app.keyboards.buttons["search"].firstMatch.tap()
        sleep(1)
        groupShot("search")
    }

    func testChipsRowAndOrderSwitch() {
        launch()
        tab("Exercises")
        wait(app.buttons["seg-Body Part"], 10).tap()
        wait(el("section-legs"), 10)
        // A–Z (it took over from "Used First") has the most used section and letters, no body parts and no chips.
        app.buttons["seg-A–Z"].tap()
        XCTAssert(waitGone(el("section-legs"), timeout: 3))
        wait(el("section-mostUsed"), 3)
        XCTAssertFalse(app.buttons["jump-Chest"].exists)
        groupShot("exercises-used-first")
        app.buttons["seg-Body Part"].tap()
        wait(el("section-legs"), 3)
        // One way to pick a body part: the chips. No body-part filter menu next to them.
        XCTAssertFalse(app.buttons["Any Body Part"].exists, "body-part dropdown overlaps the chips")
        // Under a body-part header a row names its equipment, not the body part again.
        let legExt = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Leg Extension (Machine)'")).firstMatch
        wait(legExt, 5)
        XCTAssert(legExt.label.contains("Machine/Other"), legExt.label)
        XCTAssertFalse(legExt.label.contains("Legs"), "row repeats its section's body part: \(legExt.label)")
        // Equipment (it took over from the category filter): the same list by equipment, with its own chips.
        app.buttons["seg-Equipment"].tap()
        let cable = app.buttons["jump-Cable"]
        wait(cable, 3)
        let barbell = app.buttons["jump-Barbell"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        barbell.withOffset(CGVector(dx: 200, dy: 0)).press(forDuration: 0.05, thenDragTo: barbell.withOffset(CGVector(dx: 50, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.2)
        cable.tap()
        let kickback = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Cable Kickback'")).firstMatch
        XCTAssert(waitUntil(3) { self.el("section-cable").exists && !legExt.exists }, "Cable section")
        scrollTo(kickback, in: app.collectionViews.firstMatch)
        XCTAssert(kickback.label.contains("Cable"), kickback.label)
        groupShot("filter-cable")
        for _ in 0..<8 where !app.buttons["seg-Body Part"].isHittable { app.collectionViews.firstMatch.swipeDown(velocity: XCUIGestureVelocity(4000)) }
        app.buttons["seg-Body Part"].tap()
        wait(el("section-legs"), 3)
        wait(app.buttons["jump-Arms"])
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
        wait(app.buttons["seg-Body Part"], 10).tap()
        wait(el("section-legs"), 10)
        groupShot("exercises-axl")
    }

    /// The add-exercise picker uses the same body-part sections as the Exercises tab; a search is one flat list.
    func testPickerGroupedByBodyPart() {
        launch()
        wait(app.buttons["startEmpty"], 240).tap()
        wait(app.buttons["addExercises"], 10).tap()
        let search = wait(app.searchFields.firstMatch, 5)
        let legs = wait(el("pickerSection-legs"), 5, "Legs header in the picker")
        XCTAssert(legs.label.hasPrefix("Legs"), legs.label)
        // His most used leg machine comes first under Legs, named by equipment (the header says the body part).
        let first = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Leg Extension (Machine)'")).firstMatch
        wait(first, 5)
        XCTAssertGreaterThanOrEqual(first.frame.minY, legs.frame.maxY)
        XCTAssert(first.label.contains("Machine/Other"), first.label)
        sleep(1)
        groupShot("picker")
        search.tap()
        search.typeText("press")
        wait(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Chest Press (Machine)'")).firstMatch)
        XCTAssertEqual(app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'pickerSection-'")).count, 0,
                       "search shows no section headers")
        groupShot("picker-search")
        // Leave search (iOS 26 shows an X in place of the toolbar), then close the picker.
        for label in ["Close", "Cancel"] where app.buttons[label].firstMatch.exists {
            app.buttons[label].firstMatch.tap()
            break
        }
        wait(app.buttons["Cancel"].firstMatch, 3).tap()
        cancelActiveWorkoutViaUI()
    }

    /// Start: one "Templates" heading with one "..." menu (one-tap start, grouping and sort), no "Quick Start" label.
    func testStartOneTemplatesMenu() {
        launch()
        wait(app.buttons["startEmpty"], 240)
        XCTAssertFalse(app.staticTexts["Quick Start"].exists, "label over the single start button")
        XCTAssertFalse(app.buttons["Sort templates"].exists, "second menu under the heading")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'My Templates'")).firstMatch.exists)
        let options = app.buttons["Template options"]
        scrollTo(options, maxSwipes: 4)
        options.tap()
        for item in ["Start with One Tap", "By Body Part", "One List", "Name", "Last Performed", "Default Order"] {
            wait(app.buttons[item].firstMatch, 3, "menu item \(item)")
        }
        groupShot("start-menu")
        // Sort by Name from the merged menu: inside Legs, Hack Squats now comes before Leg Curls.
        app.buttons["Name"].firstMatch.tap()
        let hack = templateCard("Hack Squats")
        let legCurls = templateCard("Leg Curls")
        XCTAssert(hack.frame.minY < legCurls.frame.minY || (hack.frame.minY == legCurls.frame.minY && hack.frame.minX < legCurls.frame.minX),
                  "Name sort: \(hack.frame) vs \(legCurls.frame)")
        options.tap()
        wait(app.buttons["Recent (Done Today Last)"].firstMatch, 3).tap()
    }
}
