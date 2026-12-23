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

    private func frames() -> Int {
        Int(value("frameStats").split(separator: " ").dropFirst().first ?? "") ?? -1
    }
}
