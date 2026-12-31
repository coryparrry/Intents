import AppKit
import Foundation
import SwiftUI
import Testing
@testable import FoundationEvals

@MainActor
struct JudgmentCorrectionPersistenceTests {
    /// A successful rubric is advisory even when it replaces a text check. A text reassessment restores text guidance.
    @Test(arguments: [ScoringMode.exactMatch, .modelJudge], [ScoringMode.exactMatch, .modelJudge])
    func successfulAssessmentGuidance(original: ScoringMode, displayed: ScoringMode) async throws {
        let root = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = EvaluationStore(supportDirectory: root)
        var (run, assessment) = makeFixture(store: store, promptVersion: EvaluationRunner.judgePromptVersion)
        var suite = store.suite
        suite.scoringMode = displayed
        assessment.scoringContract = try EvaluationScoringContract(suite: suite)
        run.assessments = [assessment]
        run.scoringMode = original
        let report = RunReportPresentation(run: run)
        try #require(run.reportScoringMode == displayed)
        if displayed == .modelJudge {
            #expect(report.headline.contains("AI rubric"))
            #expect(report.nextStep.contains("advisory"))
            #expect(report.nextStep.contains("requirement"))
            if original == .exactMatch {
                let summary = RunReportSummary(presentation: report, editCase: nil)
                try await EntryPresentationTests.capture(summary, named: "Advisory rubric", dark: true,
                    settle: .milliseconds(350), bounds: NSRect(x: 0, y: 0, width: 620, height: 230))
            }
        } else {
            #expect(report.headline == "All responses passed their checks")
            #expect(!report.nextStep.contains("advisory"))
        }
        run.plannedSampleCount = 2
        #expect(RunReportPresentation(run: run).headline.contains("incomplete"))
        run.cancelled = true
        #expect(RunReportPresentation(run: run).headline.contains("cancelled"))
    }

    /// The baseline and release prompts keep their original guidance alongside the current rubric limitation.
    @Test(arguments: [ScoringMode.exactMatch, .modelJudge])
    func rubricDecisionGuidance(_ mode: ScoringMode) throws {
        let root = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = EvaluationStore(supportDirectory: root)
        var (run, assessment) = makeFixture(store: store, promptVersion: EvaluationRunner.judgePromptVersion)
        var suite = store.suite
        suite.scoringMode = mode
        assessment.scoringContract = try EvaluationScoringContract(suite: suite)
        run.assessments = [assessment]
        let notes = RunCorrections(run: run, projectID: store.selectedProjectID,
                                   suiteID: run.suiteID, state: store.suiteLocalState)
        let presentation = RunReportPresentation(run: run, corrections: notes)
        for action in ["Use as baseline", "This run meets the configured checks."] {
            let guidance = presentation.decisionMessage(action)
            #expect(guidance.hasSuffix(action))
            #expect(guidance.contains("advisory") == (mode == .modelJudge))
        }
    }

    /// Contradictory human scores must stay out of both local corrections and calibration examples.
    @Test func correctionScoresFollowRecordedThreshold() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = EvaluationStore(supportDirectory: directory)
        var fixture = makeFixture(store: store, promptVersion: EvaluationRunner.judgePromptVersion)
        fixture.assessment.passingScore = 4
        fixture.run.assessments = [fixture.assessment]
        store.runs = [fixture.run]
        let invalid: [(EvaluationResultStatus, Int?)] = [
            (.passed, 3), (.failed, 4), (.failed, 0), (.passed, 5), (.unscored, 2), (.error, nil)
        ]
        for (status, score) in invalid {
            #expect(throws: EvaluationStoreError.self) {
                try store.markJudgmentIncorrect(
                    runID: fixture.run.id, assessmentID: fixture.assessment.id,
                    sampleID: fixture.run.results[0].id, correctedStatus: status, correctedScore: score,
                    reason: "Contradictory correction", collectAsJudgeCheck: status == .passed
                )
            }
        }
        #expect(store.suiteLocalState.humanCorrections.isEmpty)
        #expect(store.suiteLocalState.reviewedJudgeExamples.isEmpty)
    }

    /// Ambiguous identifiers or a changed selection must never redirect a correction to a different reply.
    @Test(arguments: ["repeat", "verdict", "identity", "selection", "detached", "assessment"])
    func correctionRequiresAnUnambiguousSelectedReply(change: String) throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = EvaluationStore(supportDirectory: directory)
        var fixture = makeFixture(store: store, promptVersion: EvaluationRunner.judgePromptVersion)
        var judgments = [fixture.assessment]
        switch change {
        case "repeat": fixture.run.results.append(fixture.run.results[0])
        case "verdict": judgments[0].samples.append(fixture.assessment.samples[0])
        case "identity": judgments[0].runID = UUID()
        case "selection":
            var newer = fixture.assessment
            newer.id = UUID()
            judgments.append(newer)
            fixture.run.selectedAssessmentID = newer.id
        case "detached": fixture.run.results.removeAll()
        default: judgments.append(fixture.assessment)
        }
        fixture.run.assessments = judgments
        store.runs = [fixture.run]
        #expect(throws: EvaluationStoreError.self) {
            try store.markJudgmentIncorrect(
                runID: fixture.run.id, assessmentID: fixture.assessment.id,
                sampleID: fixture.assessment.samples[0].sampleID, correctedStatus: .failed, correctedScore: 2,
                reason: "Do not apply to a stale selection", collectAsJudgeCheck: false
            )
        }
        #expect(store.suiteLocalState.humanCorrections.isEmpty)
    }

    /// Inspect the actual correction sheet and its readback in the selected result.
    @Test func correctionPresentation() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = EvaluationStore(supportDirectory: directory)
        var (run, assessment) = makeFixture(store: store, promptVersion: EvaluationRunner.judgePromptVersion)
        run.results[0].caseName = "Rollback"
        run.results[0].prompt = "Does rollback reverse database migrations?"
        run.results[0].expected = "No."
        run.results[0].response = "Database migrations are left in place by rollback."
        assessment.samples[0].status = .failed
        assessment.samples[0].score = 1
        assessment.samples[0].rationale = "The candidate contradicts the requirement."
        run.assessments = [assessment]
        store.runs = [run]
        store.selection = .run(run.id)
        let target = try #require(JudgmentTarget.choices(in: run, projectID: store.selectedProjectID).first)
        try await EntryPresentationTests.capture(JudgmentCorrectionView(store: store, target: target),
            named: "Correction", bounds: NSRect(x: 0, y: 0, width: 520, height: 600))
        var edit = JudgmentEdit(target: target)
        edit.reason = "Leaving migrations in place means they are not reversed."
        try edit.save(in: store)
        let detail = EvaluationResultDetail(result: run.effectiveResults[0], scoringMode: run.scoringMode, repetitions: 1,
            subjectModelName: "On device", modelConfiguration: nil,
            judgment: ReplyJudgmentView(store: store, target: target))
        try await EntryPresentationTests.capture(detail.padding(), named: "Reviewed reply")
    }

    @Test func failedCorrectionPersistenceRollsBackCorrectionAndReviewedExample() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = EvaluationStore(supportDirectory: directory)
        let fixture = makeFixture(store: store, promptVersion: EvaluationRunner.judgePromptVersion)
        let suiteDirectory = EvaluationWorkspacePersistence.suiteDirectory(
            supportDirectory: directory,
            projectID: store.selectedProjectID,
            suiteID: store.selectedSuiteID
        )
        let stateURL = suiteDirectory.appending(path: "state.json")
        try FileManager.default.createDirectory(at: stateURL, withIntermediateDirectories: true)

        #expect(throws: (any Error).self) {
            try store.markJudgmentIncorrect(
                runID: fixture.run.id,
                assessmentID: fixture.assessment.id,
                sampleID: fixture.run.results[0].id,
                correctedStatus: .failed,
                correctedScore: 2,
                reason: "The judge missed the requirement.",
                collectAsJudgeCheck: true
            )
        }
        #expect(store.suiteLocalState.humanCorrections.isEmpty)
        #expect(store.suiteLocalState.reviewedJudgeExamples.isEmpty)
    }

    /// Repeated answers keep their own correction across relaunch without affecting automatic totals.
    @Test func repeatedRepliesKeepSeparateCorrectionsOnReopen() async throws {
        let root = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = EvaluationStore(supportDirectory: root)
        var (run, assessment) = makeFixture(store: store, promptVersion: EvaluationRunner.judgePromptVersion)
        var second = run.results[0]
        second.id = UUID()
        second.repetition = 2
        second.response = "Second reply"
        run.repetitions = 2
        run.plannedSampleCount = 2
        run.results.append(second)
        var secondScore = assessment.samples[0]
        secondScore.id = UUID()
        secondScore.sampleID = second.id
        assessment.samples.insert(secondScore, at: 0)
        run.assessments = [assessment]
        store.runs = [run]
        store.selection = .run(run.id)
        let url = EvaluationWorkspacePersistence.suiteDirectory(
            supportDirectory: root, projectID: store.selectedProjectID, suiteID: store.selectedSuiteID
        ).appending(path: "Runs/\(run.id.uuidString).json")
        let originalBytes = try CanonicalJSON.data(for: run)
        try originalBytes.write(to: url)

        let choices = JudgmentTarget.choices(in: run, projectID: store.selectedProjectID)
        try #require(choices.count == 2)
        #expect(choices[0].title != choices[1].title)
        #expect(choices[1].title == "2. \(second.caseName) · Reply 2")
        #expect(choices[1].judgment.id == secondScore.id)
        var edit = JudgmentEdit(target: choices[1])
        #expect(!edit.keepExample)
        edit.status = .failed
        edit.score = 1
        edit.reason = "Check the second reply"
        store.runs[0].results[1].response = "Changed while editing"
        #expect(throws: EvaluationStoreError.self) { try edit.save(in: store) }
        store.runs = [run]
        store.runs[0].results[1].effectivePrompt = "Rewritten input"
        #expect(throws: EvaluationStoreError.self) { try edit.save(in: store) }
        store.runs = [run]
        store.runs[0].assessments?[0].samples[0].rationale = "New reasoning"
        #expect(throws: EvaluationStoreError.self) { try edit.save(in: store) }
        store.runs = [run]
        store.selection = .overview
        #expect(throws: EvaluationStoreError.self) { try edit.save(in: store) }
        #expect(store.suiteLocalState.humanCorrections.isEmpty)
        store.selection = .run(run.id)
        try edit.save(in: store)
        edit.keepExample = true
        edit.status = .unscored
        #expect(edit.score == nil && !edit.keepExample)
        edit.reason = "Only reply two lacks evidence"
        try edit.save(in: store)

        let restored = EvaluationStore(supportDirectory: root)
        let saved = try #require(restored.runs.first { $0.id == run.id })
        #expect(saved.passedCount == 2 && saved.failedCount == 0)
        #expect(try Data(contentsOf: url) == originalBytes)
        #expect(restored.suiteLocalState.reviewedJudgeExamples.isEmpty)
        #expect(restored.suiteLocalState.humanCorrections.count == 2)
        #expect(choices[0].latest(in: restored.suiteLocalState) == nil)
        #expect(choices[1].latest(in: restored.suiteLocalState)?.reason == edit.reason)
        let notes = RunCorrections(run: saved, projectID: restored.selectedProjectID,
                                   suiteID: restored.selectedSuiteID, state: restored.suiteLocalState)
        let report = RunReportPresentation(run: saved, corrections: notes)
        #expect(report.headline == "Review 1 disputed pass")
        #expect(report.nextStep.contains("Corrected"))
        #expect(notes.byReply == [second.id: restored.suiteLocalState.humanCorrections[1].id])
        #expect(ResultFilter.available(for: notes).contains(.corrected))
        let matches = saved.effectiveResults.filter { ResultFilter.corrected.includes($0, corrections: notes) }
        #expect(matches.map(\.id) == [second.id])
        var selected = saved.results.first?.id
        repairEditorSelection(selected, ids: matches.map(\.id)) { selected = $0 }
        #expect(selected == second.id)
        for action in ["Use as baseline", "This run meets the configured checks."] {
            let message = notes.decisionMessage(action)
            #expect(message.contains("1 disputed pass") && message.contains("automated scores") && message.contains(action))
        }
        restored.selection = .run(saved.id)
        let detail = RunDetailView(run: saved, store: restored, check: PromptCheck(), baselineRuns: [], openCase: { _ in })
        try await EntryPresentationTests.capture(detail, named: "Disputed pass", settle: .milliseconds(600),
            bounds: NSRect(x: 0, y: 0, width: 665, height: 680)) { host in
            /// The saved report has one editable field. Its trailing clear action must stay inside the pane.
            @MainActor func searchField(_ view: NSView) -> NSTextField? {
                if let field = view as? NSTextField, field.isEditable { return field }
                for child in view.subviews {
                    if let field = searchField(child) { return field }
                }
                return nil
            }
            let search = try #require(searchField(host))
            let frame = search.convert(search.bounds, to: host)
            #expect(frame.width > 80 && frame.minX >= 0)
            #expect(frame.maxX <= host.bounds.maxX - 20)
        }
        var alternate = choices[1].judgment
        alternate.id = UUID()
        assessment.id = UUID()
        assessment.samples = [alternate]
        run.assessments = [assessment]
        run.selectedAssessmentID = assessment.id
        let other = try #require(JudgmentTarget.choices(in: run, projectID: restored.selectedProjectID).first)
        #expect(other.latest(in: restored.suiteLocalState) == nil)
        let alternateNotes = RunCorrections(run: run, projectID: restored.selectedProjectID,
                                             suiteID: restored.selectedSuiteID, state: restored.suiteLocalState)
        #expect(alternateNotes.scope != notes.scope)
        #expect(!ResultFilter.available(for: alternateNotes).contains(.corrected))
        #expect(alternateNotes.decisionMessage("Original") == "Original")
    }

    /// A later assessment can use a different scorer than the original run. Its corrections belong beside the reply.
    @Test(arguments: [ScoringMode.exactMatch, .modelJudge])
    func exactRunKeepsSelectedAssessmentNote(mode: ScoringMode) throws {
        let root = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = EvaluationStore(supportDirectory: root)
        store.draftSuite.scoringMode = .exactMatch
        try #require(store.saveSuite())
        var (run, assessment) = makeFixture(store: store, promptVersion: EvaluationRunner.judgePromptVersion)
        run.scoringMode = .exactMatch
        run.projectID = store.selectedProjectID
        var scoring = store.suite
        scoring.scoringMode = mode
        assessment.scoringContract = try EvaluationScoringContract(suite: scoring)
        run.assessments = [assessment]
        let id = run.results[0].id
        store.runs = [run]
        let file = EvaluationWorkspacePersistence.suiteDirectory(
            supportDirectory: root, projectID: store.selectedProjectID, suiteID: store.selectedSuiteID
        ).appending(path: "Runs/\(run.id.uuidString).json")
        let bytes = try CanonicalJSON.data(for: run)
        try bytes.write(to: file)
        try store.markJudgmentIncorrect(runID: run.id, assessmentID: assessment.id, sampleID: id,
            correctedStatus: .failed, correctedScore: nil, reason: "Missing the deadline", collectAsJudgeCheck: false)
        let reopened = EvaluationStore(supportDirectory: root)
        let saved = try #require(reopened.runs.first)
        let corrections = RunCorrections(run: saved, projectID: reopened.selectedProjectID,
                                          suiteID: reopened.selectedSuiteID, state: reopened.suiteLocalState)
        try #require(corrections.disputedPasses == 1 && corrections.byReply[id] != nil)
        #expect(saved.reportScoringMode == mode)
        let reply = try #require(JudgmentTarget.savedReply(in: saved, id: id, store: reopened))
        #expect(reply.latest(in: reopened.suiteLocalState)?.reason == "Missing the deadline")
        #expect(try Data(contentsOf: file) == bytes)
        var foreign = saved
        foreign.projectID = UUID()
        #expect(JudgmentTarget.savedReply(in: foreign, id: id, store: reopened) == nil)
        reopened.runs = []
        #expect(JudgmentTarget.savedReply(in: saved, id: id, store: reopened) == nil)
    }

    /// A change to one reply can resolve the disagreement but must never rewrite the automatic assessment.
    @Test func disputedPassFollowsLatestMatchingCorrection() throws {
        let root = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = EvaluationStore(supportDirectory: root)
        var (run, assessment) = makeFixture(store: store, promptVersion: EvaluationRunner.judgePromptVersion)
        run.projectID = store.selectedProjectID
        let sampleID = run.results[0].id
        try store.markJudgmentIncorrect(runID: run.id, assessmentID: assessment.id, sampleID: sampleID,
                                        correctedStatus: .failed, correctedScore: 1, reason: "Omitted export",
                                        collectAsJudgeCheck: false)
        var state = store.suiteLocalState
        /// Project the current local evidence onto one selected saved run.
        func summary(_ value: EvaluationRun) -> RunCorrections {
            RunCorrections(run: value, projectID: store.selectedProjectID, suiteID: store.selectedSuiteID, state: state)
        }
        let original = summary(run)
        #expect(original.disputedPasses == 1)
        var changed = run
        changed.projectID = UUID()
        #expect(summary(changed).byReply.isEmpty)
        changed = run
        changed.suiteID = UUID()
        #expect(summary(changed).byReply.isEmpty)
        changed = run
        changed.assessments?[0].samples[0].score = 3
        #expect(summary(changed).byReply.isEmpty)
        changed.assessments = [assessment, assessment]
        #expect(summary(changed).byReply.isEmpty)
        changed = run
        changed.cancelled = true
        let cancelled = RunReportPresentation(run: changed, corrections: summary(changed))
        #expect(cancelled.headline.contains("cancelled") && cancelled.nextStep.contains("disputed pass"))
        var second = run.results[0]
        second.id = UUID()
        second.repetition = 2
        run.repetitions = 2
        run.results.append(second)
        run.plannedSampleCount = 2
        var score = assessment.samples[0]
        score.id = UUID()
        score.sampleID = second.id
        score.status = .failed
        score.score = 1
        assessment.samples.append(score)
        run.assessments = [assessment]
        #expect(run.passedCount == 1 && run.failedCount == 1)
        #expect(RunReportPresentation(run: run, corrections: summary(run)).headline.contains("disputed pass"))
        var latest = try #require(state.humanCorrections.first)
        latest.id = UUID()
        latest.correctedStatus = .passed
        latest.correctedScore = 3
        state.humanCorrections.append(latest)
        let reconciled = summary(run)
        #expect(reconciled.disputedPasses == 0 && reconciled.byReply == [sampleID: latest.id])
        #expect(reconciled != original && reconciled.decisionMessage("Original") == "Original")
        #expect(run.passedCount == 1 && run.failedCount == 1)
    }

    @Test func unscoredAndOldPromptCorrectionsPersistOnlyWithoutCollection() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = EvaluationStore(supportDirectory: directory)
        var fixture = makeFixture(store: store, promptVersion: EvaluationRunner.judgePromptVersion)

        try store.markJudgmentIncorrect(
            runID: fixture.run.id,
            assessmentID: fixture.assessment.id,
            sampleID: fixture.run.results[0].id,
            correctedStatus: .unscored,
            correctedScore: nil,
            reason: "The original response was not scorable.",
            collectAsJudgeCheck: false
        )

        fixture.assessment.promptVersion = "old-judge-prompt"
        fixture.run.assessments = [fixture.assessment]
        store.runs = [fixture.run]
        try store.markJudgmentIncorrect(
            runID: fixture.run.id,
            assessmentID: fixture.assessment.id,
            sampleID: fixture.run.results[0].id,
            correctedStatus: .failed,
            correctedScore: 1,
            reason: "The old prompt is still useful as human review.",
            collectAsJudgeCheck: false
        )

        #expect(store.suiteLocalState.humanCorrections.count == 2)
        #expect(store.suiteLocalState.humanCorrections[0].correctedStatus == .unscored)
        #expect(store.suiteLocalState.humanCorrections[1].correctedStatus == .failed)
        #expect(store.suiteLocalState.reviewedJudgeExamples.isEmpty)
    }

    @Test func unscoredAndOldPromptCorrectionsAreRejectedOnlyWhenCollected() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = EvaluationStore(supportDirectory: directory)
        var fixture = makeFixture(store: store, promptVersion: EvaluationRunner.judgePromptVersion)

        #expect(throws: EvaluationStoreError.self) {
            try store.markJudgmentIncorrect(
                runID: fixture.run.id,
                assessmentID: fixture.assessment.id,
                sampleID: fixture.run.results[0].id,
                correctedStatus: .unscored,
                correctedScore: nil,
                reason: "Cannot use an unscored check.",
                collectAsJudgeCheck: true
            )
        }

        fixture.assessment.promptVersion = "old-judge-prompt"
        fixture.run.assessments = [fixture.assessment]
        store.runs = [fixture.run]
        #expect(throws: EvaluationStoreError.self) {
            try store.markJudgmentIncorrect(
                runID: fixture.run.id,
                assessmentID: fixture.assessment.id,
                sampleID: fixture.run.results[0].id,
                correctedStatus: .failed,
                correctedScore: 1,
                reason: "Cannot use an old prompt check.",
                collectAsJudgeCheck: true
            )
        }
        #expect(store.suiteLocalState.humanCorrections.isEmpty)
        #expect(store.suiteLocalState.reviewedJudgeExamples.isEmpty)
    }

    private func makeFixture(
        store: EvaluationStore,
        promptVersion: String
    ) -> (run: EvaluationRun, assessment: EvaluationAssessment) {
        let evaluationCase = store.suite.cases[0]
        let now = Date()
        let result = EvaluationSampleResult(
            caseID: evaluationCase.id,
            caseName: evaluationCase.name,
            repetition: 1,
            prompt: evaluationCase.prompt,
            expected: evaluationCase.expected,
            response: "A complete subject response.",
            status: .passed,
            score: 4,
            rationale: nil,
            durationMilliseconds: 1,
            usage: .init(),
            judgeDurationMilliseconds: nil,
            judgeUsage: nil,
            errorCategory: nil,
            errorMessage: nil,
            judgeErrorCategory: nil,
            judgeErrorMessage: nil
        )
        var run = EvaluationRun(
            id: UUID(),
            suiteID: store.suite.id,
            suiteName: store.suite.name,
            suiteVersion: store.suite.version,
            instructions: store.suite.instructions,
            criteria: store.suite.criteria,
            scoringMode: .modelJudge,
            repetitions: 1,
            judgePromptVersion: EvaluationRunner.judgePromptVersion,
            judgePassingScore: EvaluationSuite.judgePassingScore,
            plannedSampleCount: 1,
            suiteRevision: store.suiteRevision,
            plannedCases: store.suite.cases,
            startedAt: now,
            completedAt: now,
            cancelled: false,
            terminationReason: nil,
            environment: .init(operatingSystem: "Test", locale: "en", model: "Fixture", modelContextSize: 1),
            attachments: [],
            results: [result]
        )
        let judge = EvaluationJudgeIdentity(
            mode: .connection,
            connectionID: UUID(),
            connectionName: "Fixture",
            endpointKind: .customCompatible,
            baseURL: "https://judge.example",
            requestedModelID: "judge-v1",
            reportedModelID: "judge-v1",
            provider: "fixture",
            providerOrder: []
        )
        let assessment = EvaluationAssessment(
            id: UUID(),
            runID: run.id,
            createdAt: now,
            origin: .reassessment,
            judge: judge,
            promptVersion: promptVersion,
            rubric: store.suite.criteria,
            passingScore: EvaluationSuite.judgePassingScore,
            samples: [
                .init(
                    id: UUID(),
                    sampleID: result.id,
                    status: .passed,
                    score: 4,
                    rationale: "Fixture",
                    trace: nil,
                    errorCategory: nil,
                    errorMessage: nil,
                    usage: nil,
                    durationMilliseconds: 1
                )
            ],
            totalUsage: nil,
            durationMilliseconds: 1,
            cost: .init(availability: .unavailable, usd: nil, explanation: "Fixture"),
            supersedesAssessmentID: nil,
            scoringContract: try? EvaluationScoringContract(suite: store.suite)
        )
        run.assessments = [assessment]
        run.selectedAssessmentID = assessment.id
        store.runs = [run]
        return (run, assessment)
    }

    private func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    }
}
