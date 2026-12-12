import XCTest

/// Pass 9 before/after screenshots: docs/reference/shots/pass9-<prefix>-<name>.png, prefix from the PASS9_PREFIX
/// environment variable (`TEST_RUNNER_PASS9_PREFIX=before xcodebuild test ...`), default "after".
/// Self-contained (its own tab tapping by `tab-<id>`), so the same file runs against the pass 7 flat bar and the
/// pass 9 glass capsule.
final class Pass9ShotsTests: XCTestCase {
    private var app: XCUIApplication!
    private let prefix = ProcessInfo.processInfo.environment["PASS9_PREFIX"] ?? "after"
    private static let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("docs/reference/shots")

    private func open(_ screen: String, extra: [String] = [], wait: UInt32 = 3) {
        app?.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-gymlogProvisionalNotifications", "YES", "-gymlogTestStore", "fresh", "-gymlogScreen", screen] + extra
        app.launch()
        let up = NSPredicate { _, _ in
            self.app.buttons["tab-start"].exists || self.app.buttons["finishButton"].exists || self.app.buttons["summaryDone"].exists
        }
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: up, object: nil)], timeout: 240), .completed,
                       "app did not come up")
        sleep(wait)
    }

    private func shot(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = "pass9-\(prefix)-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
        try? FileManager.default.createDirectory(at: Self.dir, withIntermediateDirectories: true)
        try? screenshot.pngRepresentation.write(to: Self.dir.appendingPathComponent("pass9-\(prefix)-\(name).png"))
    }

    private func tapTab(_ id: String) {
        app.buttons["tab-\(id)"].tap()
        sleep(2)
    }

    /// One slow upward drag in the middle of the screen (content moves up = scroll down), finger held at the end.
    private func scrollDown() {
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -260)), withVelocity: .slow,
                   thenHoldForDuration: 0.2)
        sleep(2)
    }

    func testShots() {
        open("start")
        shot("tab-start")
        for id in ["history", "profile", "exercises"] {
            tapTab(id)
            shot("tab-\(id)")
        }
        // Bar after scrolling down (pass 9: shrunk) on History.
        tapTab("history")
        scrollDown()
        shot("history-scrolled")
        // Keyboard up on History's search.
        let search = app.textFields["historySearch"]
        if search.waitForExistence(timeout: 5) {
            search.tap()
            search.typeText("Bench")
            sleep(2)
            shot("history-keyboard")
        }
        open("minimized")
        shot("minibar")
        scrollDown()
        shot("minibar-scrolled")
        // Pass 9: the celebration on every finish (stars falling, three stars over "Nice work!").
        open("summary", wait: 0)
        usleep(600_000)
        shot("finish-celebration")
        sleep(2)
        shot("finish-summary")
        open("start", extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        shot("start-axxxl")
        tapTab("history")
        shot("history-axxxl")
        app.terminate()
    }

    /// The three icon sets in the real bar (DEBUG `-gymlogIconSet`), History selected: pass9-iconset-<A|B|C>.png,
    /// stacked into pass9-icon-options.png on the Mac.
    func testIconOptions() {
        for set in ["A", "B", "C"] {
            open("start", extra: ["-gymlogIconSet", set])
            tapTab("history")
            let screenshot = XCUIScreen.main.screenshot()
            try? screenshot.pngRepresentation.write(to: Self.dir.appendingPathComponent("pass9-iconset-\(set).png"))
        }
        app.terminate()
    }
}
