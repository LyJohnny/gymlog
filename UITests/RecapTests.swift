import XCTest

/// Recaps on the bundled history (last workout Dec 11 2026) with "now" pinned, so the numbers never move.
final class RecapTests: GymLogUITestCase {
    private func open(_ screen: String, now: String = "2026-12-29", _ extra: [String] = []) {
        launch(cleanStart: false, extra: ["-gymlogScreen", screen, "-gymlogNow", now] + extra)
        wait(app.navigationBars["Recap"], 60)
    }

    private var period: XCUIElement { app.staticTexts["recapPeriod"] }

    private func expectPeriod(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssert(waitUntil(10) { self.period.label == text }, "\(period.label) is not \(text)", file: file, line: line)
    }

    /// The headline of the page on screen (its neighbours may be loaded beside it).
    private func expectHeadline(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let all = app.descendants(matching: .any).matching(identifier: "recapHeadline")
        XCTAssert(waitUntil(20) { all.allElementsBoundByIndex.contains { $0.label == text && $0.frame.minX >= 0 && $0.frame.maxX <= self.app.frame.width } },
                  "no headline \(text): \(all.allElementsBoundByIndex.map(\.label))", file: file, line: line)
    }

    private func hasText(_ text: String) -> Bool {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch.waitForExistence(timeout: 5)
    }

    func testOpensFromTheProfileCardDuringABreak() {
        launch(cleanStart: false, extra: ["-gymlogScreen", "profile", "-gymlogNow", "2026-12-29"])
        let card = wait(app.buttons["recapCard"], 60)
        XCTAssert(waitUntil(20) { (card.value as? String)?.hasSuffix("Dec 7 – 13") == true }, "\(card.value ?? "")")
        XCTAssert(waitUntil(20) { self.el("emptyWeek").exists })
        XCTAssertEqual(el("emptyWeek").label, "No workouts this week. Last: Dec 11.")
        XCTAssertFalse(app.staticTexts["Week streak"].exists, "a streak of 0 is not shown")
        XCTAssert(app.staticTexts["Most weeks in a row"].exists)
        card.tap()
        wait(app.navigationBars["Recap"], 10)
        expectPeriod("This week")
        XCTAssertEqual(wait(app.staticTexts["recapMessage"], 20).label, "No workouts this week. Last workout: Dec 11.")
        XCTAssertFalse(el("recapDays").exists, "no empty grid")
        app.navigationBars["Recap"].buttons["Close"].tap()
        XCTAssert(waitGone(app.navigationBars["Recap"]))
    }

    func testEmptyWeekJumpsToTheLastActiveOne() {
        open("recapEmpty")
        let jump = wait(app.buttons["recapJump"], 20)
        XCTAssertEqual(jump.label, "See the week of Dec 7")
        XCTAssertFalse(app.buttons["recapNext"].isEnabled, "nothing after this week")
        jump.tap()
        expectPeriod("Dec 7 – 13")
        XCTAssert(el("recapDays").waitForExistence(timeout: 20))
        XCTAssert(app.buttons["recapNext"].isEnabled)
    }

    func testArrowsAndSwipesStopAtBothEnds() {
        open("recapWeek", ["-gymlogRecapDate", "2024-01-01"]) // before the first workout: opens on the first period
        XCTAssertFalse(app.buttons["recapPrevious"].isEnabled, "nothing before the first week")
        let first = period.label
        app.buttons["recapNext"].tap()
        XCTAssert(waitUntil(5) { self.period.label != first })
        app.buttons["recapPrevious"].tap()
        expectPeriod(first)

        app.terminate()
        open("recapMonth", ["-gymlogRecapDate", "2026-11-15"])
        expectHeadline("6 gym days in November 2026")
        app.swipeRight()
        expectPeriod("October 2026")
        expectHeadline("12 gym days in October 2026")
        app.swipeLeft()
        expectPeriod("November 2026")
        app.buttons["recapNext"].tap()
        expectPeriod("December 2026")
        XCTAssertFalse(app.buttons["recapNext"].isEnabled)
    }

    func testSwitchingKeepsTheDate() {
        open("recapWeek", ["-gymlogRecapDate", "2025-06-12"])
        expectPeriod("Jun 9 – 15, 2025")
        app.buttons["seg-Month"].tap()
        expectPeriod("June 2025")
        app.buttons["seg-Year"].tap()
        expectPeriod("2025")
        app.buttons["seg-Week"].tap()
        expectPeriod("Jun 9 – 15, 2025")
    }

    func testRealNumbers() {
        open("recapMonth", ["-gymlogRecapDate", "2026-11-15"])
        expectHeadline("6 gym days in November 2026")
        XCTAssert(hasText("71,145 lb"))
        XCTAssert(app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Sets, 100'")).firstMatch.exists)
        XCTAssert(hasText("vs October"))
        XCTAssert(el("recapBodyMap").label.hasPrefix("Body map. Most: "), el("recapBodyMap").label)
        app.buttons["seg-Year"].tap()
        expectHeadline("113 gym days this year")
    }

    func testRecordsSayWhatHeDid() {
        open("recapMonth", ["-gymlogRecapDate", "2026-10-15"])
        expectHeadline("12 gym days in October 2026")
        XCTAssert(hasText("Best set · Oct 26"))
        XCTAssertFalse(app.staticTexts["Best estimated max · Oct 26"].exists)
    }

    func testAWeekOnABreakPinnedToNovember() {
        open("recapWeek", now: "2026-11-27")
        expectPeriod("This week")
        expectHeadline("2 gym days this week")
        XCTAssert(hasText("24,625 lb"))
        XCTAssertFalse(el("liftTrend").exists, "a week has no trend")
    }

    func testYearStoryPagesAdvance() {
        open("recapYear")
        expectHeadline("113 gym days this year")
        let page = el("recapPage")
        XCTAssertEqual(page.value as? String, "1 of 6")
        app.swipeLeft()
        XCTAssert(waitUntil(5) { page.value as? String == "2 of 6" }, "swipe")
        let middle = app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.6))
        for n in 3...6 {
            middle.tap()
            XCTAssert(waitUntil(5) { page.value as? String == "\(n) of 6" }, "tap to page \(n)")
        }
        middle.tap()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.6)).tap()
        XCTAssert(waitUntil(5) { page.value as? String == "5 of 6" }, "tap back")
        app.buttons["recapPrevious"].tap()
        expectPeriod("2025")
        expectHeadline("119 gym days in 2025")
        XCTAssertEqual(page.value as? String, "1 of 6", "another year starts at its first page")
    }

    /// Gains are sets he really did, never an estimate.
    func testGainsShowRealSets() {
        open("recapYear", ["-gymlogRecapPage", "3"])
        XCTAssert(waitUntil(20) { self.app.staticTexts["Biggest gains"].exists })
        let lifts = app.descendants(matching: .any).matching(identifier: "liftTrend")
        XCTAssertEqual(lifts.count, 3)
        XCTAssertEqual(lifts.element(boundBy: 0).label, "Seated Row (Cable)")
        XCTAssertEqual(lifts.element(boundBy: 0).value as? String, "From 10 reps at 85 pounds to 8 reps at 100 pounds. +15 lb")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'one-rep'")).firstMatch.exists)
    }

    func testShareSheetOpensAndCancels() {
        open("recapYear", ["-gymlogRecapPage", "5"])
        let share = wait(app.buttons["recapShare"], 20)
        XCTAssert(waitUntil(10) { share.isEnabled && share.isHittable })
        share.tap()
        let sheet = app.otherElements["ActivityListView"]
        XCTAssert(sheet.waitForExistence(timeout: 20), "share sheet")
        let close = app.buttons["header.closeButton"].exists ? app.buttons["header.closeButton"] : app.buttons["Close"].firstMatch
        if close.exists && close.isHittable { close.tap() } else { app.swipeDown(velocity: .fast) }
        XCTAssert(waitGone(sheet, timeout: 10))
        XCTAssert(share.isHittable, "still on the summary")
    }

    func testFailedLoadOffersRetry() {
        open("recapMonth", ["-gymlogRecapDate", "2026-11-15", "-gymlogRecapFail", "YES"])
        let retry = wait(app.buttons["recapRetry"], 20)
        XCTAssertEqual(app.staticTexts["recapMessage"].label, "Couldn’t load this recap. Your workouts are safe.")
        retry.tap()
        expectHeadline("6 gym days in November 2026")
        XCTAssertFalse(retry.exists)
    }

    func testLargestTextKeepsTheHeadlineWhole() {
        let big = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        open("recapMonth", ["-gymlogRecapDate", "2026-11-15"] + big)
        expectHeadline("6 gym days in November 2026")
        let lead = el("recapHeadline"), width = app.frame.width
        XCTAssert(lead.frame.minX >= 0 && lead.frame.maxX <= width, "\(lead.frame)")
        XCTAssertGreaterThan(lead.frame.height, 100, "the number and its words are on two lines")
        for id in ["recapPrevious", "recapNext", "seg-Year"] {
            XCTAssert(app.buttons[id].isHittable && app.buttons[id].frame.maxX <= width, id)
        }
    }

    /// docs/reference/shots/recap1-*.png of what is below the fold, and of the largest text size.
    func testShots() {
        func save(_ name: String) {
            sleep(1)
            try? XCUIScreen.main.screenshot().pngRepresentation.write(to: Self.shotsDir.appendingPathComponent("recap1-\(name).png"))
        }
        func drag(_ dy: CGFloat = -560) {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.88))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: dy)), withVelocity: .slow, thenHoldForDuration: 0.3)
        }
        let big = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        for (name, screen, args, pages) in [("week-nov23", "recapWeek", ["-gymlogRecapDate", "2026-11-25"], 3),
                                            ("month-nov", "recapMonth", ["-gymlogRecapDate", "2026-11-15"], 3),
                                            ("month-oct", "recapMonth", ["-gymlogRecapDate", "2026-10-15"], 5),
                                            ("year-3", "recapYear", ["-gymlogRecapPage", "2"], 2),
                                            ("ax-week", "recapWeek", ["-gymlogRecapDate", "2026-11-25"] + big, 4),
                                            ("ax-month", "recapMonth", ["-gymlogRecapDate", "2026-11-15"] + big, 4),
                                            ("ax-year", "recapYear", big, 1),
                                            ("ax-year-gains", "recapYear", ["-gymlogRecapPage", "3"] + big, 2),
                                            ("ax-year-rhythm", "recapYear", ["-gymlogRecapPage", "4"] + big, 1),
                                            ("ax-empty", "recapEmpty", big, 1)] {
            open(screen, args)
            sleep(2)
            save(name)
            for i in 1..<pages { drag(); save("\(name)-\(i + 1)") }
            app.terminate()
        }
        launch(cleanStart: false, extra: ["-gymlogScreen", "profile", "-gymlogNow", "2026-12-29"] + big)
        sleep(3)
        save("ax-profile")
    }
}
