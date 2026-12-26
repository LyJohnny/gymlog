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
        openSettings("Data")
        scrollTo(app.buttons["restoreFromBackup"])
    }

    private func backupRow(_ text: String) -> XCUIElement {
        app.buttons.matching(identifier: "backupRow").matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func deleteEverything() {
        scrollTo(app.buttons["Delete all data"], maxSwipes: 10)
        app.buttons["Delete all data"].tap()
        wait(app.alerts.textFields.firstMatch).typeText("DELETE")
        app.alerts.buttons["Delete everything"].tap()
        XCTAssert(waitUntil(20) { let l = self.el("dataCount-Workouts").label; return l.contains("0") && !l.contains("1,358") },
                  "delete all: \(el("dataCount-Workouts").label)")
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
        XCTAssert(workoutsInSettings().contains("1,358"), workoutsInSettings())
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
        XCTAssert(el("firstRunBackup").label.contains("1,358 workouts"), el("firstRunBackup").label)
        shotE("first-run-offer")
        app.buttons["firstRunRestore"].tap()
        XCTAssert(tabButton("start").waitForExistence(timeout: 60))
        wait(el("backupBanner").firstMatch, 5)
        shotE("restored-banner")
        // At once, while the banner is up: it covers no control.
        openSettings()
        XCTAssert(workoutsInSettings().contains("1,358"), workoutsInSettings())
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
        XCTAssert(workoutsInSettings().contains("1,358"), workoutsInSettings())
        shotE("after-settings-end")
        deleteEverything()

        for _ in 0..<3 { app.swipeDown(velocity: .slow) }
        scrollTo(app.buttons["restoreFromBackup"])
        sleep(3) // the empty backup after the delete
        app.buttons["restoreFromBackup"].tap()
        let row = backupRow("Before delete")
        wait(row, 15)
        XCTAssert(row.label.contains("1,358 workouts"), row.label)
        XCTAssert(app.buttons.matching(identifier: "backupRow").matching(NSPredicate(format: "label CONTAINS ' 0 workouts'")).firstMatch.waitForExistence(timeout: 5),
                  "no automatic backup after Delete all data")
        XCTAssert(backupRow("Before delete").waitForExistence(timeout: 5), "no pinned backup from Delete all data")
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
        // No relaunch: every screen shows the restored data.
        tabButton("history").tap()
        sleep(1)
        tabButton("exercises").tap()
        openSettings()
        XCTAssert(workoutsInSettings().contains("1,358"), workoutsInSettings())
        closeSettings(from: "Data")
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
        closeSettings(from: "Data")

        wait(app.buttons["miniBar"]).tap()
        wait(app.buttons["finishButton"]).tap()
        wait(app.buttons["Discard Unfinished Sets"]).tap()
        wait(app.buttons["Done"].firstMatch, 10)
        sleep(2)
        app.buttons["Done"].firstMatch.tap()
        sleep(6)
        openSettings()
        app.buttons["restoreFromBackup"].tap()
        wait(app.buttons.matching(identifier: "backupRow").matching(NSPredicate(format: "label CONTAINS '1,359 workouts'")).firstMatch, 15,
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
        XCTAssert(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'saved on this iPhone only'")).firstMatch.exists)
        waitForBackup("on this iPhone only")
        shotE("failed-note")
        el("backupFailure").buttons["Dismiss"].firstMatch.tap()
        XCTAssert(waitGone(el("backupFailure").firstMatch))
        app.buttons["backUpNow"].tap()
        wait(el("backupFailure").firstMatch, 20, "second failure noted")
        closeSettings(from: "Data")
        sleep(2)
        XCTAssertFalse(el("backupBanner").firstMatch.exists, "a second banner on the same day")
    }

    /// After "Delete all data" and one new workout, a new phone sees both the newest and the full history.
    func testFirstLaunchOffersTheLargestToo() {
        openImported()
        openSettings()
        deleteEverything()
        sleep(4)
        open("fresh", ["-gymlogFirstRun", "YES"])
        wait(app.buttons["firstRunRestore"], 20)
        XCTAssert(el("firstRunBackup").label.contains("1,358 workouts"), "the empty newest one is not the default")
        // A small history on top.
        app.buttons["firstRunEmpty"].tap()
        XCTAssert(tabButton("start").waitForExistence(timeout: 15))
        app.buttons["startEmpty"].tap()
        wait(app.buttons["addExercises"], 10).tap()
        let search = wait(app.searchFields.firstMatch)
        search.tap()
        search.typeText("lat")
        wait(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Lat Pulldown (Cable)'")).firstMatch).tap()
        wait(app.buttons["pickerAdd"]).tap()
        wait(app.buttons["check-0-0"], 10).tap()
        app.buttons["finishButton"].tap()
        if app.buttons["Discard Unfinished Sets"].waitForExistence(timeout: 2) { app.buttons["Discard Unfinished Sets"].tap() }
        wait(app.buttons["Done"].firstMatch, 10)
        sleep(6)
        open("fresh", ["-gymlogFirstRun", "YES"])
        wait(el("firstRunNewest"), 20)
        XCTAssert(el("firstRunNewest").label.contains("Newest: 1 workout"), el("firstRunNewest").label)
        XCTAssert(el("firstRunLargest").label.contains("Largest: 1,358 workouts"), el("firstRunLargest").label)
        shotE("first-run-newest-largest")
        el("firstRunLargest").tap()
        app.buttons["firstRunRestore"].tap()
        XCTAssert(tabButton("start").waitForExistence(timeout: 60))
        openSettings()
        XCTAssert(workoutsInSettings().contains("1,358"), workoutsInSettings())
    }

    /// Killed the moment a first-launch restore was saved: the next launch doesn't ask, and imports nothing on top.
    func testKillRightAfterFirstLaunchRestoreIsSettled() {
        openImported()
        openSettings()
        app.buttons["backUpNow"].tap()
        waitForBackup("in iCloud")
        open("fresh", ["-gymlogFirstRun", "YES", "-gymlogDieAfterRestore", "YES"])
        wait(app.buttons["firstRunRestore"], 20).tap()
        XCTAssert(app.wait(for: .notRunning, timeout: 60), "the app was meant to die here")
        open("keep")
        XCTAssert(tabButton("start").waitForExistence(timeout: 20), "asked again after a saved restore")
        XCTAssertFalse(app.buttons["firstRunImport"].exists)
        openSettings()
        XCTAssert(workoutsInSettings().contains("1,358"), workoutsInSettings())
    }

    func testDontWaitBeforeICloudAnswered() {
        openImported()
        open("fresh", cloud: "slow", ["-gymlogFirstRun", "YES"])
        wait(app.buttons["firstRunDontWait"], 10).tap()
        wait(app.staticTexts["Still checking iCloud"], 5)
        XCTAssertFalse(app.staticTexts["iCloud is off"].exists)
        shotE("first-run-still-checking")
    }

    /// An edit without a workout is backed up when the app goes to the background; going there again backs up nothing.
    func testEditIsBackedUpOnLeavingTheApp() {
        openImported()
        sleep(12) // the launch backup
        tabButton("profile").tap()
        let rows = app.buttons["bodyMeasurements"]
        scrollTo(rows, maxSwipes: 15)
        rows.tap()
        let weight = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Body Weight'")).firstMatch
        wait(weight).tap()
        wait(app.navigationBars.buttons["Add entry"]).tap()
        let value = wait(app.textFields["Value"])
        value.tap()
        value.typeText("181")
        app.navigationBars.buttons["Save"].tap()
        sleep(1)
        func count() -> Int {
            openSettings()
            app.buttons["restoreFromBackup"].tap()
            wait(app.buttons["backupRow"].firstMatch, 15)
            sleep(2)
            let n = app.buttons.matching(identifier: "backupRow").count
            app.navigationBars.buttons.firstMatch.tap()
            closeSettings(from: "Data")
            return n
        }
        XCUIDevice.shared.press(.home)
        sleep(5)
        app.activate()
        app.navigationBars.buttons.firstMatch.tap()
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertEqual(count(), 2, "the launch backup and the edit")
        XCUIDevice.shared.press(.home)
        sleep(4)
        app.activate()
        XCTAssertEqual(count(), 2, "nothing changed, nothing backed up")
    }

    /// The build as it ships while iCloud is not enabled for the app id: no question on first launch, backups on the
    /// phone, and nothing on any of these screens mentions iCloud.
    func testBuildWithoutICloudNeverMentionsIt() {
        openImported()
        open("fresh", cloud: "none", ["-gymlogFirstRun", "YES", "-gymlogCloudClear", "YES"])
        XCTAssert(tabButton("start").waitForExistence(timeout: 120), "imports without asking")
        func noICloud(_ place: String) {
            let hits = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] 'icloud'"))
            XCTAssertEqual(hits.count, 0, "\(place): \(hits.firstMatch.exists ? hits.firstMatch.label : "")")
        }
        openSettings()
        wait(el("backupLocalOnly"))
        XCTAssertEqual(el("backupLocalOnly").label, "On this iPhone only")
        app.buttons["backUpNow"].tap()
        waitForBackup("on this iPhone only")
        noICloud("Data")
        backToAccount(from: "Data")
        noICloud("Account")
        app.buttons["settings-About"].tap()
        wait(app.navigationBars["About"])
        noICloud("About")
        backToAccount(from: "About")
        app.buttons["settings-Data"].tap()
        wait(app.navigationBars["Data"])
        scrollTo(app.buttons["restoreFromBackup"])
        shotE("local-only-settings")
        app.buttons["restoreFromBackup"].tap()
        wait(backupRow("1,358 workouts"), 10)
        noICloud("Restore list")
        shotE("local-only-restore")
        backupRow("1,358 workouts").tap()
        wait(app.buttons["confirmRestore"])
        noICloud("Restore prompt")
        app.buttons["confirmRestore"].tap()
        wait(el("backupBanner").firstMatch, 60)
        noICloud("Banner")
        openSettings()
        scrollTo(app.buttons["Delete all data"], maxSwipes: 10)
        app.buttons["Delete all data"].tap()
        wait(app.alerts.firstMatch)
        noICloud("Delete prompt")
    }

    /// While a restore replaces the store, a lock-screen Done does nothing and a watch Done waits; the waiting one then
    /// counts in the new store, on the restored workout (`BackupDebug.pokeIfAsked`).
    func testLockScreenAndWatchDuringARestore() {
        openImported()
        open("fresh", ["-gymlogCloudClear", "YES", "-gymlogPokeDuringRestore", "YES"])
        XCTAssert(tabButton("start").waitForExistence(timeout: 30))
        sleep(10)
        templateCard("Chest Press Machine").tap()
        wait(app.buttons["check-0-1"], 10)
        minimiseSheet()
        openSettings()
        app.buttons["backUpNow"].tap()
        sleep(4)
        closeSettings(from: "Data")
        sleep(1)
        cancelActiveWorkoutViaUI()
        openSettings()
        app.buttons["restoreFromBackup"].tap()
        wait(app.buttons["backupRow"].firstMatch, 15).tap()
        wait(app.buttons["confirmRestore"]).tap()
        let second = app.buttons["check-0-1"]
        if !second.waitForExistence(timeout: 30) { wait(app.buttons["miniBar"]).tap() }
        wait(second, 10)
        XCTAssert(waitUntil(5) { second.label == "Uncheck set" }, "the watch's Done was lost: \(second.label)")
        XCTAssertNotEqual(app.buttons["check-0-0"].label, "Uncheck set", "the lock screen wrote while the store was replaced")
        // The new store is live: a tick on the phone works as always.
        app.buttons["check-0-0"].tap()
        XCTAssert(waitUntil(5) { self.app.buttons["check-0-0"].label == "Uncheck set" })
        cancelActiveWorkoutViaUI()
    }
}
