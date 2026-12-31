import XCTest

/// Sweep 2, tabs and bar: tap cost, re-tapping the current tab.
final class Sweep2TabTests: GymLogUITestCase {
    private func centre(_ e: XCUIElement) -> XCUICoordinate {
        let f = e.frame
        return app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: f.midX, dy: f.midY))
    }

    private func rest(_ s: TimeInterval) { RunLoop.current.run(until: Date().addingTimeInterval(s)) }

    /// Long frames for 12 tab taps against 12 taps on nothing (`-gymlogFrameStats`). All by coordinate, nothing is
    /// queried while counting. Simulator numbers: compare the two lines of one run.
    func testTabTapFrameStats() {
        launch(extra: ["-gymlogFrameStats", "YES"])
        tab("Profile"); rest(2)
        tab("Exercises"); rest(2)
        tab("History")
        wait(app.buttons.matching(identifier: "historyCard").firstMatch, 10)
        let at = Dictionary(uniqueKeysWithValues: Self.tabLabels.keys.map { ($0, centre(tabButton($0))) })
        let dead = app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.975)) // left of the bar
        let reset = centre(el("frameStatsReset"))
        for round in 1...3 {
            for name in ["dead", "tabs"] {
                rest(1)
                reset.tap()
                rest(1)
                for id in ["profile", "history", "start", "history", "exercises", "history",
                           "profile", "exercises", "start", "profile", "start", "history"] {
                    (name == "dead" ? dead : at[id]!).tap()
                    rest(1)
                }
                print("[tabtap] round \(round) \(name): \(value("frameStats"))")
            }
        }
        XCTAssertEqual(selectedTab(), "history")
    }

    /// Tapping the tab you are on: at its first screen it scrolls back to the top and the bar comes back, on every tab.
    func testRetapScrollsToTop() {
        launch()
        let full = tabBar.frame.width
        // The titles are pinned in the top bar, so the first thing in each page marks the scroll position.
        for (id, first) in [("start", "startEmpty"), ("history", "historyCard"), ("profile", "recapCard"), ("exercises", "searchField")] {
            if selectedTab() != id { tabButton(id).tap(); rest(1.5) }
            let mark = app.descendants(matching: .any).matching(identifier: first).firstMatch
            wait(mark, 10)
            let y = mark.frame.minY
            for _ in 0..<3 { app.swipeUp(velocity: .fast) }
            rest(1)
            XCTAssertLessThan(tabBar.frame.width, full * 0.9, "\(id): bar not shrunk")
            XCTAssertFalse(mark.exists && abs(mark.frame.minY - y) < 5, "\(id) did not scroll")
            tabButton(id).tap()
            XCTAssert(waitUntil(4) { mark.exists && abs(mark.frame.minY - y) < 2 }, "\(id): not back at the top")
            XCTAssertEqual(tabBar.frame.width, full, accuracy: 1, "\(id): bar did not come back")
            XCTAssertEqual(selectedTab(), id)
        }
    }

    /// With a screen pushed, the first tap goes back to the tab's first screen, where it was scrolled to; the next one
    /// scrolls to the top.
    func testRetapPopsPushedScreen() {
        launch()
        tab("Exercises")
        rest(1)
        // The title is pinned in the top bar; the search field under it marks the scroll position.
        let title = el("searchField")
        let top = wait(title, 5).frame.minY
        app.swipeUp()
        rest(1)
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'performed'")).allElementsBoundByIndex.first { $0.isHittable && $0.frame.minY > 150 }!
        row.tap()
        let edit = app.navigationBars.buttons["Edit"]
        wait(edit, 5, "detail")
        tabButton("exercises").tap()
        XCTAssert(waitGone(edit), "still on the pushed screen")
        rest(1)
        XCTAssertFalse(title.exists && abs(title.frame.minY - top) < 2, "popped and scrolled in one tap")
        tabButton("exercises").tap()
        XCTAssert(waitUntil(4) { title.exists && abs(title.frame.minY - top) < 2 }, "second tap did not scroll to the top")

        // The path followed: opening a screen again works, on the tabs with their own path too.
        tab("Profile")
        for _ in 0..<2 {
            let weight = wait(app.buttons["bodyWeight"], 10)
            weight.tap()
            XCTAssert(waitGone(el("screenTitle-Profile")), "nothing pushed")
            rest(1)
            tabButton("profile").tap()
            wait(el("screenTitle-Profile"), 5, "Profile root")
        }
        tab("History")
        for _ in 0..<2 {
            wait(app.buttons.matching(identifier: "historyCard").firstMatch, 10).tap()
            XCTAssert(waitGone(el("screenTitle-History")), "nothing pushed")
            rest(1)
            tabButton("history").tap()
            wait(el("screenTitle-History"), 5, "History root")
        }
    }

    /// History's calendar opens on this month at the bottom: tapping the tab again goes back there, not to 2024.
    func testRetapOnCalendarGoesToThisMonth() {
        launch()
        tab("History")
        wait(app.buttons["seg-Calendar"], 10).tap()
        rest(1.5)
        let month = Date().formatted(.dateTime.month(.abbreviated))
        let header = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH[c] %@", month)).allElementsBoundByIndex.last { $0.isHittable }
        guard let header else { return XCTFail("no \(month) header") }
        let label = header.label, y = header.frame.minY
        app.swipeDown(velocity: .fast)
        rest(1)
        tabButton("history").tap()
        let again = app.staticTexts.matching(NSPredicate(format: "label == %@", label)).firstMatch
        XCTAssert(waitUntil(4) { again.exists && abs(again.frame.minY - y) < 2 }, "not back at \(label)")
        app.buttons["seg-List"].tap() // remembered across launches
    }

    /// "R" really starts the count again.
    func testFrameStatsReset() {
        launch(extra: ["-gymlogFrameStats", "YES"])
        tab("History")
        wait(el("frameStatsReset"), 10)
        rest(4)
        let before = frames()
        el("frameStatsReset").tap()
        let after = frames()
        XCTAssertGreaterThan(before, 150)
        XCTAssertLessThan(after, before, "reset did nothing: \(before) -> \(after)")
    }

    /// Skipping a rest that is paused records what was rested (about 20 s at launch), not the time it sat paused.
    func testSkippingPausedRestLeavesPauseOut() {
        launch(cleanStart: false, extra: ["-gymlogScreen", "activeResting"])
        let pause = wait(el("timer-pause"), 10)
        rest(1)
        pause.tap()
        rest(25)
        app.buttons["timer-skip"].tap()
        app.buttons["finishButton"].tap()
        app.buttons["Discard Unfinished Sets"].tap()
        wait(app.buttons["summaryDone"], 5)
        rest(1)
        app.buttons["summaryDone"].tap()
        XCTAssert(waitGone(app.buttons["summaryDone"]))
        rest(1)
        tab("History")
        wait(app.buttons["seg-List"], 5).tap()
        wait(app.buttons.matching(identifier: "historyCard").firstMatch, 10).tap()
        // "0:23 / 1:40": taken / planned.
        let taken = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "[0-9]+:[0-9]+ / 1:40"))
        wait(taken.firstMatch, 5, "rest taken")
        let last = seconds(String(taken.allElementsBoundByIndex.last!.label.split(separator: " ")[0]))
        XCTAssert((20...35).contains(last), "rest taken \(last) s: the pause was counted")
    }

    private func frames() -> Int {
        Int(value("frameStats").split(separator: " ").dropFirst().first ?? "") ?? -1
    }
}
