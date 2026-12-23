import Darwin
import XCTest

/// The rest-timer Live Activity on the simulator's real lock screen (springboard draws the widget extension), with the
/// app suspended when the rest ends: the card must offer the next set by itself.
/// Shots: docs/reference/shots/sweep1fix-A-<prefix>-<name>.png, prefix from SWEEP1_PREFIX (default "after").
final class RestLiveActivityTests: GymLogUITestCase {
    private let prefix = ProcessInfo.processInfo.environment["SWEEP1_PREFIX"] ?? "after"
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    private func fixShot(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = "sweep1fix-A-\(prefix)-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
        try? screenshot.pngRepresentation.write(to: Self.shotsDir.appendingPathComponent("sweep1fix-A-\(prefix)-\(name).png"))
    }

    /// Locks, then wakes to the lock screen.
    private func lockAndWake() {
        XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton"))
        sleep(2)
        XCUIDevice.shared.press(.home)
        sleep(2)
    }

    /// Answers the first-run "Allow Live Activities?" question on the card, if it shows.
    private func allowLiveActivities() {
        for label in ["Allow", "Always Allow"] where springboard.buttons[label].exists {
            springboard.buttons[label].tap()
            sleep(1)
        }
    }

    private var cardButtons: String {
        ["Skip", "Done"].filter { springboard.buttons[$0].exists }.joined(separator: "+")
    }

    /// Starts a rest (the debug launch ticks set 1 of the newest template), locks and kills the app, as gone as a
    /// suspended one: nothing but the card itself can react from here.
    private func restWithoutApp(seconds: Int) -> Date {
        launch() // the first launch on a new simulator imports the history the rest below needs
        launch(cleanStart: false, extra: ["-gymlogDebugRest", "\(seconds)"])
        let started = Date()
        sleep(4) // the activity is requested after the first sync
        lockAndWake()
        allowLiveActivities()
        XCTAssert(springboard.buttons["Skip"].exists, "no resting card on the lock screen")
        let pid = (app.value(forKey: "processID") as? NSNumber)?.int32Value ?? 0
        XCTAssertGreaterThan(pid, 0)
        kill(pid, SIGKILL)
        return started
    }

    private func wait(until seconds: TimeInterval, after start: Date) {
        Thread.sleep(forTimeInterval: max(0, seconds - Date().timeIntervalSince(start)))
    }

    /// iOS marks a Live Activity stale no sooner than 120 s after its last update, whatever `staleDate` says, so after
    /// a 50 s rest the card has to offer the next set at 0:00 by itself; at 120 s it turns into the not-resting card.
    func testRestEndingWithoutTheAppOffersNextSet() {
        let started = restWithoutApp(seconds: 50)
        fixShot("lock-resting")
        wait(until: 65, after: started)
        let atEnd = cardButtons
        fixShot("lock-rest-over")
        wait(until: 135, after: started)
        print("RESTLA 15 s after the end: \(atEnd); 135 s after the start: \(cardButtons)")
        fixShot("lock-rest-over-stale")
        XCTAssert(atEnd.contains("Done"), "rest over, but no Done on the card")
        XCTAssertEqual(cardButtons, "Done", "still resting once iOS marked the card stale")
        springboard.swipeUp()
        sleep(1)
    }

    /// Done on a card sitting at 0:00 ticks the next set and starts its rest, though the app was not running.
    /// The system starts the app for it without the test's launch arguments, so it would open the normal store: first
    /// `xcrun simctl spawn <id> defaults write com.johnnyly.gymlog gymlogTestStore keep`, then run with
    /// `TEST_RUNNER_COLD_DONE=1`; skipped otherwise.
    func testDoneAtZeroStartsTheNextRest() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["COLD_DONE"] == "1", "needs gymlogTestStore in the app's defaults")
        let started = restWithoutApp(seconds: 20)
        wait(until: 25, after: started)
        let next = springboard.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "(set 3 of")).firstMatch
        XCTAssertFalse(next.exists)
        springboard.buttons["Done"].tap()
        XCTAssert(next.waitForExistence(timeout: 20), "Done did not move the card on to set 3")
        XCTAssert(springboard.buttons["Skip"].exists, "no rest running after Done")
        fixShot("lock-done-at-zero")
        springboard.swipeUp()
        sleep(1)
    }

    /// The permission question is answered while a rest is already running: its notification still comes, once.
    /// Needs an app that was never asked (`simctl uninstall` first); skipped otherwise.
    func testAllowingNotificationsMidRestStillAlerts() throws {
        launch()
        launch(cleanStart: false, extra: ["-gymlogDebugRest", "40", "-gymlogProvisionalNotifications", "NO"])
        let started = Date()
        let allow = springboard.alerts.buttons["Allow"]
        guard allow.waitForExistence(timeout: 8) else { throw XCTSkip("notification permission already answered") }
        sleep(3)
        allow.tap()
        sleep(2)
        lockAndWake()
        allowLiveActivities()
        wait(until: 45, after: started)
        fixShot("lock-rest-complete-banner")
        let banner = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Rest complete"))
        XCTAssert(banner.firstMatch.waitForExistence(timeout: 5), "no rest-complete notification")
        springboard.swipeUp()
        sleep(1)
    }
}
