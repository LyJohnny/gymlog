import Darwin
import XCTest

/// Pass 10 verifier findings on the deferred tick save. A tick saves ~0.35 s after the tap; the app is hard-killed
/// inside that window and relaunched: the stored tick and the stored rest timer must agree (both there or both gone).
/// Timing is done with fixed sleeps and coordinate taps: an element query right after the tap takes an accessibility
/// snapshot on the app's main thread (~150 ms), which would move the kill.
final class Pass10SaveTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ store: String, screen: String? = nil, extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-gymlogProvisionalNotifications", "YES", "-gymlogTestStore", store]
            + (screen.map { ["-gymlogScreen", $0] } ?? []) + extra
        app.launch()
        let up = NSPredicate { _, _ in self.app.buttons["tab-start"].exists }
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: up, object: nil)], timeout: 240), .completed,
                       "app did not come up")
        sleep(3)
    }

    private func button(_ id: String, _ timeout: TimeInterval = 10) -> XCUIElement {
        let b = app.buttons[id]
        XCTAssert(b.waitForExistence(timeout: timeout), "\(id) missing")
        return b
    }

    private func collapseMuscleStrip() {
        let toggle = app.buttons["muscleStripToggle"]
        if toggle.waitForExistence(timeout: 5), toggle.label == "Hide muscle figures" { toggle.tap(); sleep(1) }
    }

    /// A point on the screen, not tied to the element (an element coordinate looks the element up again on tap).
    private func screenPoint(of id: String) -> XCUICoordinate {
        let frame = button(id).frame
        return app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: frame.midX, dy: frame.midY))
    }

    private var pid: pid_t { (app.value(forKey: "processID") as? NSNumber).map { pid_t($0.int32Value) } ?? 0 }

    /// Type a weight (saved per digit), tick, SIGKILL `delay` after the tap, relaunch: tick and rest bar agree.
    private func tickKillRelaunch(after delay: TimeInterval) {
        launch("fresh", screen: "active", extra: ["-gymlogResetTemplate", "Chest Press Machine"])
        collapseMuscleStrip()
        button("weight-0-0").tap()
        button("key-1").tap(); button("key-2").tap(); button("key-3").tap()
        sleep(1)
        let point = screenPoint(of: "check-0-0")
        let target = pid
        XCTAssertGreaterThan(target, 0)
        DispatchQueue.global().asyncAfter(deadline: .now() + delay) { kill(target, SIGKILL) }
        // The tap waits for the app to go idle and may see it die: that is the point of the test, not a failure.
        let killed = XCTExpectedFailure.Options()
        killed.isStrict = false
        XCTExpectFailure("app killed while the tap waits for it", options: killed) { point.tap() }
        sleep(3)

        launch("keep")
        if !app.buttons["check-0-0"].waitForExistence(timeout: 3), app.buttons["miniBar"].exists {
            app.buttons["miniBar"].tap()
            sleep(2)
        }
        let check = button("check-0-0")
        let ticked = check.label == "Uncheck set"
        let restBar = app.descendants(matching: .any)["restBar"].exists
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "relaunch-after-kill-\(Int(delay * 1000))ms"
        attachment.lifetime = .keepAlways
        add(attachment)
        print("PASS10SAVE kill=\(delay) ticked=\(ticked) restBar=\(restBar) weight=\(app.buttons["weight-0-0"].value as? String ?? "nil")")
        XCTAssertEqual(app.buttons["weight-0-0"].value as? String, "123", "typed weight lost")
        XCTAssertEqual(ticked, restBar, "stored tick (\(ticked)) and stored rest timer (\(restBar)) disagree")
        app.terminate()
    }

    /// Inside the window between the rest timer starting (~50 ms) and the tick's save (~350 ms).
    func testKillAt580msAfterTick() { tickKillRelaunch(after: 0.58) }
    func testKillAt200msAfterTick() { tickKillRelaunch(after: 0.20) }

    /// Double tap on Finish: the second tap lands where Share is on the summary; it must not open the share sheet.
    /// Done stays tappable at once.
    func testDoubleTapFinishDoesNotShare() {
        launch("fresh", screen: "activeLastSet", extra: ["-gymlogResetTemplate", "Chest Press Machine"])
        collapseMuscleStrip()
        button("check-0-3").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        sleep(2)
        let point = screenPoint(of: "finishButton")
        point.tap()
        point.tap()
        sleep(2)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "double-tap-finish"
        attachment.lifetime = .keepAlways
        add(attachment)
        XCTAssertFalse(app.otherElements["ActivityListView"].exists, "share sheet opened by the second tap")
        if app.alerts.count > 0 { app.alerts.firstMatch.buttons.element(boundBy: 1).tap(); sleep(1) }
        let done = button("summaryDone")
        XCTAssert(done.isHittable, "Done covered")
        done.tap()
        sleep(1)
        XCTAssertFalse(app.buttons["summaryDone"].exists)
        app.terminate()
    }
}
