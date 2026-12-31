import Foundation
import Testing
import SwiftUI
@testable import FoundationEvals

@MainActor
struct WorkspacePresentationTests {
    /// Match the import instructions to the expected-answer check applied on save.
    @Test(arguments: ScoringMode.allCases)
    func importRequirements(mode: ScoringMode) {
        let message = CaseImportView.instructions(for: mode)
        #expect(message.contains("expected answer") == mode.needsExpected)
        #expect(message.contains("Only the prompt") != mode.needsExpected)
    }

    /// A previous judge's approval cannot authorize a new disclosure.
    @Test(arguments: [nil, "old", "current"] as [String?])
    func documentGenerationInstructions(approval: String?) {
        let instruction = DocumentSuiteView.generationStep(approval: approval, disclosure: "current")
        #expect(instruction.contains("Allow sending") == (approval != "current"))
    }

    /// The menu command reveals only a newly inserted case, including at the suite capacity boundary.
    @Test(arguments: [0, 1, 25, 99, 100])
    func menuCaseSelectionRequiresInsertion(count: Int) throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = EvaluationStore(supportDirectory: directory)
        store.selection = .evaluations
        store.draftSuite.cases = (0..<count).map {
            EvaluationCase(name: "Example \($0)", prompt: "Check", expected: "Answer")
        }
        store.addCase(revealInEditor: true)
        if count < EvaluationStore.maximumCases {
            #expect(store.draftSuite.cases.count == count + 1)
            #expect(store.caseToReveal == store.draftSuite.cases.last?.id)
            #expect(store.selection == .suite)
        } else {
            #expect(store.caseToReveal == nil)
            #expect(store.selection == .evaluations)
        }
    }

    /// Every editor tab must identify its own sidebar destination without overriding another workspace.
    @Test(arguments: SuiteEditorPage.allCases)
    func editorSelectionFollowsVisiblePage(page: SuiteEditorPage) {
        for source in [SidebarSelection.suite, .evaluations] {
            let destination = page.sidebarSelection(from: source)
            #expect(destination == (page == .review ? .evaluations : .suite))
        }
        for other in [SidebarSelection.overview, .batchRuns, .traces, .appIntentTesting, .run(UUID())] {
            #expect(page.sidebarSelection(from: other) == other)
        }
    }

    /// Unknown phases permit cancellation but never a local start or pause.
    @Test(arguments: [nil, "unknown", "running", "pending", "paused", "completed", "cancelled"] as [String?])
    func savedJobControlsSeparateStoppingFromStarting(phase: String?) {
        let controls = ProductionJobControls(phase: phase)
        #expect(controls.canPause == (phase == "running" || phase == "pending"))
        #expect(controls.canCancel == (phase != "completed" && phase != "cancelled"))
        #expect(controls.canStart == (phase == "pending" || phase == "paused"))
    }

    /// Show the release impact only when a draft omits a critical case.
    @MainActor @Test func omittedCriticalCases() {
        #expect(DocumentSuiteView.omissionWarning(0) == nil)
        #expect(DocumentSuiteView.omissionWarning(1) == "This suite will omit one critical case and its release requirement.")
        #expect(DocumentSuiteView.omissionWarning(2) == "This suite will omit 2 critical cases and their release requirements.")
    }

    /// A billed retry can survive even when no committed response has a price.
    @Test(arguments: [0, 1, 2, 10, 100])
    func partialBatchCostPreservesRecordedCharges(completed: Int) {
        for missing in 0...completed {
            for amount in [0.0001, 0.25, 37.5] {
                let text = ProductionCostDisplay.summary(amount: amount, completed: completed, missing: missing)
                #expect(text.contains(String(format: "$%.4f", amount)))
                #expect(text.contains("partial") == (missing > 0 || completed == 0))
            }
        }
        let unknown = ProductionCostDisplay.summary(amount: 0, completed: completed, missing: completed)
        #expect(unknown.contains("Unavailable"))
    }

    /// Keeps overview counters and chart outcomes aligned with selected assessments, including original errors and invalid judge evidence.
    @Test(arguments: ["passed", "failed", "unscored", "subjectError", "judgeError", "missingAssessment", "duplicateAssessment"])
    func overviewOutcomeReductionPreservesAssessmentSemantics(scenario: String) throws {
        var run = fixture(status: scenario == "subjectError" ? .error : .passed)
        var selected = assessment(for: run, status: scenario == "failed" ? .failed : scenario == "unscored" ? .unscored : .passed)
        if scenario == "judgeError" { selected.samples[0].errorCategory = "fixtureUnavailable" }
        run.assessments = scenario == "duplicateAssessment" ? [selected, selected] : [selected]
        if scenario == "missingAssessment" { run.selectedAssessmentID = UUID() }
        let record = EvaluationSuiteRecord(id: run.suiteID, name: run.suiteName,
            createdAt: .now, updatedAt: .now, archivedAt: nil, repositoryDefinitionPath: nil, lastRepositoryRevision: nil)
        let summary = SuiteOverviewSummary(record: record, suite: EvaluationSuite(), currentRevision: "current",
            draft: nil, runs: [run], localState: .init())
        let point = try #require(summary.history.first)
        let expected: SuiteCheckState = scenario == "passed" ? .passed : scenario == "failed" ? .failed
            : scenario == "unscored" ? .collected : .incomplete
        #expect(summary.passedCount == run.passedCount)
        #expect(summary.failedCount == run.failedCount)
        #expect(summary.errorCount == run.errorCount)
        #expect(summary.state == expected)
        #expect(point.state == expected)
        #expect(point.rate == run.passRate)
        #expect(point.hasFailures == (run.failedCount > 0 || run.errorCount > 0))
    }


    /// The compact cohort list must not make later results impossible to find or exceed the existing display limit.
    @Test func cohortListSearchesBeyondTheInitiallyVisibleRows() {
        let keys = (0..<120).map { String(format: "cohort%03d", $0) }.reversed()
        let names = Array(keys)
        let compact = ProductionCohortDisplay.visibleKeys(names, search: "", expanded: false)
        #expect(compact == (0..<6).map { String(format: "cohort%03d", $0) })
        #expect(ProductionCohortDisplay.visibleKeys(names, search: "COHORT119", expanded: false) == ["cohort119"])
        #expect(ProductionCohortDisplay.visibleKeys(names, search: "", expanded: true).count == 100)
        #expect(ProductionCohortDisplay.visibleKeys(names, search: "missing", expanded: false).isEmpty)
    }

    /// Keeps sub-millisecond and millisecond latency ticks distinct.
    @Test func latencyAxisKeepsMillisecondValuesDistinct() {
        let zero = RunSummaryDashboard.latencyAxisLabel(seconds: 0)
        let quarter = RunSummaryDashboard.latencyAxisLabel(seconds: 0.00025)
        let half = RunSummaryDashboard.latencyAxisLabel(seconds: 0.0005)
        let one = RunSummaryDashboard.latencyAxisLabel(seconds: 0.001)
        let two = RunSummaryDashboard.latencyAxisLabel(seconds: 0.002)
        #expect(zero != quarter)
        #expect(quarter != half)
        #expect(half != one)
        #expect(one != two)
    }


    @Test func savedResultsDistinguishPassingFailingAndUnassessedRuns() {
        for (status, expected) in [(EvaluationResultStatus.passed, SuiteCheckState.passed),
                                   (.failed, .failed), (.unscored, .collected), (.error, .incomplete)] {
            let run = fixture(status: status)
            #expect(SuiteCheckState.evaluate(run: run, currentRevision: "current", hasDraft: false) == expected)
        }
        #expect(SuiteCheckState.evaluate(run: nil, currentRevision: "current", hasDraft: false) == .notRun)
    }

    /// Excludes unscored samples from pass-rate trends while retaining scored failures.
    @Test func trendOmitsUnscoredRatesWithoutHidingScoredFailures() {
        let unscored = fixture(status: .unscored)
        let failed = fixture(status: .failed)
        let trend = RunTrendSummary(runs: [unscored, failed])

        #expect(trend.recentCount == 2)
        #expect(trend.points.map(\.id) == [failed.id])
        #expect(trend.points.map(\.rate) == [0])
        #expect(RunTrendSummary(runs: [unscored]).points.isEmpty)
    }

    /// Only fully scored compatible runs can support an improvement; a true zero remains comparable.
    @Test func trendComparesCompleteCompatibleRunsIncludingZeroPercent() {
        let latest = fixture()
        var previous = latest
        previous.id = UUID()
        previous.startedAt = latest.startedAt.addingTimeInterval(-60)
        previous.results[0].status = .failed
        previous.results[0].score = 1
        #expect(RunTrendSummary(runs: [latest, previous]).delta == 100)
        #expect(RunTrendSummary(runs: [previous, latest]).delta == -100)
        previous.results[0].status = .passed; previous.results[0].score = 4
        #expect(RunTrendSummary(runs: [latest, previous]).delta == 0)
    }

    /// Partial, interrupted, unscored, mismatched and malformed evidence never produces a directional headline.
    @Test(arguments: ["missing", "cancelled", "stopped", "unscored", "error", "rubric", "prompt", "expected", "caseSet", "repetitions", "coordinates", "suite"])
    func trendSuppressesUnsupportedChanges(kind: String) {
        let previous = fixture()
        var latest = previous
        latest.id = UUID()
        switch kind {
        case "missing": latest.results = []
        case "cancelled": latest.cancelled = true
        case "stopped": latest.terminationReason = "Stopped by policy"
        case "unscored": latest.results[0].status = .unscored
        case "error": latest.results[0].status = .error
        case "rubric": latest.criteria = "Changed rubric"
        case "prompt": latest.plannedCases?[0].prompt = "Changed prompt"
        case "expected": latest.plannedCases?[0].expected = "Changed answer"
        case "caseSet": latest.plannedCases?.append(.init(name: "Added", prompt: "New", expected: "New")); latest.plannedSampleCount = 2
        case "repetitions": latest.repetitions = 2; latest.plannedSampleCount = 2
        case "coordinates": latest.results[0].repetition = 2
        default: latest.suiteID = UUID()
        }
        let trend = RunTrendSummary(runs: [latest, previous])
        #expect(trend.delta == nil)
        #expect(trend.comparisonCaption.contains("unavailable"))
    }

    /// The same coverage context is used by the headline, history rows and point annotations.
    @Test func runCoverageDistinguishesSavedScoredAndInterruptedSamples() {
        var run = fixture()
        #expect(RunCoverageSummary(run: run).caption == "1 / 1 scored · 1 / 1 saved · Complete")
        run.plannedSampleCount = 2
        #expect(RunCoverageSummary(run: run).caption == "1 / 2 scored · 1 / 2 saved · Incomplete")
        run.cancelled = true
        #expect(RunCoverageSummary(run: run).caption.contains("Cancelled"))
        run.cancelled = false; run.terminationReason = "Stopped by policy"
        #expect(RunCoverageSummary(run: run).caption.contains("Stopped early"))
        run.terminationReason = nil; run.results[0].status = .unscored
        #expect(RunCoverageSummary(run: run).scored == 0)
        #expect(!RunCoverageSummary(run: run).isFullyScored)
        run.plannedSampleCount = nil; run.plannedCases = nil; run.suiteDefinition = nil
        #expect(RunCoverageSummary(run: run).planned == nil)
        #expect(RunCoverageSummary(run: run).caption.contains("Coverage unavailable"))
    }

    /// A pattern's tag must retain the human-failure verdict until the user deliberately broadens the filter.
    @Test func patternFilterExcludesOtherVerdictsSharingTheTag() {
        let annotations = EvaluationReviewVerdict.allCases.map { verdict in
            EvaluationReviewAnnotation(id: UUID(), runID: UUID(), sampleID: UUID(), sourceDigest: "fixture",
                verdict: verdict, note: "Reviewed", tags: ["shared tag"], updatedAt: Date())
        }
        let failures = annotations.filter { ReviewSampleFilter.failed.includes(current: $0, hasCompleteEvidence: true, tag: "shared tag") }
        #expect(failures.map(\.verdict) == [.failed])
        #expect(annotations.filter { ReviewSampleFilter.all.includes(current: $0, hasCompleteEvidence: true, tag: "shared tag") }.count == 3)
        #expect(!ReviewSampleFilter.failed.includes(current: nil, hasCompleteEvidence: true, tag: "shared tag"))
        #expect(!ReviewSampleFilter.failed.includes(current: failures.first, hasCompleteEvidence: true, tag: "other tag"))
    }

    @Test func changedSuitesDoNotDisplayOldPassingChecksAsCurrent() {
        let run = fixture()
        #expect(SuiteCheckState.evaluate(run: run, currentRevision: "changed", hasDraft: false) == .changed)
        #expect(SuiteCheckState.evaluate(run: run, currentRevision: "current", hasDraft: true) == .changed)
    }

    /// Only shows a short text explanation when it can account for the entire verdict.
    @Test func shortCheckSummaryDoesNotMisattributeFieldOrExecutionFailures() {
        var run = fixture()
        run.scoringMode = .exactMatch
        run.plannedSampleCount = 1
        run.results[0].expected = "Paris"
        run.results[0].response = "Paris"
        run.results[0].rationale = "Exact match after trimming whitespace."
        #expect(RunReportPresentation(run: run).shortTextCheck?.id == run.results[0].id)
        run.results[0].status = .failed
        run.results[0].fieldAssertionResults = [
            .init(assertion: .init(pointer: "/city"), passed: false, actualJSON: nil, explanation: "Missing city")
        ]
        #expect(RunReportPresentation(run: run).shortTextCheck == nil)
        run.results[0].fieldAssertionResults = nil
        run.results[0].errorMessage = "Subject interrupted"
        #expect(RunReportPresentation(run: run).shortTextCheck == nil)
    }

    /// Offers an edit only for a text mismatch whose original case is still in the current suite.
    @Test func failedTextCheckLinksOnlyToItsExistingCase() {
        var run = fixture(status: .failed)
        var suite = EvaluationSuite()
        run.suiteID = suite.id
        run.scoringMode = .exactMatch
        suite.scoringMode = .exactMatch
        run.results[0].caseID = suite.cases[0].id
        run.results[0].response = "READY."
        run.results[0].rationale = "Response did not exactly match the expected text."
        let caseID = suite.cases[0].id
        #expect(RunReportPresentation(run: run).editableFailedCase(in: suite) == caseID)
        run.results[0].response = String(repeating: "x", count: 121)
        #expect(RunReportPresentation(run: run).shortTextCheck == nil)
        #expect(RunReportPresentation(run: run).editableFailedCase(in: suite) == caseID)

        var otherSuite = suite
        otherSuite.id = UUID()
        #expect(RunReportPresentation(run: run).editableFailedCase(in: otherSuite) == nil)
        var collectOnly = suite
        collectOnly.scoringMode = .review
        #expect(RunReportPresentation(run: run).editableFailedCase(in: collectOnly) == nil)
        var reassessed = run
        reassessed.assessments = [assessment(for: run, status: .failed)]
        #expect(RunReportPresentation(run: reassessed).editableFailedCase(in: suite) == nil)
        suite.cases = []
        #expect(RunReportPresentation(run: run).editableFailedCase(in: suite) == nil)
    }

    @Test func missingAndCancelledSamplesCannotLookPassed() {
        var run = fixture()
        run.plannedSampleCount = 2
        #expect(SuiteCheckState.evaluate(run: run, currentRevision: "current", hasDraft: false) == .incomplete)
        run.plannedSampleCount = 1
        run.cancelled = true
        #expect(SuiteCheckState.evaluate(run: run, currentRevision: "current", hasDraft: false) == .incomplete)
        run.cancelled = false
        run.results = []
        run.plannedSampleCount = 0
        #expect(SuiteCheckState.evaluate(run: run, currentRevision: "current", hasDraft: false) == .incomplete)
    }

    @Test func overviewReadsOtherSuitesWithoutChangingSelection() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = EvaluationStore(supportDirectory: directory)
        let first = store.selectedSuiteID
        #expect(store.saveSuite())
        var run = fixture()
        run.suiteID = first
        run.suiteRevision = store.suiteRevision
        let root = EvaluationWorkspacePersistence.suiteDirectory(
            supportDirectory: directory, projectID: store.selectedProjectID, suiteID: first
        )
        try CanonicalJSON.data(for: run).write(to: root.appending(path: "Runs/\(run.id).json"))
        let second = try store.createSuite(name: "Second suite")
        let summaries = await WorkspaceOverviewLoader().load(project: store.selectedProject, directory: directory)
        #expect(summaries.first { $0.id == first }?.state == .passed)
        #expect(summaries.first { $0.id == first }?.latestRunID == run.id)
        #expect(summaries.first { $0.id == second }?.state == .notRun)
        #expect(store.selectedSuiteID == second)
        #expect(store.runs.isEmpty)

        try store.switchSuite(id: first)
        store.draftSuite.name = "Draft name"
        try store.switchSuite(id: second)
        let draftSummaries = await WorkspaceOverviewLoader().load(project: store.selectedProject, directory: directory)
        #expect(draftSummaries.first { $0.id == first }?.state == .changed)
        #expect(draftSummaries.first { $0.id == first }?.name == "Draft name")
    }

    @Test(arguments: ["current", "staleRevision", "foreignSuite"])
    func overviewOnlyDisplaysDraftsForTheCurrentCanonicalSuite(kind: String) async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = EvaluationStore(supportDirectory: directory)
        #expect(store.saveSuite())
        let root = EvaluationWorkspacePersistence.suiteDirectory(
            supportDirectory: directory, projectID: store.selectedProjectID, suiteID: store.selectedSuiteID
        )
        var run = fixture()
        run.suiteID = store.selectedSuiteID
        run.suiteRevision = store.suiteRevision
        try CanonicalJSON.data(for: run).write(to: root.appending(path: "Runs/\(run.id).json"))
        var draft = store.suite
        draft.name = "Unsaved draft"
        draft.cases.append(EvaluationCase(name: "Draft case", prompt: "Draft", expected: "Draft"))
        if kind == "foreignSuite" { draft.id = UUID() }
        struct SavedDraft: Encodable {
            var canonicalRevision: String
            var suite: EvaluationSuite
        }
        let bytes = try CanonicalJSON.data(for: SavedDraft(
            canonicalRevision: kind == "staleRevision" ? "older-revision" : store.suiteRevision,
            suite: draft
        ))
        let draftURL = root.appending(path: "suite-draft.json")
        try bytes.write(to: draftURL)

        let summaries = await WorkspaceOverviewLoader().load(project: store.selectedProject, directory: directory)
        let summary = try #require(summaries.first)
        let isCurrent = kind == "current"
        #expect(summary.hasDraft == isCurrent)
        #expect(summary.name == (isCurrent ? draft.name : store.suite.name))
        #expect(summary.caseCount == (isCurrent ? draft.cases.count : store.suite.cases.count))
        #expect(summary.state == (isCurrent ? .changed : .passed))
        #expect(try Data(contentsOf: draftURL) == bytes)
    }

    @Test func overviewRejectsAForeignCanonicalSuite() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = EvaluationStore(supportDirectory: directory)
        #expect(store.saveSuite())
        let root = EvaluationWorkspacePersistence.suiteDirectory(
            supportDirectory: directory, projectID: store.selectedProjectID, suiteID: store.selectedSuiteID
        )
        var foreign = store.suite
        foreign.id = UUID()
        foreign.name = "Foreign suite"
        try CanonicalJSON.data(for: foreign).write(to: root.appending(path: "suite.json"))

        let summaries = await WorkspaceOverviewLoader().load(project: store.selectedProject, directory: directory)
        let summary = try #require(summaries.first)
        #expect(summary.state == .unavailable)
        #expect(summary.loadError != nil)
        #expect(summary.name == store.selectedSuiteRecord.name)
    }

    @Test func foreignAndMismatchedRunFilesDoNotReplaceOwnedHistory() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = EvaluationStore(supportDirectory: directory)
        store.draftSuite.releasePolicy.required = true
        #expect(store.saveSuite())
        var owned = fixture()
        owned.suiteID = store.suite.id
        owned.projectID = store.selectedProjectID
        owned.suiteRevision = store.suiteRevision
        owned.historySequence = 1
        var foreign = fixture()
        foreign.suiteID = UUID()
        foreign.projectID = store.selectedProjectID
        foreign.historySequence = 99
        var renamed = fixture()
        renamed.suiteID = store.suite.id
        renamed.projectID = store.selectedProjectID
        renamed.historySequence = 50
        let root = EvaluationWorkspacePersistence.suiteDirectory(
            supportDirectory: directory, projectID: store.selectedProjectID, suiteID: store.selectedSuiteID
        ).appending(path: "Runs")
        try CanonicalJSON.data(for: owned).write(to: root.appending(path: "\(owned.id.uuidString).json"))
        try CanonicalJSON.data(for: foreign).write(to: root.appending(path: "\(foreign.id.uuidString).json"))
        try CanonicalJSON.data(for: renamed).write(to: root.appending(path: "mismatched-name.json"))

        let reloaded = EvaluationStore(supportDirectory: directory)
        #expect(reloaded.runs.map(\.id) == [owned.id])
        #expect(reloaded.notice?.contains("did not belong to this suite and was ignored") == true)
        #expect(reloaded.notice?.contains("could not be read") == false)

        let summaries = await WorkspaceOverviewLoader().load(
            project: reloaded.selectedProject,
            directory: directory
        )
        #expect(summaries.first?.latestRunID == owned.id)
        let releaseReport = try reloaded.projectReleaseCheckReport(projectID: reloaded.selectedProjectID)
        #expect(releaseReport.suites.first?.report.failures.contains {
            $0.contains("unreadable run record")
        } == false)
    }

    @Test func corruptSuiteHistoryDoesNotMasqueradeAsNeverRunOrHideOtherSuites() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = EvaluationStore(supportDirectory: directory)
        store.draftSuite.releasePolicy.required = true
        #expect(store.saveSuite())
        let first = store.selectedSuiteID
        let root = EvaluationWorkspacePersistence.suiteDirectory(
            supportDirectory: directory, projectID: store.selectedProjectID, suiteID: first
        )
        try Data("invalid-json".utf8).write(to: root.appending(path: "Runs/broken.json"))
        let second = try store.createSuite(name: "Unaffected suite")
        let summaries = await WorkspaceOverviewLoader().load(project: store.selectedProject, directory: directory)
        #expect(summaries.first { $0.id == first }?.state == .unavailable)
        #expect(summaries.first { $0.id == first }?.loadError != nil)
        #expect(summaries.first { $0.id == second }?.state == .notRun)
        let releaseReport = try store.projectReleaseCheckReport(projectID: store.selectedProjectID)
        #expect(releaseReport.suites.first { $0.suiteID == first }?.report.failures.contains {
            $0.contains("unreadable run record")
        } == true)
    }

    @Test func approvedComparisonKeepsTheReviewedAssessmentWhenSelectionChanges() {
        var run = fixture()
        let approved = assessment(for: run, status: .passed)
        let later = assessment(for: run, status: .failed)
        run.assessments = [approved, later]
        run.selectedAssessmentID = later.id
        var approval = EvaluationBaselineApproval(
            id: UUID(), runID: run.id, assessmentID: approved.id, suiteRevision: "current",
            approvedAt: .now, note: nil, revokedAt: nil
        )
        let baseline = BaselinePresentation.approvedRun(approval: approval, runs: [run])
        #expect(baseline?.selectedAssessmentID == approved.id)
        #expect(baseline?.passedCount == 1)
        #expect(run.selectedAssessmentID == later.id)
        approval.assessmentID = UUID()
        #expect(BaselinePresentation.approvedRun(approval: approval, runs: [run]) == nil)
        approval.assessmentID = nil
        #expect(BaselinePresentation.approvedRun(approval: approval, runs: [run])?.passedCount == 1)
    }

    @Test func repositoryEditsInvalidatePassingOverviewWithoutSwitchingSuites() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = directory.appending(path: "repository")
        try FileManager.default.createDirectory(at: repository.appending(path: ".git"), withIntermediateDirectories: true)
        let store = EvaluationStore(supportDirectory: directory.appending(path: "storage"))
        try store.linkSelectedProject(toRepository: repository.path)
        var run = fixture()
        run.suiteID = store.suite.id
        run.suiteRevision = store.suiteRevision
        let root = EvaluationWorkspacePersistence.suiteDirectory(
            supportDirectory: store.overviewStorageDirectory, projectID: store.selectedProjectID, suiteID: store.selectedSuiteID
        )
        try CanonicalJSON.data(for: run).write(to: root.appending(path: "Runs/\(run.id).json"))
        let loader = WorkspaceOverviewLoader()
        let initial = await loader.load(project: store.selectedProject, directory: store.overviewStorageDirectory)
        #expect(initial.first?.state == .passed)
        let definitionURL = try #require(EvaluationWorkspacePersistence.repositoryDefinitionURL(
            project: store.selectedProject, suite: store.selectedSuiteRecord
        ))
        var definition = EvaluationSuiteDefinition(suite: store.suite)
        definition.instructions = "Changed outside the app"
        try CanonicalJSON.data(for: definition).write(to: definitionURL)
        let refreshed = await loader.load(project: store.selectedProject, directory: store.overviewStorageDirectory)
        #expect(refreshed.first?.state == .changed)
        #expect(refreshed.first?.repositoryChanged == true)
        #expect(store.suite.instructions != definition.instructions)
    }

    @Test func overviewUsesDurableHistoryOrderWhenRunTimestampsDiffer() {
        let suite = EvaluationSuite()
        let record = EvaluationSuiteRecord(id: suite.id, name: suite.name, createdAt: .now, updatedAt: .now,
                                           archivedAt: nil, repositoryDefinitionPath: nil, lastRepositoryRevision: nil)
        var older = fixture(status: .failed)
        older.historySequence = 1
        older.startedAt = .distantFuture
        var latest = fixture()
        latest.historySequence = 2
        let summary = SuiteOverviewSummary(record: record, suite: suite, currentRevision: "current", draft: nil,
                                           runs: [older, latest], localState: .init())
        #expect(summary.latestRunID == latest.id)
        #expect(summary.state == .passed)
    }

    @Test func overviewHidesBaselineApprovalWhenItsRunOrAssessmentIsMissing() {
        let suite = EvaluationSuite()
        let record = EvaluationSuiteRecord(
            id: suite.id,
            name: suite.name,
            createdAt: .now,
            updatedAt: .now,
            archivedAt: nil,
            repositoryDefinitionPath: nil,
            lastRepositoryRevision: nil
        )
        var run = fixture()
        run.suiteID = suite.id
        let assessment = assessment(for: run, status: .passed)
        run.assessments = [assessment]

        var state = EvaluationSuiteLocalState()
        state.baselineApprovals = [
            .init(
                id: UUID(),
                runID: run.id,
                assessmentID: assessment.id,
                suiteRevision: "current",
                approvedAt: .now,
                note: nil,
                revokedAt: nil
            )
        ]

        let valid = SuiteOverviewSummary(
            record: record,
            suite: suite,
            currentRevision: "current",
            draft: nil,
            runs: [run],
            localState: state
        )
        #expect(valid.approvedRunID == run.id)

        state.baselineApprovals[0].assessmentID = UUID()
        let missingAssessment = SuiteOverviewSummary(
            record: record,
            suite: suite,
            currentRevision: "current",
            draft: nil,
            runs: [run],
            localState: state
        )
        #expect(missingAssessment.approvedRunID == nil)

        state.baselineApprovals[0].assessmentID = assessment.id
        let missingRun = SuiteOverviewSummary(
            record: record,
            suite: suite,
            currentRevision: "current",
            draft: nil,
            runs: [],
            localState: state
        )
        #expect(missingRun.approvedRunID == nil)
    }

    private func assessment(for run: EvaluationRun, status: EvaluationResultStatus) -> EvaluationAssessment {
        .init(
            id: UUID(), runID: run.id, createdAt: .now, origin: .reassessment,
            judge: .init(mode: .sameModel, connectionID: nil, connectionName: "Fixture",
                         endpointKind: nil, baseURL: nil, requestedModelID: "fixture", reportedModelID: nil,
                         provider: nil, providerOrder: []),
            promptVersion: "test", rubric: run.criteria, passingScore: 3,
            samples: [.init(id: UUID(), sampleID: run.results[0].id, status: status,
                            score: status == .passed ? 4 : 1, rationale: nil, trace: nil,
                            errorCategory: nil, errorMessage: nil, usage: nil, durationMilliseconds: nil)],
            totalUsage: nil, durationMilliseconds: 0,
            cost: .init(availability: .known, usd: 0, explanation: "Fixture"), supersedesAssessmentID: nil
        )
    }

    @Test func recentHistoryPreservesIncompleteAndUnscoredOutcomes() throws {
        var run = fixture()
        run.cancelled = true
        #expect(try #require(SuiteHistoryPoint.recent([run]).first).state == .incomplete)
        run.cancelled = false
        run.plannedSampleCount = 2
        #expect(try #require(SuiteHistoryPoint.recent([run]).first).state == .incomplete)
        run.plannedSampleCount = 1
        run.suiteRevision = nil // Older runs still have a historical outcome.
        #expect(try #require(SuiteHistoryPoint.recent([run]).first).state == .passed)
        #expect(try #require(SuiteHistoryPoint.recent([fixture(status: .unscored)]).first).state == .collected)
        #expect(try #require(SuiteHistoryPoint.recent([fixture(status: .error)]).first).state == .incomplete)
    }

    @Test func caseVerdictsDistinguishSavedOutcomesFromChangedDrafts() throws {
        let run = fixture()
        let caseID = try #require(run.results.first?.caseID)
        let current = CaseVerdict(run: run, caseID: caseID, currentRevision: "current")
        #expect(current.mark == .passed)
        #expect(current.title == "Passed")
        for verdict in [
            CaseVerdict(run: run, caseID: caseID, currentRevision: "current", hasDraft: true),
            CaseVerdict(run: run, caseID: caseID, currentRevision: "changed")
        ] {
            #expect(verdict.mark == .attention)
            #expect(verdict.title == "Out of date")
            #expect(verdict.results.first?.response == "READY")
        }
        var incomplete = run
        incomplete.repetitions = 2
        #expect(CaseVerdict(run: incomplete, caseID: caseID).title == "Incomplete")
        incomplete.repetitions = 1
        incomplete.cancelled = true
        #expect(CaseVerdict(run: incomplete, caseID: caseID).mark == .passed)
        #expect(CaseVerdict(run: run, caseID: UUID(), hasDraft: true).title == "Not run")
        let unscored = fixture(status: .unscored)
        #expect(CaseVerdict(run: unscored, caseID: try #require(unscored.results.first?.caseID)).title == "Not scored")
    }

    @Test func recentHistoryIncludesNewestSavedRunsDespiteClockSkew() throws {
        let start = Date(timeIntervalSince1970: 1_000)
        let runs = (1...25).map { sequence in
            var run = fixture()
            run.historySequence = UInt64(sequence)
            run.startedAt = sequence == 25 ? start : start.addingTimeInterval(Double(sequence))
            return run
        }
        let recent = SuiteHistoryPoint.recent(runs)
        #expect(recent.count == 24)
        #expect(recent.contains { $0.id == runs[24].id })
        #expect(!recent.contains { $0.id == runs[0].id })
        #expect(recent.map(\.date) == recent.map(\.date).sorted())
        #expect(SuiteHistoryPoint.recent(runs, limit: 0).isEmpty)

        let legacy = runs.map { item in
            var run = item
            run.historySequence = nil
            return run
        }
        #expect(!SuiteHistoryPoint.recent(legacy).contains { $0.id == legacy[24].id })
    }

    @Test func recentTimelineKeepsNewestSavedRunAfterClockMovesBackward() {
        let date = Date(timeIntervalSince1970: 1_000)
        var summary = SuiteOverviewSummary(record: .init(id: UUID(), name: "Clock changes", createdAt: date,
            updatedAt: date, archivedAt: nil, repositoryDefinitionPath: nil, lastRepositoryRevision: nil))
        summary.history = (1...7).map { sequence in
            .init(id: UUID(), date: sequence == 7 ? date : date.addingTimeInterval(Double(sequence)),
                  rate: 1, hasFailures: false, state: .passed, historySequence: UInt64(sequence))
        }
        let recent = RecentRunsTimeline.recentItems(in: [summary])
        #expect(recent.count == 6)
        #expect(recent.map(\.id) == Array(summary.history.reversed().prefix(6)).map(\.id))
        #expect(recent.first?.id == summary.history.last?.id)
        #expect(!recent.contains { $0.id == summary.history.first?.id })
    }

    @Test func recentTimelineOrdersAcrossSuitesAndFallsBackForLegacyRuns() {
        let date = Date(timeIntervalSince1970: 1_000)
        var first = SuiteOverviewSummary(record: .init(id: UUID(), name: "First", createdAt: date, updatedAt: date,
            archivedAt: nil, repositoryDefinitionPath: nil, lastRepositoryRevision: nil))
        var second = SuiteOverviewSummary(record: .init(id: UUID(), name: "Second", createdAt: date, updatedAt: date,
            archivedAt: nil, repositoryDefinitionPath: nil, lastRepositoryRevision: nil))
        first.history = [.init(id: UUID(), date: date, rate: 1, hasFailures: false, state: .passed, historySequence: 2)]
        second.history = [.init(id: UUID(), date: date.addingTimeInterval(60), rate: 0, hasFailures: true,
                               state: .failed, historySequence: 1)]
        #expect(RecentRunsTimeline.recentItems(in: [second, first]).map { $0.suite.id } == [first.id, second.id])
        first.history[0].historySequence = nil
        second.history[0].historySequence = nil
        #expect(RecentRunsTimeline.recentItems(in: [first, second]).map { $0.suite.id } == [second.id, first.id])
        #expect(RecentRunsTimeline.recentItems(in: []).isEmpty)
    }

    @Test func sameNamedSuitesKeepSeparateTrendSeries() {
        let date = Date(timeIntervalSince1970: 1_000)
        var first = SuiteOverviewSummary(record: .init(id: UUID(), name: "Smoke", createdAt: date, updatedAt: date,
                                                     archivedAt: nil, repositoryDefinitionPath: nil, lastRepositoryRevision: nil))
        var second = SuiteOverviewSummary(record: .init(id: UUID(), name: "Smoke", createdAt: date, updatedAt: date,
                                                      archivedAt: nil, repositoryDefinitionPath: nil, lastRepositoryRevision: nil))
        first.history = [.init(id: UUID(), date: date, rate: 1, hasFailures: false, state: .passed)]
        second.history = [.init(id: UUID(), date: date.addingTimeInterval(1), rate: 0, hasFailures: true, state: .failed)]
        let points = HomeTrendChart.points(for: [first, second])
        #expect(points.map(\.suite) == ["Smoke", "Smoke"])
        #expect(points.map(\.suiteID) == [first.id, second.id])
        #expect(Set(points.map(\.suiteID)).count == 2)
        #expect(points.map(\.rate) == [100, 0])
        second.name = "Renamed"
        #expect(HomeTrendChart.points(for: [second]).first?.suiteID == second.id)
    }

    @Test func sparklineHighlightsLatestScoredSaveDespiteClockSkew() {
        let date = Date(timeIntervalSince1970: 1_000)
        var summary = SuiteOverviewSummary(record: .init(id: UUID(), name: "Smoke", createdAt: date, updatedAt: date))
        var older = fixture()
        older.historySequence = 10
        older.startedAt = date.addingTimeInterval(60)
        var latestScored = fixture(status: .failed)
        latestScored.historySequence = 11
        latestScored.startedAt = date
        var latestUnscored = fixture(status: .unscored)
        latestUnscored.historySequence = 12
        latestUnscored.startedAt = date.addingTimeInterval(-60)
        summary.history = SuiteHistoryPoint.recent([older, latestScored, latestUnscored])
        #expect(summary.history.last?.id == older.id)
        #expect(summary.latestScoredRunID == latestScored.id)
        summary.history = summary.history.map { point in
            var legacy = point
            legacy.historySequence = nil
            return legacy
        }
        #expect(summary.latestScoredRunID == older.id)
        summary.history = SuiteHistoryPoint.recent([latestUnscored])
        #expect(summary.latestScoredRunID == nil)
    }

    @Test func interruptedRunsRetainVerdictsForCompletedCases() throws {
        for status in [EvaluationResultStatus.passed, .failed, .unscored, .error] {
            var run = fixture(status: status)
            let caseID = try #require(run.results.first?.caseID)
            let completed = CaseVerdict(run: run, caseID: caseID)
            let pending = EvaluationCase(name: "Pending", prompt: "Next", expected: "Next")
            run.plannedCases?.append(pending)
            run.plannedSampleCount = 2
            for cancelled in [true, false] {
                run.cancelled = cancelled
                run.terminationReason = cancelled ? nil : "Stopped early"
                let verdict = CaseVerdict(run: run, caseID: caseID)
                #expect(!verdict.isIncomplete)
                #expect(verdict.mark == completed.mark)
                #expect(verdict.title == completed.title)
                if status == .failed {
                    #expect(verdict.mark == .failed)
                    #expect(verdict.title == "Failed")
                }
                if status == .passed { #expect(verdict.title == "Passed") }
                if status == .unscored { #expect(verdict.title == "Not scored") }
                if status == .error { #expect(verdict.title == "Needs review") }
                #expect(CaseVerdict(run: run, caseID: pending.id).title == "Not run")
                run.repetitions = 2
                #expect(CaseVerdict(run: run, caseID: caseID).title == "Incomplete")
                run.repetitions = 1
            }
        }
    }

    private func fixture(status: EvaluationResultStatus = .passed) -> EvaluationRun {
        let evaluationCase = EvaluationCase(name: "Fixture", prompt: "Say READY", expected: "READY")
        let result = EvaluationSampleResult(
            caseID: evaluationCase.id, caseName: evaluationCase.name, repetition: 1,
            prompt: evaluationCase.prompt, expected: evaluationCase.expected, response: "READY",
            status: status, score: status == .passed ? 4 : nil, rationale: nil,
            durationMilliseconds: 10, usage: .init(), judgeDurationMilliseconds: nil, judgeUsage: nil,
            errorCategory: nil, errorMessage: nil, judgeErrorCategory: nil, judgeErrorMessage: nil
        )
        let now = Date()
        return EvaluationRun(
            id: UUID(), suiteID: UUID(), suiteName: "Fixture", suiteVersion: "v1",
            instructions: "", criteria: "Return READY", scoringMode: .modelJudge,
            repetitions: 1, judgePromptVersion: "test", judgePassingScore: 3,
            plannedSampleCount: 1, suiteRevision: "current", plannedCases: [evaluationCase],
            startedAt: now, completedAt: now.addingTimeInterval(1), cancelled: false, terminationReason: nil,
            environment: .init(operatingSystem: "Test", locale: "en", model: "Fixture", modelContextSize: 1),
            attachments: [], results: [result]
        )
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "WorkspacePresentation-\(UUID())")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}

extension WorkspacePresentationTests {
    /// Protect each independently editable field while allowing an untouched suggestion to apply immediately.
    @Test func suggestionProtectsPartialHumanDrafts() {
        #expect(!ReviewSampleEditor.hasDraft(verdict: .needsEvidence, note: "", tags: []))
        #expect(ReviewSampleEditor.hasDraft(verdict: .failed, note: "", tags: []))
        #expect(ReviewSampleEditor.hasDraft(verdict: .needsEvidence, note: "", tags: ["date"]))
        #expect(ReviewSampleEditor.hasDraft(verdict: .needsEvidence, note: "Check date", tags: []))
    }

    /// A late suite may still need attention even if all summaries received so far are healthy.
    @Test func incompleteAttentionFilterCannotDeclareSuccess() {
        #expect(WorkspaceOverviewView.awaitingAttentionResults(attentionOnly: true, loaded: 1, total: 2))
        #expect(!WorkspaceOverviewView.awaitingAttentionResults(attentionOnly: true, loaded: 2, total: 2))
    }
}
