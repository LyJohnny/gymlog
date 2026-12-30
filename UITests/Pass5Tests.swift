import XCTest

/// Pass 5: History body diagrams (day / week / workout / calendar day) and their scrolling cost.
final class Pass5Tests: GymLogUITestCase {
    /// Every place that shows what was trained has a diagram with a spoken description.
    func testHistoryDiagrams() {
        launch()
        tab("History")
        let day = wait(el("dayFigures").firstMatch, 10, "day header figures")
        XCTAssert(((day.value as? String) ?? "").hasPrefix("Main: "), "day figures value: \(day.value ?? "")")
        // Weeks: the newest week with workouts has a figure in its (combined) label.
        app.buttons["seg-Weeks"].tap()
        // (The newest weeks are empty on a Monday before the first workout and during a break from the gym, so skip empty weeks.)
        wait(app.buttons.matching(identifier: "historyWeek").firstMatch, 10)
        let weeks = app.buttons.matching(identifier: "historyWeek").allElementsBoundByIndex.prefix(12)
        let week = weeks.first(where: { !$0.label.contains("No workouts") }) ?? weeks[0]
        XCTAssert(week.label.contains("Muscles that week:"), week.label)
        // Workout detail.
        app.buttons["seg-List"].tap()
        wait(app.buttons.matching(identifier: "historyCard").firstMatch, 10).tap()
        let detail = wait(el("workoutMuscleDiagram"), 5, "workout detail diagram")
        XCTAssert(((detail.value as? String) ?? "").hasPrefix("Main: "), "\(detail.value ?? "")")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        // Calendar: tapping a day opens the day screen, which has the day's diagram.
        app.buttons["seg-Calendar"].tap()
        sleep(2)
        let trained = app.buttons.matching(NSPredicate(format: "label ENDSWITH ', workout'")).allElementsBoundByIndex.last(where: { $0.isHittable }) ?? app.buttons["none"]
        do {
            XCTAssert(trained.exists, "no trained day on screen in the calendar")
            trained.tap()
            wait(el("dayMuscleDiagram"), 5, "day screen diagram")
        }
    }

    /// Scroll hitches in the full History list with and without the day figures (simulator numbers; compare the two).
    func testHistoryScrollWithFigures() { measureHistoryScroll(hideFigures: false) }
    func testHistoryScrollWithoutFigures() { measureHistoryScroll(hideFigures: true) }

    /// Fast swipes down the full History list (1,349 workouts), long frames counted in the app (`-gymlogFrameStats`).
    /// XCTOSSignpostMetric reports nothing on the simulator, so the app counts frames itself.
    private func measureHistoryScroll(hideFigures: Bool) {
        launch(extra: ["-gymlogFrameStats", "YES"] + (hideFigures ? ["-gymlogHideDayFigures", "YES"] : []))
        tab("History")
        wait(app.buttons.matching(identifier: "historyCard").firstMatch, 10)
        sleep(2)
        el("frameStatsReset").tap()
        let start = Date()
        for _ in 0..<15 { app.swipeUp(velocity: .fast) }
        let secs = Date().timeIntervalSince(start)
        let stats = (el("frameStats").value as? String) ?? "?"
        print("[pass5] History scroll \(hideFigures ? "WITHOUT" : "WITH") figures: \(stats), 15 swipes \(String(format: "%.1f", secs)) s")
        XCTAssertNotEqual(stats, "?")
    }
}
