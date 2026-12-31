import XCTest

/// Buttons and states that don't need real Health data. The rest is in docs/testing.
@MainActor
final class ButtonTests: XCTestCase {
    private var app: XCUIApplication!
    /// Only the test of the iPhone's own Language setting uses it. If that test fails, the others still run in English.
    private var usesLanguageSetting = false

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    /// Starts with the page where data is read, unless another screen was asked for.
    private func launchApp() {
        if !app.launchArguments.contains("-screen") { app.launchArguments += ["-screen", "overview"] }
        if !usesLanguageSetting, !app.launchArguments.contains("-AppleLanguages") { app.launchArguments += ["-AppleLanguages", "(en)"] }
        app.launch()
    }

    /// A tab, or one of the pages in the last tab.
    private func show(_ name: String) {
        let tab = app.tabBars.buttons[name]
        XCTAssert(app.tabBars.firstMatch.waitForExistence(timeout: 20), app.debugDescription)
        if tab.exists { return tab.tap() }
        app.tabBars.buttons.element(boundBy: 3).tap()
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'data-' AND label == %@", name)).firstMatch
        if !row.waitForExistence(timeout: 2) {
            // The last rows may be below the edge of the screen. Otherwise a page is open on top.
            if app.navigationBars["Data"].exists { app.swipeUp() } else { app.navigationBars.buttons.element(boundBy: 0).tap() }
            if !row.waitForExistence(timeout: 2) { app.swipeUp() }
        }
        XCTAssert(row.waitForExistence(timeout: 5), name + app.debugDescription)
        row.tap()
    }

    /// Empty at first, then made-up data, then deleting with and without a change of mind.
    func test1_EmptyThenSampleThenDelete() {
        launchApp()
        XCTAssert(app.buttons["Read Health data"].waitForExistence(timeout: 20))
        for tab in ["Sampling", "Coverage", "Feasibility"] {
            show(tab)
            XCTAssert(app.staticTexts["No audit yet"].waitForExistence(timeout: 5), tab)
        }
        show("Overview")
        loadSampleData()

        openDeleteDialog()
        app.alerts.buttons["Cancel"].tap()
        XCTAssert(dialogText.waitForNonExistence(timeout: 5))
        XCTAssert(app.buttons["Delete saved data"].exists, "Cancelling must keep the report")

        openDeleteDialog()
        app.alerts.buttons["Delete saved data"].tap()
        XCTAssert(app.buttons["Read Health data"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Delete saved data"].exists)
        show("Sampling")
        XCTAssert(app.staticTexts["No audit yet"].waitForExistence(timeout: 5))
    }

    /// Refusing Health access explains itself and keeps the report already on screen.
    func test2_RefusedAccessKeepsTheReport() {
        launchApp()
        loadSampleData()
        app.buttons["Read Health data"].tap()
        answerRecordQuestion(keep: false)
        refuseHealthAccess()

        let notice = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'No readable data'")).firstMatch
        XCTAssert(notice.waitForExistence(timeout: 30), app.debugDescription)
        show("Feasibility")
        XCTAssertFalse(app.staticTexts["No audit yet"].exists)

        // Neither the sample nor the empty read may be saved.
        app.terminate()
        launchApp()
        XCTAssert(app.buttons["Read Health data"].waitForExistence(timeout: 20))
        show("Sampling")
        XCTAssert(app.staticTexts["No audit yet"].waitForExistence(timeout: 5))
    }

    /// Rows and section titles open the right explanation.
    func test3_Explanations() {
        launchApp()
        loadSampleData()
        tapRow("Resting Heart Rate")
        XCTAssert(app.navigationBars["Resting heart rate"].waitForExistence(timeout: 5))
        XCTAssert(app.staticTexts["In this made-up data"].exists)
        app.buttons["Done"].tap()

        show("Coverage")
        app.buttons["Explain Waking time with a recent HRV sample"].tap()
        XCTAssert(app.navigationBars["Waking time with a recent reading"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()

        show("Feasibility")
        tapRow("Daily overnight recovery")
        XCTAssert(app.navigationBars["Daily overnight recovery"].waitForExistence(timeout: 5))
    }

    /// The iPhone's Language setting for PulseMood changes every screen and explanation.
    func test4_LanguageFromSettings() {
        usesLanguageSetting = true
        launchApp()
        XCTAssert(app.buttons["Read Health data"].waitForExistence(timeout: 20))
        chooseLanguage(["简体中文", "Chinese, Simplified"])

        launchApp()
        app.buttons["使用虚构数据"].tap()
        XCTAssert(app.staticTexts["这是虚构数据，不是你的数据。"].waitForExistence(timeout: 30))
        for tab in ["今天", "趋势", "数据", "概览", "采样", "覆盖", "可行性"] {
            show(tab)
            for _ in 0..<(["今天", "数据"].contains(tab) ? 2 : 5) {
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
        show("概览")
        for _ in 0..<6 { app.swipeDown() }
        tapRow("静息心率")
        XCTAssert(app.navigationBars["静息心率"].waitForExistence(timeout: 5))
        expectNoEnglish(on: "explanation")
        app.buttons["完成"].tap()

        chooseLanguage(["English"])
        launchApp()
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
            for _ in 0..<12 where !(row.exists && row.isHittable) { settings.swipeUp() }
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

    /// All texts at one moment. Asking for them one by one fails when a text such as "Calculating" goes away meanwhile.
    private func visibleTexts() -> [String] {
        func texts(in element: any XCUIElementSnapshot) -> [String] {
            (element.elementType == .staticText ? [element.label] : []) + element.children.flatMap(texts)
        }
        do { return texts(in: try app.snapshot()) } catch { XCTFail("The screen can't be read. \(error)"); return [] }
    }

    private func expectNoEnglish(on screen: String) {
        let labels = visibleTexts()
        // Model names and Apple's own identifiers stay as they are.
        let english = labels.filter { label in
            label.range(of: "\\p{Han}", options: .regularExpression) == nil
                && label.range(of: "[a-z]{3,}", options: .regularExpression) != nil
                && !["PulseMood", "Apple Watch"].contains(label) && !label.hasPrefix("com.apple.")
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
        show("Feasibility")
        XCTAssert(text(containing: "Can't be judged. This read is missing: Heart Rate").waitForExistence(timeout: 5))
        show("Overview")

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
        show("Feasibility")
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
        show("Overview")
        for _ in 0..<8 where !app.buttons["Use sample data"].isHittable { app.swipeUp() }
        app.buttons["Use sample data"].tap()
        XCTAssert(text(containing: "This is made-up sample data").waitForExistence(timeout: 30))
        show("Feasibility")
        openCalibration()
        scrollToShareButtons()
        XCTAssertFalse(app.buttons["Share as text"].isEnabled || app.buttons["Share as JSON"].isEnabled)
    }

    /// The record starts only when asked for, survives a restart, follows deletions into the saved
    /// report, and is gone after deleting.
    func test8_OnDeviceRecord() {
        launch(reads: "full,full")
        read()
        XCTAssert(text(containing: "Read from Health on").waitForExistence(timeout: 20))
        XCTAssertFalse(scrollTo("Recording since", andBack: false), "Reading alone must not start a record")
        // An upgrade looks the same: a saved report and no record.
        launch(reads: "full")
        expectOnEveryTab("Saved report, read from Health on")
        XCTAssertFalse(scrollTo("Recording since", andBack: false))

        read(keepingRecord: true)
        XCTAssert(scrollTo("Last updated"), app.debugDescription)
        XCTAssert(text(containing: "Recording since").exists)

        // Reopened after all workouts were deleted in Health: no read, and they leave the saved report.
        app.terminate()
        app.launchArguments = ["-fakeReads", "error", "-fakeDeletes", "workouts"]
        launchApp()
        expectNoWorkouts()
        show("Sampling")
        XCTAssert(text(containing: "Saved report").waitForExistence(timeout: 20))
        XCTAssertFalse(text(containing: "Partial data").exists, "Deleted on purpose isn't missing")
        launch(reads: "error")
        expectNoWorkouts()
        XCTAssert(scrollTo("Last updated"))
        keepPicture("record")

        launch(reads: "error", language: "zh-Hans")
        XCTAssert(scrollTo("上次更新"), app.debugDescription)
        expectNoEnglish(on: "record")
        keepPicture("record-zh")

        launch(reads: "error")
        openDeleteDialog()
        app.alerts.buttons["Delete saved data"].tap()
        XCTAssert(app.buttons["Read Health data"].waitForExistence(timeout: 10))
        launch(reads: "full")
        XCTAssert(app.buttons["Read Health data"].waitForExistence(timeout: 20))
        XCTAssertFalse(scrollTo("Recording since", andBack: false))

        launch(reads: "full", language: "zh-Hans")
        app.buttons["读取健康数据"].tap()
        XCTAssert(app.alerts["要在这台 iPhone 上保存记录吗？"].waitForExistence(timeout: 5), app.debugDescription)
        keepPicture("record-question-zh")
        app.alerts.buttons["取消"].tap()
    }

    /// The saved report can't be cleaned after a deletion: it is neither shown nor shared, until it can be.
    func test9_UncleanedReportStaysHidden() {
        launch(reads: "full")
        read(keepingRecord: true)
        XCTAssert(scrollTo("Last updated"), app.debugDescription)
        for deletes in [["-fakeDeletes", "workouts"], []] {
            app.terminate()
            app.launchArguments = ["-fakeReads", "error", "-failSaves", "YES"] + deletes
            launchApp()
            show("Feasibility")
            XCTAssert(app.staticTexts["No audit yet"].waitForExistence(timeout: 40), app.debugDescription)
            XCTAssertFalse(app.buttons["Report in English"].exists || app.buttons["Preview calibration summary"].exists)
            // A failed read must not bring it back either.
            show("Overview")
            read()
            show("Feasibility")
            XCTAssert(app.staticTexts["No audit yet"].waitForExistence(timeout: 5), app.debugDescription)
        }
        launch(reads: "error")
        expectNoWorkouts()
        openDeleteDialog()
        app.alerts.buttons["Delete saved data"].tap()
        XCTAssert(app.buttons["Read Health data"].waitForExistence(timeout: 10))
    }

    /// Everything was to be deleted and the report couldn't be: it doesn't come back in this session, after a
    /// failed or good read, or after a restart. The next launch that can delete it does.
    func test10_UnfinishedDeletionStaysHidden() {
        launch(reads: "full")
        read(keepingRecord: true)
        XCTAssert(scrollTo("Last updated"), app.debugDescription)
        for isFirst in [true, false] {
            app.terminate()
            app.launchArguments = ["-fakeReads", "error,full", "-failDeletes", "YES"]
            launchApp()
            if isFirst {
                XCTAssert(text(containing: "Saved report").waitForExistence(timeout: 20))
                openDeleteDialog()
                app.alerts.buttons["Delete saved data"].tap()
            }
            expectUnfinishedDeletion()
            read()
            read()
            expectUnfinishedDeletion()
        }
        launch(reads: "error")
        XCTAssert(app.buttons["Read Health data"].waitForExistence(timeout: 20))
        XCTAssertFalse(text(containing: "Couldn't delete the saved data").exists)
        XCTAssertFalse(scrollTo("Recording since", andBack: false) || app.buttons["Delete saved data"].exists, app.debugDescription)
        read()
        XCTAssertFalse(text(containing: "Last report").exists)
    }

    /// A chosen main watch survives a restart, is named when it has no data, and can be set back to automatic.
    func test11_MainWatch() {
        launch(reads: "twoWatches")
        read(keepingRecord: true)
        expectWatch("Watch7,5", "Main watch, automatic")

        // A choice that can't be saved says so, and isn't there after a restart.
        app.terminate()
        app.launchArguments = ["-fakeReads", "error", "-failNotes", "YES"]
        launchApp()
        tapRow("Watch6,1")
        expectWatch("Watch6,1", "Main watch, chosen by you")
        XCTAssert(text(containing: "Your choice of watch isn't saved yet.").waitForExistence(timeout: 10), app.debugDescription)
        launch(reads: "error")
        expectWatch("Watch7,5", "Main watch, automatic")

        // Once it is on screen without that notice, it is saved.
        tapRow("Watch6,1")
        expectWatch("Watch6,1", "Main watch, chosen by you")
        XCTAssertFalse(text(containing: "isn't saved yet").exists)
        launch(reads: "full")
        expectWatch("Watch6,1", "Main watch, chosen by you")
        // The new report has nothing from it. The choice stays, and another watch steps in.
        read()
        XCTAssert(scrollTo("Your main watch, Watch6,1, has no data in this period. Watch7,5 is used instead."), app.debugDescription)
        expectWatch("Watch7,5", "Main watch, automatic")
        keepPicture("main-watch")

        launch(reads: "error", language: "zh-Hans")
        XCTAssert(scrollTo("你选的主手表 Watch6,1 在这段时间内没有数据，已改用 Watch7,5。"), app.debugDescription)
        XCTAssert(scrollTo("自动选择主手表"), app.debugDescription)
        expectNoEnglish(on: "devices")
        keepPicture("main-watch-zh")

        launch(reads: "twoWatches")
        read()
        expectWatch("Watch6,1", "Main watch, chosen by you")
        tapRow("Choose the main watch automatically")
        expectWatch("Watch7,5", "Main watch, automatic")
        launch(reads: "error")
        expectWatch("Watch7,5", "Main watch, automatic")
        XCTAssertFalse(app.buttons["Choose the main watch automatically"].exists)
        openDeleteDialog()
        app.alerts.buttons["Delete saved data"].tap()
        XCTAssert(app.buttons["Read Health data"].waitForExistence(timeout: 10))
    }

    /// Every page of the Trends screen, in both languages. The made-up year has one gradual change.
    func test12_Trends() {
        launchApp()
        show("Trends")
        XCTAssert(text(containing: "No on-device record").waitForExistence(timeout: 20), app.debugDescription)
        XCTAssert(text(containing: "This isn't medical advice.").exists)
        XCTAssertFalse(app.buttons["restingHeartRate"].exists, "No numbers without a record")

        show("Overview")
        loadSampleData()
        show("Trends")
        XCTAssert(app.buttons["overnightHRV"].waitForExistence(timeout: 40), app.debugDescription)
        XCTAssert(app.staticTexts["This is made-up sample data, not yours."].exists)
        for signal in ["overnightHRV", "sleepingHeartRate", "restingHeartRate", "sleepDuration", "sleepRegularity"] {
            let row = app.buttons[signal]
            for _ in 0..<8 where !(row.exists && row.isHittable) { app.swipeUp() }
            XCTAssert(row.label.contains("Data quality: ") && row.label.contains("30-day median: "), row.label)
            XCTAssertEqual(row.label.contains("14 nights ending "), signal == "sleepRegularity", row.label)
        }
        let row = app.buttons["restingHeartRate"]
        for _ in 0..<8 where !(row.exists && row.isHittable) { app.swipeDown() }
        row.tap()
        XCTAssert(app.navigationBars["Resting heart rate"].waitForExistence(timeout: 5))
        XCTAssert(text(containing: "This isn't medical advice.").exists, "On every page")
        for days in ["90 days", "365 days", "30 days"] {
            let button = app.buttons[days]
            for _ in 0..<4 where !button.isHittable { app.swipeDown() }
            button.tap()
            XCTAssert(scrollTo("your median resting heart rate was"), days + app.debugDescription)
            for _ in 0..<4 { app.swipeDown() }
        }

        // The newest day with a value, then what was known that evening.
        tapNewestDayWithAValue()
        XCTAssert(app.buttons["Known that day"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssert(scrollTo("Median of 30 days") && scrollTo("Confidence: "), app.debugDescription)
        for _ in 0..<4 { app.swipeDown() }
        app.buttons["Known that day"].tap()
        XCTAssert(text(containing: "Readings that arrived later are left out.").waitForExistence(timeout: 5))
        XCTAssert(app.staticTexts["Before this day"].waitForExistence(timeout: 40) || scrollTo("Median of 7 days"), app.debugDescription)
        XCTAssertFalse(text(containing: "had no complete record").exists)

        // The same after leaving the app and coming back.
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssert(app.staticTexts["Before this day"].waitForExistence(timeout: 40) || scrollTo("Median of 7 days"), app.debugDescription)

        // Leaving the made-up data takes its results away.
        show("Overview")
        for _ in 0..<8 { app.swipeUp() }
        openDeleteDialog()
        app.alerts.buttons["Delete saved data"].tap()
        show("Trends")
        XCTAssert(text(containing: "No on-device record").waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertFalse(app.staticTexts["Before this day"].exists)

        app.terminate()
        app.launchArguments = ["-sampleData", "YES", "-screen", "trends", "-AppleLanguages", "(zh-Hans)"]
        launchApp()
        XCTAssert(app.buttons["overnightHRV"].waitForExistence(timeout: 60), app.debugDescription)
        for _ in 0..<4 { expectNoEnglish(on: "trends"); app.swipeUp() }
        for page in [["-trend", "restingHeartRate", "-trendLength", "90"], ["-trend", "sleepRegularity"],
                     ["-trend", "overnightHRV", "-trendDay", "4"]] {
            app.terminate()
            app.launchArguments = ["-sampleData", "YES", "-screen", "trends", "-AppleLanguages", "(zh-Hans)"] + page
            launchApp()
            XCTAssert(text(containing: "根据健康数据今天的内容得出").waitForExistence(timeout: 60) || scrollTo("根据健康数据今天的内容得出"), app.debugDescription)
            for _ in 0..<3 { expectNoEnglish(on: page[1]); app.swipeUp() }
        }
    }

    /// Trends come from the record: they follow a deletion in Health and are gone once everything is deleted.
    func test13_TrendsFollowTheRecord() {
        launch(reads: "full")
        read(keepingRecord: true)
        show("Trends")
        let row = app.buttons["restingHeartRate"]
        XCTAssert(row.waitForExistence(timeout: 60), app.debugDescription)
        for _ in 0..<8 where !row.isHittable { app.swipeUp() }
        XCTAssert(row.label.contains("bpm"), row.label)

        // After a restart they are calculated again. Then every resting heart rate is deleted in Health.
        app.terminate()
        app.launchArguments = ["-fakeReads", "error", "-fakeDeletes", "restingHeartRate", "-screen", "trends"]
        launchApp()
        let gone = expectation(for: NSPredicate(format: "exists == true AND label CONTAINS 'No value in the last 365 days.'"), evaluatedWith: row)
        wait(for: [gone], timeout: 60)
        XCTAssertFalse(row.label.contains("bpm"), row.label)

        show("Overview")
        openDeleteDialog()
        app.alerts.buttons["Delete saved data"].tap()
        XCTAssert(app.buttons["Read Health data"].waitForExistence(timeout: 10))
        show("Trends")
        XCTAssert(text(containing: "No on-device record").waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertFalse(row.exists)
    }

    /// Counting the recovery results of past nights, in both languages.
    func test14_RecoveryResults() {
        app.launchArguments = ["-sampleData", "YES", "-screen", "data"]
        launchApp()
        show("Recovery results")
        XCTAssert(app.navigationBars["Recovery results"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssert(text(containing: "How often each result").waitForExistence(timeout: 60), app.debugDescription)
        XCTAssert(app.staticTexts["This is made-up sample data, not yours."].exists)
        func expectNights(_ count: String) {
            XCTAssert(app.staticTexts.matching(NSPredicate(format: "label == %@ OR label == %@", count, "All nights, \(count)")).firstMatch
                .waitForExistence(timeout: 5), count + app.debugDescription)
        }
        for (days, nights) in [("30 days", "30"), ("90 days", "90")] {
            let button = app.buttons[days]
            for _ in 0..<4 where !(button.exists && button.isHittable) { app.swipeDown() }
            button.tap()
            XCTAssert(scrollTo("All nights"))
            expectNights(nights)
        }
        for part in ["All limits side by side", "Another result than the night before", "One limit in detail", "When one signal changed", "Nights with another result"] {
            XCTAssert(scrollTo(part), part + app.debugDescription)
        }
        XCTAssert(scrollTo("doesn't choose a limit"), app.debugDescription)
        XCTAssertFalse(text(containing: "Share as").exists, "Nothing can be shared from here")

        app.terminate()
        app.launchArguments = ["-sampleData", "YES", "-screen", "recovery", "-AppleLanguages", "(zh-Hans)"]
        launchApp()
        XCTAssert(text(containing: "全部夜晚").waitForExistence(timeout: 60) || scrollTo("全部夜晚"), app.debugDescription)
        for _ in 0..<7 { expectNoEnglish(on: "recovery results"); app.swipeUp() }
    }

    /// Counting suggestions that are never made, in both languages.
    func test17_SuggestionCount() {
        app.launchArguments = ["-sampleData", "YES", "-screen", "data"]
        launchApp()
        show("Breathing suggestions")
        XCTAssert(app.navigationBars["Breathing suggestions"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssert(text(containing: "You never get such a suggestion").waitForExistence(timeout: 60), app.debugDescription)
        app.buttons["365 days"].tap()
        for part in ["Nights that could be judged", "Before any pause", "Suggestions left", "Most nights in a row without one"] {
            XCTAssert(scrollTo(part), part + app.debugDescription)
        }
        // The newest suggestions, each with an answer.
        XCTAssert(scrollTo("doesn't show that breathing helps"), app.debugDescription)
        let answer = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'met then' OR label CONTAINS 'be determined' OR label CONTAINS 'Before the record began'"))
        XCTAssert(answer.firstMatch.waitForExistence(timeout: 90), app.debugDescription)

        app.terminate()
        app.launchArguments = ["-sampleData", "YES", "-screen", "suggestions", "-AppleLanguages", "(zh-Hans)"]
        launchApp()
        XCTAssert(text(containing: "不会真的收到").waitForExistence(timeout: 60), app.debugDescription)
        for _ in 0..<4 { expectNoEnglish(on: "breathing suggestions"); app.swipeUp() }
    }

    /// The tone changes one line on Today, only for a new night. It and the switch for the character are kept after a restart.
    func test18_Tone() {
        app.launchArguments = ["-sampleData", "YES", "-screen", "data"]
        launchApp()
        show("Character and tone")
        let playful = text(containing: "A little morning check-in.")
        XCTAssert(playful.waitForExistence(timeout: 5), app.debugDescription)
        playful.tap()
        let character = app.switches["Show character"]
        XCTAssertEqual(character.value as? String, "1")
        app.terminate()
        app.launchArguments = ["-sampleData", "YES", "-screen", "today"]
        launchApp()
        expectResult()
        // VoiceOver only gets the words, so the character itself shows only in the pictures.
        keepPicture("today-character")
        let isNew = result.label.hasPrefix("Last night") && !result.label.contains("Not enough data")
        XCTAssertEqual(result.label.contains("A little morning check-in."), isNew, result.label)
        XCTAssertFalse(result.label.contains("Your overnight readings are ready."), result.label)

        app.terminate()
        app.launchArguments = ["-screen", "tone", "-AppleLanguages", "(zh-Hans)"]
        launchApp()
        XCTAssert(text(containing: "早上来打个招呼").waitForExistence(timeout: 10), app.debugDescription)
        expectNoEnglish(on: "tone")
        app.switches["显示角色"].switches.firstMatch.tap()

        app.terminate()
        app.launchArguments = ["-screen", "tone"]
        launchApp()
        XCTAssert(character.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(character.value as? String, "0")
        app.terminate()
        app.launchArguments = ["-sampleData", "YES", "-screen", "today"]
        launchApp()
        expectResult()
        keepPicture("today-no-character")
        app.terminate()
        app.launchArguments = ["-screen", "tone"]
        launchApp()
        XCTAssert(character.waitForExistence(timeout: 10), app.debugDescription)
        character.switches.firstMatch.tap()
        XCTAssertEqual(character.value as? String, "1")
    }

    /// Writing, changing and exporting a note. It survives a restart, and goes with everything else.
    func test19_MoodNotes() {
        app.launchArguments = ["-screen", "mood"]
        launchApp()
        let calm = app.buttons["mood-calm"]
        XCTAssert(calm.waitForExistence(timeout: 20), app.debugDescription)
        calm.tap()
        XCTAssert(app.navigationBars["New note"].waitForExistence(timeout: 5), app.debugDescription)
        app.switches["Work"].firstMatch.tap()
        XCTAssert(scrollTo("Up to 500 characters."))
        let field = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue == 'Text, if you like'")).firstMatch
        XCTAssert(field.waitForExistence(timeout: 5), app.debugDescription)
        field.tap()
        field.typeText("Own words 7")
        app.buttons["Save"].tap()
        let note = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Own words 7'")).firstMatch
        XCTAssert(note.waitForExistence(timeout: 5) || scrollTo("Own words 7"), app.debugDescription)

        // Changed after a restart.
        app.terminate()
        launchApp()
        XCTAssert(calm.waitForExistence(timeout: 20))
        XCTAssert(scrollTo("Own words 7"), app.debugDescription)
        note.tap()
        XCTAssert(app.navigationBars["Change note"].waitForExistence(timeout: 5), app.debugDescription)
        app.buttons["Cancel"].tap()
        XCTAssert(app.navigationBars["Change note"].waitForNonExistence(timeout: 5))

        // The export leaves the text out until it is asked for.
        app.swipeDown()
        tapRow("Export notes")
        XCTAssert(app.navigationBars["Export notes"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssert(scrollTo("Preview: 1 note"), app.debugDescription)
        XCTAssertFalse(text(containing: "Own words 7").exists)
        app.swipeDown()
        app.switches["Include what you wrote yourself"].switches.firstMatch.tap()
        XCTAssert(scrollTo("Own words 7"), app.debugDescription)

        // Another tab and back is a new export.
        show("Today")
        show("Mood")
        XCTAssert(app.navigationBars["Export notes"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssert(scrollTo("Preview: 1 note"), app.debugDescription)
        XCTAssertFalse(text(containing: "Own words 7").exists)
        app.swipeDown()
        app.switches["Include what you wrote yourself"].switches.firstMatch.tap()

        // There are only notes, and "Delete saved data" reaches them while the export is still open in its tab.
        show("Overview")
        openDeleteDialog()
        app.alerts.buttons["Delete saved data"].tap()
        XCTAssert(dialogText.waitForNonExistence(timeout: 5))
        show("Mood")
        XCTAssert(calm.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.navigationBars["Export notes"].exists)
        XCTAssertFalse(text(containing: "Own words 7").exists)
        app.terminate()
        app.launchArguments = ["-screen", "mood"]
        launchApp()
        XCTAssert(calm.waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["Export notes"].exists)
        XCTAssertFalse(text(containing: "Own words 7").exists)
    }

    /// Off at first, kept over a restart, and turned off with everything else. What the Watch does with it isn't tested here.
    func test21_AppleWatch() {
        app.launchArguments = ["-screen", "watch"]
        launchApp()
        let shows = app.switches["Show on Apple Watch"]
        XCTAssert(shows.waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertEqual(shows.value as? String, "0")
        shows.switches.firstMatch.tap()
        XCTAssertEqual(shows.value as? String, "1")

        app.terminate()
        app.launchArguments = ["-screen", "watch", "-AppleLanguages", "(zh-Hans)"]
        launchApp()
        let inChinese = app.switches["在 Apple Watch 上显示"]
        XCTAssert(inChinese.waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertEqual(inChinese.value as? String, "1")
        expectNoEnglish(on: "watch")

        app.terminate()
        app.launchArguments = []
        launchApp()
        XCTAssert(app.buttons["Read Health data"].waitForExistence(timeout: 20))
        openDeleteDialog()
        app.alerts.buttons["Delete saved data"].tap()
        XCTAssert(app.buttons["Delete saved data"].waitForNonExistence(timeout: 20), app.debugDescription)
        show("Apple Watch")
        XCTAssert(shows.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(shows.value as? String, "0")
    }

    /// A week in two parts, with made-up notes and nights, in both languages.
    func test20_WeeklyLookBack() {
        app.launchArguments = ["-sampleData", "YES", "-sampleNotes", "YES", "-screen", "mood"]
        launchApp()
        tapRow("Weekly look back")
        XCTAssert(app.navigationBars["Weekly look back"].waitForExistence(timeout: 5), app.debugDescription)
        for part in ["What you noted", "Days with a note", "What your watch measured", "Nights without a result", "shown next to each other"] {
            XCTAssert(scrollTo(part), part + app.debugDescription)
        }
        app.terminate()
        app.launchArguments += ["-AppleLanguages", "(zh-Hans)"]
        launchApp()
        let row = app.buttons["每周回顾"]
        XCTAssert(row.waitForExistence(timeout: 20), app.debugDescription)
        expectNoEnglish(on: "mood")
        row.tap()
        XCTAssert(text(containing: "你记下的").waitForExistence(timeout: 60), app.debugDescription)
        for _ in 0..<4 { expectNoEnglish(on: "week"); app.swipeUp() }
    }

    /// Last night in words: from sample data, then from the record, also right after a restart, and gone with the record.
    func test15_Today() {
        app.launchArguments = ["-screen", "today"]
        launchApp()
        XCTAssert(text(containing: "No on-device record").waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertFalse(app.descendants(matching: .any)["todayResult"].exists)
        app.buttons["Go to Overview"].tap()
        XCTAssert(app.buttons["Read Health data"].waitForExistence(timeout: 5), app.debugDescription)

        loadSampleData()
        show("Today")
        expectResult()
        XCTAssert(app.staticTexts["This is made-up sample data, not yours."].exists)
        XCTAssert(scrollTo("This isn't medical advice."), app.debugDescription)
        keepPicture("today-sample")

        launch(reads: "full", screen: "overview")
        read(keepingRecord: true)
        show("Today")
        expectResult()
        XCTAssertFalse(app.staticTexts["This is made-up sample data, not yours."].exists)
        let before = words
        launch(reads: "error", screen: "today")
        expectResult()
        XCTAssertEqual(words, before, "The same after a restart")
        if !before.contains("No new night") {
            tapRow("Overnight HRV")
            XCTAssert(app.buttons["Known that day"].waitForExistence(timeout: 5), app.debugDescription)

            // The saved result stays, says that it is the previous one, and offers another try.
            launch(reads: "error", screen: "today", failing: ["-failTrends", "1"])
            XCTAssert(text(containing: "Showing the previous result.").waitForExistence(timeout: 20), app.debugDescription)
            XCTAssertEqual(words, before)
            app.buttons["Try again"].tap()
            XCTAssert(text(containing: "Showing the previous result.").waitForExistence(timeout: 20), app.debugDescription)
            launch(reads: "error", screen: "today")
            expectResult()
        }

        show("Overview")
        openDeleteDialog()
        app.alerts.buttons["Delete saved data"].tap()
        XCTAssert(app.buttons["Read Health data"].waitForExistence(timeout: 10))
        launch(reads: "error", screen: "today")
        XCTAssert(text(containing: "No on-device record").waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertFalse(result.exists)
    }

    /// The exercise stops when asked and when the app is left. The reminder is off until it is turned on, and goes with everything else.
    func test16_BreatheAndRemind() {
        func open(_ notifications: String) {
            app.terminate()
            app.launchArguments = ["-screen", "today", "-fakeReads", "full", "-fakeNotifications", notifications]
            launchApp()
            let row = app.buttons["Breathe for a minute"]
            XCTAssert(row.waitForExistence(timeout: 20), app.debugDescription)
            for _ in 0..<6 where !row.isHittable { app.swipeUp() }
            row.tap()
            XCTAssert(app.buttons["Start"].waitForExistence(timeout: 5), app.debugDescription)
        }
        open("deny")
        XCTAssert(text(containing: "Breathe comfortably.").exists, app.debugDescription)
        app.buttons["Start"].tap()
        XCTAssert(text(containing: "Round 1 of 6").waitForExistence(timeout: 5), app.debugDescription)
        keepPicture("breathe-running")
        XCTAssertFalse(app.switches["Remind me"].exists, "Nothing else while it runs")
        app.buttons["Stop"].tap()
        XCTAssert(text(containing: "Stopped.").waitForExistence(timeout: 5), app.debugDescription)
        app.buttons["Start again"].tap()
        XCTAssert(text(containing: "Round 1 of 6").waitForExistence(timeout: 5), app.debugDescription)
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssert(text(containing: "Stopped.").waitForExistence(timeout: 10), "It doesn't go on by itself. " + app.debugDescription)

        let remind = app.switches["Remind me"]
        XCTAssertEqual(remind.value as? String, "0")
        remind.switches.firstMatch.tap()
        XCTAssert(text(containing: "The iPhone doesn't let PulseMood show notifications.").waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(remind.value as? String, "0")

        open("allow")
        remind.switches.firstMatch.tap()
        XCTAssert(app.switches["Not today"].waitForExistence(timeout: 5), app.debugDescription)
        keepPicture("breathe-reminder")
        open("allow")
        XCTAssertEqual(remind.value as? String, "1", "Kept after a restart")

        show("Overview")
        read()
        openDeleteDialog()
        app.alerts.buttons["Delete saved data"].tap()
        XCTAssert(app.buttons["Read Health data"].waitForExistence(timeout: 10))
        open("allow")
        XCTAssertEqual(remind.value as? String, "0", "Gone with everything else")
    }

    /// Without the note that it is from before the restart, which goes once it has been calculated again, and the line that comes then.
    private var words: String {
        result.label.replacingOccurrences(of: "Previous result, ", with: "").replacingOccurrences(of: ", Your overnight readings are ready.", with: "")
    }
    private var result: XCUIElement { app.descendants(matching: .any)["todayResult"].firstMatch }

    /// Which one depends on the time of day: before the made-up night is over, it is the one before or none.
    private func expectResult() {
        XCTAssert(result.waitForExistence(timeout: 60), app.debugDescription)
        let label = result.label
        XCTAssert(label.contains("Last night") || label.contains("Night to ") || label.contains("No new night"), label)
        XCTAssert(["More than usual", "About usual", "Less than usual", "One signal changed", "Signals disagree", "Not enough data", "No new night"]
            .contains(where: label.contains), label)
    }

    /// The list starts with today, which may not have a value yet.
    private func tapNewestDayWithAValue() {
        XCTAssert(scrollTo("Days"), app.debugDescription)
        let rows = app.buttons.matching(NSPredicate(format: "label ENDSWITH ' bpm'"))
        // Rows above the visible part of the list still exist, so take the first one that can be tapped.
        var visible: XCUIElement? { rows.allElementsBoundByIndex.first(where: \.isHittable) }
        for _ in 0..<4 where visible == nil { app.swipeUp() }
        guard let row = visible else { return XCTFail("No day with a value. " + app.debugDescription) }
        row.tap()
    }

    private func expectWatch(_ model: String, _ state: String) {
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", model, state)).firstMatch
        _ = row.waitForExistence(timeout: 10)
        for _ in 0..<8 where !row.exists { app.swipeUp() }
        XCTAssert(row.exists, "\(model) isn't \(state). " + app.debugDescription)
    }

    private func expectUnfinishedDeletion() {
        show("Feasibility")
        XCTAssert(app.staticTexts["No audit yet"].waitForExistence(timeout: 20), app.debugDescription)
        show("Overview")
        XCTAssert(text(containing: "Couldn't delete the saved data").waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertFalse(scrollTo("Recording since", andBack: false))
        XCTAssert(app.buttons["Delete saved data"].exists, "It can be tried again")
    }

    /// Made-up data only. The workflow puts these with the other pictures.
    private func keepPicture(_ name: String) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    private func expectNoWorkouts() {
        XCTAssert(scrollTo("Workouts"), app.debugDescription)
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Workouts' AND label CONTAINS 'No readable data'")).firstMatch
        XCTAssert(row.waitForExistence(timeout: 40), app.debugDescription)
    }

    private func scrollTo(_ part: String, andBack: Bool = true) -> Bool {
        let row = text(containing: part)
        _ = row.waitForExistence(timeout: 3)
        for _ in 0..<6 where !(row.exists && row.isHittable) { app.swipeUp() }
        // A fast swipe can pass it. A list keeps only the rows near the screen, so look for it on the way back.
        for _ in 0..<(andBack ? 12 : 0) where !(row.exists && row.isHittable) { app.swipeDown(velocity: .slow) }
        return row.exists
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

    private func launch(reads: String, language: String? = nil, screen: String = "overview", failing: [String] = []) {
        app.terminate()
        app.launchArguments = ["-fakeReads", reads, "-screen", screen] + (language.map { ["-AppleLanguages", "(\($0))"] } ?? []) + failing
        launchApp()
    }

    /// Taps "Read Health data" or "Read again" and waits for the read to end.
    private func read(keepingRecord: Bool = false) {
        let button = app.buttons.matching(NSPredicate(format: "label IN {'Read Health data', 'Read again'}")).firstMatch
        // Further down the list, the button isn't there at all until the list is scrolled back up.
        _ = button.waitForExistence(timeout: 5)
        for _ in 0..<8 where !(button.exists && button.isHittable) { app.swipeDown() }
        XCTAssert(button.waitForExistence(timeout: 20), app.debugDescription)
        button.tap()
        answerRecordQuestion(keep: keepingRecord)
        // The button is off while a read runs; give it a moment to turn off before waiting for it to come back.
        sleep(1)
        // On a slow machine, looking at the screen once can take almost half a minute while a year is read.
        let done = expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: button)
        wait(for: [done], timeout: 90)
    }

    /// Asked before every read until a record is kept.
    private func answerRecordQuestion(keep: Bool) {
        let question = app.alerts["Keep a record on this iPhone?"]
        guard question.waitForExistence(timeout: 3) else { return }
        if keep { keepPicture("record-question") }
        question.buttons[keep ? "Read and keep a record" : "Only read this report"].tap()
    }

    private func text(containing part: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
    }

    private func expectOnEveryTab(_ part: String) {
        for tab in ["Overview", "Sampling", "Coverage", "Feasibility", "Overview"] {
            show(tab)
            XCTAssert(text(containing: part).waitForExistence(timeout: 20), "\(part) on \(tab). " + app.debugDescription)
        }
    }

    /// "Don't Allow" is a row at the end of the Health sheet's long list on iOS 27, and a button above it before.
    private func refuseHealthAccess() {
        let sheet = app.navigationBars["Health Access"]
        XCTAssert(sheet.waitForExistence(timeout: 30), app.debugDescription)
        let refuse = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Don' AND label ENDSWITH 'Allow' AND elementType IN %@",
                                  [XCUIElement.ElementType.button, .staticText].map(\.rawValue))).firstMatch
        for _ in 0..<8 where !(refuse.exists && refuse.isHittable) { app.swipeUp() }
        refuse.tap()
        // iOS then says that access can be turned on later.
        let confirm = app.alerts["Health Access"].buttons["OK"]
        if confirm.waitForExistence(timeout: 5) { confirm.tap() }
        XCTAssert(sheet.waitForNonExistence(timeout: 10), app.debugDescription)
    }

    private var dialogText: XCUIElement { text(containing: "Your Health data stays in the Health app.") }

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
