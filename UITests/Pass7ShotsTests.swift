import XCTest

/// Pass 7 before/after screenshots: docs/reference/shots/pass7-<prefix>-<name>.png, prefix from the PASS7_PREFIX
/// environment variable (`TEST_RUNNER_PASS7_PREFIX=before xcodebuild test ...`), default "after".
/// Self-contained (its own tab tapping), so the same file runs against the glass system bar and the flat bar.
final class Pass7ShotsTests: XCTestCase {
    private var app: XCUIApplication!
    private let prefix = ProcessInfo.processInfo.environment["PASS7_PREFIX"] ?? "after"
    private static let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("docs/reference/shots")

    private func open(_ screen: String, extra: [String] = [], wait: UInt32 = 3) {
        app?.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-gymlogProvisionalNotifications", "YES", "-gymlogTestStore", "fresh", "-gymlogScreen", screen] + extra
        app.launch()
        let up = NSPredicate { _, _ in
            self.app.buttons["tab-start"].exists || self.app.tabBars.firstMatch.exists
                || self.app.buttons["finishButton"].exists || self.app.buttons["summaryDone"].exists
        }
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: up, object: nil)], timeout: 240), .completed,
                       "app did not come up")
        sleep(wait)
    }

    private func shot(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = "pass7-\(prefix)-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
        try? FileManager.default.createDirectory(at: Self.dir, withIntermediateDirectories: true)
        try? screenshot.pngRepresentation.write(to: Self.dir.appendingPathComponent("pass7-\(prefix)-\(name).png"))
    }

    /// Flat bar: the app's own `tab-<id>` buttons. Glass bar (before): the system tab bar's buttons, by label.
    private func tapTab(_ id: String, _ label: String) {
        let own = app.buttons["tab-\(id)"]
        if own.exists { own.tap(); sleep(2); return }
        let bar = app.tabBars.firstMatch
        if !bar.buttons[label].exists { bar.buttons.firstMatch.tap(); sleep(1) } // minimised: expand first
        bar.buttons[label].firstMatch.tap()
        sleep(2)
    }

    func testShots() {
        open("start")
        shot("tab-start")
        for (id, label) in [("history", "History"), ("profile", "Profile"), ("exercises", "Exercises")] {
            tapTab(id, label)
            shot("tab-\(id)")
        }
        if prefix != "before" {
            // The keyboard covers the bar (it does not ride up on top of the keyboard).
            tapTab("history", "History")
            let search = app.textFields["historySearch"]
            if search.waitForExistence(timeout: 5) {
                search.tap()
                search.typeText("Bench")
                sleep(2)
                shot("history-keyboard")
                XCTAssertFalse(app.buttons["tab-history"].isHittable, "bar sits above the keyboard")
            }
        }
        open("minimized")
        shot("minibar")
        open("start", extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"])
        tapTab("history", "History")
        shot("history-axl")
        app.terminate()
    }

    /// Holds a slow sideways drag half way for a few seconds (twice) so a screenshot can be taken from the Mac
    /// (`xcrun simctl io <id> screenshot`) while the finger is down: both pages and the pill between two tabs.
    func testMidSwipeHold() {
        open("start")
        tapTab("history", "History")
        for _ in 0..<2 {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
            from.press(forDuration: 0.1, thenDragTo: from.withOffset(CGVector(dx: -170, dy: 0)), withVelocity: .slow,
                       thenHoldForDuration: 4)
            sleep(2)
        }
        app.terminate()
    }
}
