import XCTest

/// Exercises tab after refine 2: A–Z with the letter strip, body-part and equipment order, and one thumbnail tile.
final class Refine2ExercisesTests: GymLogUITestCase {
    private var strip: XCUIElement { el("letterIndex") }
    private var list: XCUIElement { app.collectionViews.firstMatch }

    private func save(_ name: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: Self.shotsDir.appendingPathComponent("refine2-B-after-\(name).png"))
    }

    private func openExercises(extra: [String] = []) {
        launch(extra: extra)
        tab("Exercises")
        wait(app.textFields["searchField"], 10)
    }

    /// Section header ids on screen, top to bottom.
    private func headers() -> [String] {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'section-'"))
            .allElementsBoundByIndex.filter(\.isHittable).sorted { $0.frame.minY < $1.frame.minY }.map(\.identifier)
    }

    func testIndexDragJumpsToLetters() {
        openExercises()
        wait(el("section-mostUsed"), 5)
        wait(strip, 5, "letter strip in the default order")
        sleep(1)
        save("az-top")

        // Clear of the floating bar, the search row and the rows, and a full-size target.
        XCTAssertGreaterThanOrEqual(strip.frame.width, 44)
        XCTAssertLessThan(strip.frame.maxY, tabBar.frame.minY)
        XCTAssertGreaterThan(strip.frame.minY, app.buttons["seg-A–Z"].frame.maxY)
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Leg Extension (Machine)'")).firstMatch
        XCTAssertTrue(row.isHittable)

        // Drag to the end: the last letter's section comes up. A picture half way through the hold shows the bubble.
        let top = strip.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.02))
        let middle = strip.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5))
        let bottom = strip.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.99))
        DispatchQueue.global().asyncAfter(deadline: .now() + 3.5) { self.save("az-drag") }
        top.press(forDuration: 0.3, thenDragTo: middle, withVelocity: 150, thenHoldForDuration: 5)
        let landed = headers().first ?? ""
        XCTAssertNotEqual(landed, "section-mostUsed")
        XCTAssertEqual(landed, "section-" + (strip.value as? String ?? "?"), "list and strip disagree")
        XCTAssertLessThan(el(landed).frame.minY, 120, "the letter's header should be at the top")

        top.press(forDuration: 0.1, thenDragTo: bottom)
        XCTAssertEqual(strip.value as? String, "W")
        XCTAssert(waitUntil(3) { self.el("section-W").exists && self.el("section-W").isHittable })

        // Straight back up, by a plain tap.
        top.tap()
        XCTAssert(waitUntil(3) { self.headers().first == "section-A" }, "\(headers())")
        XCTAssertEqual(selectedTab(), "exercises")
    }

    /// The strip owns a drag that starts on it: slanted or sideways, the pages stay put.
    func testDragFromStripNeverChangesTab() {
        openExercises()
        wait(strip, 5)
        // Rightward is the direction that brings in the neighbouring page (Exercises is the last tab): start at the
        // strip's inner edge to have room. Fast, so a page change would go through.
        let inner = strip.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.3))
        for (dx, dy) in [(40, 0), (40, 20), (40, -20), (-250, 0), (-250, 120), (-250, -80)] {
            inner.press(forDuration: 0, thenDragTo: inner.withOffset(CGVector(dx: dx, dy: dy)), withVelocity: 1500, thenHoldForDuration: 0)
            sleep(1)
            XCTAssertEqual(selectedTab(), "exercises", "drag by \(dx), \(dy) from the strip changed tab")
        }
        XCTAssertNotEqual(strip.value as? String, "A", "the strip did not take the drags")
        // The same short, fast drag beside the strip does change the page, so the checks above mean something.
        let beside = inner.withOffset(CGVector(dx: -60, dy: 0))
        beside.press(forDuration: 0, thenDragTo: beside.withOffset(CGVector(dx: 40, dy: 0)), withVelocity: 1500, thenHoldForDuration: 0)
        XCTAssert(waitUntil(3) { self.selectedTab() == "start" }, "control drag did not change tab")
    }

    /// Every letter's own spot lands on that letter: no header may end up under the status bar or half off.
    func testEveryLetterLands() {
        openExercises()
        wait(strip, 5)
        let n = 20 // letters in the bundled library
        var seen: [String] = []
        for i in 0..<n {
            strip.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: (CGFloat(i) + 0.5) / CGFloat(n))).tap()
            let letter = strip.value as? String ?? "?"
            seen.append(letter)
            XCTAssert(waitUntil(2) { self.el("section-\(letter)").exists && self.el("section-\(letter)").isHittable }, letter)
        }
        XCTAssertEqual(seen, seen.sorted())
        XCTAssertEqual(Set(seen).count, n, "\(seen)")
    }

    func testModePersistsAcrossRelaunch() {
        openExercises()
        XCTAssert(app.buttons["seg-A–Z"].isSelected)
        app.buttons["seg-Body Part"].tap()
        let legs = wait(el("section-legs"), 5)
        XCTAssert(legs.label.hasPrefix("Legs, ") && legs.label.hasSuffix("exercises"), "header shows its count: \(legs.label)")
        XCTAssertFalse(strip.exists, "no letter strip by body part")
        sleep(1)
        save("body-part")

        app.terminate()
        launch(cleanStart: false)
        tab("Exercises")
        wait(el("section-legs"), 10, "Body Part was not remembered")
        XCTAssert(app.buttons["seg-Body Part"].isSelected)
        app.buttons["seg-A–Z"].tap()
        wait(strip, 5)
        app.terminate()
        launch(cleanStart: false)
        tab("Exercises")
        wait(strip, 10, "A–Z was not remembered")
    }

    func testSearchHidesIndex() {
        openExercises()
        wait(strip, 5)
        let search = app.textFields["searchField"]
        search.tap()
        XCTAssert(waitGone(strip, timeout: 3), "strip should go as soon as the field is active")
        search.typeText("raise")
        wait(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Lateral Raise (Cable)'")).firstMatch)
        XCTAssertFalse(strip.exists)
        XCTAssertEqual(headers(), [])
        app.keyboards.buttons["search"].firstMatch.tap()
        sleep(1)
        XCTAssertFalse(strip.exists, "still searching with the keyboard down")
        save("search")
        app.buttons["Clear search"].firstMatch.tap()
        wait(strip, 5, "strip comes back")
    }

    /// Every row, in every order: exactly one tile, same size, same place.
    func testEveryRowHasTheSameThumbnail() {
        openExercises(extra: ["-gymlogThumbIDs", "YES"])
        let tile = NSPredicate(format: "identifier BEGINSWITH 'exerciseThumb-'")
        for mode in ["A–Z", "Body Part", "Equipment"] {
            app.buttons["seg-\(mode)"].tap()
            sleep(1)
            if mode == "Equipment" { save("equipment") }
            var checked = 0
            for _ in 0..<5 {
                // The rows are the cells that sit below the header cells and hold an exercise button ("name, body part").
                for cell in list.cells.allElementsBoundByIndex {
                    let row = cell.buttons.matching(NSPredicate(format: "label CONTAINS ', '")).firstMatch
                    guard cell.frame.height > 50, row.exists, row.frame.width > 300 else { continue }
                    let tiles = row.otherElements.matching(tile)
                    XCTAssertEqual(tiles.count, 1, row.label)
                    let frame = tiles.firstMatch.frame
                    XCTAssertEqual(frame.width, 44, accuracy: 0.5, row.label)
                    XCTAssertEqual(frame.height, 44, accuracy: 0.5, row.label)
                    XCTAssertEqual(frame.minX, 16, accuracy: 0.5, row.label)
                    checked += 1
                }
                list.swipeUp(velocity: .fast)
            }
            XCTAssertGreaterThan(checked, 30, "rows checked in \(mode)")
            for _ in 0..<8 { list.swipeDown(velocity: XCUIGestureVelocity(4000)) }
        }
    }

    /// An exercise with no muscles on record gets its initial on the same tile.
    func testCustomExerciseFallback() {
        openExercises(extra: ["-gymlogThumbIDs", "YES"])
        app.buttons["newExercise"].tap()
        let name = wait(app.textFields["Name"])
        name.tap()
        name.typeText("Zz Custom Thing")
        app.navigationBars.buttons["Save"].tap()
        XCTAssert(waitUntil(5) { (self.strip.exists) })
        strip.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.99)).tap()
        XCTAssertEqual(strip.value as? String, "Z", "a new letter joins the strip")
        let initial = app.otherElements["exerciseThumb-letter"].firstMatch
        wait(initial, 5)
        XCTAssertEqual(initial.frame.width, 44, accuracy: 0.5)
        sleep(1)
        save("custom-fallback")
    }

    /// The names need the whole width at the largest text: no strip, the jump chips still work by body part.
    func testLargestText() {
        openExercises(extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        wait(el("section-mostUsed"), 5)
        XCTAssertFalse(strip.exists)
        sleep(1)
        save("largest-text")
        list.swipeUp()
        sleep(1)
        save("largest-text-rows")
    }

    /// Slow frames of one drag down the whole strip. Only when asked for, like `Sweep2FrameTests`.
    func testIndexDragFrames() throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["SWEEP2_FRAMES"] == nil, "frame measurements, set SWEEP2_FRAMES")
        openExercises(extra: ["-gymlogFrameStats", "YES"])
        let probe = wait(app.buttons["frameProbe-exercises"], 10)
        let spot = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: probe.frame.midX, dy: probe.frame.midY))
        let top = strip.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.02))
        let bottom = strip.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.99))
        sleep(2)
        for run in 1...2 {
            spot.tap()
            top.press(forDuration: 0.1, thenDragTo: bottom, withVelocity: 250, thenHoldForDuration: 0.3)
            spot.tap()
            sleep(1)
            print("[sweep2] index drag \(run) | \((probe.value as? String) ?? "?")")
        }
    }
}
