import XCTest

/// Data-safety fixes of 2026-12-29 (docs/HANDOFF.md, "Safety 1"): a forgotten workout, saves that fail, backups while a
/// workout is open. The app is steered with files (`SafetyDebug`): saves fail with real I/O errors.
final class SafetyFixTests: GymLogUITestCase {
    private var control: URL!
    private let template = "Chest Press Machine"

    override func setUpWithError() throws {
        control = FileManager.default.temporaryDirectory.appendingPathComponent("gymlog-control-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: control, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: control) }

    private func put(_ name: String) { FileManager.default.createFile(atPath: control.appendingPathComponent(name).path, contents: nil); usleep(400_000) }
    private func drop(_ name: String) { try? FileManager.default.removeItem(at: control.appendingPathComponent(name)); usleep(400_000) }

    private func open(_ store: String = "keep", _ extra: [String] = []) {
        app?.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-gymlogProvisionalNotifications", "YES", "-gymlogTestStore", store, "-gymlogControl", control.path] + extra
        app.launch()
        XCTAssert(tabButton("start").waitForExistence(timeout: 60))
    }

    private func shotS(_ name: String) {
        sleep(1)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: Self.shotsDir.appendingPathComponent("safety1-\(name).png"))
    }

    /// A clean store with an open workout (4 sets), the first `ticks` of them ticked and on disk.
    private func startWorkout(ticks: Int, _ extra: [String] = []) {
        launch(extra: ["-gymlogResetTemplate", template])
        templateCard(template).tap()
        wait(app.buttons["check-0-0"], 10)
        for i in 0..<ticks {
            app.buttons["check-0-\(i)"].tap()
            XCTAssert(waitUntil { self.app.buttons["check-0-\(i)"].label == "Uncheck set" })
        }
        sleep(1)
        open("keep", extra)
        showWorkout()
    }

    private func showWorkout() {
        if !app.buttons["finishButton"].waitForExistence(timeout: 5) { wait(app.buttons["miniBar"]).tap() }
        wait(app.buttons["finishButton"])
    }

    private func isTicked(_ set: Int) -> Bool { wait(app.buttons["check-0-\(set)"]).label == "Uncheck set" }

    private func finish() {
        app.buttons["finishButton"].tap()
        wait(app.buttons["Discard Unfinished Sets"]).tap()
    }

    private var banner: XCUIElement { el("saveErrorBanner").firstMatch }
    private func bannerSays(_ text: String) -> Bool {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch.exists
    }
    private var hero: String { wait(el("summaryHero").firstMatch, 10).label + app.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: "|") }

    // MARK: C: finishing days late

    func testFinishDaysLateEndsAtTheLastSet() {
        startWorkout(ticks: 2, ["-gymlogAgeWorkout", "259200"])
        finish()
        let atLastSet = app.buttons["endAtLastSet"]
        wait(atLastSet, 5, "no choice of end time")
        XCTAssert(atLastSet.label.hasPrefix("End at last set ("), atLastSet.label)
        XCTAssertEqual(app.buttons["endNow"].label, "End now")
        shotS("finish-choice")
        atLastSet.tap()
        XCTAssertFalse(hero.contains("72:") || hero.contains("72h") || hero.contains("72 h"), hero)
        shotS("finish-summary")
    }

    func testFinishDaysLateCanStillEndNow() {
        startWorkout(ticks: 2, ["-gymlogAgeWorkout", "259200"])
        finish()
        wait(app.buttons["endNow"]).tap()
        XCTAssert(hero.contains("72"), hero)
    }

    /// A long session with a set just now and no break over 3 h: no question.
    func testLongSessionWithAFreshSetIsNotAsked() {
        startWorkout(ticks: 1, ["-gymlogAgeWorkout", "10200"]) // 2 h 50
        app.buttons["check-0-1"].tap()
        sleep(1)
        finish()
        XCTAssert(hero.contains("2"), hero)
        XCTAssertFalse(app.buttons["endAtLastSet"].exists)
    }

    /// Two sets three days ago, one more just now: still asked, and the default ends it three days ago with all three sets.
    func testASetAfterABreakDoesNotHideTheBreak() {
        startWorkout(ticks: 2, ["-gymlogAgeWorkout", "259200"])
        app.buttons["check-0-2"].tap()
        XCTAssert(waitUntil { self.isTicked(2) })
        sleep(1)
        finish()
        let end = wait(app.buttons["endAtLastSet"], 5, "no choice of end time")
        XCTAssert(end.label.hasPrefix("End at "), end.label)
        XCTAssertFalse(end.label.contains("last set"), end.label)
        shotS("finish-after-break")
        end.tap()
        XCTAssertFalse(hero.contains("72:") || hero.contains("72h") || hero.contains("72 h"), hero)
        XCTAssert(hero.contains("3"), hero)
    }

    // MARK: B: Finish while saves fail

    func testFinishWhileSavesFailThenKilledKeepsTheSets() {
        startWorkout(ticks: 2)
        put("fail-saves")
        finish()
        wait(banner, 10)
        XCTAssert(bannerSays("Trying again"), "banner text")
        shotS("banner-trying")
        app.terminate()
        drop("fail-saves")
        open()
        showWorkout()
        XCTAssert(isTicked(0) && isTicked(1), "ticked sets lost")
        XCTAssertFalse(banner.exists)
        finish()
        wait(app.buttons["summaryDone"], 10)
        XCTAssertFalse(banner.exists)
        sleep(1)
        open()
        sleep(2)
        XCTAssertFalse(app.buttons["miniBar"].exists || app.buttons["finishButton"].exists, "finished twice")
    }

    func testFinishIsSavedByTheRetryWithoutTouchingAnything() {
        startWorkout(ticks: 2)
        put("fail-saves")
        finish()
        wait(banner, 10)
        drop("fail-saves")
        XCTAssert(waitGone(banner, timeout: 12), "nothing retried")
        XCTAssert(app.buttons["summaryDone"].exists)
        app.terminate() // no edit, no trip to the background
        open()
        sleep(2)
        XCTAssertFalse(app.buttons["miniBar"].exists || app.buttons["finishButton"].exists, "the finish was never saved")
    }

    func testGivesUpAfterAMinuteThenRetryWorks() {
        startWorkout(ticks: 1)
        put("fail-saves")
        app.buttons["check-0-1"].tap()
        wait(banner, 10)
        XCTAssert(bannerSays("Trying again"), "banner text")
        let retry = app.buttons["saveRetry"].firstMatch
        XCTAssertFalse(retry.exists)
        wait(retry, 90, "never gave up")
        XCTAssert(bannerSays("Keep the app open and tap Retry"))
        shotS("banner-gave-up")
        // Two banners: the workout sheet's, and the one of the screen behind it.
        app.buttons.matching(identifier: "saveRetry").allElementsBoundByIndex.first(where: \.isHittable)?.tap()
        XCTAssert(waitGone(retry, timeout: 3) && bannerSays("Trying again"), "Retry starts over")
        drop("fail-saves")
        XCTAssert(waitGone(banner, timeout: 8))
        app.terminate()
        open()
        showWorkout()
        XCTAssert(isTicked(1))
    }

    /// Leaving the app saves once more, also after giving up or between two tries.
    func testLeavingTheAppSaves() {
        startWorkout(ticks: 1)
        put("fail-saves")
        app.buttons["check-0-1"].tap()
        wait(banner, 10)
        drop("fail-saves")
        XCUIDevice.shared.press(.home)
        sleep(1)
        app.terminate()
        open()
        showWorkout()
        XCTAssert(isTicked(1))
    }

    /// Away and back while nothing can be saved: the workout, its unsaved tick and the banner are still there.
    func testComingBackWhileSavesFailKeepsTheWorkoutOnScreen() {
        startWorkout(ticks: 1)
        put("fail-saves")
        app.buttons["check-0-1"].tap()
        wait(banner, 10)
        XCUIDevice.shared.press(.home)
        sleep(2)
        app.activate()
        sleep(2)
        XCTAssert(app.buttons["finishButton"].exists, "the open workout vanished")
        XCTAssert(isTicked(0) && isTicked(1))
        XCTAssert(banner.exists)
        drop("fail-saves")
        XCTAssert(waitGone(banner, timeout: 12))
        open()
        showWorkout()
        XCTAssert(isTicked(1))
    }

    // MARK: E: lock-screen Done with a failing save

    func testLockScreenDoneFailingShowsTheBannerAndIsRetried() {
        startWorkout(ticks: 1)
        put("fail-saves")
        put("done")
        wait(banner, 10, "silent")
        XCTAssert(bannerSays("Trying again"))
        drop("fail-saves")
        XCTAssert(waitGone(banner, timeout: 12))
        app.terminate()
        open()
        showWorkout()
        XCTAssert(isTicked(1))
        XCTAssertFalse(banner.exists)
    }

    func testLockScreenDoneLostWithTheProcessIsSaidNextTime() {
        startWorkout(ticks: 1)
        put("fail-saves")
        put("done")
        sleep(1)
        app.terminate()
        drop("fail-saves")
        open()
        wait(banner, 10, "silent after a relaunch")
        shotS("banner-lock-screen")
        showWorkout()
        XCTAssertFalse(isTicked(1))
        XCTAssertFalse(bannerSays("Trying again"), "nothing is left to retry")
        // Ticking it again settles it, also for the next launch.
        app.buttons["check-0-1"].tap()
        XCTAssert(waitGone(banner, timeout: 5))
        open()
        showWorkout()
        sleep(1)
        XCTAssert(isTicked(1))
        XCTAssertFalse(banner.exists)
    }

    // MARK: D: a backup while a workout stays open

    private func backupRows() -> XCUIElementQuery { app.buttons.matching(identifier: "backupRow") }

    private func openBackupList() {
        tabButton("profile").tap()
        openSettings("Data")
        scrollTo(app.buttons["restoreFromBackup"])
        app.buttons["restoreFromBackup"].tap()
        wait(backupRows().firstMatch, 15)
        sleep(2)
    }

    private func closeBackupList() {
        app.navigationBars.buttons.firstMatch.tap()
        closeSettings(from: "Data")
    }

    func testIdleOpenWorkoutIsBackedUpAndRestoredOnce() {
        startWorkout(ticks: 2, ["-gymlogCloud", "none", "-gymlogCloudClear", "YES", "-gymlogAgeWorkout", "2400"])
        minimiseSheet()
        sleep(12) // the backup 5 s after launch
        openBackupList()
        let before = backupRows().count
        closeBackupList()
        // An edit elsewhere while the workout sits idle, then he leaves the app.
        addBodyWeight()
        XCUIDevice.shared.press(.home)
        sleep(5)
        app.activate()
        app.navigationBars.buttons.firstMatch.tap()
        app.navigationBars.buttons.firstMatch.tap()
        openBackupList()
        XCTAssertEqual(backupRows().count, before + 1, "no backup while an idle workout is open")
        closeBackupList()

        // The workout goes on, is thrown away, and comes back from that backup exactly once.
        cancelActiveWorkoutViaUI()
        openBackupList()
        backupRows().element(boundBy: 0).tap()
        wait(app.buttons["confirmRestore"]).tap()
        wait(el("backupBanner").firstMatch, 60, "restore finished")
        showWorkout()
        XCTAssert(isTicked(0) && isTicked(1) && !isTicked(2))
        cancelActiveWorkoutViaUI()
        sleep(1)
        XCTAssertFalse(app.buttons["miniBar"].exists, "a second copy of the open workout")
    }

    private func addBodyWeight() {
        tabButton("profile").tap()
        let rows = app.buttons["bodyMeasurements"]
        scrollTo(rows, maxSwipes: 15)
        rows.tap()
        wait(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Body Weight'")).firstMatch).tap()
        wait(app.navigationBars.buttons["Add entry"]).tap()
        let value = wait(app.textFields["Value"])
        value.tap()
        value.typeText("181")
        app.navigationBars.buttons["Save"].tap()
        sleep(1)
    }

    // MARK: F: safety backup fails; retired session

    func testNothingIsDeletedOrRestoredWhenTheSafetyBackupFails() {
        launch()
        open("fresh", ["-gymlogCloud", "none", "-gymlogCloudClear", "YES"])
        sleep(12) // one good backup to restore from
        put("fail-backups")
        openBackupList()
        backupRows().firstMatch.tap()
        wait(app.buttons["confirmRestore"]).tap()
        wait(el("restoreError").firstMatch, 20)
        XCTAssert(bannerSays("Nothing was changed"))
        app.navigationBars.buttons.firstMatch.tap()

        scrollTo(app.buttons["Delete all data"], maxSwipes: 10)
        app.buttons["Delete all data"].tap()
        wait(app.alerts.textFields.firstMatch).typeText("DELETE")
        app.alerts.buttons["Delete everything"].tap()
        XCTAssert(waitUntil(20) { self.bannerSays("Nothing was deleted, because the backup before it failed") })
        XCTAssert(el("dataCount-Workouts").label.contains("1,358"), el("dataCount-Workouts").label)
        open()
        tabButton("profile").tap()
        openSettings("Data")
        scrollTo(app.buttons["Delete all data"], maxSwipes: 10)
        XCTAssert(el("dataCount-Workouts").label.contains("1,358"), el("dataCount-Workouts").label)
    }

    func testARetiredSessionStaysSilent() throws {
        launch()
        put("retire")
        open("fresh", ["-gymlogScreen", "restToast"])
        let result = control.appendingPathComponent("retire-result")
        XCTAssert(waitUntil(25) { FileManager.default.fileExists(atPath: result.path) }, "probe never finished")
        XCTAssertEqual(try String(contentsOf: result, encoding: .utf8), "newEnded=true oldSilent=true")
    }
}
