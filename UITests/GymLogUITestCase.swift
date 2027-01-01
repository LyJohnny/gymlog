import XCTest

/// Shared launch, waiting and screenshot helpers. Every test starts from a known state: no active workout
/// (`-gymlogScreen start` cancels it) and provisional notifications (no permission prompt).
class GymLogUITestCase: XCTestCase {
    var app: XCUIApplication!

    /// docs/reference/shots in the repo (the simulator test runner can write to the Mac's file system).
    static let shotsDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("docs/reference/shots")

    override func setUp() {
        continueAfterFailure = false
        addUIInterruptionMonitor(withDescription: "System alert") { alert in
            for label in ["Allow", "OK", "Don't Allow", "Not Now"] where alert.buttons[label].exists {
                alert.buttons[label].tap()
                return true
            }
            return false
        }
    }

    /// Set after the first launch of a test: later launches reopen the same test store.
    private var launchedInThisTest = false

    /// `cleanStart`: cancel any active workout and land on the Start tab.
    /// Every launch uses the DEBUG test store (`-gymlogTestStore`), never the simulator's normal store. The first launch
    /// of each test starts from the clean post-import snapshot (`fresh`), so workouts finished by earlier tests never
    /// pile up; later launches in the same test keep what it did (`keep`, for relaunch checks).
    func launch(cleanStart: Bool = true, extra: [String] = []) {
        app = XCUIApplication()
        let store = ["-gymlogTestStore", launchedInThisTest ? "keep" : "fresh"]
        launchedInThisTest = true
        app.launchArguments = ["-gymlogProvisionalNotifications", "YES"] + store + (cleanStart ? ["-gymlogScreen", "start"] : []) + extra
        app.launch()
        // First launch imports 1,349 workouts; afterwards the tab bar shows almost at once.
        XCTAssert(tabButton("start").waitForExistence(timeout: 240), "tab bar never appeared")
        if cleanStart { XCTAssert(waitGone(app.buttons["miniBar"], timeout: 5)) }
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    @discardableResult
    func wait(_ e: XCUIElement, _ timeout: TimeInterval = 5, _ message: String = "", file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        XCTAssert(e.waitForExistence(timeout: timeout), "missing: \(e) \(message)", file: file, line: line)
        return e
    }

    func waitGone(_ e: XCUIElement, timeout: TimeInterval = 5) -> Bool {
        let p = NSPredicate(format: "exists == false")
        return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: p, object: e)], timeout: timeout) == .completed
    }

    func waitUntil(_ timeout: TimeInterval = 5, _ condition: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if condition() { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        return condition()
    }

    /// A Start-screen template card; the grid is lazy, so scroll down until it is loaded and on screen.
    func templateCard(_ name: String, timeout: TimeInterval = 240) -> XCUIElement {
        wait(app.buttons["startEmpty"], timeout, "Start screen")
        let card = app.buttons["template-\(name)"]
        scrollTo(card, maxSwipes: 12)
        // The grid may already be scrolled past the card (an earlier step left it at the bottom): go back up.
        var n = 0
        while !(card.exists && card.isHittable) && n < 12 { app.swipeDown(velocity: .slow); n += 1 }
        XCTAssert(card.exists, "template \(name) not found")
        // "Hittable" is also true for a card half under the inline nav bar or the workout mini bar; the tap then lands
        // on the bar. Nudge it into the clear middle of the screen (body-part headers move cards around).
        let top = (app.navigationBars.firstMatch.exists ? app.navigationBars.firstMatch.frame.maxY : 60) + 10
        let bottom = tabBar.frame.minY - 80
        n = 0
        while card.exists && (card.frame.midY < top || card.frame.midY > bottom) && n < 6 {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: card.frame.midY < top ? 220 : -220)))
            n += 1
        }
        return card
    }

    func value(_ id: String) -> String { (el(id).value as? String) ?? "" }

    /// The app's own flat tab bar (pass 7, after the Claude iOS app): `tabBar` with buttons `tab-<id>`.
    var tabBar: XCUIElement { el("tabBar") }

    /// Bar button accessibility labels by tab id (the bar shows icons only).
    static let tabLabels = ["profile": "Profile", "history": "History", "start": "Start workout", "exercises": "Exercises"]

    /// A tab bar button by tab id ("profile", "history", "start", "exercises").
    func tabButton(_ id: String) -> XCUIElement { app.buttons["tab-\(id)"] }

    /// The selected tab's id (the bar button with the selected trait).
    func selectedTab() -> String? {
        Self.tabLabels.keys.first { id in
            let b = tabButton(id)
            return b.exists && b.isSelected
        }
    }

    /// Taps a root tab by its screen name ("Profile", "History", "Start Workout", "Exercises") in the tab bar.
    func tab(_ name: String) {
        let ids = ["Profile": "profile", "History": "history", "Start Workout": "start", "Exercises": "exercises"]
        let id = ids[name] ?? name
        let button = tabButton(id)
        XCTAssertEqual(button.label, Self.tabLabels[id], "tab label")
        button.tap()
    }

    /// Scrolls the main scroll view up until the element is hittable.
    func scrollTo(_ e: XCUIElement, in container: XCUIElement? = nil, maxSwipes: Int = 8) {
        var n = 0
        while !(e.exists && e.isHittable) && n < maxSwipes {
            (container ?? app).swipeUp(velocity: .slow)
            n += 1
        }
    }

    /// From Profile: the gear, then one of its screens ("Personal", "Workouts", "Data", "Apple Watch & alerts", "About").
    func openSettings(_ screen: String) {
        wait(app.buttons["settingsButton"], 10).tap()
        wait(app.navigationBars["Settings"], 10)
        wait(app.buttons["settings-\(screen)"]).tap()
        wait(app.navigationBars[screen])
    }

    /// From a settings screen back to the Settings list.
    func backToAccount(from screen: String) {
        wait(app.navigationBars[screen]).buttons.firstMatch.tap()
        wait(app.navigationBars["Settings"])
    }

    /// From a settings screen back to Profile.
    func closeSettings(from screen: String) {
        backToAccount(from: screen)
        app.navigationBars["Settings"].buttons["Close"].tap()
        XCTAssert(waitGone(app.navigationBars["Settings"]), "settings did not close")
    }

    /// Saves a screenshot as an attachment and as docs/reference/shots/ui-<flow>-<step>.png.
    func shot(_ flow: String, _ step: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = "ui-\(flow)-\(step)"
        attachment.lifetime = .keepAlways
        add(attachment)
        try? FileManager.default.createDirectory(at: Self.shotsDir, withIntermediateDirectories: true)
        try? screenshot.pngRepresentation.write(to: Self.shotsDir.appendingPathComponent("ui-\(flow)-\(step).png"))
    }

    /// Clock text "1:35" -> seconds.
    func seconds(_ clock: String) -> Int {
        let parts = clock.split(separator: ":").compactMap { Int($0) }
        return parts.reduce(0) { $0 * 60 + $1 }
    }

    /// Drags the workout sheet down from just above its header (minimise).
    func minimiseSheet() {
        let finish = app.buttons["finishButton"]
        let top = finish.coordinate(withNormalizedOffset: CGVector(dx: -2.0, dy: -0.4)) // same point as before: the button is 44 pt tall now, was 36
        top.press(forDuration: 0.1, thenDragTo: top.withOffset(CGVector(dx: 0, dy: 650)))
    }

    /// Cancels the active workout through the UI if one is open.
    func cancelActiveWorkoutViaUI() {
        // Only when the sheet is minimised: the bar stays in the tree behind an open sheet, and a tap at its spot then
        // lands on whatever row of the sheet is there (since refine pass 3 that can be "Cancel Workout").
        if app.buttons["miniBar"].isHittable { app.buttons["miniBar"].tap() }
        let cancel = app.buttons["cancelWorkout"]
        guard app.buttons["finishButton"].waitForExistence(timeout: 3) else { return }
        scrollTo(cancel, in: app.collectionViews.firstMatch)
        cancel.tap()
        wait(app.buttons["confirmCancelWorkout"]).tap()
        XCTAssert(waitGone(app.buttons["finishButton"]))
    }
}
