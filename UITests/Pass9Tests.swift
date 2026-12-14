import XCTest

/// Pass 9: Instagram-style floating glass bar (shrinks on scroll down, back on scroll up), outline/filled icons,
/// smoother paging swipe.
final class Pass9Tests: GymLogUITestCase {
    /// A sideways drag across the middle of the screen. `dx` < 0 = finger moves left (the page on the right comes in).
    private func drag(_ dx: CGFloat, y: CGFloat = 0.45, velocity: XCUIGestureVelocity = .fast) {
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: dx < 0 ? 0.8 : 0.2, dy: y))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: dx, dy: 0)), withVelocity: velocity,
                   thenHoldForDuration: 0)
    }

    /// Long frames while the pages move (finger down or settling), 20 swipes around History with a pause after each so
    /// the test's own accessibility queries (which block the app's main thread for 30-70 ms each, seen in Instruments)
    /// do not land inside a swipe. `-gymlogFrameStats`; simulator numbers, compare side by side only.
    func testSwipeFrameStatsPaused() {
        launch(extra: ["-gymlogFrameStats", "YES"])
        tab("History")
        wait(app.buttons.matching(identifier: "historyCard").firstMatch, 10)
        sleep(2)
        el("frameStatsReset").tap()
        sleep(1)
        for _ in 0..<5 {
            for dx: CGFloat in [250, -250, -250, 250] { // History -> Profile -> History -> Start -> History
                drag(dx)
                RunLoop.current.run(until: Date().addingTimeInterval(1.0))
            }
        }
        XCTAssert(waitUntil(3) { self.selectedTab() == "history" }, "did not end on History")
        let stats = (el("frameStats").value as? String) ?? "?"
        print("[pass9] 20 paused tab swipes around History: \(stats)")
        XCTAssertNotEqual(stats, "?")
    }

    /// Vertical drag in the middle of the screen: `dy` < 0 = finger moves up (content scrolls down).
    private func scroll(_ dy: CGFloat) {
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: dy < 0 ? 0.65 : 0.35))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: dy)), withVelocity: .slow,
                   thenHoldForDuration: 0.3)
    }

    /// The bar is a floating capsule: narrower than the screen, centred, lifted off the bottom edge, four tappable
    /// icon buttons with labels, one selected.
    func testFloatingCapsuleGeometry() {
        launch()
        let w = app.frame.width, h = app.frame.height, bar = tabBar.frame
        XCTAssertLessThan(bar.width, w - 60, "bar should be a capsule narrower than the screen")
        XCTAssertEqual(bar.midX, w / 2, accuracy: 2, "bar not centred")
        XCTAssertGreaterThan(bar.minX, 30, "bar too close to the left edge")
        XCTAssertLessThan(bar.maxY, h - 12, "bar sits on the bottom edge")
        XCTAssertGreaterThan(bar.maxY, h - 40, "bar too high")
        XCTAssertEqual(tabBar.buttons.count, 4)
        for (id, label) in Self.tabLabels {
            XCTAssertEqual(tabButton(id).label, label)
            XCTAssert(tabButton(id).isHittable, id)
        }
        XCTAssertEqual(selectedTab(), "start")
    }

    /// Scrolling down shrinks the bar (all four buttons stay tappable), scrolling up brings it back, on every tab;
    /// changing tab also brings it back.
    func testBarShrinksOnScrollDownAndReturnsOnScrollUp() {
        launch()
        let full = tabBar.frame.width
        for id in ["history", "profile", "exercises", "start"] {
            tabButton(id).tap()
            XCTAssert(waitUntil(3) { self.selectedTab() == id }, id)
            sleep(1)
            XCTAssertEqual(tabBar.frame.width, full, accuracy: 1, "\(id): bar not full size on arrival")
            scroll(-300)
            XCTAssert(waitUntil(3) { self.tabBar.frame.width < full * 0.9 }, "\(id): bar did not shrink on scroll down")
            for t in Self.tabLabels.keys { XCTAssert(tabButton(t).isHittable, "\(id): tab-\(t) not tappable when shrunk") }
            scroll(120)
            XCTAssert(waitUntil(3) { abs(self.tabBar.frame.width - full) < 1 }, "\(id): bar did not come back on scroll up")
            scroll(-300)
            XCTAssert(waitUntil(3) { self.tabBar.frame.width < full * 0.9 }, "\(id): bar did not shrink again")
        }
        // Shrunk on Start: a tab change brings it back.
        tabButton("history").tap()
        XCTAssert(waitUntil(3) { abs(self.tabBar.frame.width - full) < 1 }, "bar stayed shrunk after a tab change")
    }

    /// The workout row stays just above the bar, never over it, also when the bar shrinks.
    func testMiniBarFollowsShrunkBar() {
        launch(cleanStart: false, extra: ["-gymlogScreen", "minimized"])
        let mini = wait(app.buttons["miniBar"], 10)
        XCTAssertLessThanOrEqual(mini.frame.maxY, tabBar.frame.minY + 1, "mini bar overlaps the bar")
        let full = tabBar.frame.width
        scroll(-300)
        XCTAssert(waitUntil(3) { self.tabBar.frame.width < full * 0.9 }, "bar did not shrink")
        sleep(1)
        XCTAssertLessThanOrEqual(mini.frame.maxY, tabBar.frame.minY + 1, "mini bar overlaps the shrunk bar")
        XCTAssertLessThan(tabBar.frame.minY - mini.frame.maxY, 24, "mini bar left behind by the shrunk bar")
        XCTAssert(mini.isHittable)
        for t in Self.tabLabels.keys { XCTAssert(tabButton(t).isHittable, "tab-\(t) under the mini bar") }
    }

    /// Finishing always shows the celebration header (pass 9: stars on every finish, not only on a record).
    func testFinishAlwaysCelebrates() {
        launch(extra: ["-gymlogResetTemplate", "Chest Press Machine"])
        templateCard("Chest Press Machine").tap()
        wait(app.buttons["check-0-3"], 10)
        // Pass 10: the rest bar and timer panel now arrive ~80 ms after the tick (as in the reference), so with the
        // muscle figures expanded (an earlier test may leave them so) the next set is below the fold by the time it is
        // looked up; this used to pass only because the lookup raced the panel's slide-in. Scroll to it first.
        for i in 0..<4 {
            scrollTo(app.buttons["check-0-\(i)"], maxSwipes: 4)
            app.buttons["check-0-\(i)"].tap()
        }
        app.buttons["finishButton"].tap()
        let header = wait(el("summaryCelebration"), 5, "celebration")
        XCTAssert(header.label.contains("Nice work"), "celebration text: \(header.label)")
        wait(el("summaryHero"), 5)
        app.buttons["summaryDone"].tap()
        XCTAssert(waitGone(el("summaryHero")))
    }
}
