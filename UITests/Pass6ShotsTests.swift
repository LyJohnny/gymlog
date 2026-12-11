import XCTest

/// Pass 6 before/after screenshots: docs/reference/shots/pass6-<prefix>-<name>.png, prefix from the PASS6_PREFIX
/// environment variable (`TEST_RUNNER_PASS6_PREFIX=before xcodebuild test ...`), default "after".
/// Self-contained (its own tab tapping), so the same file runs against the old flat bar and the system tab bar.
final class Pass6ShotsTests: XCTestCase {
    private var app: XCUIApplication!
    private let prefix = ProcessInfo.processInfo.environment["PASS6_PREFIX"] ?? "after"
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
        attachment.name = "pass6-\(prefix)-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
        try? FileManager.default.createDirectory(at: Self.dir, withIntermediateDirectories: true)
        try? screenshot.pngRepresentation.write(to: Self.dir.appendingPathComponent("pass6-\(prefix)-\(name).png"))
    }

    /// Old UI: the app's own `tab-<id>` buttons. New UI: the system tab bar's buttons, by label.
    private func tapTab(_ id: String, _ label: String) {
        let own = app.buttons["tab-\(id)"]
        if own.exists { own.tap(); sleep(2); return }
        let bar = app.tabBars.firstMatch
        if !bar.buttons[label].exists { bar.buttons.firstMatch.tap(); sleep(1) } // minimised: expand first
        bar.buttons[label].firstMatch.tap()
        sleep(2)
    }

    /// Slow upward drags in the middle of the screen (content moves up = scroll down).
    private func scrollDown(_ times: Int = 2) {
        for _ in 0..<times {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -200)), withVelocity: .slow,
                       thenHoldForDuration: 0.2)
        }
        sleep(1)
    }

    private func waitUntil(_ timeout: TimeInterval, _ condition: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if condition() { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        return condition()
    }

    /// Brings `e` into the upper part of the screen.
    private func bringUp(_ e: XCUIElement) {
        var n = 0
        while !(e.exists && e.frame.minY > 80 && e.frame.minY < 420) && n < 20 { scrollDown(1); n += 1 }
        XCTAssert(e.exists, "missing \(e)")
    }

    func testShots() {
        // Four tabs, bar at rest and after scrolling down.
        open("start")
        for (id, label) in [("start", "Start"), ("history", "History"), ("profile", "Profile"), ("exercises", "Exercises")] {
            if id != "start" { tapTab(id, label) }
            shot("tab-\(id)")
            scrollDown(2)
            shot("tab-\(id)-scrolled")
            if prefix != "before" {
                // The bar minimises on every tab: only the selected tab's button is left, marked "Collapsed".
                let bar = app.tabBars.firstMatch
                XCTAssertEqual(bar.buttons.count, 1, "\(id): bar did not minimise")
                XCTAssertEqual(bar.buttons.firstMatch.value as? String, "Collapsed", "\(id): bar did not minimise")
                XCTAssertEqual(bar.buttons.firstMatch.label, label)
                // Scrolling back up brings the full bar back.
                let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
                from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 150)), withVelocity: .fast,
                           thenHoldForDuration: 0.2)
                XCTAssert(waitUntil(3) { bar.buttons.count == 4 }, "\(id): bar did not come back on scrolling up")
            }
        }

        // Profile: "This week" and the stats grid.
        open("start")
        tapTab("profile", "Profile")
        XCTAssert(app.staticTexts["This week"].firstMatch.waitForExistence(timeout: 30))
        bringUp(app.staticTexts["This week"].firstMatch)
        shot("profile-week")
        bringUp(app.staticTexts["Week streak"].firstMatch)
        shot("profile-stats")

        // Workout states.
        open("activeResting")
        shot("rest-ring")
        open("summary")
        shot("finish-summary")
        open("minimized")
        shot("minibar")
        scrollDown(2)
        shot("minibar-scrolled")

        // Accessibility XL on History.
        open("start", extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"])
        tapTab("history", "History")
        shot("history-axl")
        app.terminate()
    }
}
