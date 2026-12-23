import XCTest

/// Sweep 2, History and Exercises: before/after screenshots at the default and the largest text size.
/// docs/reference/shots/sweep2fix-D1-<SWEEP2D1_PREFIX>-<name>.png, only when that variable is set.
final class Sweep2ShotsTests: GymLogUITestCase {
    private let prefix = ProcessInfo.processInfo.environment["SWEEP2D1_PREFIX"] ?? ""

    override func setUpWithError() throws {
        try XCTSkipIf(prefix.isEmpty, "screenshot tour, set SWEEP2D1_PREFIX")
    }

    private func snap(_ name: String) {
        sleep(1)
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: Self.shotsDir.appendingPathComponent("sweep2fix-D1-\(prefix)-\(name).png"))
    }

    private func openExercise(_ name: String) {
        let field = wait(app.textFields["searchField"])
        field.tap()
        if app.buttons["Clear search"].exists { app.buttons["Clear search"].tap() }
        app.typeText(name)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
            .coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.2)).tap()
        wait(app.buttons["seg-History"])
    }

    func testDefaultSize() {
        launch()
        tab("History")
        wait(app.buttons.matching(identifier: "historyCard").firstMatch, 10)
        snap("history-list")
        app.buttons["seg-Calendar"].tap()
        snap("calendar")
        app.buttons["seg-Weeks"].tap()
        let weeks = app.buttons.matching(identifier: "historyWeek")
        wait(weeks.firstMatch, 15)
        weeks.allElementsBoundByIndex.prefix(4).first { !$0.label.contains("No workouts") }?.tap()
        snap("weeks-open")
        app.buttons["seg-List"].tap()
        app.buttons.matching(identifier: "historyCard").firstMatch.tap()
        app.swipeUp()
        snap("detail")
        tab("Exercises")
        snap("exercises")
        openExercise("Chest Press (Machine)")
        for t in ["History", "Charts", "Records"] { app.buttons["seg-\(t)"].tap(); snap("ex-\(t.lowercased())") }
        app.navigationBars.buttons.element(boundBy: 0).tap()
        openExercise("Arnold Press")
        for t in ["History", "Charts", "Records"] { app.buttons["seg-\(t)"].tap(); snap("exnone-\(t.lowercased())") }
    }

    func testLargestText() {
        launch(extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        tab("History")
        let card = app.buttons.matching(identifier: "historyCard").firstMatch
        wait(card, 10)
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.05)).tap()
        wait(app.navigationBars.buttons["Edit"])
        snap("axxxl-detail-1")
        app.swipeUp()
        snap("axxxl-detail-2")
        app.navigationBars.buttons["Edit"].tap()
        app.swipeUp()
        snap("axxxl-edit")
        app.navigationBars.buttons["Cancel"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        sleep(1)
        app.swipeUp(velocity: .slow)
        snap("axxxl-history-card")
        app.buttons["seg-Calendar"].tap()
        snap("axxxl-calendar")
        app.buttons["seg-Weeks"].tap()
        sleep(2)
        app.swipeUp()
        snap("axxxl-weeks")
        tab("Exercises")
        app.swipeUp()
        snap("axxxl-exercises")
        app.swipeDown(); app.swipeDown()
        openExercise("Chest Press (Machine)")
        snap("axxxl-ex-about")
        for t in ["History", "Charts", "Records"] {
            app.buttons["seg-\(t)"].tap()
            snap("axxxl-ex-\(t.lowercased())")
            if t != "History" { app.swipeUp(); snap("axxxl-ex-\(t.lowercased())-2") }
        }
    }
}
