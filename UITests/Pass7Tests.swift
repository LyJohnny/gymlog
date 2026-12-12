import XCTest

/// Pass 7: the bar buttons, the workout row above the bar, and paging swipes between the tabs (the bar itself is
/// pass 9's floating capsule now; see `Pass9Tests`).
final class Pass7Tests: GymLogUITestCase {
    private let ids = ["profile", "history", "start", "exercises"]

    /// A sideways drag across the middle of the screen. `dx` < 0 = finger moves left (the page on the right comes in).
    private func drag(_ dx: CGFloat, y: CGFloat = 0.45, velocity: XCUIGestureVelocity = .fast) {
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: dx < 0 ? 0.8 : 0.2, dy: y))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: dx, dy: 0)), withVelocity: velocity,
                   thenHoldForDuration: 0)
    }

    /// Bar: four buttons with labels, ids and exactly one selected; icon row low and compact; tapping moves the
    /// selection and the page.
    func testBarButtonsLabelsAndSelection() {
        launch()
        XCTAssertEqual(tabBar.buttons.count, 4)
        for id in ids {
            let b = tabButton(id)
            XCTAssert(b.exists, id)
            XCTAssertEqual(b.label, Self.tabLabels[id])
            XCTAssertGreaterThanOrEqual(b.frame.height, 44, "\(id) tap target height")
            XCTAssertGreaterThanOrEqual(b.frame.width, 44, "\(id) tap target width")
        }
        XCTAssertEqual(selectedTab(), "start")
        // Evenly spaced and centred on the screen. (Pass 7 had the Claude app's centres at 1/5 .. 4/5 of the width;
        // pass 9's floating capsule is narrower, so only the spacing and centring are kept.)
        let w = app.frame.width
        let mids = ids.map { tabButton($0).frame.midX }
        let step = mids[1] - mids[0]
        for i in 1..<mids.count { XCTAssertEqual(mids[i] - mids[i - 1], step, accuracy: 2, "\(ids[i]) spacing") }
        XCTAssertEqual((mids[0] + mids[3]) / 2, w / 2, accuracy: 2, "bar not centred")
        // Compact and low: the bar's top is within 90 pt of the screen bottom.
        XCTAssertGreaterThan(tabBar.frame.minY, app.frame.height - 90, "bar too tall")
        for id in ids {
            tabButton(id).tap()
            XCTAssert(waitUntil(3) { self.selectedTab() == id }, "tap \(id)")
            XCTAssertEqual(ids.filter { self.tabButton($0).isSelected }.count, 1, "one selected")
        }
    }

    /// Swiping changes the selected bar button too, and each tab keeps its scroll position and pushed screen.
    func testSwipeKeepsEachTabsStateAndSelectionFollows() {
        launch()
        tab("History")
        let firstCard = wait(app.buttons.matching(identifier: "historyCard").firstMatch, 10)
        let firstLabel = firstCard.label
        for _ in 0..<3 { app.swipeUp(velocity: .fast) }
        sleep(1)
        let topCard = app.buttons.matching(identifier: "historyCard").allElementsBoundByIndex.first { $0.isHittable }
        let scrolledLabel = topCard?.label ?? ""
        XCTAssertNotEqual(scrolledLabel, firstLabel, "History did not scroll")
        // To Start and back by swiping: the list is where it was.
        drag(-250)
        XCTAssert(waitUntil(3) { self.selectedTab() == "start" }, "swipe left from History")
        XCTAssert(tabButton("start").isSelected && !tabButton("history").isSelected, "bar selection did not follow")
        drag(250)
        XCTAssert(waitUntil(3) { self.selectedTab() == "history" }, "swipe right from Start")
        let back = app.buttons.matching(identifier: "historyCard").allElementsBoundByIndex.first { $0.isHittable }
        XCTAssertEqual(back?.label, scrolledLabel, "History scroll position lost")
        // A pushed workout detail survives a trip to Profile by the bar.
        back?.tap()
        let nav = wait(app.navigationBars.buttons.element(boundBy: 0), 5, "workout detail")
        tab("Profile")
        XCTAssert(waitUntil(3) { self.selectedTab() == "profile" })
        tab("History")
        XCTAssert(nav.waitForExistence(timeout: 3), "pushed detail lost after a tab change")
        // Swipes on a pushed screen never change tab.
        drag(-250, y: 0.5)
        sleep(1)
        XCTAssertEqual(selectedTab(), "history", "swipe on pushed History detail changed tab")
    }

    /// The workout row: directly above the bar, not overlapping it, tap opens the workout sheet.
    func testMiniBarAboveBar() {
        launch(cleanStart: false, extra: ["-gymlogScreen", "minimized"])
        let mini = wait(app.buttons["miniBar"], 10)
        XCTAssertLessThanOrEqual(mini.frame.maxY, tabBar.frame.minY + 1, "mini bar overlaps the bar")
        XCTAssertLessThan(tabBar.frame.minY - mini.frame.maxY, 20, "mini bar not directly above the bar")
        XCTAssertGreaterThanOrEqual(mini.frame.height, 44)
        for id in ids { XCTAssert(tabButton(id).isHittable, "\(id) under the mini bar") }
        mini.tap()
        wait(app.buttons["finishButton"], 5, "workout sheet")
        // The sheet is not a page: swiping sideways on it never changes tab.
        let before = selectedTab()
        drag(250, y: 0.3)
        sleep(1)
        XCTAssert(app.buttons["finishButton"].exists, "sheet went away on a sideways swipe")
        XCTAssertEqual(selectedTab(), before)
    }

    /// Long frames while paging between History and both neighbours (`-gymlogFrameStats`; simulator numbers).
    func testSwipeFrameStatsAroundHistory() {
        launch(extra: ["-gymlogFrameStats", "YES"])
        tab("History")
        wait(app.buttons.matching(identifier: "historyCard").firstMatch, 10)
        sleep(2)
        el("frameStatsReset").tap()
        let start = Date()
        for _ in 0..<5 {
            drag(250); drag(-250) // History -> Profile -> History
            drag(-250); drag(250) // History -> Start -> History
        }
        sleep(1)
        XCTAssert(waitUntil(3) { self.selectedTab() == "history" }, "did not end on History")
        let stats = (el("frameStats").value as? String) ?? "?"
        print("[pass7] 20 tab swipes around History: \(stats), \(String(format: "%.1f", Date().timeIntervalSince(start))) s")
        XCTAssertNotEqual(stats, "?")
    }
}
