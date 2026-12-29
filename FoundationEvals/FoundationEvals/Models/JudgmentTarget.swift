import Foundation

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
                        passingScore: assessment.passingScore, reply: result, judgment: sample, position: index + 1)
        }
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
            && passingScore == current.passingScore && promptVersion == current.promptVersion
    }

    /// Corrections are append-only, separate from automatic scores and specific to the displayed assessment.
    func latest(in state: EvaluationSuiteLocalState) -> EvaluationHumanCorrection? {
        state.humanCorrections.last { $0.runID == runID && $0.assessmentID == assessmentID && $0.sampleID == id }
    }

    /// Share the reason for ineligibility between the correction sheet and the final write.
    func collectionIssue(for status: EvaluationResultStatus) -> String? {
        guard reply.hasCompleteSubjectEvidenceForJudging else {
            return "Only a complete saved subject response can become a known-good judge check."
        }
        guard status == .passed || status == .failed else {
            return "A known-good judge check must use a passed or failed corrected status."
        }
        guard promptVersion == EvaluationRunner.judgePromptVersion else {
            return "Only an assessment using the current judge prompt can become a known-good judge check."
        }
        return nil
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
