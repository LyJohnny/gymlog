import XCTest

/// Backup and restore on a stand-in for iCloud (`-gymlogCloud`, a simulator has no account): first launch, Settings,
/// automatic backup after a workout, iCloud off, and failures.
final class BackupUITests: GymLogUITestCase {
    private func shotE(_ name: String) {
        let png = XCUIScreen.main.screenshot().pngRepresentation
        try? png.write(to: Self.shotsDir.appendingPathComponent("sweep1fix-E-\(name).png"))
    }

    private func open(_ store: String, cloud: String = "on", _ extra: [String] = []) {
        app?.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-gymlogProvisionalNotifications", "YES", "-gymlogTestStore", store, "-gymlogCloud", cloud] + extra
        app.launch()
    }

    /// The store as after the first import (and its snapshot), no backups anywhere.
    private func openImported(cloud: String = "on") {
        launch()
        open("fresh", cloud: cloud, ["-gymlogCloudClear", "YES"])
        XCTAssert(tabButton("start").waitForExistence(timeout: 60))
    }

    private func openSettings() {
        tabButton("profile").tap()
        wait(app.buttons["settingsButton"], 10).tap()
        wait(app.navigationBars["Settings"], 10)
        scrollTo(app.buttons["restoreFromBackup"])
    }

    private func waitForBackup(_ place: String) {
        XCTAssert(waitUntil(30) { self.el("backupLast").label.contains(place) }, el("backupLast").label)
    }

    private func workoutsInSettings() -> String {
        scrollTo(app.buttons["Delete all data"], maxSwipes: 10)
        return el("dataCount-Workouts").label
    }

    func testFirstLaunchWithoutBackupAndSkipIsRemembered() {
        openImported()
        open("fresh", ["-gymlogFirstRun", "YES", "-gymlogCloudClear", "YES"])
        wait(app.buttons["firstRunDontWait"], 10)
        shotE("first-run-checking")
        app.buttons["firstRunDontWait"].tap()
        wait(app.buttons["firstRunCheckAgain"], 5)
        shotE("first-run-no-backup")
        app.buttons["firstRunCheckAgain"].tap()
        wait(app.buttons["firstRunDontWait"], 5)
        // Not touched: the search gives up by itself.
        wait(app.buttons["firstRunCheckAgain"], 25, "search never gave up")
        app.buttons["firstRunEmpty"].tap()
        XCTAssert(tabButton("start").waitForExistence(timeout: 15))
        open("keep")
        XCTAssert(tabButton("start").waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["firstRunEmpty"].exists, "asked again after Continue Without Importing")
        openSettings()
        XCTAssert(workoutsInSettings().contains("0"), workoutsInSettings())
    }

    func testFirstLaunchICloudOffCanStillImport() {
        openImported()
        open("fresh", cloud: "off", ["-gymlogFirstRun", "YES", "-gymlogCloudClear", "YES"])
        wait(app.staticTexts["iCloud is off"], 10)
        shotE("first-run-icloud-off")
        app.buttons["firstRunImport"].tap()
        XCTAssert(tabButton("start").waitForExistence(timeout: 120))
        openSettings()
        XCTAssert(workoutsInSettings().contains("1,349"), workoutsInSettings())
    }

    func testFirstLaunchRestoresFromICloud() {
        openImported()
        openSettings()
        app.buttons["backUpNow"].tap()
        waitForBackup("in iCloud")
        // A new phone: nothing in the store, the file shows up after a few seconds.
        open("fresh", ["-gymlogFirstRun", "YES", "-gymlogCloudDelay", "5"])
        wait(app.buttons["firstRunDontWait"], 10)
        wait(app.buttons["firstRunRestore"], 20)
        XCTAssert(el("firstRunBackup").label.contains("1,349 workouts"), el("firstRunBackup").label)
        shotE("first-run-offer")
        app.buttons["firstRunRestore"].tap()
        XCTAssert(tabButton("start").waitForExistence(timeout: 60))
        wait(el("backupBanner").firstMatch, 5)
        shotE("restored-banner")
        el("backupBanner").buttons["Dismiss"].firstMatch.tap()
        openSettings()
        XCTAssert(workoutsInSettings().contains("1,349"), workoutsInSettings())
        open("keep")
        XCTAssert(tabButton("start").waitForExistence(timeout: 30))
        XCTAssertFalse(app.buttons["firstRunRestore"].exists, "asked again after a restore")
    }

    func testDeleteAllThenRestoreFromSettings() {
        openImported()
        openSettings()
        app.buttons["backUpNow"].tap()
        waitForBackup("in iCloud")
        for _ in 0..<4 { app.swipeDown(velocity: .slow) }
        shotE("after-settings")
        XCTAssert(workoutsInSettings().contains("1,349"), workoutsInSettings())
        shotE("after-settings-end")
        app.buttons["Delete all data"].tap()
        let field = wait(app.alerts.textFields.firstMatch)
        field.typeText("DELETE")
        app.alerts.buttons["Delete everything"].tap()
        XCTAssert(waitUntil(20) { self.el("dataCount-Workouts").label.contains("0") && !self.el("dataCount-Workouts").label.contains("1,349") },
                  "delete all: \(el("dataCount-Workouts").label)")

        for _ in 0..<3 { app.swipeDown(velocity: .slow) }
        scrollTo(app.buttons["restoreFromBackup"])
        sleep(3) // the empty backup after the delete
        app.buttons["restoreFromBackup"].tap()
        let row = app.buttons.matching(identifier: "backupRow").matching(NSPredicate(format: "label CONTAINS '1,349 workouts'")).firstMatch
        wait(row, 15)
        XCTAssert(app.buttons.matching(identifier: "backupRow").matching(NSPredicate(format: "label CONTAINS ' 0 workouts'")).firstMatch.waitForExistence(timeout: 5),
                  "no automatic backup after Delete all data")
        shotE("restore-list")
        row.tap()
        wait(app.buttons["confirmRestore"])
        sleep(1)
        shotE("restore-confirm")
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssert(waitGone(app.buttons["confirmRestore"]))
        row.tap()
        wait(app.buttons["confirmRestore"]).tap()
        wait(el("backupBanner").firstMatch, 60, "restore finished")
        el("backupBanner").buttons["Dismiss"].firstMatch.tap()
        // No relaunch: every screen shows the restored data.
        tabButton("history").tap()
        sleep(1)
        tabButton("exercises").tap()
        openSettings()
        XCTAssert(workoutsInSettings().contains("1,349"), workoutsInSettings())
        app.navigationBars.buttons["Done"].tap()
        tabButton("start").tap()
        templateCard("Chest Press Machine").tap()
        wait(app.buttons["check-0-0"], 10).tap()
        cancelActiveWorkoutViaUI()
    }

    func testBacksUpAfterAWorkoutAndRefusesRestoreDuringOne() {
        openImported()
        sleep(12) // the first automatic backup, 5 s after launch
        templateCard("Chest Press Machine").tap()
        wait(app.buttons["check-0-0"], 10).tap()
        minimiseSheet()
        openSettings()
        waitForBackup("in iCloud")
        app.buttons["restoreFromBackup"].tap()
        wait(app.buttons["backupRow"].firstMatch, 15).tap()
        wait(app.buttons["confirmRestore"]).tap()
        wait(el("restoreError").firstMatch, 10)
        XCTAssert(app.staticTexts["Finish or cancel your current workout first."].exists)
        app.navigationBars.buttons.firstMatch.tap()
        wait(app.navigationBars["Settings"]).buttons["Done"].tap()

        wait(app.buttons["miniBar"]).tap()
        wait(app.buttons["finishButton"]).tap()
        wait(app.buttons["Discard Unfinished Sets"]).tap()
        wait(app.buttons["Done"].firstMatch, 10)
        sleep(2)
        app.buttons["Done"].firstMatch.tap()
        sleep(6)
        openSettings()
        app.buttons["restoreFromBackup"].tap()
        wait(app.buttons.matching(identifier: "backupRow").matching(NSPredicate(format: "label CONTAINS '1,350 workouts'")).firstMatch, 15,
             "no backup after finishing a workout")
    }

    func testICloudOffBacksUpOnThePhone() {
        openImported(cloud: "off")
        openSettings()
        app.buttons["backUpNow"].tap()
        waitForBackup("on this iPhone only")
        shotE("icloud-off")
        app.buttons["restoreFromBackup"].tap()
        wait(app.staticTexts["On this iPhone"], 10)
    }

    func testFailureShowsOneBannerAndANote() {
        openImported(cloud: "broken")
        wait(el("backupBanner").firstMatch, 30, "banner after the failed backup")
        shotE("failed-banner")
        el("backupBanner").buttons["Dismiss"].firstMatch.tap()
        XCTAssert(waitGone(el("backupBanner").firstMatch))
        openSettings()
        wait(el("backupFailure").firstMatch)
        shotE("failed-note")
        el("backupFailure").buttons["Dismiss"].firstMatch.tap()
        XCTAssert(waitGone(el("backupFailure").firstMatch))
        app.buttons["backUpNow"].tap()
        wait(el("backupFailure").firstMatch, 20, "second failure noted")
        app.navigationBars.buttons["Done"].tap()
        sleep(2)
        XCTAssertFalse(el("backupBanner").firstMatch.exists, "a second banner on the same day")
    }
}
