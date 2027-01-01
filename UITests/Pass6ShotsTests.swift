import XCTest

/// Pass 6 before/after screenshots: docs/reference/shots/pass6-<prefix>-<name>.png, prefix from the PASS6_PREFIX
/// environment variable (`TEST_RUNNER_PASS6_PREFIX=before xcodebuild test ...`), default "after".
/// Self-contained (its own tab tapping), so the same file runs against the flat bars (pass 4-5, pass 7+) and the
/// pass 6 system tab bar.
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

    /// The bar is still there (near the bottom, four buttons) after scrolling, and scrolled to the end the lowest
    /// content of the tab ends above it (nothing left hidden under the bar). History is narrowed with its search
    /// first (1,349 workouts are too many to swipe through).
    private func checkBarStaysAndLastRowReachable(_ id: String) {
        let bar = app.descendants(matching: .any)["tabBar"]
        XCTAssert(bar.exists, "\(id): bar gone after scrolling")
        XCTAssertEqual(bar.buttons.count, 4, "\(id): bar lost buttons after scrolling")
        let barTop = bar.frame.minY
        let tabWords: Set<String> = ["Profile", "History", "Start", "Exercises"]
        XCTAssertGreaterThan(barTop, app.frame.height - 120, "\(id): bar moved")
        for t in ["profile", "history", "start", "exercises"] { XCTAssert(app.buttons["tab-\(t)"].isHittable, "\(id): tab-\(t)") }
        let search = app.textFields["historySearch"]
        if id == "history" {
            search.tap()
            search.typeText("Dumbbell Lateral\n")
            sleep(2)
        }
        // Fling to the end: until the screen stops changing.
        var previous = Data()
        for _ in 0..<30 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
                .press(forDuration: 0.02, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)),
                       withVelocity: .fast, thenHoldForDuration: 0)
            sleep(2)
            let png = XCUIScreen.main.screenshot().pngRepresentation
            if png == previous { break }
            previous = png
        }
        let content = (app.staticTexts.allElementsBoundByIndex + app.buttons.allElementsBoundByIndex)
            .filter { !$0.identifier.hasPrefix("tab-") && $0.identifier != "frameStatsReset" && $0.identifier != "frameStats" }
            // The tabs' own words ("Profile" under its icon) sit inside the bar; they are not page content.
            .filter { !(tabWords.contains($0.label) && bar.frame.contains($0.frame)) }
            .map(\.frame).filter { !$0.isEmpty && $0.minY < app.frame.height && $0.minY > 0 }
        let lowest = content.map(\.maxY).max() ?? 0
        XCTAssertLessThanOrEqual(lowest, barTop + 1, "\(id): content ends under the bar (\(lowest) > \(barTop))")
        XCTAssertGreaterThan(lowest, barTop - 250, "\(id): did not reach the end (\(lowest) vs bar \(barTop))")
        if id == "history", app.buttons["Clear search"].exists { app.buttons["Clear search"].tap() }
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
                // Pass 7 replaced the minimising glass bar on purpose; pass 9's capsule shrinks on scroll but never
                // hides: four tappable buttons after scrolling, and the end of every tab is reachable above it.
                checkBarStaysAndLastRowReachable(id)
            }
        }

        // Profile: "This week" and the weekly chart with the goal line.
        open("start")
        tapTab("profile", "Profile")
        XCTAssert(app.staticTexts["This week"].firstMatch.waitForExistence(timeout: 30))
        bringUp(app.staticTexts["This week"].firstMatch)
        shot("profile-week")
        bringUp(app.descendants(matching: .any)["goalConsistency"])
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
