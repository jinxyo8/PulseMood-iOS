import XCTest

/// Buttons and states that don't need real Health data. The rest is in docs/testing.
@MainActor
final class ButtonTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    /// Empty at first, then made-up data, then deleting with and without a change of mind.
    func test1_EmptyThenSampleThenDelete() {
        app.launch()
        XCTAssert(app.buttons["Read Health data"].waitForExistence(timeout: 20))
        for tab in ["Sampling", "Coverage", "Feasibility"] {
            app.tabBars.buttons[tab].tap()
            XCTAssert(app.staticTexts["No audit yet"].waitForExistence(timeout: 5), tab)
        }
        app.tabBars.buttons["Overview"].tap()
        loadSampleData()

        openDeleteDialog()
        app.alerts.buttons["Cancel"].tap()
        XCTAssert(dialogText.waitForNonExistence(timeout: 5))
        XCTAssert(app.buttons["Delete saved data"].exists, "Cancelling must keep the report")

        openDeleteDialog()
        app.alerts.buttons["Delete saved data"].tap()
        XCTAssert(app.buttons["Read Health data"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Delete saved data"].exists)
        app.tabBars.buttons["Sampling"].tap()
        XCTAssert(app.staticTexts["No audit yet"].waitForExistence(timeout: 5))
    }

    /// Refusing Health access explains itself and keeps the report already on screen.
    func test2_RefusedAccessKeepsTheReport() {
        app.launch()
        loadSampleData()
        app.buttons["Read Health data"].tap()
        refuseHealthAccess()

        let notice = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'No readable data'")).firstMatch
        XCTAssert(notice.waitForExistence(timeout: 30), app.debugDescription)
        app.tabBars.buttons["Feasibility"].tap()
        XCTAssertFalse(app.staticTexts["No audit yet"].exists)

        // Neither the sample nor the empty read may be saved.
        app.terminate()
        app.launch()
        XCTAssert(app.buttons["Read Health data"].waitForExistence(timeout: 20))
        app.tabBars.buttons["Sampling"].tap()
        XCTAssert(app.staticTexts["No audit yet"].waitForExistence(timeout: 5))
    }

    /// Rows and section titles open the right explanation.
    func test3_Explanations() {
        app.launch()
        loadSampleData()
        tapRow("Resting Heart Rate")
        XCTAssert(app.navigationBars["Resting heart rate"].waitForExistence(timeout: 5))
        XCTAssert(app.staticTexts["In this made-up data"].exists)
        app.buttons["Done"].tap()

        app.tabBars.buttons["Coverage"].tap()
        app.buttons["Explain Waking time with a recent HRV sample"].tap()
        XCTAssert(app.navigationBars["Waking time with a recent reading"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()

        app.tabBars.buttons["Feasibility"].tap()
        tapRow("Daily overnight recovery")
        XCTAssert(app.navigationBars["Daily overnight recovery"].waitForExistence(timeout: 5))
    }

    /// The iPhone's Language setting for PulseMood changes every screen and explanation.
    func test4_LanguageFromSettings() {
        app.launch()
        XCTAssert(app.buttons["Read Health data"].waitForExistence(timeout: 20))
        chooseLanguage(["简体中文", "Chinese, Simplified"])

        app.launch()
        app.buttons["使用虚构数据"].tap()
        XCTAssert(app.staticTexts["这是虚构数据，不是你的数据。"].waitForExistence(timeout: 30))
        for tab in ["概览", "采样", "覆盖", "可行性"] {
            app.tabBars.buttons[tab].tap()
            for _ in 0..<5 {
                expectNoEnglish(on: tab)
                app.swipeUp()
            }
        }
        tapRow("预览校准摘要")
        XCTAssert(app.navigationBars["校准摘要"].waitForExistence(timeout: 5))
        for _ in 0..<5 {
            expectNoEnglish(on: "calibration summary")
            app.swipeUp()
        }
        app.buttons["完成"].tap()
        app.tabBars.buttons["概览"].tap()
        for _ in 0..<6 { app.swipeDown() }
        tapRow("静息心率")
        XCTAssert(app.navigationBars["静息心率"].waitForExistence(timeout: 5))
        expectNoEnglish(on: "explanation")
        app.buttons["完成"].tap()

        chooseLanguage(["English"])
        app.launch()
        XCTAssert(app.buttons["Read Health data"].waitForExistence(timeout: 20))
    }

    /// Settings > Apps > PulseMood > Language, on an iPhone that only has English set up.
    private func chooseLanguage(_ names: [String]) {
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.terminate()
        settings.launch()
        func open(_ labels: [String]) {
            let row = settings.descendants(matching: .any)
                .matching(NSPredicate(format: "label IN %@ AND elementType IN %@", labels,
                                      [XCUIElement.ElementType.button, .cell, .staticText].map(\.rawValue))).firstMatch
            _ = row.waitForExistence(timeout: 5)
            // On a slow machine the list can fill in after the first pass, so go back to the top and look again.
            for pass in 0..<3 where !(row.exists && row.isHittable) {
                if pass > 0 { for _ in 0..<12 { settings.swipeDown() } }
                for _ in 0..<12 where !(row.exists && row.isHittable) { settings.swipeUp() }
            }
            XCTAssert(row.exists, "No \(labels) in Settings. " + settings.debugDescription)
            row.tap()
        }
        open(["Apps"])
        open(["PulseMood"])
        let language = settings.buttons["PREFERRED_LANGUAGE"]
        XCTAssert(language.waitForExistence(timeout: 5), "No Language row. " + settings.debugDescription)
        language.tap()
        open(names)
        sleep(3)
    }

    private func expectNoEnglish(on screen: String) {
        let labels = app.staticTexts.allElementsBoundByIndex.map(\.label)
        // Model names and Apple's own identifiers stay as they are.
        let english = labels.filter { label in
            label.range(of: "\\p{Han}", options: .regularExpression) == nil
                && label.range(of: "[a-z]{3,}", options: .regularExpression) != nil
                && label != "PulseMood" && !label.hasPrefix("com.apple.")
                && label.range(of: "^(Watch|iPhone)[0-9]", options: .regularExpression) == nil
        }
        XCTAssertEqual(english, [], screen)
    }

    /// A read that brings nothing back leaves the last report, marked as old on every tab and after a restart.
    func test5_EmptyReadIsMarkedOnEveryTab() {
        launch(reads: "full,none,full")
        read()
        expectOnEveryTab("Read from Health on")
        read()
        expectOnEveryTab("Last report, not new results")
        XCTAssert(text(containing: "found no readable data").exists)
        XCTAssertFalse(text(containing: "denied").exists, "An empty read says nothing about access")

        // The warning is still there after a restart, and the report can still be deleted.
        launch(reads: "full")
        expectOnEveryTab("Last report, not new results")
        read()
        XCTAssert(text(containing: "Read from Health on").waitForExistence(timeout: 20))
        XCTAssertFalse(text(containing: "Last report").exists, "A good read clears the warning")

        launch(reads: "error")
        expectOnEveryTab("Saved report, read from Health on")
        read()
        XCTAssert(text(containing: "didn't finish").waitForExistence(timeout: 20))
        openDeleteDialog()
        app.alerts.buttons["Delete saved data"].tap()
        XCTAssert(app.buttons["Read Health data"].waitForExistence(timeout: 5))
        launch(reads: "full")
        XCTAssert(app.buttons["Read Health data"].waitForExistence(timeout: 20), "Deleting must survive a restart")
    }

    /// A read that lost types says which, marks results down, and recovers.
    func test6_PartialReadIsMarkedDownUntilItRecovers() {
        launch(reads: "full,partial")
        read()
        XCTAssert(text(containing: "Read from Health on").waitForExistence(timeout: 20))
        XCTAssertFalse(text(containing: "Partial data").exists)
        read()
        expectOnEveryTab("Partial data")
        XCTAssert(text(containing: "Main data: Heart Rate. Other data: Workouts.").exists)
        app.tabBars.buttons["Feasibility"].tap()
        XCTAssert(text(containing: "Can't be judged. This read is missing: Heart Rate").waitForExistence(timeout: 5))
        app.tabBars.buttons["Overview"].tap()

        // Still partial after a restart, until a full read.
        launch(reads: "partial,full")
        expectOnEveryTab("Partial data")
        read()
        expectOnEveryTab("Partial data")
        read()
        XCTAssert(text(containing: "Partial data").waitForNonExistence(timeout: 20))
        openDeleteDialog()
        app.alerts.buttons["Delete saved data"].tap()
    }

    /// The summary can be read in full before sharing, and HRV variation is off every time it opens.
    func test7_CalibrationSummary() {
        launch(reads: "full")
        read()
        app.tabBars.buttons["Feasibility"].tap()
        openCalibration()
        let toggle = app.switches["Include night-to-night HRV variation"]
        XCTAssert(toggle.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.value as? String, "0")
        scrollToShareButtons()
        XCTAssertFalse(app.staticTexts["Spread"].exists)
        XCTAssert(app.buttons["Share as text"].isEnabled && app.buttons["Share as JSON"].isEnabled)

        for _ in 0..<8 where !toggle.isHittable { app.swipeDown() }
        toggle.switches.firstMatch.tap()
        XCTAssertEqual(toggle.value as? String, "1")
        for _ in 0..<8 where !app.staticTexts["Spread"].exists { app.swipeUp() }
        XCTAssert(app.staticTexts["Spread"].exists, app.debugDescription)

        app.buttons["Done"].tap()
        openCalibration()
        XCTAssertEqual(toggle.value as? String, "0", "The choice must not carry over")
        app.buttons["Done"].tap()

        // Made-up numbers must not leave the app as if they were real.
        app.tabBars.buttons["Overview"].tap()
        for _ in 0..<8 where !app.buttons["Use sample data"].isHittable { app.swipeUp() }
        app.buttons["Use sample data"].tap()
        XCTAssert(text(containing: "This is made-up sample data").waitForExistence(timeout: 30))
        app.tabBars.buttons["Feasibility"].tap()
        openCalibration()
        scrollToShareButtons()
        XCTAssertFalse(app.buttons["Share as text"].isEnabled || app.buttons["Share as JSON"].isEnabled)
    }

    private func openCalibration() {
        tapRow("Preview calibration summary")
        XCTAssert(app.navigationBars["Calibration summary"].waitForExistence(timeout: 5))
    }

    private func scrollToShareButtons() {
        let last = app.buttons["Share as JSON"]
        for _ in 0..<10 where !(last.exists && last.isHittable) { app.swipeUp() }
        XCTAssert(last.exists, app.debugDescription)
    }

    private func launch(reads: String) {
        app.terminate()
        app.launchArguments = ["-fakeReads", reads]
        app.launch()
    }

    /// Taps "Read Health data" or "Read again" and waits for the read to end.
    private func read() {
        let button = app.buttons.matching(NSPredicate(format: "label IN {'Read Health data', 'Read again'}")).firstMatch
        XCTAssert(button.waitForExistence(timeout: 20))
        for _ in 0..<8 where !button.isHittable { app.swipeDown() }
        button.tap()
        // The button is off while a read runs; give it a moment to turn off before waiting for it to come back.
        sleep(1)
        let done = expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: button)
        wait(for: [done], timeout: 30)
    }

    private func text(containing part: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
    }

    private func expectOnEveryTab(_ part: String) {
        for tab in ["Overview", "Sampling", "Coverage", "Feasibility", "Overview"] {
            app.tabBars.buttons[tab].tap()
            XCTAssert(text(containing: part).waitForExistence(timeout: 20), "\(part) on \(tab). " + app.debugDescription)
        }
    }

    /// On iOS 27 "Don't Allow" is a row at the end of the Health sheet's long list.
    private func refuseHealthAccess() {
        let sheet = app.navigationBars["Health Access"]
        // iOS makes this sheet, and the first one can take a while on a slow machine.
        XCTAssert(sheet.waitForExistence(timeout: 120), app.debugDescription)
        let refuse = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Don' AND label ENDSWITH 'Allow'")).firstMatch
        for _ in 0..<8 where !(refuse.exists && refuse.isHittable) { app.swipeUp() }
        refuse.tap()
        // iOS then says that access can be turned on later.
        let confirm = app.alerts["Health Access"].buttons["OK"]
        if confirm.waitForExistence(timeout: 5) { confirm.tap() }
        XCTAssert(sheet.waitForNonExistence(timeout: 10), app.debugDescription)
    }

    private var dialogText: XCUIElement { app.staticTexts["The originals stay in the Health app."] }

    private func loadSampleData() {
        XCTAssert(app.buttons["Use sample data"].waitForExistence(timeout: 20))
        app.buttons["Use sample data"].tap()
        XCTAssert(app.staticTexts["This is made-up sample data, not yours."].waitForExistence(timeout: 30))
    }

    private func tapRow(_ start: String) {
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch
        for _ in 0..<8 where !(row.exists && row.isHittable) { app.swipeUp() }
        XCTAssert(row.exists, "No row \(start). " + app.debugDescription)
        row.tap()
    }

    private func openDeleteDialog() {
        let delete = app.buttons["Delete saved data"]
        for _ in 0..<8 where !(delete.exists && delete.isHittable) { app.swipeUp() }
        delete.tap()
        XCTAssert(dialogText.waitForExistence(timeout: 5), app.debugDescription)
    }
}
