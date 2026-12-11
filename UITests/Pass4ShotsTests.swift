import XCTest

/// Pass 4 before/after screenshots: docs/reference/shots/pass4-<prefix>-<screen>.png, prefix from the
/// PASS4_PREFIX environment variable (`TEST_RUNNER_PASS4_PREFIX=before xcodebuild test ...`), default "after".
/// Self-contained (no helpers that know the tab bar), so the same file runs against the old and the new UI.
final class Pass4ShotsTests: XCTestCase {
    private var app: XCUIApplication!
    private let prefix = ProcessInfo.processInfo.environment["PASS4_PREFIX"] ?? "after"
    private static let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("docs/reference/shots")

    private func open(_ screen: String, extra: [String] = [], wait: UInt32 = 4) {
        app?.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-gymlogProvisionalNotifications", "YES", "-gymlogTestStore", "fresh", "-gymlogScreen", screen] + extra
        app.launch()
        // Pass 3 UI and pass 6 on: system tab bar; pass 4-5: `tab-start`. Either, or the workout sheet, means the app is up.
        let up = NSPredicate { _, _ in
            self.app.buttons["tab-start"].exists || self.app.tabBars.firstMatch.exists
                || self.app.buttons["finishButton"].exists || self.app.buttons["summaryDone"].exists
        }
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: up, object: nil)], timeout: 240), .completed,
                       "app did not come up")
        sleep(wait)
    }

    private func shot(_ name: String) {
        let png = XCUIScreen.main.screenshot().pngRepresentation
        try? FileManager.default.createDirectory(at: Self.dir, withIntermediateDirectories: true)
        try? png.write(to: Self.dir.appendingPathComponent("pass4-\(prefix)-\(name).png"))
    }

    func testShots() {
        for screen in ["start", "history", "profile", "exercises", "active", "activeResting", "minimized", "summary", "paused"] {
            // New UI: reach the other root tabs by tapping them, as he does (the DEBUG `history` / `exercises`
            // launch shows those screens in a separate window without the tab bar).
            if ["history", "profile", "exercises"].contains(screen), prefix != "before" {
                open("start")
                // Pass 7 flat bar: `tab-<id>`; pass 6 glass bar: by label.
                let own = app.buttons["tab-\(screen)"]
                if own.exists { own.tap() } else { app.tabBars.buttons[screen.capitalized].firstMatch.tap() }
                sleep(3)
            } else {
                open(screen)
            }
            shot(screen)
        }
        // Cancel prompt over the active workout.
        open("active")
        let cancel = app.buttons["cancelWorkout"]
        var n = 0
        while !(cancel.exists && cancel.isHittable) && n < 8 { app.swipeUp(velocity: .slow); n += 1 }
        cancel.tap()
        sleep(2)
        shot("prompt")
        // Accessibility XL text on the main screens.
        let axl = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        for screen in ["start", "active", "profile"] {
            open(screen, extra: axl)
            shot("\(screen)-axl")
        }
        app.terminate()
    }
}
