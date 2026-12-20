import XCTest

final class WorkflowTraceUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testPromptEditingUndoAndPersistence() throws {
        try withFixtureApplication { app in
            app.menuBars.menuBarItems["Evaluation"].click()
            app.menuItems["Show Suite Editor"].click()
            let prompt = app.textViews["Case prompt"]
            XCTAssertTrue(prompt.waitForExistence(timeout: 5))
            prompt.click()
            prompt.typeKey("a", modifierFlags: .command)
            let text = "Why is the sky blue?\nExplain it in two short paragraphs.\nUse plain language."
            prompt.typeText(text)
            XCTAssertEqual(prompt.value as? String, text)
            prompt.typeKey("a", modifierFlags: .command)
            prompt.typeKey(.delete, modifierFlags: [])
            XCTAssertEqual(prompt.value as? String, "")
            prompt.typeKey("z", modifierFlags: .command)
            XCTAssertEqual(prompt.value as? String, text)
            let firstCaseName = try XCTUnwrap(app.textFields["Case name"].value as? String)
            let initialCaseButtons = app.buttons.matching(
                NSPredicate(format: "identifier BEGINSWITH %@", "Select case ")
            )
            XCTAssertEqual(initialCaseButtons.count, 1, "The fixture starts with one editable case")
            let firstCaseID = initialCaseButtons.firstMatch.identifier
            app.buttons["Add Case"].click()
            XCTAssertEqual(prompt.value as? String, "")
            prompt.click()
            prompt.typeText("A different case prompt")
            XCTAssertTrue(app.staticTexts["Saved automatically on this Mac"].waitForExistence(timeout: 5))
            app.buttons[firstCaseID].click()
            XCTAssertEqual(app.textFields["Case name"].value as? String, firstCaseName)
            XCTAssertEqual(prompt.value as? String, text)
            prompt.click()
            prompt.typeKey("z", modifierFlags: .command)
            XCTAssertEqual(prompt.value as? String, text)
            try capture(app, name: "prompt-editor")
            app.typeKey("q", modifierFlags: .command)
            XCTAssertTrue(app.wait(for: .notRunning, timeout: 5))
            app.launch()
            try UITestStorage.openSuiteEditor(in: app)
            XCTAssertTrue(prompt.waitForExistence(timeout: 5))
            XCTAssertEqual(prompt.value as? String, text)
        }
    }

    @MainActor
    func testTypingAutosavesLatestTextAcrossRelaunch() throws {
        try withFixtureApplication { app in
            app.menuBars.menuBarItems["Evaluation"].click()
            app.menuItems["Show Suite Editor"].click()
            let name = app.textFields["Suite name"]
            XCTAssertTrue(name.waitForExistence(timeout: 5))
            name.click()
            name.typeKey("a", modifierFlags: .command)
            let text = "Typing stays responsive and the latest edit survives reopening"
            name.typeText(text)
            XCTAssertEqual(name.value as? String, text)
            // Quit immediately after typing to exercise the pending-save flush.
            app.typeKey("q", modifierFlags: .command)
            XCTAssertTrue(app.wait(for: .notRunning, timeout: 5))
            app.launch()
            try UITestStorage.openSuiteEditor(in: app)
            XCTAssertTrue(name.waitForExistence(timeout: 5))
            XCTAssertEqual(name.value as? String, text)
        }
    }

    @MainActor
    /// Verifies cancellation and confirmation of destructive workspace actions and their persisted result.
    func testWorkspaceResetConfirmationAndPersistence() throws {
        try withFixtureApplication(windowWidth: 1000) { app in
            /// Opens the workspace action menu and invokes the named action on the UI actor.
            @MainActor func choose(_ title: String) {
                app.descendants(matching: .any).matching(identifier: "Start from Scratch").firstMatch.click()
                app.menuItems[title].click()
            }
            choose("Clear This Suite’s Runs and Traces")
            let dialog = app.sheets.firstMatch
            XCTAssertTrue(dialog.waitForExistence(timeout: 3), app.debugDescription)
            dialog.buttons["Cancel"].click()
            app.radioButtons["Workflow trace"].click()
            XCTAssertTrue(app.popUpButtons["Trace case"].exists)

            choose("Clear This Suite’s Runs and Traces")
            dialog.buttons["Clear This Suite’s Runs and Traces"].click()
            XCTAssertTrue(app.textFields["Suite name"].waitForExistence(timeout: 3))
            XCTAssertFalse(app.popUpButtons["Trace case"].exists)
            let priorName = app.textFields["Suite name"].value as? String
            XCTAssertNotEqual(priorName, "Untitled Suite")

            choose("Reset Current Suite")
            dialog.buttons["Reset Current Suite"].click()
            XCTAssertEqual(app.textFields["Suite name"].value as? String, "Untitled Suite")
            try capture(app, name: "blank-suite-after-reset")
            app.terminate()
            app.launch()
            try UITestStorage.openSuiteEditor(in: app)
            XCTAssertTrue(app.textFields["Suite name"].waitForExistence(timeout: 5))
            XCTAssertEqual(app.textFields["Suite name"].value as? String, "Untitled Suite")
            XCTAssertFalse(app.buttons["Run evaluation"].isEnabled)
        }
    }

    @MainActor
    func testNativeWorkflowSupportsStageInspectionHierarchyAndKeyboardSelection() throws {
        try withFixtureApplication { app in
            XCTAssertTrue(app.radioButtons["Workflow trace"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.descendants(matching: .any)["Workflow spans"].exists)
            XCTAssertTrue(app.staticTexts["App-observed timing"].exists)
            app.buttons["Expand all spans"].click()

            span(WorkflowTraceFixture.generationID, in: app)
                .coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)).click()
            assertSelectedTitle("Generate response", in: app)
            assertDetailContains("The model reports these token counts. Input includes cached tokens. Output includes reasoning tokens.", in: app)
            assertDetailContains("Input", in: app)
            assertDetailContains("Output", in: app)
            assertDetailContains("First visible content", in: app)
            assertDetailMetric("Input", value: "64", in: app)
            assertDetailMetric("Cached input", value: "8", in: app)
            assertDetailMetric("Output", value: "12", in: app)
            assertDetailMetric("Reasoning", value: "0", in: app)
            assertDetailMetric("First visible content", value: "22 ms", in: app)
            try capture(app, name: "recorded-workflow")

            span(WorkflowTraceFixture.preparationID, in: app).click()
            assertSelectedTitle("Prepare input", in: app)
            app.radioButtons["Input / Output"].click()
            assertDetailContains(WorkflowTraceFixture.effectivePrompt, in: app)
            try capture(app, name: "preparation")

            span(WorkflowTraceFixture.judgeID, in: app).click()
            assertSelectedTitle("AI judge", in: app)
            assertDetailContains(WorkflowTraceFixture.judgePrompt, in: app)
            assertDetailContains(WorkflowTraceFixture.judgeResponse, in: app)
            try capture(app, name: "judge")

            // This is a local HTTP tool called by native generation, not model inference over HTTP.
            let request = span(WorkflowTraceFixture.successRequestID, in: app)
            XCTAssertTrue(request.waitForExistence(timeout: 2))
            request.click()
            assertSelectedTitle("POST /fixture/search", in: app)
            app.radioButtons["Details"].click()
            assertDetailContains("Method", in: app)
            assertDetailContains("POST", in: app)
            assertDetailContains("Status code", in: app)
            assertDetailContains("200", in: app)
            assertDetailContains("http://127.0.0.1:8765/fixture/search", in: app)
            try capture(app, name: "local-http-tool")

            // Arrow selection follows the visible depth-first rows, including tool children.
            request.click()
            app.typeKey(.downArrow, modifierFlags: [])
            assertSelectedTitle(WorkflowTraceFixture.failedToolTitle, in: app)
            app.typeKey(.downArrow, modifierFlags: [])
            assertSelectedTitle("POST /fixture/unavailable", in: app)
            assertDetailContains("503", in: app)
            assertDetailContains("Fixture service unavailable", in: app)
            try capture(app, name: "failed-local-http-tool")

            app.typeKey(.upArrow, modifierFlags: [])
            assertSelectedTitle(WorkflowTraceFixture.failedToolTitle, in: app)
            app.typeKey(.leftArrow, modifierFlags: [])
            XCTAssertTrue(span(WorkflowTraceFixture.failedRequestID, in: app).waitForNonExistence(timeout: 2))
            app.typeKey(.rightArrow, modifierFlags: [])
            XCTAssertTrue(span(WorkflowTraceFixture.failedRequestID, in: app).waitForExistence(timeout: 2))

            app.buttons["Collapse Generate response"].click()
            XCTAssertTrue(request.waitForNonExistence(timeout: 2))
            XCTAssertFalse(span(WorkflowTraceFixture.failedRequestID, in: app).exists)
            XCTAssertTrue(span(WorkflowTraceFixture.scoringID, in: app).exists)
            app.buttons["Expand Generate response"].click()
            XCTAssertTrue(request.waitForExistence(timeout: 2))

            app.buttons["Collapse all spans"].click()
            XCTAssertTrue(span(WorkflowTraceFixture.rootID, in: app).exists)
            XCTAssertFalse(span(WorkflowTraceFixture.generationID, in: app).exists)
            app.buttons["Expand all spans"].click()
            XCTAssertTrue(request.waitForExistence(timeout: 2))

            // The original result report remains available from the same saved run.
            app.radioButtons["Report"].click()
            XCTAssertTrue(app.staticTexts["Evaluation result headline"].waitForExistence(timeout: 2))
            app.radioButtons["Workflow trace"].click()
            XCTAssertTrue(app.descendants(matching: .any)["Workflow spans"].waitForExistence(timeout: 2))
        }
    }

    @MainActor
    func testLegacySampleKeepsDurationsWithoutInventingTimelinePlacement() throws {
        try withFixtureApplication { app in
            selectCase("Legacy durations", in: app)
            XCTAssertTrue(app.staticTexts[WorkflowTraceFixture.legacyTimingExplanation].waitForExistence(timeout: 2))
            XCTAssertTrue(app.descendants(matching: .any)["Workflow spans"].exists)
            XCTAssertFalse(span(WorkflowTraceFixture.successRequestID, in: app).exists)
            try capture(app, name: "legacy")

            selectCase("Native workflow with local tools", in: app)
            XCTAssertTrue(span(WorkflowTraceFixture.rootID, in: app).waitForExistence(timeout: 2))
            XCTAssertFalse(app.staticTexts[WorkflowTraceFixture.legacyTimingExplanation].exists)
        }
    }

    @MainActor
    func testCancelledHTTPRequestRetainsItsErrorAndDoesNotInventAStatusCode() throws {
        try withFixtureApplication { app in
            selectCase("Cancelled request", in: app)
            app.buttons["Expand all spans"].click()
            let request = span(WorkflowTraceFixture.cancelledRequestID, in: app)
            XCTAssertTrue(request.waitForExistence(timeout: 2))
            request.click()
            assertSelectedTitle("POST /fixture/cancelled", in: app)
            assertDetailContains("Fixture request cancelled before receiving a response", in: app)
            assertDetailContains("POST", in: app)
            let details = app.descendants(matching: .any)["Span details"]
            XCTAssertFalse(details.staticTexts.matching(
                NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "Status code", "Status code")
            ).firstMatch.exists)
            try capture(app, name: "cancelled-local-http-tool")
        }
    }

    /// Verifies scrolling reveals the full final span in an overflowing waterfall.
    @MainActor
    func testOverflowingWaterfallScrollsTheEntireLastSpanIntoView() throws {
        try withFixtureApplication { app in
            selectCase("Overflowing native workflow", in: app)
            app.buttons["Expand all spans"].click()
            let waterfall = workflowViewport(in: app)
            let lastSpan = span(WorkflowTraceFixture.overflowLastSpanID, in: app)
            let window = app.windows.firstMatch
            XCTAssertFalse(isFullyVisibleVertically(lastSpan, in: waterfall, window: window),
                "The 38-span fixture must extend below the initial viewport")

            scrollDownToReveal(lastSpan, in: waterfall, window: window)
            try capture(app, name: "overflowing-waterfall")
            assertFullyVisibleVertically(lastSpan, in: waterfall, window: window, minimumHeight: 32)
            lastSpan.click()
            assertSelectedTitle("Judge attempt 1", in: app)
        }
    }

    /// Verifies long judge output can be scrolled fully into view in the inspector.
    @MainActor
    func testLongJudgeInspectorScrollsTheEntireOutputIntoView() throws {
        try withFixtureApplication(longJudgeEvidence: true) { app in
            span(WorkflowTraceFixture.judgeID, in: app).click()
            assertSelectedTitle("AI judge", in: app)
            app.radioButtons["Input / Output"].click()
            let details = app.descendants(matching: .any)["Span details"]
            let inspector = details.scrollViews.firstMatch
            XCTAssertTrue(inspector.waitForExistence(timeout: 2), app.debugDescription)
            let output = details.staticTexts.matching(NSPredicate(
                format: "label CONTAINS %@ OR value CONTAINS %@",
                WorkflowTraceFixture.longJudgeOutput, WorkflowTraceFixture.longJudgeOutput
            )).firstMatch
            let window = app.windows.firstMatch
            XCTAssertFalse(isFullyVisibleVertically(output, in: inspector, window: window),
                "The 240-line judge input must place its output below the initial viewport")

            scrollDownToReveal(output, in: inspector, window: window)
            assertFullyVisibleVertically(output, in: inspector, window: window, minimumHeight: 10)
            try capture(app, name: "long-judge-output")
        }
    }

    @MainActor
    func testFittedTimelineKeepsDetailsAndResizesWithSidebar() throws {
        try withFixtureApplication { app in
            let list = workflowViewport(in: app)
            XCTAssertTrue(list.waitForExistence(timeout: 5))
            XCTAssertFalse(app.popUpButtons["Timeline zoom"].exists)
            let details = app.descendants(matching: .any)["Span details"]
            XCTAssertTrue(details.exists)
            XCTAssertFalse(app.buttons["Hide span details"].exists)
            let window = app.windows.firstMatch
            let originalWidth = list.frame.width
            XCTAssertLessThanOrEqual(list.frame.maxX, details.frame.minX + 2)
            XCTAssertGreaterThanOrEqual(list.frame.minX, window.frame.minX)
            assertTraceRowsInsideViewport(list, in: app)
            span(WorkflowTraceFixture.generationID, in: app).click()
            assertSelectedTitle("Generate response", in: app)
            let wasSidebarVisible = app.buttons["Hide Sidebar"].exists
            let sidebar = app.buttons[wasSidebarVisible ? "Hide Sidebar" : "Show Sidebar"]
            sidebar.click()
            var previousFrames: [CGRect] = []
            var stableSince = ContinuousClock.now
            let resized = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                let frames = [list.frame, details.frame]
                guard app.buttons[wasSidebarVisible ? "Show Sidebar" : "Hide Sidebar"].exists,
                      frames[0].width != originalWidth else {
                    previousFrames = []
                    return false
                }
                guard frames == previousFrames else {
                    previousFrames = frames
                    stableSince = .now
                    return false
                }
                return stableSince.duration(to: .now) >= .milliseconds(250)
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [resized], timeout: 10), .completed,
                           "Toggling the sidebar must finish resizing the trace viewport")
            XCTAssertNotEqual(list.frame.width, originalWidth)
            XCTAssertLessThanOrEqual(list.frame.maxX, details.frame.minX + 2)
            XCTAssertGreaterThanOrEqual(list.frame.minX, window.frame.minX)
            assertTraceRowsInsideViewport(list, in: app)
            XCTAssertTrue(details.exists)
            try capture(app, name: "fitted-timeline-sidebar-resize")
        }
    }

    @MainActor
    func testMinimumWidthWindowKeepsTraceContentInsideWindow() throws {
        try withFixtureApplication(windowWidth: 1_000) { app in
            let window = app.windows.firstMatch
            XCTAssertTrue(window.waitForExistence(timeout: 5))
            XCTAssertGreaterThanOrEqual(window.frame.width, 990, "The app must keep its 1000-point minimum width.")
            XCTAssertLessThanOrEqual(window.frame.width, 1_010, "The test must exercise the app's 1000-point minimum width.")
            try capture(app, name: "minimum-width-trace")
            let list = workflowViewport(in: app)
            let details = app.descendants(matching: .any)["Span details"]
            XCTAssertTrue(list.waitForExistence(timeout: 3))
            XCTAssertTrue(details.exists)
            assertWithinWindow(list, window: window)
            assertWithinWindow(details, window: window)
            XCTAssertGreaterThanOrEqual(list.frame.width, 300)
            XCTAssertGreaterThanOrEqual(details.frame.width, 240)
            XCTAssertLessThanOrEqual(list.frame.maxX, details.frame.minX + 2, "The split panes must not overlap.")
            assertTraceRowsInsideViewport(list, in: app)

            let firstMetric = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "Outcome", "Outcome")).firstMatch
            let lastMetric = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "First content", "First content")).firstMatch
            XCTAssertTrue(firstMetric.exists)
            XCTAssertTrue(lastMetric.exists)
            assertWithinWindow(firstMetric, window: window)
            assertWithinWindow(lastMetric, window: window)

            let casePicker = app.popUpButtons["Trace case"]
            let expandAll = app.buttons["Expand all spans"]
            let traceTab = app.radioButtons["Workflow trace"]
            XCTAssertTrue(casePicker.exists)
            XCTAssertTrue(expandAll.exists)
            XCTAssertTrue(traceTab.exists)
            assertWithinWindow(casePicker, window: window)
            assertWithinWindow(expandAll, window: window)
            assertWithinWindow(traceTab, window: window)
            try capture(app, name: "minimum-width-trace")
        }
    }

    /// Verifies run review actions live in the Report tab alongside the three-tab navigation.
    @MainActor
    func testReportKeepsAdvancedToolsInDedicatedTabs() throws {
        try withFixtureApplication(openTrace: false, windowWidth: 1_000) { app in
            for title in ["Report", "Workflow trace", "Performance"] {
                let tab = app.radioButtons[title]
                XCTAssertTrue(tab.isHittable)
                XCTAssertEqual(app.radioButtons.matching(identifier: title).count, 1)
                assertWithinWindow(tab, window: app.windows.firstMatch)
            }
            XCTAssertTrue(app.staticTexts["Evaluation result headline"].waitForExistence(timeout: 5))
            let resultSearch = app.textFields["Search results"]
            reveal(resultSearch, in: app)
            XCTAssertTrue(resultSearch.isHittable)
            XCTAssertTrue(app.staticTexts["Results"].exists)
            XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "Response latency", "Response latency")).firstMatch.exists)
            let approve = app.buttons["Approve as baseline"]
            XCTAssertTrue(approve.exists)
            XCTAssertEqual(app.buttons.matching(identifier: "Approve as baseline").count, 1)
            try capture(app, name: "simplified-results-report")

            for iteration in 0..<2 {
                let releaseReport = app.buttons["Release report"]
                reveal(releaseReport, in: app)
                XCTAssertTrue(app.staticTexts["Review and release"].exists)
                XCTAssertTrue(releaseReport.isHittable)
                XCTAssertTrue(approve.isHittable)
                XCTAssertEqual(app.buttons.matching(identifier: "Approve as baseline").count, 1)
                if iteration == 0 { try capture(app, name: "report-review-and-release-section") }

                app.radioButtons["Performance"].click()
                XCTAssertTrue(app.scrollViews["Run performance scroll"].waitForExistence(timeout: 3))
                XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "Response latency", "Response latency")).firstMatch.exists)
                XCTAssertFalse(approve.exists)
                if iteration == 0 { try capture(app, name: "minimum-width-performance-tab") }

                app.radioButtons["Workflow trace"].click()
                XCTAssertTrue(app.popUpButtons["Trace case"].waitForExistence(timeout: 3))
                XCTAssertFalse(approve.exists)
                app.radioButtons["Report"].click()
                XCTAssertTrue(app.staticTexts["Evaluation result headline"].waitForExistence(timeout: 3))
                XCTAssertFalse(app.scrollViews["Run performance scroll"].exists)
                XCTAssertTrue(approve.exists)
            }
        }
    }

    /// Opening another saved run must never leave the first run's release verdict in its report.
    @MainActor
    func testReleaseReportFollowsTheSelectedRun() throws {
        try withFixtureApplication(openTrace: false, includeBaseline: true) { app in
            /// Cancelling must leave each run unapproved, even when the Touch Bar mirrors the sheet buttons.
            @MainActor func cancelBaselineApproval() {
                let approve = app.buttons["Approve as baseline"]
                approve.click()
                let sheet = app.sheets.containing(.button, identifier: "Use as baseline").firstMatch
                XCTAssertTrue(sheet.waitForExistence(timeout: 3))
                sheet.buttons["Cancel"].click()
                XCTAssertTrue(sheet.waitForNonExistence(timeout: 3))
                XCTAssertTrue(approve.isEnabled, "Cancelling must not approve the selected run")
            }
            cancelBaselineApproval()
            let openReport = app.buttons["Release report"]
            app.buttons["Jump to release checks"].click()
            XCTAssertTrue(openReport.waitForExistence(timeout: 3))
            XCTAssertTrue(openReport.isHittable)
            openReport.click()
            let report = app.staticTexts.matching(NSPredicate(
                format: "label CONTAINS %@ OR value CONTAINS %@", "Exit status:", "Exit status:"
            )).firstMatch
            XCTAssertTrue(report.waitForExistence(timeout: 5))
            XCTAssertTrue((report.label + (report.value as? String ?? "")).contains(WorkflowTraceFixture.runID))

            let earlierID = "D0000000-0000-0000-0000-000000000003"
            let earlierRun = app.descendants(matching: .any)["Sidebar run \(earlierID)"].firstMatch
            try UITestStorage.waitFor(earlierRun, in: app, timeout: 5)
            earlierRun.click()
            reveal(openReport, in: app)
            XCTAssertFalse(report.exists)
            cancelBaselineApproval()
            openReport.click()
            XCTAssertTrue(report.waitForExistence(timeout: 5))
            let displayed = report.label + (report.value as? String ?? "")
            XCTAssertTrue(displayed.contains(earlierID))
            XCTAssertFalse(displayed.contains(WorkflowTraceFixture.runID))
        }
    }

    /// Confirming a second run replaces the first approval instead of leaving both approved.
    @MainActor
    func testConfirmingBaselineReplacesPriorApproval() throws {
        try withFixtureApplication(openTrace: false, includeBaseline: true, deterministicScoring: true) { app in
            let approve = app.buttons["Approve as baseline"]
            for id in [WorkflowTraceFixture.runID, "D0000000-0000-0000-0000-000000000003"] {
                app.descendants(matching: .any)["Sidebar run \(id)"].firstMatch.click()
                XCTAssertTrue(approve.wait(for: \.isEnabled, toEqual: true, timeout: 5))
                approve.click()
                let sheet = app.sheets.containing(.button, identifier: "Use as baseline").firstMatch
                XCTAssertTrue(sheet.waitForExistence(timeout: 5))
                sheet.buttons["Use as baseline"].click()
                XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
                XCTAssertTrue(approve.wait(for: \.isEnabled, toEqual: false, timeout: 5))
            }
            app.descendants(matching: .any)["Sidebar run \(WorkflowTraceFixture.runID)"].firstMatch.click()
            XCTAssertTrue(approve.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        }
    }

    /// Verifies report controls and setup sections remain reachable at minimum window width.
    @MainActor
    func testNavigationKeepsControlsVisibleAtMinimumWidth() throws {
        try withFixtureApplication(openTrace: false, windowWidth: 1_000) { app in
            let window = app.windows.firstMatch
            XCTAssertEqual(window.frame.width, 1_000, accuracy: 10,
                           "Exercise the minimum width, not the restored window size")
            let search = app.textFields["Search results"]
            reveal(search, in: app)
            XCTAssertTrue(search.isHittable)
            XCTAssertLessThanOrEqual(search.frame.maxX, window.frame.maxX - 16)
            for title in ["All", "Passed", "Failed", "Issues"] {
                XCTAssertTrue(app.radioButtons[title].isHittable)
            }
            try capture(app, name: "minimum-width-result-controls")

            for _ in 0..<2 {
                app.radioButtons["Workflow trace"].click()
                XCTAssertTrue(app.popUpButtons["Trace case"].waitForExistence(timeout: 3))
                app.radioButtons["Report"].click()
                XCTAssertEqual(app.radioButtons.matching(identifier: "Report").count, 1)
                XCTAssertTrue(search.waitForExistence(timeout: 3))
            }

            app.typeKey("3", modifierFlags: .command)
            for title in ["Cases", "Runs", "Review", "Setup"] {
                XCTAssertTrue(app.radioButtons[title].isHittable)
                assertWithinWindow(app.radioButtons[title], window: window)
            }
            try capture(app, name: "minimum-width-suite-tabs")
            UITestStorage.selectSetupSection("Scoring", in: app)
            let scoringSection = app.descendants(matching: .any)["Setup section Scoring"]
            XCTAssertTrue(scoringSection.isHittable && scoringSection.frame.intersects(window.frame),
                          "Scoring must be reachable as a section of the Setup page")
            try capture(app, name: "minimum-width-setup-scoring")
            app.scrollViews["Suite editor scroll"].scroll(byDeltaX: 0, deltaY: -1500)
            app.radioButtons["Runs"].click()
            XCTAssertTrue(app.textFields["Suite name"].isHittable)
            app.radioButtons["Setup"].click()
            XCTAssertTrue(app.textFields["Suite name"].isHittable,
                          "Returning to a page must start at its heading")
            app.radioButtons["Cases"].click()
            try capture(app, name: "minimum-width-navigation-return")
            XCTAssertTrue(app.buttons["Add Case"].isHittable)
        }
    }

    /// History links to one comparison view, whose token details remain available on demand.
    @MainActor
    func testHistoryOpensComparisonAndOptionalTokenUsage() throws {
        try withFixtureApplication(openTrace: false, includeBaseline: true) { app in
            app.typeKey("3", modifierFlags: .command)
            app.radioButtons["Runs"].click()
            let compare = app.buttons["Compare runs"]
            XCTAssertTrue(compare.waitForExistence(timeout: 5))
            XCTAssertFalse(app.popUpButtons["Baseline picker"].exists)
            compare.click()
            XCTAssertTrue(app.popUpButtons["Baseline picker"].waitForExistence(timeout: 5))
            let backToRuns = app.buttons["Back to runs"]
            XCTAssertTrue(backToRuns.waitForExistence(timeout: 3))
            backToRuns.click()
            XCTAssertTrue(compare.waitForExistence(timeout: 3))
            XCTAssertFalse(app.popUpButtons["Baseline picker"].exists)
            compare.click()
            XCTAssertTrue(app.popUpButtons["Baseline picker"].waitForExistence(timeout: 5))
            let tokenDetails = app.disclosureTriangles["Token usage"]
            XCTAssertTrue(tokenDetails.exists)
            let tokens = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "Response model tokens", "Response model tokens")).firstMatch
            XCTAssertFalse(tokens.exists)
            tokenDetails.click()
            XCTAssertTrue(tokens.waitForExistence(timeout: 3))
            tokenDetails.click()
            XCTAssertFalse(tokens.exists)
        }
    }

    /// Scoring and trace explanations stay available without covering the main controls.
    @MainActor
    func testScoringAndTraceTechnicalDetailsCanBeExpanded() throws {
        try withFixtureApplication { app in
            let details = app.descendants(matching: .any)["Span details"]
            let technical = details.disclosureTriangles["Technical details"]
            XCTAssertTrue(technical.waitForExistence(timeout: 5))
            let spanID = details.descendants(matching: .any)["Trace detail Span ID"]
            XCTAssertFalse(spanID.exists)
            technical.click()
            XCTAssertTrue(spanID.waitForExistence(timeout: 3))

            app.typeKey("3", modifierFlags: .command)
            UITestStorage.selectSetupSection("Scoring", in: app)
            let guide = app.disclosureTriangles["How scoring works"]
            XCTAssertTrue(guide.waitForExistence(timeout: 5))
            let editor = app.scrollViews["Suite editor scroll"]
            XCTAssertTrue(editor.waitForExistence(timeout: 3))
            editor.coordinate(withNormalizedOffset: CGVector(dx: 0.90, dy: 0.20))
                .scroll(byDeltaX: 0, deltaY: -400)
            XCTAssertTrue(guide.isHittable && editor.frame.contains(guide.frame), app.debugDescription)
            let scale = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "Passing score: 3 or 4", "Passing score: 3 or 4")).firstMatch
            XCTAssertFalse(scale.exists)
            guide.click()
            XCTAssertTrue(scale.waitForExistence(timeout: 3))
        }
    }

    @MainActor
    func testPerformanceChartsShowUnitsScoreGuideAndPercentagePoints() throws {
        try withFixtureApplication(openTrace: false, includeBaseline: true, judgePassingScore: 4) { app in
            app.radioButtons["Performance"].click()

            // Swift Charts does not expose its axis tick labels as separate AX text.
            // Assert the chart's accessible unit description, then save a screenshot
            // so the visible tick labels can be reviewed with the fixture.
            let latencyChart = app.descendants(matching: .any)["Response latency in seconds by sample"]
            reveal(latencyChart, in: app, scrollID: "Run performance scroll")
            XCTAssertTrue(latencyChart.waitForExistence(timeout: 3), "The chart must expose its sample and seconds units.")

            let scoreGuide = app.staticTexts.matching(
                NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "≥4", "≥4")
            ).firstMatch
            reveal(scoreGuide, in: app, scrollID: "Run performance scroll")
            app.scrollViews["Run performance scroll"].swipeUp()
            try capture(app, name: "run-analysis-units-score-guide")
            XCTAssertTrue(scoreGuide.exists, "The score guide must use this run's passing threshold.")

            let baselinePicker = app.popUpButtons["Baseline picker"]
            XCTAssertTrue(baselinePicker.waitForExistence(timeout: 3))
            baselinePicker.click()
            // This fixture has exactly one prior run, after the "No baseline" option.
            XCTAssertEqual(baselinePicker.menuItems.count, 2)
            let priorBaselineAction = baselinePicker.menuItems.element(boundBy: 1)
            XCTAssertTrue(priorBaselineAction.waitForExistence(timeout: 3), "The saved prior run must be selectable as the baseline.")
            priorBaselineAction.click()
            let selectedBaseline = baselinePicker.value as? String
            XCTAssertNotNil(selectedBaseline)
            XCTAssertNotEqual(selectedBaseline, "No baseline")

            let percentagePoints = app.staticTexts.matching(
                NSPredicate(
                    format: "(label CONTAINS %@ OR value CONTAINS %@) AND (label CONTAINS %@ OR value CONTAINS %@)",
                    "Mean pass-rate change", "Mean pass-rate change", "percentage points", "percentage points"
                )
            ).firstMatch
            reveal(percentagePoints, in: app, scrollID: "Run performance scroll")
            XCTAssertTrue(percentagePoints.exists)
            try capture(app, name: "run-analysis-units-score-guide-and-comparison")

            app.radioButtons["Report"].click()
            app.radioButtons["Performance"].click()
            reveal(baselinePicker, in: app, scrollID: "Run performance scroll")
            XCTAssertEqual(baselinePicker.value as? String, selectedBaseline,
                           "Switching tabs must preserve the chosen comparison baseline")
        }
    }

    /// Launches the isolated fixture app and opens its saved run detail for a test.
    @MainActor
    private func withFixtureApplication(
        longJudgeEvidence: Bool = false,
        openTrace: Bool = true,
        includeBaseline: Bool = false,
        deterministicScoring: Bool = false,
        judgePassingScore: Int = 3,
        windowWidth: Int = 1_400,
        _ body: (XCUIApplication) throws -> Void
    ) throws {
        let storage = try UITestStorage.makeDirectory(prefix: "workflow-trace")
        defer { try? FileManager.default.removeItem(at: storage) }
        try WorkflowTraceFixture.write(
            to: storage,
            longJudgeEvidence: longJudgeEvidence,
            includeBaseline: includeBaseline,
            deterministicScoring: deterministicScoring,
            judgePassingScore: judgePassingScore
        )

        let app = XCUIApplication()
        app.launchArguments += [
            "--disable-mcp-autostart", "--evaluation-storage", storage.path,
            "--evaluation-window-width", String(windowWidth), "--evaluation-window-height", "780",
            "-SUEnableAutomaticChecks", "NO", "-SUAutomaticallyUpdate", "NO"
        ]
        app.launch()
        defer { app.terminate() }
        try UITestStorage.openSuiteEditor(in: app)
        let showSidebar = app.buttons["Show Sidebar"]
        if showSidebar.exists { showSidebar.click() }
        let savedRun = app.descendants(matching: .any)
            .matching(identifier: "Sidebar run \(WorkflowTraceFixture.runID)").firstMatch
        try UITestStorage.waitFor(savedRun, in: app, timeout: 5)
        savedRun.click()
        try UITestStorage.waitFor(app.radioButtons["Workflow trace"], in: app, timeout: 5)
        if openTrace {
            app.radioButtons["Workflow trace"].click()
            try UITestStorage.waitFor(app.popUpButtons["Trace case"], in: app, timeout: 5)
        }
        try body(app)
    }

    @MainActor
    private func reveal(
        _ element: XCUIElement, in app: XCUIApplication,
        direction: SwipeDirection = .up, scrollID: String = "Run report scroll"
    ) {
        let page = app.scrollViews[scrollID]
        XCTAssertTrue(page.exists)
        for _ in 0..<12 where !element.isHittable {
            if direction == .up { page.swipeUp() } else { page.swipeDown() }
        }
        XCTAssertTrue(element.isHittable, app.debugDescription)
    }

    private enum SwipeDirection { case up, down }

    @MainActor
    private func span(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.activate()
        return app.descendants(matching: .any)["Trace span \(id)"]
    }

    @MainActor
    private func workflowViewport(in app: XCUIApplication) -> XCUIElement {
        // NSOutlineView's accessibility frame includes its border outside the
        // enclosing scroll view. Measure the actual viewport and row content.
        app.scrollViews.containing(.outline, identifier: "Workflow spans").firstMatch
    }

    @MainActor
    private func assertTraceRowsInsideViewport(
        _ viewport: XCUIElement,
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        for id in [WorkflowTraceFixture.rootID, WorkflowTraceFixture.generationID] {
            let row = span(id, in: app)
            XCTAssertTrue(row.exists, file: file, line: line)
            XCTAssertGreaterThanOrEqual(row.frame.minX, viewport.frame.minX,
                "Trace content must stay inside the viewport's left edge", file: file, line: line)
            XCTAssertLessThanOrEqual(row.frame.maxX, viewport.frame.maxX,
                "Trace content must stay inside the viewport's right edge", file: file, line: line)
        }
    }

    @MainActor
    private func selectCase(_ name: String, in app: XCUIApplication) {
        app.popUpButtons["Trace case"].click()
        let item = app.menuItems["\(name) · repetition 1"]
        XCTAssertTrue(item.waitForExistence(timeout: 2), app.debugDescription)
        item.click()
    }

    @MainActor
    private func assertSelectedTitle(
        _ title: String,
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        // Resolve the current inspector by its expected value on every snapshot.
        // Selection can replace this SwiftUI accessibility element after a scroll.
        let expected = NSPredicate(format: "label == %@ OR value == %@", title, title)
        let selectedTitle = app.staticTexts.matching(identifier: "Selected span title")
            .matching(expected).firstMatch
        XCTAssertTrue(
            selectedTitle.waitForExistence(timeout: 5),
            app.debugDescription, file: file, line: line
        )
    }

    @MainActor
    private func assertDetailContains(
        _ text: String,
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let details = app.descendants(matching: .any)["Span details"]
        let evidence = details.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", text, text)
        ).firstMatch
        XCTAssertTrue(
            evidence.waitForExistence(timeout: 2),
            app.debugDescription, file: file, line: line
        )
    }

    @MainActor
    private func assertDetailMetric(
        _ label: String,
        value: String,
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let details = app.descendants(matching: .any)["Span details"]
        let metric = details.descendants(matching: .any)["Trace detail \(label)"]
        XCTAssertTrue(metric.waitForExistence(timeout: 2), app.debugDescription, file: file, line: line)
        let evidence = metric.staticTexts.matching(
            NSPredicate(format: "label == %@ OR value == %@", value, value)
        ).firstMatch
        XCTAssertTrue(evidence.exists, metric.debugDescription, file: file, line: line)
    }

    @MainActor
    private func scrollDownToReveal(_ element: XCUIElement, in scrollView: XCUIElement, window: XCUIElement) {
        // Use actual wheel scrolling; clicking an off-screen element would let XCTest scroll for us.
        for _ in 0..<12 {
            if isFullyVisibleVertically(element, in: scrollView, window: window) { return }
            scrollView.scroll(byDeltaX: 0, deltaY: -500)
        }
    }

    @MainActor
    private func isFullyVisibleVertically(_ element: XCUIElement, in scrollView: XCUIElement, window: XCUIElement) -> Bool {
        guard element.exists else { return false }
        let frame = element.frame
        let viewport = contentViewport(of: scrollView, window: window)
        return !viewport.isNull && frame.height > 0
            && frame.minY >= viewport.minY - 1 && frame.maxY <= viewport.maxY + 1
    }

    @MainActor
    private func assertWithinWindow(
        _ element: XCUIElement,
        window: XCUIElement,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let frame = element.frame
        let bounds = window.frame
        XCTAssertGreaterThanOrEqual(frame.minX, bounds.minX - 1, "\(element) extends past the left edge of the window.", file: file, line: line)
        XCTAssertLessThanOrEqual(frame.maxX, bounds.maxX + 1, "\(element) extends past the right edge of the window.", file: file, line: line)
    }

    /// Computes the visible scroll area, excluding any overlapping workspace status bar.
    @MainActor
    private func contentViewport(of scrollView: XCUIElement, window: XCUIElement) -> CGRect {
        let viewport = scrollView.frame.intersection(window.frame)
        let statusBar = window.descendants(matching: .any)["Workspace status"]
        guard !viewport.isNull else { return .null }
        let bottom = statusBar.exists ? min(viewport.maxY, statusBar.frame.minY) : viewport.maxY
        guard bottom > viewport.minY else { return .null }
        // The footer can overlay content even when the element is fully inside the window.
        return CGRect(x: viewport.minX, y: viewport.minY, width: viewport.width, height: bottom - viewport.minY)
    }

    /// Asserts that an element is fully visible with its minimum height in the scroll viewport.
    @MainActor
    private func assertFullyVisibleVertically(
        _ element: XCUIElement,
        in scrollView: XCUIElement,
        window: XCUIElement,
        minimumHeight: CGFloat,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertTrue(element.exists, element.debugDescription, file: file, line: line)
        let frame = element.frame
        let viewport = contentViewport(of: scrollView, window: window)
        XCTAssertFalse(viewport.isNull, "The scroll viewport must be inside the window and above any visible workspace status bar", file: file, line: line)
        XCTAssertGreaterThanOrEqual(frame.height, minimumHeight, "The element must retain its full height", file: file, line: line)
        XCTAssertGreaterThanOrEqual(frame.minY, viewport.minY - 1, "Element \(frame) starts above viewport \(viewport)", file: file, line: line)
        XCTAssertLessThanOrEqual(frame.maxY, viewport.maxY + 1, "Element \(frame) ends below viewport \(viewport)", file: file, line: line)
    }

    @MainActor
    private func capture(_ app: XCUIApplication, name: String) throws {
        app.activate()
        let screenshot = app.windows.firstMatch.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = "Trace inspector test fixture — \(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
        try screenshot.pngRepresentation.write(
            to: try UITestStorage.screenshotURL(name: name),
            options: .atomic
        )
    }
}

/// Persists an explicitly labelled test run through the app's normal JSON storage boundary.
/// Times, responses, and HTTP metadata below are deterministic fixture values, not real model results.
private enum WorkflowTraceFixture {
    static let runName = "Trace inspector test fixture"
    static let runID = "D0000000-0000-0000-0000-000000000001"
    static let rootID = "A0000000-0000-0000-0000-000000000001"
    static let preparationID = "A0000000-0000-0000-0000-000000000002"
    static let generationID = "A0000000-0000-0000-0000-000000000003"
    static let successRequestID = "A0000000-0000-0000-0000-000000000005"
    static let failedRequestID = "A0000000-0000-0000-0000-000000000007"
    static let scoringID = "A0000000-0000-0000-0000-000000000008"
    static let judgeID = "A0000000-0000-0000-0000-000000000009"
    static let cancelledRequestID = "C0000000-0000-0000-0000-000000000004"
    static let failedToolTitle = "Fetch unavailable records with a deliberately long tool label to verify row truncation"
    static let legacyTimingExplanation = "Start offsets were not recorded for this saved sample. Durations are shown without timeline placement."
    static let effectivePrompt = "Test fixture instructions. Return the fixture response."
    static let judgePrompt = "Assess whether the native model returned the fixture response after using its local reference tools."
    static let judgeResponse = "{\"checks\":[{\"criterionIndex\":1,\"score\":4,\"rationale\":\"The fixture response follows the fixture instructions.\"}]}"
    static let overflowLastSpanID = "E0000000-0000-0000-0000-000000000038"
    static let longJudgeOutput = "Fixture judge output reached."
    private static let longJudgePrompt = "Trace inspector long-input test fixture.\n" + String(repeating: "Fixture input.\n", count: 240)

    /// Writes the saved run, suite, and optional baseline into isolated fixture storage.
    static func write(
        to directory: URL,
        longJudgeEvidence: Bool = false,
        includeBaseline: Bool = false,
        deterministicScoring: Bool = false,
        judgePassingScore: Int = 3
    ) throws {
        let runs = directory.appending(path: "Runs", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: runs, withIntermediateDirectories: true)
        var firstSample = recordedSample
        if longJudgeEvidence {
            firstSample["judgeTrace"] = [
                "instructions": "Apply the fixture rubric using the on-device judge.",
                "prompt": longJudgePrompt,
                "rawResponse": longJudgeOutput
            ]
        }
        let document: [String: Any] = [
            "id": runID,
            "suiteID": "D0000000-0000-0000-0000-000000000002",
            "suiteName": runName,
            "suiteVersion": "fixture-v1",
            "instructions": "Trace inspector test fixture; no model or network request is executed.",
            "criteria": "Fixture response equals the expected text.",
            "scoringMode": deterministicScoring ? "exactMatch" : "modelJudge",
            "judgePromptVersion": "fixture-v1",
            "judgePassingScore": judgePassingScore,
            "repetitions": 1,
            "plannedSampleCount": deterministicScoring ? 1 : 4,
            "startedAt": "2026-09-08T09:00:00Z",
            "completedAt": "2026-09-08T09:00:03Z",
            "cancelled": false,
            "environment": [
                "operatingSystem": "macOS test fixture",
                "locale": "en_GB",
                "model": "On-device model (test fixture)",
                "modelContextSize": 4096
            ],
            "attachments": [],
            "results": deterministicScoring ? [firstSample] : [firstSample, legacySample, cancelledSample, overflowingSample]
        ]
        let data = try JSONSerialization.data(withJSONObject: document, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: runs.appending(path: "\(runID).json"), options: .atomic)
        if includeBaseline {
            var baseline = document
            baseline["id"] = "D0000000-0000-0000-0000-000000000003"
            baseline["startedAt"] = "2026-09-07T09:00:00Z"
            baseline["completedAt"] = "2026-09-07T09:00:03Z"
            if var results = baseline["results"] as? [[String: Any]], !results.isEmpty {
                results[0]["status"] = "failed"
                results[0]["score"] = 1
                baseline["results"] = results
            }
            let baselineData = try JSONSerialization.data(withJSONObject: baseline, options: [.prettyPrinted, .sortedKeys])
            try baselineData.write(to: runs.appending(path: "D0000000-0000-0000-0000-000000000003.json"), options: .atomic)
        }
        // Legacy runs are migrated only when they have a matching saved suite.
        let suite: [String: Any] = [
            "id": "D0000000-0000-0000-0000-000000000002",
            "name": runName
        ]
        try JSONSerialization.data(withJSONObject: suite).write(
            to: directory.appending(path: "suite.json"), options: .atomic
        )
    }

    private static var recordedSample: [String: Any] {
        var sample = baseSample(idPrefix: "A", name: "Native workflow with local tools", duration: 110)
        sample["score"] = 4
        sample["judgeDurationMilliseconds"] = 59
        sample["judgeUsage"] = ["inputTokens": 96, "cachedInputTokens": 0, "outputTokens": 28, "reasoningTokens": 0]
        sample["judgeTrace"] = [
            "instructions": "Apply the fixture rubric using the on-device judge.",
            "prompt": judgePrompt,
            "rawResponse": judgeResponse
        ]
        sample["featureTrace"] = [
            "customToolCalls": [],
            "profileEvents": [],
            "firstContentMilliseconds": 22.5
        ]
        sample["workflowTrace"] = ["timingSource": "App-observed monotonic clock", "spans": [
            span(id: rootID, kind: "sample", title: "Native workflow with local tools", offset: 0, duration: 170,
                 metadata: ["provider": "On device", "model": "SystemLanguageModel (test fixture)"]),
            span(id: preparationID, parent: rootID,
                 kind: "preparation", title: "Prepare input", offset: 0, duration: 5,
                 metadata: ["estimatedInputTokens": "64"]),
            span(id: generationID, parent: rootID, kind: "generation",
                 title: "Generate response", offset: 5, duration: 105,
                 metadata: ["role": "evaluation", "streaming": "true", "usageSource": "Framework-reported",
                            "inputTokens": "64", "cachedInputTokens": "8", "outputTokens": "12",
                            "reasoningTokens": "0", "firstContentMilliseconds": "22.5"]),
            span(id: "A0000000-0000-0000-0000-000000000004", parent: generationID,
                 kind: "tool", title: "Search fixture records", offset: 15, duration: 30),
            span(id: successRequestID, parent: "A0000000-0000-0000-0000-000000000004",
                 kind: "httpRequest", title: "POST /fixture/search", offset: 15, duration: 30,
                 metadata: ["method": "POST", "endpoint": "http://127.0.0.1:8765/fixture/search",
                            "statusCode": "200", "requestBytes": "26", "responseBytes": "128"]),
            span(id: "A0000000-0000-0000-0000-000000000006", parent: generationID,
                 kind: "tool", title: failedToolTitle, offset: 65, duration: 45,
                 status: "failed", error: "Fixture service unavailable"),
            span(id: failedRequestID, parent: "A0000000-0000-0000-0000-000000000006",
                 kind: "httpRequest", title: "POST /fixture/unavailable", offset: 65, duration: 45,
                 status: "failed", error: "Fixture service unavailable",
                 metadata: ["method": "POST", "endpoint": "http://127.0.0.1:8765/fixture/unavailable",
                            "statusCode": "503", "requestBytes": "26", "responseBytes": "0"]),
            span(id: scoringID, parent: rootID, kind: "scoring",
                 title: "Score response", offset: 110, duration: 60),
            span(id: judgeID, parent: scoringID, kind: "judge", title: "AI judge", offset: 111, duration: 59,
                 metadata: ["usageSource": "Framework-reported", "inputTokens": "96", "cachedInputTokens": "0",
                            "outputTokens": "28", "reasoningTokens": "0"])
        ]]
        return sample
    }

    private static var legacySample: [String: Any] {
        var sample = baseSample(idPrefix: "B", name: "Legacy durations", duration: 95)
        sample["timing"] = [
            "preparationMilliseconds": 5,
            "generationMilliseconds": 85,
            "scoringMilliseconds": 5
        ]
        return sample
    }

    private static var overflowingSample: [String: Any] {
        func identifier(_ index: Int) -> String {
            "E0000000-0000-0000-0000-" + String(format: "%012d", index)
        }
        let root = identifier(1)
        var sample = baseSample(idPrefix: "E", name: "Overflowing native workflow", duration: 880)
        var spans = [
            span(id: root, kind: "sample", title: "Overflowing native workflow", offset: 0, duration: 1_000),
            span(id: identifier(2), parent: root, kind: "preparation", title: "Prepare input", offset: 0, duration: 10)
        ]
        for index in 0..<32 {
            spans.append(span(id: identifier(index + 3), parent: root, kind: "generation",
                title: "Native setup turn \(index + 1)", offset: Double(10 + index * 25), duration: 20,
                metadata: ["role": "conversationSetup"]))
        }
        spans += [
            span(id: identifier(35), parent: root, kind: "generation", title: "Generate response", offset: 810, duration: 70),
            span(id: identifier(36), parent: root, kind: "scoring", title: "Score response", offset: 880, duration: 120),
            span(id: identifier(37), parent: identifier(36), kind: "judge", title: "AI judge", offset: 885, duration: 115),
            span(id: overflowLastSpanID, parent: identifier(37), kind: "generation", title: "Judge attempt 1",
                offset: 890, duration: 110, metadata: ["role": "judge", "judgeAttempt": "1"])
        ]
        sample["workflowTrace"] = ["timingSource": "App-observed monotonic clock", "spans": spans]
        sample["judgeTrace"] = [
            "instructions": "Apply the fixture rubric.", "prompt": judgePrompt, "rawResponse": judgeResponse,
            "attempts": [["prompt": judgePrompt, "rawResponse": judgeResponse]]
        ]
        return sample
    }

    private static var cancelledSample: [String: Any] {
        var sample = baseSample(idPrefix: "C", name: "Cancelled request", duration: 55)
        sample["status"] = "error"
        sample["response"] = ""
        sample["errorCategory"] = "cancelled"
        sample["errorMessage"] = "Fixture request cancelled before receiving a response"
        let root = "C0000000-0000-0000-0000-000000000001"
        let generation = "C0000000-0000-0000-0000-000000000002"
        let tool = "C0000000-0000-0000-0000-000000000003"
        sample["workflowTrace"] = ["timingSource": "App-observed monotonic clock", "spans": [
            span(id: root, kind: "sample", title: "Cancelled request", offset: 0, duration: 55, status: "cancelled"),
            span(id: generation, parent: root, kind: "generation", title: "Generate response",
                 offset: 5, duration: 50, status: "cancelled"),
            span(id: tool, parent: generation, kind: "tool", title: "Cancelled fixture lookup",
                 offset: 10, duration: 45, status: "cancelled"),
            span(id: cancelledRequestID, parent: tool, kind: "httpRequest", title: "POST /fixture/cancelled",
                 offset: 10, duration: 45, status: "cancelled",
                 error: "Fixture request cancelled before receiving a response",
                 metadata: ["method": "POST", "endpoint": "http://127.0.0.1:8765/fixture/cancelled",
                            "requestBytes": "26"])
        ]]
        return sample
    }

    private static func baseSample(idPrefix: String, name: String, duration: Double) -> [String: Any] {
        [
            "id": "\(idPrefix)1000000-0000-0000-0000-000000000001",
            "caseID": "\(idPrefix)2000000-0000-0000-0000-000000000001",
            "caseName": name,
            "repetition": 1,
            "prompt": "Return the fixture response after inspecting the fixture records.",
            "effectivePrompt": effectivePrompt,
            "expected": "Fixture response",
            "response": "Fixture response",
            "status": "passed",
            "durationMilliseconds": duration,
            "usage": ["inputTokens": 64, "cachedInputTokens": 8, "outputTokens": 12, "reasoningTokens": 0]
        ]
    }

    private static func span(
        id: String,
        parent: String? = nil,
        kind: String,
        title: String,
        offset: Double,
        duration: Double,
        status: String = "succeeded",
        error: String? = nil,
        metadata: [String: String] = [:]
    ) -> [String: Any] {
        var value: [String: Any] = [
            "id": id,
            "kind": kind,
            "title": title,
            "startOffsetMilliseconds": offset,
            "durationMilliseconds": duration,
            "status": status,
            "metadata": metadata
        ]
        value["parentID"] = parent
        value["errorMessage"] = error
        return value
    }
}
