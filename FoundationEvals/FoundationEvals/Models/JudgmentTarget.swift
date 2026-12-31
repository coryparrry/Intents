import Foundation

extension EvaluationRun {
    /// Scoring mode used to label the visible results in the Mac report.
    var reportScoringMode: ScoringMode {
        guard let selected = selectedAssessment, selected.runID == id,
              assessments?.count(where: { $0.id == selected.id }) == 1 else { return scoringMode }
        return selected.scoringContract?.scoringMode ?? scoringMode
    }
}

/// One selected assessment of one recorded reply. The editor keeps this value while its sheet is open.
struct JudgmentTarget: Identifiable {
    let projectID: UUID
    let suiteID: UUID
    let runID: UUID
    let assessmentID: UUID
    let promptVersion: String
    let passingScore: Int
    let reply: EvaluationSampleResult
    let judgment: EvaluationSampleAssessment
    let instructions: String
    let scoring: ScoringMode
    private let rubric: String
    private let model: EvaluationModelConfiguration?
    private let contract: EvaluationScoringContract?
    private let evidence: EvaluationSubjectEvidenceSnapshot?
    private let assessedDigest: String?
    let position: Int

    var id: UUID { reply.id }
    var title: String { "\(position). \(reply.caseName) · Reply \(reply.repetition)" }

    /// Match scores by sample identity in reply order, including renamed and repeated cases.
    /// Refuse ambiguous evidence just as the report does when projecting an assessment.
    static func choices(in run: EvaluationRun, projectID: UUID) -> [Self] {
        guard run.projectID == nil || run.projectID == projectID,
              let assessment = run.selectedAssessment, assessment.runID == run.id,
              run.assessments?.count(where: { $0.id == assessment.id }) == 1,
              Set(assessment.samples.map(\.sampleID)).count == assessment.samples.count,
              Set(run.results.map(\.id)).count == run.results.count else { return [] }
        let scores = Dictionary(uniqueKeysWithValues: assessment.samples.map { ($0.sampleID, $0) })
        return run.results.enumerated().compactMap { index, result in
            guard let sample = scores[result.id] else { return nil }
            return Self(projectID: projectID, suiteID: run.suiteID, runID: run.id,
                        assessmentID: assessment.id, promptVersion: assessment.promptVersion,
                        passingScore: assessment.passingScore, reply: result, judgment: sample,
                        instructions: run.instructions, scoring: assessment.scoringContract?.scoringMode ?? run.scoringMode,
                        rubric: assessment.rubric, model: run.execution?.configuration ?? run.suiteDefinition?.modelConfiguration,
                        contract: assessment.scoringContract, evidence: run.subjectEvidence,
                        assessedDigest: assessment.subjectEvidenceDigest, position: index + 1)
        }
    }

    /// Only saved results from the selected suite own human corrections. Batch details share the read-only view.
    @MainActor static func savedReply(in run: EvaluationRun, id: UUID, store: EvaluationStore) -> Self? {
        guard run.suiteID == store.selectedSuiteID,
              store.runs.count(where: { $0.id == run.id }) == 1 else { return nil }
        return choices(in: run, projectID: store.selectedProjectID).first { $0.id == id }
    }

    /// Preview the selected reply with its recorded request and visible conversation history.
    var toolSource: PromptToolSource {
        .recorded(reply.prompt, effective: reply.effectivePrompt, instructions: instructions, scoring: scoring,
                  expected: reply.expected, earlier: reply.featureTrace?.conversation?.finalToolSetup ?? [], model: model)
    }

    /// A human can omit the score. When supplied it must agree with the assessment's own threshold.
    func scores(for status: EvaluationResultStatus) -> [Int] {
        guard (1...4).contains(passingScore) else { return [] }
        return (1...4).filter {
            status == .passed && $0 >= passingScore || status == .failed && $0 < passingScore
        }
    }

    /// Retain the exact input, reply and judgment identity through selection and storage changes.
    func matches(_ current: Self) -> Bool {
        projectID == current.projectID && suiteID == current.suiteID && runID == current.runID
            && assessmentID == current.assessmentID && judgment.id == current.judgment.id
            && id == current.id && reply.caseID == current.reply.caseID && reply.repetition == current.reply.repetition
            && position == current.position && reply.caseName.utf8.elementsEqual(current.reply.caseName.utf8)
            && reply.prompt.utf8.elementsEqual(current.reply.prompt.utf8)
            && reply.effectivePrompt.map { Data($0.utf8) } == current.reply.effectivePrompt.map { Data($0.utf8) }
            && reply.expected.utf8.elementsEqual(current.reply.expected.utf8)
            && reply.response.utf8.elementsEqual(current.reply.response.utf8)
            && judgment.status == current.judgment.status && judgment.score == current.judgment.score
            && judgment.rationale.map { Data($0.utf8) } == current.judgment.rationale.map { Data($0.utf8) }
            && rubric.utf8.elementsEqual(current.rubric.utf8)
            && contract == current.contract && assessedDigest == current.assessedDigest
            && evidence?.digest == current.evidence?.digest && instructions.utf8.elementsEqual(current.instructions.utf8)
            && passingScore == current.passingScore && promptVersion == current.promptVersion
    }

    /// Corrections are append-only, separate from automatic scores and specific to the displayed assessment.
    func latest(in state: EvaluationSuiteLocalState) -> EvaluationHumanCorrection? {
        let last = state.humanCorrections.last { $0.runID == runID && $0.assessmentID == assessmentID && $0.sampleID == id }
        return matching(last)
    }

    /// Require the original score as well as the identifiers when projecting local notes onto saved evidence.
    fileprivate func matching(_ note: EvaluationHumanCorrection?) -> EvaluationHumanCorrection? {
        guard let note, note.runID == runID, note.assessmentID == assessmentID, note.sampleID == id,
              note.originalStatus == judgment.status, note.originalScore == judgment.score else { return nil }
        return note
    }

    /// A saved example is independent of the latest note. Only match this assessment of this reply.
    func retainedExamples(in state: EvaluationSuiteLocalState) -> RetainedJudgeExamples {
        let key = RetainedJudgeExamples.Key(run: runID, assessment: assessmentID, sample: id)
        return RetainedJudgeExamples(key: key, in: state)
    }

    /// Share the reason for ineligibility between the correction sheet and the final write.
    func collectionIssue(for status: EvaluationResultStatus, retained: RetainedJudgeExamples? = nil) -> String? {
        guard reply.hasCompleteSubjectEvidenceForJudging else {
            return "Only a complete saved subject response can become a known-good judge check."
        }
        guard status == .passed || status == .failed else {
            return "A known-good judge check must use a passed or failed corrected status."
        }
        guard promptVersion == EvaluationRunner.judgePromptVersion else {
            return "Only an assessment using the current judge prompt can become a known-good judge check."
        }
        guard let contract, contract.scoringMode == .modelJudge,
              contract.judgePromptVersion == promptVersion, contract.judgePassingScore == passingScore,
              let evidence, evidence.hasValidDigest, assessedDigest == evidence.digest,
              evidence.instructions.utf8.elementsEqual(instructions.utf8),
              let reconstructed = try? EvaluationScoringContract(scoringMode: .modelJudge,
                  rubricCriteria: rubric.split(whereSeparator: \Character.isNewline)
                      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty },
                  judgePromptVersion: promptVersion,
                  judgePassingScore: passingScore, cases: evidence.cases),
              reconstructed == contract,
              evidence.cases.count(where: { $0.id == reply.caseID }) == 1,
              let original = evidence.cases.first(where: { $0.id == reply.caseID }),
              original.prompt.utf8.elementsEqual(reply.prompt.utf8),
              original.expected.utf8.elementsEqual(reply.expected.utf8) else {
            return "Choose a current AI rubric assessment with matching saved evidence before adding a judge check."
        }
        return retained?.correctionIssue(for: status)
    }
}

/// Calibration examples outlive edits to annotations. Enrollment must preserve the original examples.
struct RetainedJudgeExamples {
    struct Key: Hashable {
        let run: UUID
        let assessment: UUID
        let sample: UUID
    }

    private let examples: [EvaluationReviewedJudgeExample]

    /// Keep separate assessments independent even when they use the same recorded reply.
    init(key: Key, in state: EvaluationSuiteLocalState) {
        examples = state.reviewedJudgeExamples.filter { $0.sourceKey == key }
    }

    var reminder: String? {
        guard let first = examples.first else { return nil }
        let verdict = examples.contains { $0.expectedStatus != first.expectedStatus }
            ? "This reply has conflicting verdicts in Judge checks."
            : "Judge checks will still use “\(first.expectedStatus.rawValue)” for this reply."
        return "\(verdict) To change the verdict, remove the old example in Review → Judge checks (assessment \(first.sourceAssessmentID.uuidString.prefix(8)))."
    }

    /// Preserve one matching example from each source. Repeating a correction must not increase its weight.
    func correctionIssue(for status: EvaluationResultStatus) -> String? {
        examples.contains { $0.reviewSource == nil || $0.expectedStatus != status } ? reminder : nil
    }

    /// A repeat request for the identical sample review can move its case group without replacing its identity.
    /// A changed review or contradictory correction needs an explicit removal in Judge checks first.
    func needsEnrollment(of review: EvaluationReviewedJudgeExample) throws -> Bool {
        let previous = examples.filter { $0.reviewSource != nil }
        guard review.reviewSource != nil, previous.count <= 1,
              examples.allSatisfy({ $0.expectedStatus == review.expectedStatus }),
              previous.allSatisfy({
                  $0.reviewSource == review.reviewSource && $0.reason.utf8.elementsEqual(review.reason.utf8)
                      && $0.scoringContract == review.scoringContract && $0.subjectEvidenceDigest == review.subjectEvidenceDigest
              }) else {
            throw EvaluationReviewError.invalid(
                "This reply already has a different judge example. Check the saved verdict and reason in Review → Judge checks. Remove the old example before replacing it.")
        }
        return previous.isEmpty
    }

    /// Flag historical contradictions without changing the examples or the automatic scores.
    static func conflicts(in examples: [EvaluationReviewedJudgeExample]) -> Set<Key> {
        let groups = Dictionary(grouping: examples, by: \.sourceKey)
        return Set(groups.compactMap { key, entries in
            guard let first = entries.first else { return nil }
            return entries.contains { $0.expectedStatus != first.expectedStatus } ? key : nil
        })
    }
}

extension EvaluationReviewedJudgeExample {
    var sourceKey: RetainedJudgeExamples.Key {
        .init(run: sourceRunID, assessment: sourceAssessmentID, sample: sampleID)
    }
}

/// The latest local annotation per reply of the selected assessment. This never rescores a run.
struct RunCorrections: Equatable {
    struct Scope: Hashable {
        let projectID: UUID
        let suiteID: UUID
        let runID: UUID
        let assessmentID: UUID?
    }

    let scope: Scope
    private(set) var byReply: [UUID: UUID] = [:]
    private(set) var disputedPasses = 0

    /// Follow append order, including when two corrections have the same timestamp. Visiting a report is read-only.
    init(run: EvaluationRun, projectID: UUID, suiteID: UUID, state: EvaluationSuiteLocalState) {
        scope = Scope(projectID: projectID, suiteID: suiteID, runID: run.id,
                      assessmentID: run.selectedAssessmentID ?? run.selectedAssessment?.id)
        guard run.suiteID == suiteID, let assessmentID = scope.assessmentID else { return }
        var latest: [UUID: EvaluationHumanCorrection] = [:]
        for note in state.humanCorrections where note.runID == run.id && note.assessmentID == assessmentID {
            latest[note.sampleID] = note
        }
        guard !latest.isEmpty else { return }
        for target in JudgmentTarget.choices(in: run, projectID: projectID) {
            guard let note = target.matching(latest[target.id]) else { continue }
            byReply[target.id] = note.id
            if target.judgment.status == .passed && note.correctedStatus != .passed {
                disputedPasses += 1
            }
        }
    }

    var disputeHeadline: String? {
        guard disputedPasses > 0 else { return nil }
        return disputedPasses == 1 ? "Review 1 disputed pass" : "Review \(disputedPasses) disputed passes"
    }

    /// Carry the disagreement into the existing decision text, without changing eligibility or the automatic verdict.
    func decisionMessage(_ original: String) -> String {
        guard let disputeHeadline else { return original }
        return "\(disputeHeadline). Release checks still use the automated scores.\n\n\(original)"
    }
}

/// A correction never adds a replay example unless the reviewer chooses to keep one.
struct JudgmentEdit {
    let target: JudgmentTarget
    var status: EvaluationResultStatus {
        didSet {
            if status != oldValue { score = nil }
            if target.collectionIssue(for: status) != nil { keepExample = false }
        }
    }
    var score: Int?
    var reason = ""
    var reviewer = ""
    var keepExample = false

    /// Start with the opposite verdict and leave the optional score to the reviewer.
    init(target: JudgmentTarget) {
        self.target = target
        status = target.judgment.status == .passed ? .failed : .passed
    }

    /// Revalidate the original target at the store boundary, keeping this draft intact if writing fails.
    @MainActor func save(in store: EvaluationStore) throws {
        try store.markJudgmentIncorrect(
            runID: target.runID, assessmentID: target.assessmentID, sampleID: target.id,
            correctedStatus: status, correctedScore: score, reason: reason,
            reviewer: reviewer.isEmpty ? nil : reviewer, collectAsJudgeCheck: keepExample, reviewed: target
        )
    }
}
