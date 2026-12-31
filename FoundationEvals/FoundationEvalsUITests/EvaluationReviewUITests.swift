import Foundation
import CryptoKit
import XCTest

final class EvaluationReviewUITests: XCTestCase {
    /// The overview starts with a short recent list and reveals the remaining saved runs on request.
    @MainActor
    func testOverviewRevealsMoreRecentRuns() throws {
        continueAfterFailure = false
        let storage = try reviewStorage()
        defer { try? FileManager.default.removeItem(at: storage) }
        let directory = storage.appending(path: "Runs")
        let original = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil).first)
        var run = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: original)) as? [String: Any])
        let oldestID = try XCTUnwrap(run["id"] as? String)
        run["suiteVersion"] = "search-target"
        try JSONSerialization.data(withJSONObject: run).write(to: original)
        for index in 2...6 {
            let id = UUID().uuidString
            run["id"] = id
            run["suiteVersion"] = "v\(index)"
            run["startedAt"] = "1970-01-01T00:00:0\(index)Z"
            try JSONSerialization.data(withJSONObject: run).write(to: directory.appending(path: "\(id).json"))
        }
        let app = application(storage: storage)
        launchWorkspace(app)
        defer { app.terminate() }
        assertReviewFixture(in: app)
        let oldest = app.descendants(matching: .any)["Sidebar run \(oldestID)"]
        XCTAssertFalse(oldest.exists)
        let filter = app.textFields["Filter runs"]
        XCTAssertTrue(filter.waitForExistence(timeout: 5))
        filter.click()
        filter.typeText("search-target")
        XCTAssertTrue(oldest.waitForExistence(timeout: 3), "Search must include runs beyond the initial three")
        filter.typeKey("a", modifierFlags: .command)
        filter.typeKey(.delete, modifierFlags: [])
        XCTAssertFalse(oldest.exists)
        let showAll = app.buttons["Sidebar run expansion"]
        XCTAssertTrue(showAll.waitForExistence(timeout: 5))
        showAll.click()
        XCTAssertTrue(oldest.waitForExistence(timeout: 3))
        oldest.click()
        showAll.click()
        XCTAssertTrue(oldest.exists, "The selected run must remain in the sidebar when the list is shortened")
        app.staticTexts["Sidebar overview"].click()
        let showMore = app.buttons["Show more recent runs"]
        XCTAssertTrue(showMore.waitForExistence(timeout: 5))
        let runs = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Review example"))
        let before = runs.count
        // Each transition must retain an accessible button for the reverse action.
        for expanded in [true, false, true, false] {
            let action = expanded ? showMore : app.buttons["Show fewer recent runs"]
            XCTAssertTrue(action.waitForExistence(timeout: 3))
            action.click()
            XCTAssertEqual(runs.count, expanded ? before + 3 : before)
        }
    }

    /// Keeps saved runs collapsible beneath the selected suite in the sidebar.
    @MainActor
    func testSelectedSuiteRunsCanBeCollapsedAndExpanded() throws {
        continueAfterFailure = false
        let storage = try reviewStorage()
        defer { try? FileManager.default.removeItem(at: storage) }
        let runsDirectory = storage.appending(path: "Runs")
        let runURL = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: runsDirectory, includingPropertiesForKeys: nil).first)
        let run = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: runURL)) as? [String: Any])
        let runID = try XCTUnwrap(run["id"] as? String)
        let app = application(storage: storage)
        launchWorkspace(app)
        defer { app.terminate() }
        assertReviewFixture(in: app)

        sidebarDestination("Sidebar overview", in: app).click()
        let suiteRow = app.staticTexts["Review example"].firstMatch
        XCTAssertTrue(suiteRow.waitForExistence(timeout: 5), app.debugDescription)
        suiteRow.click()

        let disclosure = app.outlines.firstMatch.disclosureTriangles.firstMatch
        let runRow = app.descendants(matching: .any)["Sidebar run \(runID)"]
        XCTAssertTrue(disclosure.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(runRow.waitForExistence(timeout: 5), app.debugDescription)

        disclosure.click()
        let runRowHidden = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"),
            object: runRow
        )
        XCTAssertEqual(XCTWaiter.wait(for: [runRowHidden], timeout: 3), .completed, app.debugDescription)

        disclosure.click()
        XCTAssertTrue(runRow.waitForExistence(timeout: 3), app.debugDescription)
    }

    /// Keeps batch dataset actions and advanced settings available after simplifying the default sheet.
    @MainActor
    func testBatchSetupRevealsAdvancedOptionsWithoutLosingValues() throws {
        continueAfterFailure = false
        let storage = try reviewStorage()
        defer { try? FileManager.default.removeItem(at: storage) }
        let app = application(storage: storage)
        launchWorkspace(app)
        defer { app.terminate() }
        assertReviewFixture(in: app)
        sidebarDestination("Sidebar batch runs", in: app).click()
        let importHelp = app.disclosureTriangles["About JSONL imports"]
        XCTAssertTrue(importHelp.waitForExistence(timeout: 5))
        importHelp.click()
        let importDetails = NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "Imports accept JSONL", "Imports accept JSONL")
        XCTAssertTrue(app.staticTexts.matching(importDetails).firstMatch.waitForExistence(timeout: 3))
        importHelp.click()
        app.buttons["Freeze current suite"].click()
        let options = app.menuButtons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "Dataset options ")).firstMatch
        XCTAssertTrue(options.waitForExistence(timeout: 10), app.debugDescription)
        options.click()
        XCTAssertTrue(app.menuItems["Review captured outputs"].exists)
        app.menuItems["Dataset details…"].click()
        XCTAssertTrue(app.sheets.buttons["Done"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.sheets.firstMatch.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Revision")).firstMatch.exists)
        app.sheets.buttons["Done"].click()
        app.buttons["New batch"].firstMatch.click()
        let sheet = app.sheets.firstMatch
        XCTAssertTrue(sheet.textFields["Batch name"].waitForExistence(timeout: 3))
        XCTAssertTrue(sheet.popUpButtons["Batch dataset"].exists)
        XCTAssertTrue(sheet.textFields["Batch minimum pass rate"].exists)
        let advanced = sheet.buttons["Batch advanced options"]
        XCTAssertTrue(advanced.exists)
        XCTAssertFalse(sheet.textFields["Batch request timeout"].exists)
        advanced.click()
        let timeout = sheet.textFields["Batch request timeout"]
        XCTAssertTrue(timeout.waitForExistence(timeout: 3))
        XCTAssertTrue(sheet.textFields["Batch OS filter"].exists)
        XCTAssertTrue(sheet.textFields["Batch cohort minimum pass rate"].exists)
        timeout.click()
        timeout.typeKey("a", modifierFlags: .command)
        timeout.typeText("0")
        advanced.click()
        XCTAssertFalse(sheet.buttons["Create batch"].isEnabled)
        let timeoutError = NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "Request timeout must be", "Request timeout must be")
        XCTAssertTrue(sheet.staticTexts.matching(timeoutError).firstMatch.exists)
        advanced.click()
        timeout.click()
        timeout.typeKey("a", modifierFlags: .command)
        timeout.typeText("90")
        let budget = sheet.textFields["Batch time budget"]
        budget.click()
        budget.typeKey("a", modifierFlags: .command)
        budget.typeText("0")
        advanced.click()
        XCTAssertFalse(sheet.buttons["Create batch"].isEnabled)
        let budgetError = NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "Job time budget must be", "Job time budget must be")
        XCTAssertTrue(sheet.staticTexts.matching(budgetError).firstMatch.exists)
        advanced.click()
        budget.click()
        budget.typeKey("a", modifierFlags: .command)
        budget.typeText("24")
        advanced.click()
        XCTAssertTrue(sheet.buttons["Create batch"].isEnabled)
        advanced.click()
        XCTAssertEqual(timeout.value as? String, "90")
        advanced.click()

        // Storage validates the full name after submission. A rejection must leave the form editable.
        let name = sheet.textFields["Batch name"]
        let oversized = String(repeating: "x", count: 201)
        name.click()
        name.typeKey("a", modifierFlags: .command)
        name.typeText(oversized)
        sheet.buttons["Create batch"].click()
        XCTAssertTrue(sheet.staticTexts["Batch creation error"].waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(name.value as? String, oversized)
        let form = sheet.scrollViews.firstMatch
        reveal(advanced, in: app, scrollView: form)
        XCTAssertTrue(form.frame.contains(advanced.frame) && advanced.isHittable)
        advanced.click()
        XCTAssertTrue(timeout.waitForExistence(timeout: 3))
        XCTAssertEqual(timeout.value as? String, "90")
        advanced.click()

        name.click()
        name.typeKey("a", modifierFlags: .command)
        name.typeText("Recovered batch draft")
        sheet.buttons["Create batch"].click()
        let dismissed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: sheet)
        XCTAssertEqual(XCTWaiter.wait(for: [dismissed], timeout: 10), .completed, app.debugDescription)
        app.radioGroups["Batch workspace"].radioButtons["Jobs"].click()
        XCTAssertTrue(app.staticTexts["Recovered batch draft"].firstMatch.waitForExistence(timeout: 5), app.debugDescription)
        app.buttons["View results"].click()
        XCTAssertTrue(app.buttons["Manage batch"].waitForExistence(timeout: 5))
        app.buttons["Manage batch"].click()
        let manage = app.buttons["Manage batch Recovered batch draft"]
        XCTAssertTrue(manage.waitForExistence(timeout: 5))
        manage.click()
        app.buttons["View report"].click()
        XCTAssertTrue(app.staticTexts["Incomplete evidence"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Approve as baseline…"].isEnabled)
        let capture = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        capture.name = "Incomplete batch report"
        capture.lifetime = .keepAlways
        add(capture)
        app.buttons["Manage batch"].click()
        XCTAssertTrue(app.buttons["Run on this Mac"].waitForExistence(timeout: 5))
    }

    /// Selects a named result cell and preserves its response while toggling report columns at narrow and wide widths.
    @MainActor
    func testRunReportRevealsAdditionalColumns() throws {
        continueAfterFailure = false
        for width in [1_000, 1_180] {
            let storage = try reviewStorage(multipleResults: true)
            defer { try? FileManager.default.removeItem(at: storage) }
            let app = application(storage: storage)
            launchWorkspace(app, windowWidth: width)
            defer { app.terminate() }
            assertReviewFixture(in: app)
            let latest = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Latest run:")).firstMatch
            XCTAssertTrue(latest.waitForExistence(timeout: 5), app.debugDescription)
            latest.click()
            let window = app.windows.firstMatch
            XCTAssertEqual(window.frame.width, CGFloat(width), accuracy: 8, "Exercise both narrow and wide report layouts")
            let more = app.buttons["More columns"]
            XCTAssertTrue(more.waitForExistence(timeout: 5), app.debugDescription)
            let firstRow = app.descendants(matching: .outlineRow).containing(.staticText, identifier: "Meeting date").firstMatch
            firstRow.cells.containing(.staticText, identifier: "Meeting date").firstMatch.click()
            XCTAssertTrue(firstRow.isSelected, app.debugDescription)
            let secondRow = app.descendants(matching: .outlineRow).containing(.staticText, identifier: "Second case").firstMatch
            let caseCell = secondRow.cells.containing(.staticText, identifier: "Second case").firstMatch
            XCTAssertTrue(caseCell.waitForExistence(timeout: 3), app.debugDescription)
            // A row's centre can land on a column divider; target the named case cell instead.
            let hittable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: secondRow)
            XCTAssertEqual(XCTWaiter.wait(for: [hittable], timeout: 3), .completed, app.debugDescription)
            caseCell.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).click()
            let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "selected == true"), object: secondRow)
            XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 3), .completed, app.debugDescription)
            let column = app.buttons["Latency"]
            XCTAssertFalse(column.exists)
            let response = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "Second distinct response", "Second distinct response")).firstMatch
            XCTAssertTrue(response.waitForExistence(timeout: 3), app.debugDescription)
            more.click()
            XCTAssertTrue(column.waitForExistence(timeout: 3), app.debugDescription)
            XCTAssertTrue(secondRow.isSelected)
            XCTAssertTrue(response.exists)
            app.buttons["Fewer columns"].click()
            XCTAssertFalse(column.exists)
            XCTAssertTrue(secondRow.isSelected)
            XCTAssertTrue(response.exists)
            try window.screenshot().pngRepresentation.write(to: UITestStorage.screenshotURL(name: "report-columns-\(width)"))
            app.buttons["Inspect trace"].click()
            let trace = app.popUpButtons["Trace case"]
            XCTAssertTrue(trace.waitForExistence(timeout: 4))
            XCTAssertTrue((trace.value as? String)?.contains("Second case") == true)
            app.radioGroups["Run view"].radioButtons["Report"].click()
            XCTAssertTrue(response.waitForExistence(timeout: 4))
            XCTAssertTrue(secondRow.isSelected)
        }
    }

    /// Removes a deleted-source judge example, collects a replacement through human review, and verifies both changes survive relaunch.
    @MainActor
    func testUnavailableJudgeExampleCanBeRemovedAndReplacedAfterRelaunch() throws {
        let storage = try reviewStorage()
        defer { try? FileManager.default.removeItem(at: storage) }
        let source = try seedUnavailableJudgeExample(in: storage)
        let app = application(storage: storage)
        launchWorkspace(app)
        defer { app.terminate() }
        openReview(app)
        choosePane("Judge checks", app: app)
        let unavailable = app.staticTexts["Source unavailable"]
        XCTAssertTrue(unavailable.waitForExistence(timeout: 5), app.debugDescription)
        let remove = app.buttons["Remove judge example"]
        reveal(remove, in: app)
        let before = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        before.name = "Judge checks unavailable source and removal control"
        before.lifetime = .keepAlways
        add(before)
        remove.click()
        XCTAssertTrue(emptyState("No reviewed judge examples", in: app).waitForExistence(timeout: 3), app.debugDescription)
        let removedState = try currentReviewState(in: storage)
        XCTAssertTrue(try XCTUnwrap(removedState["reviewedJudgeExamples"] as? [[String: Any]]).isEmpty)

        choosePane("Samples", app: app)
        let verdict = app.popUpButtons["Human verdict"]
        reveal(verdict, in: app)
        verdict.click(); app.menuItems["Failed"].click()
        let note = app.textViews["Review note"]
        reveal(note, in: app)
        note.click(); note.typeText("The replacement judge check preserves the human failure.")
        reveal(app.buttons["Save review"], in: app)
        app.buttons["Save review"].click()
        XCTAssertTrue(app.staticTexts["Saved"].waitForExistence(timeout: 3), app.debugDescription)
        let collect = app.menuButtons.matching(NSPredicate(format: "title == %@", "Use as judge check")).firstMatch
        reveal(collect, in: app)
        XCTAssertTrue(collect.isEnabled)
        collect.click()
        let development = app.menuItems["Development"]
        XCTAssertTrue(development.waitForExistence(timeout: 3), app.debugDescription)
        development.click()
        choosePane("Judge checks", app: app)
        XCTAssertTrue(app.staticTexts["Meeting date"].waitForExistence(timeout: 3), app.debugDescription)
        XCTAssertFalse(unavailable.exists)
        let replacementState = try currentReviewState(in: storage)
        let replacements = try XCTUnwrap(replacementState["reviewedJudgeExamples"] as? [[String: Any]])
        XCTAssertEqual(replacements.count, 1)
        let replacement = try XCTUnwrap(replacements.first)
        XCTAssertNotEqual(replacement["id"] as? String, source.orphanID)
        XCTAssertEqual(replacement["sourceRunID"] as? String, source.runID)
        XCTAssertEqual(replacement["partition"] as? String, "development")
        XCTAssertEqual(replacement["expectedStatus"] as? String, "failed")

        app.terminate(); launchWorkspace(app); openReview(app)
        choosePane("Judge checks", app: app)
        XCTAssertTrue(app.staticTexts["Meeting date"].waitForExistence(timeout: 3), app.debugDescription)
        XCTAssertFalse(app.staticTexts["Source unavailable"].exists)
        XCTAssertTrue(app.buttons["Remove judge example"].exists)
        let reloadedState = try currentReviewState(in: storage)
        let reloadedExamples = try XCTUnwrap(reloadedState["reviewedJudgeExamples"] as? [[String: Any]])
        XCTAssertEqual(reloadedExamples.count, 1)
        let reloaded = try XCTUnwrap(reloadedExamples.first)
        XCTAssertEqual(reloaded["id"] as? String, replacement["id"] as? String)
        let recovered = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        recovered.name = "Judge checks replacement persisted after relaunch"
        recovered.lifetime = .keepAlways
        add(recovered)
    }

    @MainActor
    func testBlindReviewPersistsAndPromotesRegression() throws {
        let storage = try reviewStorage()
        defer { try? FileManager.default.removeItem(at: storage) }
        let app = application(storage: storage)
        launchWorkspace(app)
        defer { app.terminate() }
        openReview(app)
        let note = app.textViews["Review note"]
        XCTAssertTrue(note.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.staticTexts["Automated judgment: unscored"].exists)
        reveal(app.popUpButtons["Human verdict"], in: app)
        app.popUpButtons["Human verdict"].click()
        app.menuItems["Failed"].click()
        reveal(note, in: app)
        note.click(); note.typeText("The meeting date is incorrect.")
        reveal(app.textFields["Review tags"], in: app)
        app.textFields["Review tags"].click(); app.textFields["Review tags"].typeText("wrong date")
        reveal(app.buttons["Save review"], in: app)
        app.buttons["Save review"].click()
        XCTAssertTrue(app.staticTexts["Saved"].waitForExistence(timeout: 3))
        app.terminate(); launchWorkspace(app); openReview(app)
        XCTAssertEqual(app.textViews["Review note"].value as? String, "The meeting date is incorrect.")
        reveal(app.buttons["Create regression case"], in: app)
        app.buttons["Create regression case"].click()
        let expected = app.sheets.textViews["Regression expected answer"]
        XCTAssertTrue(expected.waitForExistence(timeout: 3))
        XCTAssertEqual(expected.value as? String, "")
        expected.click(); expected.typeText("Friday")
        app.sheets.buttons["Create case"].click()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Regression: Meeting date")).firstMatch.waitForExistence(timeout: 3), app.debugDescription)
    }

    /// Keeps draft reviews, saving, and pattern navigation usable in a minimum-width workspace.
    @MainActor
    func testDraftNavigationPatternsAndNarrowReviewLayout() throws {
        continueAfterFailure = false
        let storage = try reviewStorage()
        defer { try? FileManager.default.removeItem(at: storage) }
        let app = application(storage: storage)
        launchWorkspace(app, windowWidth: 1_000)
        defer { app.terminate() }
        openReview(app)
        let note = app.textViews["Review note"]
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        reveal(note, in: app)
        note.click(); note.typeText("The meeting date is incorrect.")
        app.radioGroups["Editor page"].radioButtons["Setup"].click()
        app.radioGroups["Editor page"].radioButtons["Review"].click()
        XCTAssertEqual(app.textViews["Review note"].value as? String, "The meeting date is incorrect.")
        reveal(app.popUpButtons["Human verdict"], in: app)
        app.popUpButtons["Human verdict"].click(); app.menuItems["Failed"].click()
        reveal(app.textFields["Review tags"], in: app)
        app.textFields["Review tags"].click(); app.textFields["Review tags"].typeText("wrong date")
        reveal(app.buttons["Save review"], in: app)
        app.buttons["Save review"].click()
        choosePane("Patterns", app: app)
        XCTAssertTrue(app.staticTexts["wrong date"].waitForExistence(timeout: 3), app.debugDescription)
        XCTAssertTrue(app.staticTexts["1 reviewed example · 1 unique case"].exists)
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Meeting date")).firstMatch.click()
        XCTAssertTrue(app.textViews["Review note"].waitForExistence(timeout: 3))
        let reviewFilter = app.popUpButtons["Review filter"]
        XCTAssertEqual(reviewFilter.value as? String, "Human failures", "Pattern navigation must retain the card's human-failure set")
        reviewFilter.click(); app.menuItems["All samples"].click()
        XCTAssertEqual(reviewFilter.value as? String, "All samples", "Reviewers can intentionally broaden the tag view")
        let window = app.windows.firstMatch
        XCTAssertEqual(window.frame.width, 1_000, accuracy: 8, "Exercise the narrow layout")
        XCTAssertTrue(app.radioGroups["Review"].radioButtons["Patterns"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Save review"].exists)
        choosePane("Patterns", app: app)
        XCTAssertTrue(app.staticTexts["wrong date"].waitForExistence(timeout: 3))
        try window.screenshot().pngRepresentation.write(to: UITestStorage.screenshotURL(name: "eval-review-narrow"))
    }

    /// A trace selection opens the saved timeline directly and returning to Review preserves the sample.
    @MainActor
    func testSidebarEvaluationsAndTracesOpenSavedEvidence() throws {
        let storage = try reviewStorage()
        defer { try? FileManager.default.removeItem(at: storage) }
        let app = application(storage: storage)
        launchWorkspace(app)
        defer { app.terminate() }
        openReview(app)
        XCTAssertTrue(app.textViews["Review note"].waitForExistence(timeout: 5))
        sidebarDestination("Sidebar traces", in: app).click()
        XCTAssertTrue(app.staticTexts["Saved traces"].waitForExistence(timeout: 3), app.debugDescription)
        let trace = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "Open saved trace ")).firstMatch
        XCTAssertTrue(trace.waitForExistence(timeout: 3))
        trace.click()
        let workflow = app.radioGroups["Run view"].radioButtons["Workflow trace"]
        XCTAssertTrue(workflow.waitForExistence(timeout: 3), app.debugDescription)
        XCTAssertTrue(app.popUpButtons["Trace case"].waitForExistence(timeout: 3), app.debugDescription)
        XCTAssertTrue((app.popUpButtons["Trace case"].value as? String)?.contains("Meeting date") == true)
        openReview(app)
        XCTAssertTrue(app.textViews["Review note"].waitForExistence(timeout: 3))
        try app.windows.firstMatch.screenshot().pngRepresentation.write(to: UITestStorage.screenshotURL(name: "eval-sidebar"))
    }

    /// The empty trace index leads to Cases, where the user can run the suite. Human review remains reachable separately.
    @MainActor
    func testSidebarDestinationsHandleNoSavedRuns() throws {
        let storage = try UITestStorage.makeDirectory(prefix: "eval-sidebar-empty")
        defer { try? FileManager.default.removeItem(at: storage) }
        let app = application(storage: storage)
        launchWorkspace(app)
        defer { app.terminate() }
        sidebarDestination("Sidebar traces", in: app).click()
        XCTAssertTrue(emptyState("No saved traces yet", in: app).waitForExistence(timeout: 3), app.debugDescription)
        app.buttons["Open suite"].click()
        XCTAssertTrue(app.buttons["Run evaluation"].waitForExistence(timeout: 5), app.debugDescription)
        let cases = app.radioGroups["Editor page"].radioButtons["Cases"]
        XCTAssertTrue(cases.isSelected || (cases.value as? NSNumber)?.intValue == 1
                      || (cases.value as? String) == "1", app.debugDescription)
        openReview(app)
        XCTAssertTrue(emptyState("Choose a saved output", in: app).waitForExistence(timeout: 3))
        app.buttons["Show runs"].click()
        XCTAssertTrue(app.buttons["Check scoring"].waitForExistence(timeout: 3))
        app.buttons["Check scoring"].click()
        XCTAssertTrue(app.buttons["Jump to Model"].waitForExistence(timeout: 5), app.debugDescription)
        app.buttons["Jump to Model"].click()
        app.menuButtons["Jump to advanced setup"].click()
        app.menuItems["Structured output"].click()
        let field = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier == %@ OR label == %@", "Add Field", "Add Field")
        ).firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        XCTAssertTrue(field.isHittable)
        let capture = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        capture.name = "Setup navigation"
        capture.lifetime = .keepAlways
        add(capture)
        for page in ["Setup", "Cases", "Runs"] {
            let tab = app.radioGroups["Editor page"].radioButtons[page]
            if page != "Setup" { tab.click() }
            XCTAssertTrue(tab.isSelected || (tab.value as? NSNumber)?.intValue == 1 || (tab.value as? String) == "1")
            openReview(app)
            XCTAssertTrue(emptyState("Choose a saved output", in: app).waitForExistence(timeout: 3))
            // Show Suite Editor returns through the same .suite route without relying on the suite name.
            try UITestStorage.openSuiteEditor(in: app)
            XCTAssertTrue(tab.isSelected || (tab.value as? NSNumber)?.intValue == 1 || (tab.value as? String) == "1")
        }
        openReview(app)
        app.menuBars.menuBarItems["Evaluation"].click()
        app.menuItems["Add Test Case"].click()
        let name = app.textFields["Case name"]
        XCTAssertTrue(name.waitForExistence(timeout: 4))
        XCTAssertEqual(name.value as? String, "Case 2")
    }

    /// Follow the live controls across the save sheet without requiring a model on the hosted Mac.
    @MainActor
    func testGuideFollowsPromptIntoSuite() async throws {
        continueAfterFailure = false
        let storage = try UITestStorage.makeDirectory(prefix: "first-guide")
        defer { try? FileManager.default.removeItem(at: storage) }
        let app = application(storage: storage)
        app.launchArguments += ["--evaluation-window-height", "700"]
        launchWorkspace(app, windowWidth: 1_000)
        defer { app.terminate() }
        sidebarDestination("Sidebar overview", in: app).click()
        tryPlaygroundAction("Start tutorial", in: app)
        XCTAssertTrue(app.staticTexts["Write a question"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.sheets.count, 0)
        let mode = app.radioButtons["Single prompt"]
        let next = app.buttons["Next"]
        XCTAssertTrue(mode.waitForExistence(timeout: 5) && next.isHittable)
        XCTAssertGreaterThan(next.frame.minY, mode.frame.maxY, "Guidance belongs below the workspace, outside the title bar")
        XCTAssertFalse(app.buttons["Back"].exists)
        let field = app.descendants(matching: .any)["Playground prompt"].firstMatch
        let instructions = app.descendants(matching: .any)["Tutorial directions"].firstMatch
        XCTAssertTrue(instructions.waitForExistence(timeout: 5) && field.isHittable)
        let window = app.windows.firstMatch
        XCTAssertTrue(window.frame.contains(instructions.frame) && window.frame.contains(field.frame))
        XCTAssertLessThanOrEqual(instructions.frame.maxY, field.frame.minY)
        XCTAssertLessThan(field.frame.minY - instructions.frame.maxY, 50)
        XCTAssertTrue(app.buttons["Try a prompt"].isHittable)
        try await captureTutorial("First prompt", in: app)
        tryPlaygroundAction("Hide instructions", in: app)
        XCTAssertTrue(app.buttons["Show instructions"].waitForExistence(timeout: 5))
        XCTAssertTrue(next.isHittable)
        tryPlaygroundAction("Show instructions", in: app)
        tryPlaygroundAction("Try a prompt", in: app)
        XCTAssertTrue((field.value as? String)?.contains("Paris") == true)
        try await captureTutorial("Prompt ready", in: app)
        tryPlaygroundAction("Next", in: app)
        XCTAssertTrue(app.buttons["Back"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Run prompt"].isHittable)
        try await captureTutorial("Run prompt directions", in: app)
        tryPlaygroundAction("Next", in: app)
        tryPlaygroundAction("Turn into a test", in: app)
        XCTAssertTrue(app.buttons["Create test"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Enter Paris in Verified answer, then click Create test."].waitForExistence(timeout: 5))
        try await captureTutorial("Verified answer directions", in: app)
        app.buttons["Create test"].click()
        XCTAssertTrue(app.staticTexts["Run the saved case"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.textViews["Case prompt"].waitForExistence(timeout: 5))
        try await captureTutorial("Saved case", in: app)
        for control in ["Pause tutorial", "Tutorials"] {
            let button = app.buttons[control]
            XCTAssertTrue(button.isHittable && window.frame.contains(button.frame),
                          "Saving should keep \(control) inside the window")
        }
        tryPlaygroundAction("Pause tutorial", in: app)
        tryPlaygroundAction("Tutorials", in: app)
        let search = app.textFields["Search tutorials"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.click()
        search.typeText("direct action")
        XCTAssertTrue(app.buttons["Start Call a Mac App Intent with JSON"].waitForExistence(timeout: 5))
        try await captureTutorial("Search guides", in: app)
        tryPlaygroundAction("Resume tutorial", in: app)
        XCTAssertTrue(app.staticTexts["Run the saved case"].waitForExistence(timeout: 5))
    }

    /// The guide and the current field must scroll into view past earlier turns on entry and resume.
    @MainActor
    func testGuideResumesBesideExistingPrompt() async throws {
        continueAfterFailure = false
        let storage = try UITestStorage.makeDirectory(prefix: "resume-prompt")
        defer { try? FileManager.default.removeItem(at: storage) }
        let app = application(storage: storage)
        app.launchArguments += ["--evaluation-window-height", "700"]
        launchWorkspace(app, windowWidth: 1_000)
        defer { app.terminate() }
        sidebarDestination("Sidebar playground", in: app).click()
        for _ in 0..<6 {
            tryPlaygroundAction("Try a prompt", in: app)
            tryPlaygroundAction("Add turn", in: app)
        }
        tryPlaygroundAction("Try a prompt", in: app)
        let field = app.descendants(matching: .any)["Playground prompt"].firstMatch
        let instructions = app.descendants(matching: .any)["Tutorial directions"].firstMatch
        for action in ["Start tutorial", "Resume tutorial"] {
            sidebarDestination("Sidebar overview", in: app).click()
            tryPlaygroundAction(action, in: app)
            XCTAssertTrue(instructions.waitForExistence(timeout: 5))
            try await captureTutorial(action + " with earlier turns", in: app)
            XCTAssertTrue(field.isHittable && app.buttons["Next"].isHittable)
            XCTAssertTrue(app.windows.firstMatch.frame.contains(instructions.frame))
            XCTAssertTrue((field.value as? String)?.contains("Paris") == true)
            if action == "Start tutorial" { tryPlaygroundAction("Pause tutorial", in: app) }
        }
        tryPlaygroundAction("Next", in: app)
        XCTAssertTrue(app.buttons["Back"].waitForExistence(timeout: 5))
        try await captureTutorial("Run after earlier turns", in: app)
        XCTAssertTrue(app.buttons["Run prompt"].isHittable && app.buttons["Pause tutorial"].isHittable)
    }

    /// Exercise the real debugger switch, workspace picker and held-out comparison without a tutorial sheet.
    @MainActor
    func testWalkthroughResumesAtTheChangedInput() async throws {
        continueAfterFailure = false
        let storage = try UITestStorage.makeDirectory(prefix: "tutorial")
        defer { try? FileManager.default.removeItem(at: storage) }
        let app = application(storage: storage)
        launchWorkspace(app)
        defer { app.terminate() }
        sidebarDestination("Sidebar playground", in: app).click()
        tryPlaygroundAction("Try a prompt", in: app)
        let draft = app.descendants(matching: .any)["Playground prompt"].firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 5))
        let original = try XCTUnwrap(draft.value as? String)
        XCTAssertTrue(original.contains("Lyon"))
        let overview = sidebarDestination("Sidebar overview", in: app)
        overview.click()
        let recorded = app.buttons["Recorded example"]
        XCTAssertTrue(recorded.waitForExistence(timeout: 5) && recorded.isHittable)
        tryPlaygroundAction("Recorded example", in: app)
        let edit = app.descendants(matching: .any)["Debugger reduced edit"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        XCTAssertEqual(app.sheets.count, 0)
        XCTAssertTrue(app.radioButtons["Input debugger"].exists)
        try await captureTutorial("1 Add R", in: app)
        edit.click()
        XCTAssertTrue(recordedReply("12.40", in: app).waitForExistence(timeout: 5))
        try await captureTutorial("2 Compare prompts", in: app)
        tryPlaygroundAction("Pause tutorial", in: app)
        overview.click()
        tryPlaygroundAction("Resume example", in: app)
        XCTAssertTrue(recordedReply("12.40", in: app).waitForExistence(timeout: 5))
        app.radioButtons["Compare prompts"].click()
        let heldOut = app.radioButtons["Postage"]
        XCTAssertTrue(heldOut.waitForExistence(timeout: 5))
        XCTAssertTrue(recordedReply("$12.40", in: app).exists)
        try await captureTutorial("3 Postage", in: app)
        heldOut.click()
        XCTAssertTrue(recordedReply("$6.85", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(recordedReply("6.85", in: app).exists)
        XCTAssertEqual(app.sheets.count, 0)
        XCTAssertTrue(app.buttons["Try my own prompt"].exists)
        try await captureTutorial("4 Done", in: app)
        tryPlaygroundAction("Done", in: app)
        XCTAssertTrue(app.buttons["Done"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(draft.waitForExistence(timeout: 5))
        XCTAssertEqual(draft.value as? String, original)
        overview.click()
        XCTAssertTrue(app.buttons["Start tutorial"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Recorded example"].exists)
        XCTAssertFalse(app.buttons["Resume example"].exists)
        XCTAssertFalse(app.buttons["Resume tutorial"].exists)
    }

    /// Match selectable replies by their complete value across native text roles.
    @MainActor
    private func recordedReply(_ text: String, in app: XCUIApplication) -> XCUIElement {
        app.windows.firstMatch.descendants(matching: .any)
            .matching(NSPredicate(format: "value == %@ OR label == %@", text, text)).firstMatch
    }

    /// Keep an image of the main window with its sidebar and the actual highlighted control.
    @MainActor
    private func captureTutorial(_ name: String, in app: XCUIApplication) async throws {
        // Capture the settled target after the 480 ms movement, before the idle nudge.
        try await Task.sleep(for: .milliseconds(650))
        let preview = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        preview.name = "Tutorial · " + name
        preview.lifetime = .keepAlways
        add(preview)
    }

    /// Exercise the Overview routes and inspect a recorded edit without starting a live model or Siri.
    @MainActor
    func testOverviewRoutesAndRecordedEdits() throws {
        continueAfterFailure = false
        let storage = try UITestStorage.makeDirectory(prefix: "playground-routes")
        defer { try? FileManager.default.removeItem(at: storage) }
        let app = application(storage: storage)
        launchWorkspace(app, windowWidth: 1_180)
        defer { app.terminate() }
        sidebarDestination("Sidebar overview", in: app).click()
        openOverviewTool("Compare prompts", in: app)
        XCTAssertTrue(app.buttons["Run 6 requests"].waitForExistence(timeout: 5))
        sidebarDestination("Sidebar overview", in: app).click()
        openOverviewTool("Debug input", in: app)
        XCTAssertTrue(app.staticTexts["Reduced input"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Pause tutorial"].exists)
        let edit = app.descendants(matching: .any)["Debugger reduced edit"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        edit.click()
        XCTAssertTrue(app.staticTexts["Input 1 of 8"].waitForExistence(timeout: 5))
        let subject = app.descendants(matching: .any)["Debugger edit 1"].firstMatch
        XCTAssertTrue(subject.waitForExistence(timeout: 5))
        subject.click()
        XCTAssertTrue(app.staticTexts["Input 2 of 8"].waitForExistence(timeout: 5))
        tryPlaygroundAction("Edit inputs", in: app)
        XCTAssertTrue(app.buttons["Show results"].waitForExistence(timeout: 5))
        tryPlaygroundAction("Show results", in: app)
        XCTAssertTrue(app.staticTexts["Input 2 of 8"].waitForExistence(timeout: 5))
        sidebarDestination("Sidebar overview", in: app).click()
        openOverviewTool("Test Siri", in: app)
        // Fresh storage has no app catalog. Siri Studio must start at the app chooser.
        XCTAssertTrue(app.staticTexts["siri-guide-progress"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["mac-intent-choose-app"].exists)
        XCTAssertTrue(app.buttons["siri-studio-back-to-direct-action"].exists)
        XCTAssertFalse(app.radioGroups["Siri Studio page"].exists)
    }

    /// A second JSON sample requires confirmation before it replaces the existing output fields.
    @MainActor
    func testPlaygroundJSONReplacement() throws {
        continueAfterFailure = false
        let storage = try UITestStorage.makeDirectory(prefix: "sample-json")
        defer { try? FileManager.default.removeItem(at: storage) }
        let app = application(storage: storage)
        launchWorkspace(app)
        defer { app.terminate() }
        sidebarDestination("Sidebar playground", in: app).click()
        for title in ["Start from JSON", "Use sample receipt", "Copy @Generable", "Use fields",
                      "Start from JSON…", "Use sample receipt", "Replace fields…"] {
            tryPlaygroundAction(title, in: app)
            if title == "Copy @Generable" {
                XCTAssertTrue(app.buttons["Copied"].waitForExistence(timeout: 5))
            }
        }
        tryPlaygroundAction("Replace schema", in: app)
        XCTAssertTrue(app.buttons["Use sample receipt"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Start from JSON…"].exists)
    }

    /// Wait for the new page or sheet before activating its named action.
    @MainActor
    private func tryPlaygroundAction(_ title: String, in app: XCUIApplication) {
        let button = app.windows.firstMatch.buttons[title]
        XCTAssertTrue(button.waitForExistence(timeout: 5), "Missing Playground action: \(title)")
        button.click()
    }

    /// A correction must identify one repetition and keep the calibration set unchanged by default.
    @MainActor func testCorrectionTargetsOneOfTwoRepeatedReplies() throws {
        continueAfterFailure = false
        let storage = try reviewStorage()
        defer { try? FileManager.default.removeItem(at: storage) }
        let source = try seedUnavailableJudgeExample(in: storage)
        let url = storage.appending(path: "Runs/\(source.runID).json")
        var run = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        var results = try XCTUnwrap(run["results"] as? [[String: Any]])
        var second = try XCTUnwrap(results.first)
        let sampleID = UUID().uuidString
        second["id"] = sampleID
        second["repetition"] = 2
        second["response"] = "Second meeting reply"
        results.append(second)
        run["results"] = results
        run["repetitions"] = 2
        run["plannedSampleCount"] = 2
        var assessments = try XCTUnwrap(run["assessments"] as? [[String: Any]])
        var scores = try XCTUnwrap(assessments[0]["samples"] as? [[String: Any]])
        var score = try XCTUnwrap(scores.first)
        score["id"] = UUID().uuidString
        score["sampleID"] = sampleID
        score["status"] = "passed"
        score["score"] = 4
        scores.append(score)
        assessments[0]["samples"] = scores
        run["assessments"] = assessments
        try JSONSerialization.data(withJSONObject: run).write(to: url, options: .atomic)

        let app = application(storage: storage)
        launchWorkspace(app, windowWidth: 1_000)
        defer { app.terminate() }
        assertReviewFixture(in: app)
        let latest = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Latest run:")).firstMatch
        XCTAssertTrue(latest.waitForExistence(timeout: 5))
        latest.click()
        let jump = app.buttons["Jump to release checks"]
        XCTAssertTrue(jump.waitForExistence(timeout: 5))
        jump.click()
        let menu = app.descendants(matching: .any)["Correct a judgment"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.click()
        let item = app.menuItems["2. Meeting date · Reply 2"]
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        item.click()
        XCTAssertTrue(app.sheets.staticTexts["Second meeting reply"].waitForExistence(timeout: 5))
        let reason = app.sheets.textViews["Correction reason"]
        reason.click()
        reason.typeText("Only the second reply.")
        app.sheets.buttons["Save correction"].click()
        XCTAssertTrue(reason.waitForNonExistence(timeout: 5))
        let state = try currentReviewState(in: storage)
        let corrections = try XCTUnwrap(state["humanCorrections"] as? [[String: Any]])
        XCTAssertEqual(corrections.count, 1)
        XCTAssertEqual(corrections.first?["sampleID"] as? String, sampleID)
        XCTAssertEqual((state["reviewedJudgeExamples"] as? [[String: Any]])?.count, 1)
        app.terminate()
        launchWorkspace(app)
        assertReviewFixture(in: app)
        XCTAssertTrue(latest.waitForExistence(timeout: 5))
        latest.click()
        let title = "Review 1 disputed pass"
        let warning = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier == %@ AND (label == %@ OR value == %@)", "Evaluation result headline", title, title
        )).firstMatch
        XCTAssertTrue(warning.waitForExistence(timeout: 5))
        let corrected = app.radioButtons["Corrected"]
        XCTAssertTrue(corrected.waitForExistence(timeout: 5))
        let search = app.textFields["Search results"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        XCTAssertTrue(app.scrollViews["Run report scroll"].frame.contains(search.frame))
        let firstReply = app.staticTexts["Reply 1 · Meeting date"]
        let secondReply = app.staticTexts["Reply 2 · Meeting date"]
        XCTAssertTrue(firstReply.waitForExistence(timeout: 5))
        XCTAssertTrue(secondReply.waitForExistence(timeout: 5))
        corrected.click()
        XCTAssertTrue(firstReply.waitForNonExistence(timeout: 5))
        XCTAssertTrue(secondReply.exists)
        XCTAssertTrue(app.staticTexts["Only the second reply."].waitForExistence(timeout: 5))
        app.buttons["Approve as baseline"].click()
        let confirmation = app.sheets.firstMatch
        XCTAssertTrue(confirmation.buttons["Use as baseline"].waitForExistence(timeout: 5))
        let message = "Release checks still use the automated scores."
        let warningText = confirmation.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", message, message))
        XCTAssertTrue(warningText.firstMatch.waitForExistence(timeout: 5))
        confirmation.buttons["Cancel"].click()
        XCTAssertTrue(confirmation.waitForNonExistence(timeout: 5))
    }

    /// The Tools menu remains available before and after the first saved run.
    @MainActor private func openOverviewTool(_ action: String, in app: XCUIApplication) {
        let menu = app.descendants(matching: .any)["Overview tools"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 5) && menu.isHittable)
        menu.click()
        let item = app.menuItems[action]
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        item.click()
    }

    /// First use must present Overview without a shortcut, menu selection or other request to open a window.
    @MainActor func testFirstLaunchPresentsOverview() throws {
        continueAfterFailure = false
        let storage = try UITestStorage.makeDirectory(prefix: "first-window")
        defer { try? FileManager.default.removeItem(at: storage) }
        let app = application(storage: storage)
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 10), app.debugDescription)
        let window = app.windows.firstMatch
        XCTAssertTrue(window.buttons["Use an example"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(app.windows.count, 1, app.debugDescription)
        XCTAssertTrue(window.buttons["Use an example"].isHittable)
        XCTAssertTrue(window.textFields["Check Prompt"].exists)
        XCTAssertTrue(window.textFields["Check Expected answer"].exists)
        let run = window.buttons["Run 3 checks"]
        XCTAssertTrue(run.exists && !run.isEnabled && window.frame.contains(run.frame))
        XCTAssertTrue(FileManager.default.fileExists(atPath: storage.appending(path: "workspace-v1.json").path))
    }

    /// Use a synthetic fixture without a local model. Neither the check nor the catalog runs the selected suite.
    @MainActor func testOverviewCheckExportsAndSavesWithoutRunning() throws {
        continueAfterFailure = false
        let storage = try UITestStorage.makeDirectory(prefix: "prompt-check")
        defer { try? FileManager.default.removeItem(at: storage) }
        let app = application(storage: storage)
        app.launchArguments += ["--evaluation-window-height", "700"]
        launchWorkspace(app, windowWidth: 1_000)
        defer { app.terminate() }
        let overview = sidebarDestination("Sidebar overview", in: app)
        overview.click()
        let run = app.buttons["Run 3 checks"]
        XCTAssertTrue(run.waitForExistence(timeout: 5) && !run.isEnabled)
        XCTAssertTrue(app.windows.firstMatch.frame.contains(run.frame))
        tryPlaygroundAction("Use an example", in: app)
        tryPlaygroundAction("Swift test", in: app)
        XCTAssertTrue(app.buttons["Copy Swift test"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Save Swift file…"].isEnabled)
        app.buttons["Done"].click()
        for action in ["Overview", "Tutorials"] {
            if action == "Tutorials" { tryPlaygroundAction(action, in: app) }
            app.menuBars.menuBarItems["Evaluation"].click()
            XCTAssertFalse(app.menuItems["Run Evaluation"].isEnabled)
            app.typeKey(.escape, modifierFlags: [])
        }
        tryPlaygroundAction("Return to work", in: app)
        tryPlaygroundAction("Save as suite…", in: app)
        let name = app.sheets.textFields["Suite name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.click()
        name.typeText("Destination")
        app.sheets.buttons["Create suite"].click()
        let expected = app.textViews["Scoring expected text"]
        XCTAssertTrue(expected.waitForExistence(timeout: 5))
        XCTAssertEqual(expected.value as? String, "Paris")
        XCTAssertFalse(app.buttons["Export Run as JSON"].exists)
    }

    /// First-use shortcuts should open the source picker page without invoking a model or a build.
    @MainActor
    func testProjectDiscoveryFromOverview() throws {
        let storage = try UITestStorage.makeDirectory(prefix: "discovery")
        defer { try? FileManager.default.removeItem(at: storage) }
        let app = application(storage: storage)
        launchWorkspace(app, windowWidth: 1_000)
        defer { app.terminate() }
        sidebarDestination("Sidebar overview", in: app).click()
        openOverviewTool("Inspect a project", in: app)
        XCTAssertTrue(app.buttons["Choose project or folder"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Run evaluation"].exists)
    }

    /// A Playground prompt survives navigation and creates a distinct editable case without model access.
    @MainActor
    func testPlaygroundCreatesEditableSuite() throws {
        continueAfterFailure = false
        let storage = try UITestStorage.makeDirectory(prefix: "playground")
        defer { try? FileManager.default.removeItem(at: storage) }
        let app = application(storage: storage)
        launchWorkspace(app, windowWidth: 1_000)
        defer { app.terminate() }
        sidebarDestination("Sidebar playground", in: app).click()
        let example = app.buttons["Try a prompt"]
        XCTAssertTrue(example.waitForExistence(timeout: 5))
        app.menuBars.menuBarItems["Evaluation"].click()
        XCTAssertFalse(app.menuItems["Run Evaluation"].isEnabled)
        app.typeKey(.escape, modifierFlags: [])
        example.click()
        sidebarDestination("Sidebar overview", in: app).click()
        sidebarDestination("Sidebar playground", in: app).click()
        let convert = app.buttons["Turn into a test"]
        XCTAssertTrue(convert.waitForExistence(timeout: 5) && convert.isEnabled)
        let preview = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        preview.name = "Playground"
        preview.lifetime = .keepAlways
        add(preview)
        convert.click()
        let save = app.buttons["Create test"]
        XCTAssertTrue(save.waitForExistence(timeout: 5) && save.isEnabled)
        save.click()
        let prompt = app.textViews["Case prompt"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))
        XCTAssertTrue((prompt.value as? String)?.contains("Lyon") == true)
        XCTAssertFalse(app.buttons["Export Run as JSON"].exists)
    }

    /// Opening the example shows one check with an editable expected answer and leaves execution to the user.
    @MainActor
    func testOverviewCreatesAnEditableFirstCheckWithoutRunningIt() throws {
        continueAfterFailure = false
        let storage = try UITestStorage.makeDirectory(prefix: "first-check")
        defer { try? FileManager.default.removeItem(at: storage) }
        let app = application(storage: storage)
        app.launchArguments += ["--evaluation-window-height", "700"]
        launchWorkspace(app, windowWidth: 1_000)
        defer { app.terminate() }
        sidebarDestination("Sidebar overview", in: app).click()
        openOverviewTool("Delivery example", in: app)
        let example = app.buttons["Create example suite"]
        XCTAssertTrue(example.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(example.isHittable)
        let previewPrompt = app.staticTexts["Example Prompt"]
        let previewAnswer = app.staticTexts["Example Expected answer"]
        XCTAssertTrue(previewPrompt.isHittable && previewAnswer.isHittable)
        let promptText = (previewPrompt.value as? String) ?? previewPrompt.label
        let expectedText = (previewAnswer.value as? String) ?? previewAnswer.label
        XCTAssertEqual(expectedText, "Paris")
        XCTAssertTrue(promptText.contains("Lyon"))
        app.buttons["Try the correction"].click()
        XCTAssertTrue(app.staticTexts["Paris · Passed"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Lyon · Failed"].exists)
        let preview = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        preview.name = "First check preview"
        preview.lifetime = .keepAlways
        add(preview)
        example.click()
        let expected = app.textViews["Scoring expected text"]
        XCTAssertTrue(expected.waitForExistence(timeout: 5), app.debugDescription)
        let prompt = app.textViews["Case prompt"]
        XCTAssertEqual(prompt.value as? String, promptText)
        XCTAssertEqual(expected.value as? String, expectedText)
        XCTAssertTrue(prompt.isHittable && expected.isHittable)
        XCTAssertTrue(app.buttons["Add Case"].isHittable)
        let editor = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        editor.name = "First check editor"
        editor.lifetime = .keepAlways
        add(editor)
        XCTAssertTrue(app.buttons["Run evaluation"].exists, app.debugDescription)
        XCTAssertFalse(app.descendants(matching: .any)["Workspace status"].exists)
    }

    /// Opens the workspace and waits for the app to apply an optional isolated test window size.
    @MainActor private func launchWorkspace(_ app: XCUIApplication, windowWidth: Int? = nil) {
        if let windowWidth {
            app.launchArguments += ["--evaluation-window-width", String(windowWidth)]
        }
        app.launch()
        // Navigate explicitly to the editor for review tests. First launch has its own test.
        app.activate()
        app.menuBars.menuBarItems["Evaluation"].click()
        app.menuItems["Show Suite Editor"].click()
        app.activate()
        let window = app.windows.firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 5),
                      "The editor command must present the main window")
        if let windowWidth {
            let sized = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                abs(window.frame.width - CGFloat(windowWidth)) <= 8
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [sized], timeout: 5), .completed,
                           "Expected a \(windowWidth)-point verification window, found \(window.frame.width) points")
        }
    }

    /// Stops a fixture test before mutation if macOS launched it with the wrong workspace.
    @MainActor private func assertReviewFixture(in app: XCUIApplication) {
        let name = app.textFields["Suite name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        XCTAssertEqual(name.value as? String, "Review example", "UI tests must use the isolated review fixture")
    }

    /// Opens a review pane through the visible segmented, menu, or sidebar navigation.
    @MainActor private func choosePane(_ title: String, app: XCUIApplication) {
        let picker = app.popUpButtons["Review"]
        let segment = app.radioGroups["Review"].radioButtons[title]
        if segment.exists {
            reveal(segment, in: app)
            segment.click()
        } else if picker.exists {
            reveal(picker, in: app)
            picker.click(); app.menuItems[title].click()
        } else {
            reveal(app.buttons[title], in: app)
            app.buttons[title].click()
        }
    }

    @MainActor private func sidebarDestination(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.staticTexts[identifier]
    }

    @MainActor private func openReview(_ app: XCUIApplication) {
        let destination = sidebarDestination("Sidebar evaluations", in: app)
        XCTAssertTrue(destination.waitForExistence(timeout: 5), app.debugDescription)
        destination.click()
        assertReviewSelected(in: app)
    }

    @MainActor private func assertReviewSelected(in app: XCUIApplication) {
        let review = app.radioGroups["Editor page"].radioButtons["Review"]
        XCTAssertTrue(review.waitForExistence(timeout: 5), app.debugDescription)
        // Native segmented controls expose numeric AX values on the hosted Mac.
        XCTAssertTrue(review.isSelected || (review.value as? NSNumber)?.intValue == 1
                      || (review.value as? String) == "1", "The Review editor page must be selected")
    }

    @MainActor private func emptyState(_ title: String, in app: XCUIApplication) -> XCUIElement {
        // The empty-state title and explanation share one combined AX static text.
        app.staticTexts.matching(NSPredicate(format: "value BEGINSWITH %@", title)).firstMatch
    }

    /// Scrolls the suite editor or the supplied batch form until the control is visible and hittable.
    @MainActor private func reveal(_ element: XCUIElement, in app: XCUIApplication, scrollView: XCUIElement? = nil) {
        XCTAssertTrue(element.waitForExistence(timeout: 5), app.debugDescription)
        let page = scrollView ?? app.scrollViews["Suite editor scroll"]
        XCTAssertTrue(page.exists)
        // Avoid nested controls in the editor and the vertical scrollbar on the batch form.
        let padding = CGVector(dx: scrollView == nil ? 0.98 : 0.03, dy: 0.5)
        let initialFrame = element.frame
        for _ in 0..<16 {
            let viewport = page.frame.intersection(app.windows.firstMatch.frame).insetBy(dx: 0, dy: 12)
            let target = element.frame
            if element.isHittable && viewport.contains(target) { return }
            let delta: CGFloat = target.minY < viewport.minY ? 180 : -180
            page.coordinate(withNormalizedOffset: padding).scroll(byDeltaX: 0, deltaY: delta)
        }
        XCTAssertTrue(element.isHittable && page.frame.intersection(app.windows.firstMatch.frame).contains(element.frame),
                      "The review control must be visible inside its scroll view: \(element); initial: \(initialFrame), final: \(element.frame), page: \(page.frame)")
    }

    /// Prepares an isolated review workspace with automatic update checks off.
    @MainActor private func application(storage: URL) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = UITestStorage.launchArguments(for: storage) + [
            "-SUEnableAutomaticChecks", "NO", "-SUAutomaticallyUpdate", "NO"
        ]
        return app
    }

    /// Adds a matching synthetic assessment to the bundled single-case run and a held-out example whose source run was deleted.
    private func seedUnavailableJudgeExample(in storage: URL) throws -> (orphanID: String, runID: String) {
        let suite = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: storage.appending(path: "suite.json"))) as? [String: Any])
        let runs = storage.appending(path: "Runs")
        let runURL = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: runs, includingPropertiesForKeys: nil).first { $0.pathExtension == "json" })
        var run = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: runURL)) as? [String: Any])
        let runID = try XCTUnwrap(run["id"] as? String)
        let samples = try XCTUnwrap(run["results"] as? [[String: Any]])
        XCTAssertEqual(samples.count, 1)
        let sample = try XCTUnwrap(samples.first)
        let sampleID = try XCTUnwrap(sample["id"] as? String)
        let cases = try XCTUnwrap(run["plannedCases"] as? [[String: Any]])
        XCTAssertEqual(cases.count, 1)
        let evaluationCase = try XCTUnwrap(cases.first)
        let conversation = try XCTUnwrap(evaluationCase["conversation"] as? [String: Any])
        XCTAssertEqual(conversation["historyPolicy"] as? String, "keepAll")
        XCTAssertTrue(try XCTUnwrap(conversation["setupTurns"] as? [[String: Any]]).isEmpty)
        let scoringCase: [String: Any] = [
            "id": try XCTUnwrap(evaluationCase["id"]), "prompt": try XCTUnwrap(evaluationCase["prompt"]),
            "expected": try XCTUnwrap(evaluationCase["expected"]), "fieldAssertions": [],
            "conversation": ["setupPrompts": [], "historyPolicy": "keepAll",
                             "modelHistoryProjection": ["policy": "keepAll", "retainedTurnCount": 2]]
        ]
        let casesDigest = SHA256.hash(data: try JSONSerialization.data(withJSONObject: [scoringCase], options: .sortedKeys))
            .map { String(format: "%02x", $0) }.joined()
        let promptVersion = "rubric-v14-document-candidate-quotes"
        let assessmentID = UUID().uuidString
        let judge: [String: Any] = ["mode": "sameModel", "connectionName": "Synthetic UI judge",
                                  "requestedModelID": "fixture", "reportedModelID": "fixture", "providerOrder": []]
        let criteria = try XCTUnwrap(suite["criteria"] as? String)
        run["assessments"] = [[
            "id": assessmentID, "runID": runID, "createdAt": "2026-10-28T00:00:00Z", "origin": "initialRun",
            "judge": judge, "observedJudgeIdentities": [judge], "promptVersion": promptVersion,
            "rubric": criteria, "passingScore": 3,
            "samples": [["id": UUID().uuidString, "sampleID": sampleID, "status": "failed", "score": 1,
                         "rationale": "Synthetic saved judgment", "durationMilliseconds": 0]],
            "durationMilliseconds": 0, "cost": ["availability": "known", "usd": 0, "explanation": "Synthetic fixture"],
            "scoringContract": ["scoringMode": "modelJudge", "rubricCriteria": criteria.split(separator: "\n").map(String.init),
                                "judgePromptVersion": promptVersion, "judgePassingScore": 3, "casesDigest": casesDigest],
            "subjectEvidenceDigest": try XCTUnwrap((run["subjectEvidence"] as? [String: Any])?["digest"])
        ]]
        run["selectedAssessmentID"] = assessmentID
        try JSONSerialization.data(withJSONObject: run).write(to: runURL, options: .atomic)
        let orphanID = UUID().uuidString
        let state: [String: Any] = ["baselineApprovals": [], "humanCorrections": [], "experiments": [],
            "reviewedJudgeExamples": [["id": orphanID, "partition": "test", "sourceRunID": UUID().uuidString,
                "sourceAssessmentID": UUID().uuidString, "sampleID": UUID().uuidString, "expectedStatus": "failed",
                "reason": "Deleted calibration source", "createdAt": "2026-10-28T00:00:00Z"]]]
        try JSONSerialization.data(withJSONObject: state).write(to: storage.appending(path: "state.json"), options: .atomic)
        return (orphanID, runID)
    }

    /// Reads the selected suite's migrated local state so UI mutations must be durable before the test continues.
    private func currentReviewState(in storage: URL) throws -> [String: Any] {
        let catalog = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: storage.appending(path: "workspace-v1.json"))) as? [String: Any])
        let projectID = try XCTUnwrap(catalog["selectedProjectID"] as? String)
        let projects = try XCTUnwrap(catalog["projects"] as? [[String: Any]])
        let project = try XCTUnwrap(projects.first { $0["id"] as? String == projectID })
        let suiteID = try XCTUnwrap(project["selectedSuiteID"] as? String)
        let stateURL = storage.appending(path: "Projects/\(projectID)/Suites/\(suiteID)/state.json")
        return try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: stateURL)) as? [String: Any])
    }

    /// Copies the bundled generic source run into isolated legacy storage for automatic workspace migration.
    /// Creates isolated review evidence and optionally adds a second result for selection tests.
    private func reviewStorage(multipleResults: Bool = false) throws -> URL {
        let storage = try UITestStorage.makeDirectory(prefix: "eval-review")
        let fixtureURL = try XCTUnwrap(
            Bundle(for: Self.self).url(forResource: "review-fixture", withExtension: "json"),
            "The UI test bundle must include its generic review-fixture.json resource."
        )
        let fixture = try JSONSerialization.jsonObject(with: Data(contentsOf: fixtureURL)) as! [String: Any]
        let suite = fixture["suite"] as! [String: Any]
        var run = fixture["run"] as! [String: Any]
        if multipleResults {
            var results = run["results"] as! [[String: Any]]
            var cases = run["plannedCases"] as! [[String: Any]]
            let caseID = UUID().uuidString
            var second = results[0]
            second["id"] = UUID().uuidString
            second["caseID"] = caseID
            second["caseName"] = "Second case"
            second["response"] = "Second distinct response"
            results.append(second)
            var planned = cases[0]
            planned["id"] = caseID
            planned["name"] = "Second case"
            cases.append(planned)
            run["results"] = results
            run["plannedCases"] = cases
        }
        try JSONSerialization.data(withJSONObject: suite).write(to: storage.appending(path: "suite.json"))
        let runs = storage.appending(path: "Runs")
        try FileManager.default.createDirectory(at: runs, withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: run).write(to: runs.appending(path: "\(run["id"] as! String).json"))
        return storage
    }
}

extension EvaluationReviewUITests {
    /// Runs an isolated Debug presentation with synthetic data and no provider requests.
    @MainActor
    private func withReviewFixture(_ scenario: String, check: (XCUIApplication) throws -> Void) throws {
        continueAfterFailure = false
        let storage = try UITestStorage.makeDirectory(prefix: "review-controls")
        defer { try? FileManager.default.removeItem(at: storage) }
        let app = XCUIApplication()
        app.launchArguments += UITestStorage.launchArguments(for: storage)
        app.launchEnvironment["INTENTS_REVIEW_FIXTURE"] = scenario
        app.launch()
        defer { app.terminate() }
        try check(app)
    }

    /// Filter a two-pair report and inspect the clipboard and the bytes handed to the save panel.
    @MainActor
    func testComparisonResultActions() throws {
        try withReviewFixture("comparison") { app in
            let picker = app.popUpButtons["Comparison filter"]
            XCTAssertTrue(picker.waitForExistence(timeout: 5))
            XCTAssertTrue(app.staticTexts["Example 1"].exists)
            picker.click()
            app.menuItems["Regressions"].click()
            XCTAssertTrue(app.staticTexts["Example 1"].waitForNonExistence(timeout: 5))
            XCTAssertTrue(app.staticTexts["Example 2"].waitForExistence(timeout: 5))
            tryPlaygroundAction("Copy summary", in: app)
            tryPlaygroundAction("Verify clipboard", in: app)
            XCTAssertTrue(app.staticTexts["Summary matches"].waitForExistence(timeout: 5))
            tryPlaygroundAction("Save example…", in: app)
            XCTAssertTrue(app.staticTexts["Saved second example only"].waitForExistence(timeout: 5))
        }
    }

    /// Exercise the real status card with a controlled completion, independent of cloud entitlements.
    @MainActor
    func testCloudStatusWhileRefreshing() throws {
        try withReviewFixture("cloud") { app in
            let refresh = app.buttons["Refresh cloud status"]
            XCTAssertTrue(app.staticTexts["Cloud metadata needed"].waitForExistence(timeout: 10))
            XCTAssertTrue(refresh.isEnabled)
            refresh.click()
            XCTAssertTrue(app.staticTexts["Checking cloud model"].waitForExistence(timeout: 5))
            XCTAssertFalse(refresh.isEnabled)
            app.buttons["Complete refresh"].click()
            XCTAssertTrue(app.staticTexts["Cloud model ready"].waitForExistence(timeout: 5))
            XCTAssertTrue(refresh.isEnabled)
        }
    }

    /// A matched reviewer with complete evidence must still respect error and interruption gates.
    @MainActor
    func testOperatorVerdictsAndReconciliation() throws {
        for scenario in ["error", "interrupted"] {
            try withReviewFixture(scenario) { app in
                let interrupted = scenario == "interrupted"
                let warning = interrupted ? "Verify what happened before assigning a verdict"
                    : "An execution error can only be marked as needing evidence."
                // WorkspaceNotice combines its title and detail into one accessibility element.
                let notice = app.windows.firstMatch.descendants(matching: .any).matching(
                    NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", warning, warning)
                ).firstMatch
                XCTAssertTrue(notice.waitForExistence(timeout: 15), app.debugDescription)
                let reconcile = app.buttons["Reconcile verified action"]
                let record = app.buttons["Record label"]
                let adjudicate = app.buttons["Adjudicate"]
                XCTAssertEqual(reconcile.exists, interrupted)
                for verdict in ["Fail", "Pass", "Needs evidence", "Pass"] {
                    app.radioButtons[verdict].click()
                    let allowed = verdict == "Needs evidence"
                    XCTAssertEqual(record.isEnabled, allowed)
                    XCTAssertEqual(adjudicate.isEnabled, allowed)
                    if interrupted { XCTAssertEqual(reconcile.isEnabled, !allowed) }
                }
                if interrupted {
                    reconcile.click()
                    XCTAssertTrue(reconcile.waitForNonExistence(timeout: 10), app.debugDescription)
                    XCTAssertFalse(notice.exists)
                    XCTAssertTrue(app.staticTexts["Confirmed output"].firstMatch.waitForExistence(timeout: 5))
                }
            }
        }
    }

    /// Switching datasets, trials and locale targets must update the count before submission.
    @MainActor
    func testPlannedBatchResponses() throws {
        try withReviewFixture("batch") { app in
            XCTAssertTrue(app.staticTexts["2 planned responses"].waitForExistence(timeout: 10))
            app.popUpButtons["Batch dataset"].click()
            app.menuItems["Other · 1 · 3"].click()
            XCTAssertTrue(app.staticTexts["3 planned responses"].waitForExistence(timeout: 5))
            app.incrementArrows.firstMatch.click()
            XCTAssertTrue(app.staticTexts["6 planned responses"].waitForExistence(timeout: 5))
            app.buttons["Batch advanced options"].click()
            let locale = app.textFields["Second locale (optional)"]
            locale.click()
            locale.typeText("fr")
            XCTAssertTrue(app.staticTexts["12 planned responses"].waitForExistence(timeout: 5))
            locale.typeKey("a", modifierFlags: .command)
            locale.typeKey(.delete, modifierFlags: [])
            XCTAssertTrue(app.staticTexts["6 planned responses"].waitForExistence(timeout: 5))
        }
    }
}
