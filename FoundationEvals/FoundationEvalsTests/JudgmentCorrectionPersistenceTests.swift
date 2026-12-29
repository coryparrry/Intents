import Foundation
import Testing
@testable import FoundationEvals

@MainActor
struct JudgmentCorrectionPersistenceTests {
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
