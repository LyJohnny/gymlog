import XCTest

/// An app update with a longer bundled history, and the CSV export screen.
final class BundledUpdateUITests: GymLogUITestCase {
    private func open(_ store: String, _ extra: [String] = []) {
        app?.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-gymlogProvisionalNotifications", "YES", "-gymlogTestStore", store] + extra
        app.launch()
        XCTAssert(tabButton("start").waitForExistence(timeout: 240))
    }

    private func openExport() {
        tabButton("profile").tap()
        wait(app.buttons["settingsButton"], 10).tap()
        wait(app.navigationBars["Settings"], 10)
        scrollTo(app.buttons["exportData"], maxSwipes: 10)
        app.buttons["exportData"].tap()
        wait(app.navigationBars["Export data"], 10)
    }

    private func shotA(_ name: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: Self.shotsDir.appendingPathComponent("refine2-A-\(name).png"))
    }

    private var exportCount: String { (el("exportCount").value as? String ?? "") + el("exportCount").label }

    func testUpdateAddsTheNewWorkoutsOnce() {
        open("fresh", ["-gymlogFirstRun", "YES", "-gymlogOldBundle", "YES"])
        openExport()
        XCTAssert(waitUntil(10) { self.exportCount.contains("1,349") }, exportCount)
        // The updated app, twice.
        for _ in 0..<2 {
            open("keep")
            tabButton("history").tap()
            XCTAssert(app.staticTexts["Cable Lateral Raise"].firstMatch.waitForExistence(timeout: 30))
            openExport()
            XCTAssert(waitUntil(20) { self.exportCount.contains("1,358") }, exportCount)
        }
    }

    func testDeletedHistoryDoesNotComeBackWithAnUpdate() {
        open("fresh", ["-gymlogFirstRun", "YES", "-gymlogOldBundle", "YES"])
        tabButton("profile").tap()
        wait(app.buttons["settingsButton"], 10).tap()
        scrollTo(app.buttons["Delete all data"], maxSwipes: 10)
        app.buttons["Delete all data"].tap()
        wait(app.alerts.textFields.firstMatch).typeText("DELETE")
        app.alerts.buttons["Delete everything"].tap()
        wait(app.staticTexts["All data deleted"], 30)
        open("keep")
        Thread.sleep(forTimeInterval: 10) // the update step runs 2 s after launch
        openExport()
        wait(app.staticTexts["No finished workouts yet"], 10)
        XCTAssertFalse(app.buttons["exportCSV"].isEnabled)
    }

    func testExportOpensTheShareSheet() {
        launch()
        openExport()
        XCTAssert(waitUntil(10) { self.exportCount.contains("1,358") }, exportCount)
        shotA("export")
        app.buttons["exportCSV"].tap()
        let sheet = app.otherElements["ActivityListView"]
        XCTAssert(sheet.waitForExistence(timeout: 60), "share sheet never opened")
        Thread.sleep(forTimeInterval: 1.5)
        shotA("share-sheet")
        XCTAssertFalse(el("exportError").exists)
    }
}
