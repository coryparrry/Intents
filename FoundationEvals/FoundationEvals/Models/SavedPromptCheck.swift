import Foundation

/// A text-only handoff. No run metadata or generated reply is inserted into a new model request.
struct SavedPromptCheck: Equatable {
    let projectID: UUID
    let suiteID: UUID
    let runID: UUID
    let sampleID: UUID
    let caseID: UUID
    let repetition: Int
    let input: PromptCheckInput
    let difference: String
    private let response: Data

    /// Offer this action only when the saved plain-text evidence agrees with both the request and the result.
    init?(run: EvaluationRun, sampleID: UUID) {
        guard let projectID = run.projectID, let definition = run.suiteDefinition,
              definition.id == run.suiteID, definition.instructions.utf8.elementsEqual(run.instructions.utf8),
              run.scoringMode == .exactMatch, definition.scoringMode == .exactMatch,
              run.developerExecution == nil, run.attachments.isEmpty, run.selectedAssessmentID == nil,
              run.assessments?.isEmpty != false, !run.cancelled, !run.stoppedEarly,
              let execution = run.execution, execution.toolNames.isEmpty,
              execution.configuration == definition.modelConfiguration,
              execution.configuration.provider == .onDevice, execution.configuration.customization == nil,
              execution.features == EvaluationFeatureConfiguration(), definition.features == execution.features,
              run.results.count(where: { $0.id == sampleID }) == 1,
              let sample = run.results.first(where: { $0.id == sampleID }),
              sample.status == .failed, sample.responseWasCaptured == true, sample.hasCompleteSubjectEvidenceForJudging,
              sample.judgeErrorCategory == nil, sample.judgeErrorMessage == nil, sample.refusal == nil,
              sample.structuredFeatureEvidence == nil, sample.fieldAssertionResults?.isEmpty != false,
              sample.toolCalls?.isEmpty != false, Self.isPlainText(sample.featureTrace),
              let sent = sample.effectivePrompt, sent.utf8.elementsEqual(sample.prompt.utf8),
              let planned = run.plannedCases, Self.matches(sample, in: planned), Self.matches(sample, in: definition.cases)
        else { return nil }
        let input = PromptCheckInput(instructions: run.instructions,
                                     example: .init(input: sample.prompt, expected: sample.expected))
        guard input.problem == nil, let difference = input.difference(in: sample.response) else { return nil }
        self.projectID = projectID
        suiteID = run.suiteID
        runID = run.id
        self.sampleID = sampleID
        caseID = sample.caseID
        repetition = sample.repetition
        self.input = input
        self.difference = difference
        response = Data(sample.response.utf8)
    }

    /// Reject documents, structured checks and conversations that a single text field cannot recreate.
    private static func matches(_ sample: EvaluationSampleResult, in cases: [EvaluationCase]) -> Bool {
        guard cases.count(where: { $0.id == sample.caseID }) == 1,
              let saved = cases.first(where: { $0.id == sample.caseID }) else { return false }
        return saved.prompt.utf8.elementsEqual(sample.prompt.utf8)
            && saved.expected.utf8.elementsEqual(sample.expected.utf8)
            && saved.documentEvidence == nil && saved.fieldAssertions?.isEmpty != false
            && saved.conversation == EvaluationConversationConfiguration()
    }

    /// Treat unexpected traces as evidence of a richer request even when the suite settings look plain.
    private static func isPlainText(_ trace: EvaluationFeatureTrace?) -> Bool {
        guard let trace else { return true }
        guard trace.customToolCalls.isEmpty, trace.builtinToolCalls?.isEmpty != false,
              trace.profileEvents.isEmpty, trace.spotlightSearch == nil else { return false }
        guard let conversation = trace.conversation else { return true }
        return conversation.restoredEntryCount == 0 && conversation.turns.count == 1
            && conversation.turns.first?.kind == .evaluation
    }

    /// Recheck the current selection and saved bytes before touching the window's scratch check.
    @MainActor func open(in store: EvaluationStore, selected: UUID?, check: PromptCheck, replacing: Bool) throws {
        guard selected == sampleID, store.selection == .run(runID), store.selectedProjectID == projectID,
              store.selectedSuiteID == suiteID, store.runs.count(where: { $0.id == runID }) == 1,
              let current = store.runs.first(where: { $0.id == runID }),
              Self(run: current, sampleID: sampleID) == self else {
            throw EvaluationStoreError.invalidSuite("This reply changed. Select the saved reply again.")
        }
        guard !check.running, replacing || !check.hasWork else {
            throw EvaluationStoreError.invalidSuite("Your temporary check has changed. Reopen it before trying again.")
        }
        check.clear()
        check.input = input
        check.shownOverHistory = true
        store.selection = .overview
    }
}
