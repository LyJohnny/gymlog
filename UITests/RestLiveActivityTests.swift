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

    /// Reopens the app on the workout, muscle figures hidden (expanded they push the later sets off screen).
    private func relaunchIntoWorkout() {
        launch(cleanStart: false)
        if !app.buttons["check-0-0"].waitForExistence(timeout: 3) { app.buttons["miniBar"].tap() }
        let toggle = wait(app.buttons["muscleStripToggle"])
        if toggle.label == "Hide muscle figures" { toggle.tap(); sleep(1) }
    }

    /// This test answered the notification question with Allow, so banners must come.
    private var allowedBanners = false

    /// Starts a rest (the debug launch ticks set 1 of the newest template), locks and kills the app, as gone as a
    /// suspended one: nothing but the card itself can react from here.
    private func restWithoutApp(seconds: Int, killed: Bool = true, banners: Bool = false) -> Date {
        launch() // the first launch on a new simulator imports the history the rest below needs
        launch(cleanStart: false, extra: ["-gymlogDebugRest", "\(seconds)"] + (banners ? ["-gymlogProvisionalNotifications", "NO"] : []))
        let started = Date()
        if banners, springboard.alerts.buttons["Allow"].waitForExistence(timeout: 5) {
            springboard.alerts.buttons["Allow"].tap()
            allowedBanners = true
        }
        sleep(4) // the activity is requested after the first sync
        lockAndWake()
        allowLiveActivities()
        XCTAssert(springboard.buttons["Skip"].exists, "no resting card on the lock screen")
        guard killed else { return started }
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
        XCTAssert(next.waitForExistence(timeout: 60), "Done did not move the card on to set 3")
        XCTAssert(springboard.buttons["Skip"].exists, "no rest running after Done")
        sleep(3)
        fixShot("lock-done-at-zero")
        XCTAssert(next.exists, "the card went back")
        springboard.swipeUp()
        sleep(1)
        relaunchIntoWorkout()
        XCTAssertEqual(wait(app.buttons["check-0-1"]).label, "Uncheck set", "set 2 not stored")
        cancelActiveWorkoutViaUI()
    }

    /// Done during a rest, tapped twice: one more set is done, with its planned weight and reps, and it is on disk (the
    /// app is killed right after). `tap` does the two taps on the button's spot.
    private func doneTwiceLogsOneSet(_ tap: (XCUICoordinate) -> Void) {
        launch() // the first launch on a new simulator imports the history the rest below needs
        launch(cleanStart: false, extra: ["-gymlogDebugRest", "90"])
        sleep(4)
        lockAndWake()
        allowLiveActivities()
        let planned = springboard.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "(set 2 of")).firstMatch.label // "100 lb x 13 (set 2 of 4)"
        let words = planned.split(separator: " ")
        XCTAssertGreaterThan(words.count, 4, "no planned set on the card: \(planned)")
        let frame = springboard.buttons["Done"].frame
        let tapped = Date()
        tap(springboard.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: frame.midX, dy: frame.midY)))
        // iOS has to wake the app first (seconds on a busy Mac).
        let moved = springboard.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "(set 3 of")).firstMatch.waitForExistence(timeout: 40)
        print("RESTLA card moved on: \(moved) after \(Date().timeIntervalSince(tapped)) s")
        sleep(4) // time for a second set to be logged, if it were
        let pid = (app.value(forKey: "processID") as? NSNumber)?.int32Value ?? 0
        XCTAssertGreaterThan(pid, 0)
        kill(pid, SIGKILL)
        fixShot("lock-done-twice")
        springboard.swipeUp()
        sleep(1)

        relaunchIntoWorkout()
        let labels = (0..<4).map { i -> String in
            scrollTo(app.buttons["check-0-\(i)"], maxSwipes: 4)
            return wait(app.buttons["check-0-\(i)"]).label
        }
        print("RESTLA planned=\(planned) after two taps: \(labels) weight=\(value("weight-0-1")) reps=\(value("reps-0-1"))")
        XCTAssertEqual(labels, ["Uncheck set", "Uncheck set", "Complete set", "Complete set"])
        XCTAssertEqual(value("weight-0-1"), String(words[0]))
        XCTAssertEqual(value("reps-0-1"), String(words[3]))
        cancelActiveWorkoutViaUI()
    }

    /// Both taps land on the same card.
    func testDoneDoubleTapDuringRestLogsOneSet() { doneTwiceLogsOneSet { $0.doubleTap() } }

    /// The second tap lands on the updated card, whose Done already stands for the set after.
    func testDoneTapTapDuringRestLogsOneSet() { doneTwiceLogsOneSet { $0.tap(); $0.tap() } }

    /// The rest-complete banner once it is there, opened so its buttons show. By swipe and View, the same
    /// view a long press opens on a phone (the simulator ignores a synthesized long press here).
    private func openBanner(_ step: String, timeout: TimeInterval) {
        let banner = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Rest complete")).firstMatch
        XCTAssert(banner.waitForExistence(timeout: timeout), "no banner \(step)")
        sleep(1)
        banner.swipeLeft(velocity: .slow)
        wait(springboard.buttons["View"]).tap()
        XCTAssert(springboard.buttons["+15 s"].waitForExistence(timeout: 5), "no buttons on the banner \(step)")
        sleep(1)
    }

    /// Needs real banners: the test allows notifications itself when the app was never asked; an install that already has
    /// the quiet permission the other tests use shows none, and the test is skipped.
    /// The banner's own buttons: +15 s brings one more banner 15 s later, Done on that one logs the next set.
    private func bannerButtons(killed: Bool) throws {
        _ = restWithoutApp(seconds: 30, killed: killed, banners: true)
        let first = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Rest complete")).firstMatch
        if !first.waitForExistence(timeout: 45), !allowedBanners { throw XCTSkip("no banner: this install has quiet (provisional) permission; uninstall the app first") }
        openBanner("after the rest", timeout: 30)
        if !killed { fixShot("banner-actions") }
        XCTAssert(springboard.buttons["Open"].exists)
        springboard.buttons["+15 s"].tap()
        let tapped = Date()
        let banner = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Rest complete")).firstMatch
        XCTAssert(waitGone(banner, timeout: 10), "banner stayed after +15 s")
        openBanner("after +15 s", timeout: 60)
        print("RESTLA second banner opened \(Date().timeIntervalSince(tapped)) s after +15 s")
        // The Done right above +15 s, not the one on the card behind.
        let plus = springboard.buttons["+15 s"].frame
        let done = springboard.buttons.matching(identifier: "Done").allElementsBoundByIndex.first { abs($0.frame.maxY - plus.minY) < 20 }
        XCTAssertNotNil(done, "no Done on the banner")
        done?.tap()
        let next = springboard.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "(set 3 of")).firstMatch
        XCTAssert(next.waitForExistence(timeout: 60), "Done did not move the card on to set 3")
        sleep(3)
        fixShot(killed ? "banner-done-killed" : "banner-done")
        springboard.swipeUp()
        sleep(1)
        relaunchIntoWorkout()
        let labels = (0..<4).map { i -> String in
            scrollTo(app.buttons["check-0-\(i)"], maxSwipes: 4)
            return wait(app.buttons["check-0-\(i)"]).label
        }
        XCTAssertEqual(labels, ["Uncheck set", "Uncheck set", "Complete set", "Complete set"])
        cancelActiveWorkoutViaUI()
    }

    func testBannerButtonsWithAppInBackground() throws { try bannerButtons(killed: false) }

    /// iOS starts the app for the button; same setup as `testDoneAtZeroStartsTheNextRest`.
    func testBannerButtonsWithAppKilled() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["COLD_DONE"] == "1", "needs gymlogTestStore in the app's defaults")
        try bannerButtons(killed: true)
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
