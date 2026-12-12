import XCTest

/// Pass 9: smoother paging swipe.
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
}
