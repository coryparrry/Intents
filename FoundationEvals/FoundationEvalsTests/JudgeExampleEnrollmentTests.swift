import Foundation
import SwiftUI
import Testing
@testable import FoundationEvals

@MainActor
struct JudgeExampleEnrollmentTests {
    /// Exercise both entry points with a real persisted run and keep the original reviewed evidence on disk.
    private func setup(at root: URL) throws -> (EvaluationStore, ReviewFixture) {
        let store = EvaluationStore(supportDirectory: root)
        store.draftSuite.scoringMode = .modelJudge
        try #require(store.saveSuite())
        var fixture = try ReviewFixture(suite: store.suite)
        let first = try fixture.addAssessment()
        let second = try fixture.addAssessment()
        fixture.run.assessments = [first, second]
        fixture.run.selectedAssessmentID = first.id
        store.runs = [fixture.run]
        let directory = EvaluationWorkspacePersistence.suiteDirectory(
            supportDirectory: root, projectID: store.selectedProjectID, suiteID: store.selectedSuiteID)
        try CanonicalJSON.data(for: fixture.run).write(to: directory.appending(path: "Runs/\(fixture.run.id).json"))
        return (store, fixture)
    }

    /// Use the exact enrollment boundary from the report without changing the human sample review.
    private func correct(_ store: EvaluationStore, status: EvaluationResultStatus, collect: Bool = true) throws {
        let run = try #require(store.runs.first)
        let assessment = try #require(run.selectedAssessment)
        try store.markJudgmentIncorrect(runID: run.id, assessmentID: assessment.id, sampleID: run.results[0].id,
                                        correctedStatus: status, correctedScore: nil,
                                        reason: "Human correction", collectAsJudgeCheck: collect)
    }

    /// A note may survive incomplete evidence, but enrollment must fail atomically.
    @Test(arguments: ["mode", "missing", "stale", "corrupt", "threshold", "cases", "rubric", "prompt", "expected"])
    func invalidCalibrationSource(_ defect: String) throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let (store, fixture) = try setup(at: root)
        var run = fixture.run
        switch defect {
        case "mode": run.assessments?[0].scoringContract?.scoringMode = .exactMatch
        case "missing": run.subjectEvidence = nil
        case "stale": run.assessments?[0].subjectEvidenceDigest = "old"
        case "rubric": run.assessments?[0].rubric += "Different"
        case "prompt": run.results[0].prompt += "Edited"
        case "expected": run.results[0].expected += "Edited"
        case "cases": run.assessments?[0].scoringContract?.casesDigest = "changed"
        case "threshold": run.assessments?[0].scoringContract?.judgePassingScore = 1
        default: run.subjectEvidence?.instructions += "Changed"
        }
        store.runs = [run]
        let target = try #require(JudgmentTarget.choices(in: run, projectID: store.selectedProjectID).first)
        #expect(target.collectionIssue(for: .failed) != nil)
        #expect(throws: (any Error).self) { try correct(store, status: .failed) }
        #expect(store.suiteLocalState.humanCorrections.isEmpty)
        #expect(store.suiteLocalState.reviewedJudgeExamples.isEmpty)
        try correct(store, status: .failed, collect: false)
        #expect(store.suiteLocalState.humanCorrections.count == 1)
    }

    /// A fresh annotation cannot make an altered assessment or case suitable for calibration.
    @Test(arguments: ["rubric", "prompt", "expected"])
    func reviewCannotEnrollAlteredEvidence(_ field: String) throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let (store, original) = try setup(at: root)
        var fixture = original
        switch field {
        case "rubric": fixture.run.assessments?[0].rubric += "Different"
        case "prompt": fixture.run.results[0].prompt += "Edited"
        default: fixture.run.results[0].expected += "Edited"
        }
        store.runs = [fixture.run]
        let annotation = fixture.annotation(verdict: .failed)
        try store.saveReview(annotation)
        #expect(throws: EvaluationReviewError.self) {
            try store.addReviewToJudgeChecks(reviewID: annotation.id, partition: .development)
        }
        #expect(store.suiteLocalState.reviewedJudgeExamples.isEmpty)
        #expect(store.suiteLocalState.review.annotations.first?.id == annotation.id)
    }

    /// Even a matching manifest cannot enroll a missing image from a saved run.
    @Test func missingJudgeImage() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let (store, fixture) = try setup(at: root)
        var run = fixture.run
        var evidence = try #require(run.subjectEvidence)
        evidence.attachments = [.init(id: UUID(), name: "Missing", kind: .image, byteCount: 10, sha256: "missing")]
        evidence.digest = try EvaluationSubjectEvidenceSnapshot.digest(instructions: evidence.instructions,
            cases: evidence.cases, attachments: evidence.attachments)
        run.subjectEvidence = evidence
        run.assessments?[0].subjectEvidenceDigest = evidence.digest
        store.runs = [run]
        #expect(throws: (any Error).self) { try correct(store, status: .failed) }
        #expect(store.suiteLocalState.humanCorrections.isEmpty && store.suiteLocalState.reviewedJudgeExamples.isEmpty)
    }

    /// A confirming note must not hide the recovery step for a cancelled run.
    @Test func incompleteCorrectedReport() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let (store, fixture) = try setup(at: root)
        try correct(store, status: .passed, collect: false)
        var run = fixture.run
        run.cancelled = true
        let notes = RunCorrections(run: run, projectID: store.selectedProjectID, suiteID: run.suiteID, state: store.suiteLocalState)
        let step = RunReportPresentation(run: run, corrections: notes).nextStep
        #expect(step.contains("Corrected") && step.contains("start a new run"))
    }

    /// The order of a saved sample review and a correction must not decide which evidence survives.
    @Test(arguments: [EvaluationReviewVerdict.failed, .passed], [EvaluationResultStatus.failed, .passed])
    func enrollmentOrder(review: EvaluationReviewVerdict, correction: EvaluationResultStatus) throws {
        for reviewFirst in [true, false] {
            let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: root) }
            let (store, fixture) = try setup(at: root)
            let annotation = fixture.annotation(verdict: review)
            try store.saveReview(annotation)
            /// Use the sample-review menu or the correction sheet in either order.
            func enroll(review: Bool) throws {
                if review { try store.addReviewToJudgeChecks(reviewID: annotation.id, partition: .test) }
                else { try correct(store, status: correction) }
            }
            try enroll(review: reviewFirst)
            let first = try #require(store.suiteLocalState.reviewedJudgeExamples.first)
            let original = try CanonicalJSON.data(for: store.suiteLocalState)
            if review.resultStatus == correction {
                try enroll(review: !reviewFirst)
                let examples = store.suiteLocalState.reviewedJudgeExamples
                #expect(examples.count == 2 && examples.contains { $0.id == first.id })
                #expect(examples.allSatisfy { $0.partition == .test && $0.expectedStatus == correction })
            } else {
                #expect(throws: (any Error).self) { try enroll(review: !reviewFirst) }
                #expect(try CanonicalJSON.data(for: store.suiteLocalState) == original)
                let reopened = EvaluationStore(supportDirectory: root)
                #expect(reopened.suiteLocalState.reviewedJudgeExamples.map(\.id) == [first.id])
                #expect(reopened.suiteLocalState.humanCorrections.count == (reviewFirst ? 0 : 1))
                try store.removeJudgeCheckExample(id: first.id)
                try enroll(review: !reviewFirst)
                #expect(store.suiteLocalState.reviewedJudgeExamples.count == 1)
            }
            #expect(store.suiteLocalState.review.annotations.map(\.id) == [annotation.id])
            #expect(store.suiteLocalState.humanCorrections.count == 1)
        }
    }

    /// Repeated corrections may annotate a reply again, but must never silently count it twice.
    @Test(arguments: [EvaluationResultStatus.passed, .failed], [EvaluationResultStatus.passed, .failed])
    func repeatedCorrection(first: EvaluationResultStatus, next: EvaluationResultStatus) throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let (store, _) = try setup(at: root)
        try correct(store, status: first)
        let saved = try CanonicalJSON.data(for: store.suiteLocalState)
        #expect(throws: (any Error).self) { try correct(store, status: next) }
        #expect(try CanonicalJSON.data(for: store.suiteLocalState) == saved)
        try correct(store, status: next, collect: false)
        let reopened = EvaluationStore(supportDirectory: root)
        #expect(reopened.suiteLocalState.humanCorrections.map(\.correctedStatus) == [first, next])
        #expect(reopened.suiteLocalState.reviewedJudgeExamples.map(\.expectedStatus) == [first])
    }

    /// Reusing a review may move the case group, but cannot replace a different saved assessment or edited snapshot.
    @Test(arguments: ["verdict", "note", "reviewID"])
    func enrollmentPreservesOtherAssessments(change: String) throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let (store, fixture) = try setup(at: root)
        try correct(store, status: .failed)
        let old = try #require(store.suiteLocalState.reviewedJudgeExamples.first)
        var selected = fixture.run
        selected.selectedAssessmentID = try #require(selected.assessments?.last?.id)
        store.runs = [selected]
        var annotation = fixture.annotation(verdict: .passed)
        try store.saveReview(annotation)
        try store.addReviewToJudgeChecks(reviewID: annotation.id, partition: .development)
        let current = try #require(store.suiteLocalState.reviewedJudgeExamples.last)
        #expect(current.sourceAssessmentID != old.sourceAssessmentID)
        try store.addReviewToJudgeChecks(reviewID: annotation.id, partition: .test)
        let examples = store.suiteLocalState.reviewedJudgeExamples
        #expect(examples.map(\.id) == [old.id, current.id])
        #expect(examples.allSatisfy { $0.partition == .test })
        switch change {
        case "verdict": annotation.verdict = .failed
        case "note": annotation.note = "Changed reason"
        default: annotation.id = UUID()
        }
        try store.saveReview(annotation)
        let saved = try CanonicalJSON.data(for: store.suiteLocalState)
        #expect(throws: EvaluationReviewError.self) {
            try store.addReviewToJudgeChecks(reviewID: annotation.id, partition: .development)
        }
        #expect(try CanonicalJSON.data(for: store.suiteLocalState) == saved)
        let reopened = EvaluationStore(supportDirectory: root)
        #expect(reopened.suiteLocalState.reviewedJudgeExamples.map(\.id) == [old.id, current.id])
    }

    /// Exercise the in-process connector for a matching review and the attempted enrollment of its opposite.
    @Test(arguments: [EvaluationReviewVerdict.failed, .passed])
    func connectorPreservesCorrection(verdict: EvaluationReviewVerdict) async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let (store, fixture) = try setup(at: root)
        try correct(store, status: .failed)
        let example = try #require(store.suiteLocalState.reviewedJudgeExamples.first)
        let annotation = fixture.annotation(verdict: verdict)
        try store.saveReview(annotation)
        let control = EvaluationAppControl(store: store, isolatedStorage: root)
        let call = try MCPToolCatalog.parse(name: "eval_judge_check_add", arguments: .object([
            "operationID": .string(UUID().uuidString),
            "expectedWorkspaceRevision": .string(try MCPWorkspaceControl.revision(store)),
            "projectID": .string(store.selectedProjectID.uuidString),
            "suiteID": .string(store.selectedSuiteID.uuidString),
            "expectedRevision": .string(store.suiteRevision),
            "reviewID": .string(annotation.id.uuidString),
            "partition": .string("test")
        ]))
        let result = await MCPStoreAuthority.make(store: store, control: control).call(call)
        await control.mcp.closeAndWait()
        #expect(result.isError == (verdict == .passed))
        let reopened = EvaluationStore(supportDirectory: root)
        let examples = reopened.suiteLocalState.reviewedJudgeExamples
        #expect(examples.first?.id == example.id)
        #expect(examples.first?.partition == (verdict == .passed ? .development : .test))
        #expect(examples.count == (verdict == .passed ? 1 : 2))
    }

    /// A retained label follows only the same run, assessment and sample. Legacy conflicts are read-only on load.
    @Test func retainedVerdicts() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let (store, fixture) = try setup(at: root)
        let target = try #require(JudgmentTarget.choices(in: fixture.run, projectID: store.selectedProjectID).first)
        try correct(store, status: .failed)
        let original = try #require(store.suiteLocalState.reviewedJudgeExamples.first)
        let existing = target.retainedExamples(in: store.suiteLocalState)
        #expect(existing.reminder?.contains("failed") == true)
        #expect(target.collectionIssue(for: .passed, retained: existing) != nil)
        #expect(target.collectionIssue(for: .failed, retained: existing) != nil)
        try await EntryPresentationTests.capture(JudgmentCorrectionView(store: store, target: target),
            named: "Retained example", bounds: NSRect(x: 0, y: 0, width: 520, height: 640))
        var contrary = original
        contrary.id = UUID()
        contrary.expectedStatus = .passed
        contrary.reason = "Later expectation"
        for key in [\EvaluationReviewedJudgeExample.sourceRunID, \.sourceAssessmentID, \.sampleID] {
            var other = contrary
            other[keyPath: key] = UUID()
            #expect(RetainedJudgeExamples.conflicts(in: [original, other]).isEmpty)
            var detached = store.suiteLocalState
            detached.reviewedJudgeExamples = [other]
            #expect(target.retainedExamples(in: detached).reminder == nil)
        }
        var legacy = store.suiteLocalState
        legacy.reviewedJudgeExamples.append(contrary)
        try store.commitReviewLocalState(legacy)
        let restored = EvaluationStore(supportDirectory: root)
        let both = restored.suiteLocalState.reviewedJudgeExamples
        for row in both {
            #expect(ReviewJudgeChecksPane.warning(for: row, conflicts: RetainedJudgeExamples.conflicts(in: both)) ==
                    "Conflicting verdicts. Remove the outdated example before replay.")
        }
        #expect(RetainedJudgeExamples.conflicts(in: both) == [original.sourceKey])
        #expect(target.retainedExamples(in: restored.suiteLocalState).reminder?.contains("conflicting") == true)
        try await EntryPresentationTests.capture(ReviewJudgeChecksPane(store: restored, showSamples: {}).padding(),
            named: "Conflicting examples", bounds: NSRect(x: 0, y: 0, width: 660, height: 640))
        #expect(restored.suiteLocalState.reviewedJudgeExamples.map(\.id) == [original.id, contrary.id])
        try restored.removeJudgeCheckExample(id: original.id)
        #expect(ReviewJudgeChecksPane.warning(for: contrary, conflicts:
            RetainedJudgeExamples.conflicts(in: restored.suiteLocalState.reviewedJudgeExamples)) == nil)
        #expect(RetainedJudgeExamples.conflicts(in: restored.suiteLocalState.reviewedJudgeExamples).isEmpty)
        #expect(restored.suiteLocalState.humanCorrections.count == 1)
    }
}
