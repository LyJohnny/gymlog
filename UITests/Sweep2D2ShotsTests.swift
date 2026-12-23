import XCTest

/// Sweep 2 screenshots (builder D2): `docs/reference/shots/sweep2fix-D2-<before|after>-*.png`. `D2_PREFIX` picks the name.
final class Sweep2D2ShotsTests: GymLogUITestCase {
    private var prefix: String { ProcessInfo.processInfo.environment["D2_PREFIX"] ?? "after" }

    private func save(_ name: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: Self.shotsDir.appendingPathComponent("sweep2fix-D2-\(prefix)-\(name).png"))
    }

    private func rest(_ s: TimeInterval) { RunLoop.current.run(until: Date().addingTimeInterval(s)) }

    private func tour(_ suffix: String) {
        for id in ["start", "history", "profile", "exercises"] {
            tabButton(id).tap()
            rest(2)
            save("\(id)\(suffix)")
            app.swipeUp(velocity: .slow)
            rest(1)
            save("\(id)\(suffix)-scrolled")
        }
    }

    func testFade() {
        launch()
        tour("")
        launch(cleanStart: false, extra: ["-gymlogScreen", "minimized"])
        wait(app.buttons["miniBar"], 10)
        tour("-workout")
    }

    func testLargestText() {
        launch(extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        rest(1); save("axxxl-start")
        tabButton("history").tap(); rest(2); save("axxxl-history")
        app.buttons["seg-Weeks"].tap(); rest(1); save("axxxl-history-weeks")
        tabButton("profile").tap(); rest(2); save("axxxl-profile-1")
        app.swipeUp(velocity: .slow); rest(1); save("axxxl-profile-2")
        app.swipeUp(velocity: .slow); rest(1); save("axxxl-profile-3")
        tabButton("exercises").tap(); rest(1)
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'performed'")).firstMatch
        scrollTo(row)
        row.tap(); rest(2); save("axxxl-exercise")
    }
}
