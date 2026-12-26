import XCTest

/// Pass 5: swiping sideways between the four tabs, and the gestures it must not take over.
final class TabSwipeTests: GymLogUITestCase {
    private let ids = ["profile", "history", "start", "exercises"]
    private let titles = ["profile": "Profile", "history": "History", "start": "Start Workout", "exercises": "Exercises"]

    private func selected() -> String? {
        selectedTab()
    }

    /// A sideways drag across the middle of the screen (away from the edges). `dx` < 0 = finger moves left.
    private func drag(_ dx: CGFloat, y: CGFloat = 0.45) {
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: dx < 0 ? 0.8 : 0.2, dy: y))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: dx, dy: 0)), withVelocity: .fast,
                   thenHoldForDuration: 0)
    }

    private func expectTab(_ id: String, _ message: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssert(waitUntil(3) { self.selected() == id }, "\(message): on \(selected() ?? "none"), wanted \(id)", file: file, line: line)
        // Only the visible tab is in the accessibility tree (VoiceOver and UI tests).
        XCTAssert(waitUntil(3) { self.el("screenTitle-\(self.titles[id]!)").exists }, "\(id) title missing", file: file, line: line)
        for other in ids where other != id {
            XCTAssertFalse(el("screenTitle-\(titles[other]!)").exists, "\(other) title visible while on \(id)", file: file, line: line)
        }
    }

    /// Start -> History -> Profile (and no further), then all the way to Exercises (and no further), then back to Start.
    func testSwipeAcrossAllTabsAndBack() {
        launch()
        expectTab("start", "launch")
        drag(250); expectTab("history", "right from Start")
        drag(250); expectTab("profile", "right from History")
        drag(250); expectTab("profile", "right from Profile (first tab)")
        drag(-250); expectTab("history", "left from Profile")
        drag(-250); expectTab("start", "left from History")
        drag(-250); expectTab("exercises", "left from Start")
        // On Exercises, drag across the title: a fast leftward drag on a row is the row's full swipe (Delete).
        drag(-250, y: 0.11); expectTab("exercises", "left from Exercises (last tab)")
        drag(250); expectTab("start", "right from Exercises")
        // A short, slow drag springs back.
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
        from.press(forDuration: 0.1, thenDragTo: from.withOffset(CGVector(dx: 50, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.3)
        expectTab("start", "short drag")
    }

    /// Row swipe actions, a sideways chip row, a pushed screen's own swipes and the edge swipe-back all still work,
    /// and the pushed screen survives a trip to another tab.
    func testRowSwipeChipsAndBackSwipeStillWork() {
        launch()
        tab("Exercises")
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Chest Press (Machine)")).firstMatch
        scrollTo(row, in: app.collectionViews.firstMatch)
        // Row swipe left reveals the actions; the tab stays.
        row.swipeLeft()
        wait(app.buttons["Delete"], 3, "row swipe action")
        XCTAssert(app.buttons["Edit"].exists)
        XCTAssertEqual(selected(), "exercises", "row swipe changed tab")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap() // close the actions
        XCTAssert(waitGone(app.buttons["Delete"]))

        // The body-part chip row scrolls sideways instead of changing tab.
        for _ in 0..<4 { app.collectionViews.firstMatch.swipeDown(velocity: .fast) }
        app.buttons["seg-Body Part"].tap() // A–Z has no chips
        let chips = app.scrollViews.containing(.button, identifier: "jump-Legs").firstMatch
        if chips.waitForExistence(timeout: 3) {
            let first = app.buttons["jump-Legs"].frame.minX
            chips.swipeLeft()
            sleep(1)
            XCTAssertEqual(selected(), "exercises", "chip row swipe changed tab")
            XCTAssertLessThan(app.buttons["jump-Legs"].frame.minX, first, "chip row did not scroll")
        }

        // A pushed screen: a leftward swipe stays on it, the tab never changes.
        scrollTo(row, in: app.collectionViews.firstMatch)
        row.tap()
        let detailEdit = app.navigationBars.buttons["Edit"]
        wait(detailEdit, 5, "exercise detail")
        drag(-250, y: 0.2)
        sleep(1)
        XCTAssertEqual(selected(), "exercises", "swipe on a pushed screen changed tab")
        XCTAssert(detailEdit.exists, "leftward swipe left the pushed screen")
        // The detail stays pushed across a tab change by swiping.
        tab("Start Workout")
        drag(-250)
        expectTabWithoutTitle("exercises")
        XCTAssert(detailEdit.waitForExistence(timeout: 3), "pushed screen lost after a tab swipe")
        // Edge swipe-back goes back (not to History).
        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.8))
        edge.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.8)),
                   withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssert(waitGone(detailEdit) && waitUntil(3) { row.isHittable }, "edge swipe did not go back")
        XCTAssertEqual(selected(), "exercises", "edge swipe changed tab")
        // A rightward swipe on a pushed screen's text: the system may go back, but the tab must not change.
        row.tap()
        wait(detailEdit, 5, "exercise detail again")
        drag(250, y: 0.85)
        sleep(1)
        XCTAssertEqual(selected(), "exercises", "rightward swipe on a pushed screen changed tab")
        if detailEdit.exists {
            let e = app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.8))
            e.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.8)),
                    withVelocity: .fast, thenHoldForDuration: 0)
        }
        XCTAssert(waitGone(detailEdit) && waitUntil(3) { row.isHittable }, "not back at the list")
        // Back at the root, the same swipe on a row now moves to the tab on the left (Start).
        drag(250, y: 0.6)
        XCTAssert(waitUntil(3) { self.selected() == "start" }, "right swipe on an Exercises row did not change tab")
    }

    private func expectTabWithoutTitle(_ id: String) {
        XCTAssert(waitUntil(3) { self.selected() == id }, "on \(selected() ?? "none"), wanted \(id)")
    }
}
