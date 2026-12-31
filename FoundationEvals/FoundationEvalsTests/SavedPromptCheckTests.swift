import Foundation
import SwiftUI
import Testing
@testable import FoundationEvals

@MainActor
struct SavedPromptCheckTests {
    /// A real suite run, persisted by the normal store, must be usable after restarting the app.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["INTENTS_PROMPT_CHECK_LIVE"] == "1",
                   "Requires a ready local model and explicit opt-in."))
    func liveSavedFailure() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = EvaluationStore(supportDirectory: root)
        // This deliberately incorrect expectation makes a real miss without telling the model the answer.
        let input = PromptCheckInput(instructions: "Reply with just the name of the city.",
                                     example: .init(input: "What is the capital of France?", expected: "Missing city 739"))
        try PromptCheckInput.Save(project: store.selectedProjectID, input: input).create(name: "City", in: store)
        let runID = UUID()
        _ = try store.startRun(id: runID, expectedRevision: store.currentSuiteRevision())
        let deadline = ContinuousClock.now.advanced(by: .seconds(90))
        while store.isRunning && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(100)) }
        if store.isRunning { store.cancelRun() }
        try #require(!store.isRunning)
        await store.closeAndWait()
        let reopened = EvaluationStore(supportDirectory: root)
        let run = try #require(reopened.runs.first { $0.id == runID })
        try #require(run.results.count == 3 && run.failedCount == 3)
        reopened.selection = .run(run.id)
        let sample = run.results[1]
        let action = try #require(SavedPromptCheck(run: run, sampleID: sample.id))
        let check = PromptCheck()
        try action.open(in: reopened, selected: sample.id, check: check, replacing: false)
        #expect(check.shownOverHistory && reopened.selection == .overview)
        #expect(check.input == input && check.task == nil && check.result == nil)
        #expect(reopened.runs.count == 1 && reopened.runs.first?.failedCount == 3)
    }

    /// The handoff uses original bytes, protects scratch work and cannot change suites behind the user's back.
    @Test func openFromHistory() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = EvaluationStore(supportDirectory: directory)
        let run = try savedRun(in: store)
        let id = run.results[0].id
        let source = try #require(SavedPromptCheck(run: run, sampleID: id))
        let check = PromptCheck()
        let detail = EvaluationResultDetail(result: run.results[0], scoringMode: .exactMatch, repetitions: 3,
            subjectModelName: "On device", modelConfiguration: run.execution?.configuration,
            recheck: RecheckPromptButton(source: source, store: store, check: check, selected: .constant(id)))
        try await EntryPresentationTests.capture(detail.padding(), named: "Recheck failure")
        check.fillExample()
        check.run { _, _, _ in "Paris" }
        await check.task?.value
        let original = check.input
        store.draftSuite.cases[0].prompt = "Newer edit"
        #expect(throws: EvaluationStoreError.self) {
            try source.open(in: store, selected: id, check: check, replacing: false)
        }
        #expect(throws: EvaluationStoreError.self) {
            try source.open(in: store, selected: UUID(), check: check, replacing: true)
        }
        store.runs[0].results[0].response = "New reply"
        #expect(throws: EvaluationStoreError.self) {
            try source.open(in: store, selected: id, check: check, replacing: true)
        }
        #expect(check.input == original && check.result?.matches == 3)
        store.runs = [run]
        store.selection = .suite
        #expect(throws: EvaluationStoreError.self) {
            try source.open(in: store, selected: id, check: check, replacing: true)
        }
        store.selection = .run(run.id)
        try source.open(in: store, selected: id, check: check, replacing: true)
        #expect(check.shownOverHistory && store.selection == .overview)
        #expect(check.input == source.input && check.result == nil && check.previous == nil)
        #expect(check.task == nil && store.runs.count == 1)
        #expect(check.input.example.input == "Café" && check.input.instructions == "Reply in French.")
        #expect(store.draftSuite.cases.first?.prompt == "Newer edit")
        #expect(source.difference == "Extra text at character 6 starts with a period.")
        _ = try store.createProject(name: "Other")
        #expect(throws: EvaluationStoreError.self) {
            try source.open(in: store, selected: id, check: check, replacing: true)
        }
    }

    /// The frozen subject is a separate record of what went to the model. Revalidate it when confirming.
    @Test(arguments: ["digest", "instructions", "prompt", "expected", "attachment", "duplicate", "missing", "removed"])
    func verifySubjectBeforeHandoff(change: String) throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = EvaluationStore(supportDirectory: root)
        var run = try savedRun(in: store)
        let id = run.results[0].id
        let cases = try #require(run.plannedCases)
        let legacy = try #require(SavedPromptCheck(run: run, sampleID: id))
        var evidence = EvaluationSubjectEvidenceSnapshot(instructions: run.instructions, cases: cases, attachments: [],
            digest: try EvaluationSubjectEvidenceSnapshot.digest(instructions: run.instructions, cases: cases, attachments: []))
        run.subjectEvidence = evidence
        let proposal = try #require(SavedPromptCheck(run: run, sampleID: id))
        let check = PromptCheck()
        check.fillExample()
        let original = check.input
        switch change {
        case "instructions": evidence.instructions = "Different instructions"
        case "prompt": evidence.cases[0].prompt = "Cafe\u{301}"
        case "expected": evidence.cases[0].expected = "Lyon"
        case "attachment":
            evidence.attachments = [.init(id: UUID(), name: "Fixture", kind: .text, byteCount: 1, sha256: "fixture",
                                          storedFilename: nil, text: "x")]
        case "duplicate": evidence.cases += cases
        case "missing": evidence.cases = []
        default: break
        }
        evidence.digest = try EvaluationSubjectEvidenceSnapshot.digest(
            instructions: evidence.instructions, cases: evidence.cases, attachments: evidence.attachments)
        if change == "digest" { evidence.digest = "invalid" }
        run.subjectEvidence = change == "removed" ? nil : evidence
        store.runs = [run]
        if change == "removed" {
            #expect(SavedPromptCheck(run: run, sampleID: id) == legacy)
        } else {
            #expect(SavedPromptCheck(run: run, sampleID: id) == nil)
        }
        #expect(throws: EvaluationStoreError.self) {
            try proposal.open(in: store, selected: id, check: check, replacing: true)
        }
        #expect(check.input == original && !check.running && store.selection == .run(run.id))
    }

    /// Never offer a stripped-down copy that would hide a different request or scoring contract.
    @Test func unsupportedEvidence() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let base = try savedRun(in: EvaluationStore(supportDirectory: root))
        let id = base.results[0].id
        try #require(SavedPromptCheck(run: base, sampleID: id) != nil)
        let changes: [(String, (inout EvaluationRun) -> Void)] = [
            ("passing", { $0.results[0].status = .passed }),
            ("actually matches", { $0.results[0].response = "Paris " }),
            ("unavailable response", { $0.results[0].responseWasCaptured = false }),
            ("error", { $0.results[0].errorMessage = "Offline" }),
            ("prepared bytes", { $0.results[0].effectivePrompt = "Cafe\u{301}" }),
            ("definition", { $0.suiteDefinition?.instructions = "Changed" }),
            ("duplicate", { $0.results.append(base.results[0]) }),
            ("repeated slot", {
                var copy = base.results[0]
                copy.id = UUID()
                $0.results.append(copy)
            }),
            ("unplanned repetition", { $0.results[0].repetition = 4 }),
            ("different context", { $0.results[0].judgeSubjectContext?.entries = [.init(role: "user", content: "Older message")] }),
            ("different instructions", { $0.results[0].judgeSubjectContext?.subjectInstructions = "Another request" }),
            ("tool evidence", { $0.results[0].judgeToolEvidence = .init(text: "Tool result") }),
            ("history", { $0.results[0].featureTrace?.conversation?.historyEntryCountBeforeFinal = 1 }),
            ("turn identifier", { $0.results[0].featureTrace?.conversation?.turns[0].id = UUID() }),
            ("turn prompt", { $0.results[0].featureTrace?.conversation?.turns[0].prompt = "Cafe\u{301}" }),
            ("turn input", { $0.results[0].featureTrace?.conversation?.turns[0].effectivePrompt = "Changed" }),
            ("turn answer", { $0.results[0].featureTrace?.conversation?.turns[0].response = "Another answer" }),
            ("turn error", { $0.results[0].featureTrace?.conversation?.turns[0].errorMessage = "Failed" }),
            ("unverified turn", { $0.results[0].featureTrace = nil }),
            ("duplicate case", { $0.plannedCases?.append(contentsOf: base.plannedCases ?? []) }),
            ("missing case", { $0.suiteDefinition?.cases = [] }),
            ("ambiguous assessment", { $0.selectedAssessmentID = UUID() }),
            ("missing history", { $0.plannedCases = nil }),
            ("no device evidence", { $0.execution = nil }),
            ("other provider", {
                $0.execution?.configuration.provider = .privateCloudCompute
                $0.suiteDefinition?.modelConfiguration.provider = .privateCloudCompute
            }),
            ("saved transcript", { $0.plannedCases?[0].conversation.restoredTranscriptJSON = "[]" }),
            ("tool", { $0.execution?.toolNames = ["Other"] }),
            ("attachment", { $0.attachments = [.init(name: "fixture", kind: .text, byteCount: 7, sha256: "")] }),
            ("scoring mode", { $0.scoringMode = .containsExpected }),
            ("developer code", { $0.developerExecution = .init(runnerID: UUID(), runnerName: "Fixture", platform: "Mac",
                operatingSystem: "Fixture", hardwareModel: "Fixture", appBundleIdentifier: "example.fixture",
                appVersion: "1", featureID: "feature", featureVersion: "1", protocolMajorVersion: 1, protocolMinorVersion: 0) })
        ]
        for (label, change) in changes {
            var altered = base
            change(&altered)
            #expect(SavedPromptCheck(run: altered, sampleID: id) == nil, "Unexpected offer for \(label)")
        }
    }

    /// Delivery-only options do not add context to an otherwise plain text request.
    @Test func deliveryOptions() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        var run = try savedRun(in: EvaluationStore(supportDirectory: root))
        run.execution?.features?.streamResponse = true
        run.execution?.features?.prewarm = true
        run.suiteDefinition?.features.streamResponse = true
        run.suiteDefinition?.features.prewarm = true
        #expect(SavedPromptCheck(run: run, sampleID: run.results[0].id) != nil)
        run.execution?.features?.prewarm = false
        #expect(SavedPromptCheck(run: run, sampleID: run.results[0].id) == nil)
    }

    /// Record an exact local mismatch with the same definition and configuration as a saved prompt check.
    private func savedRun(in store: EvaluationStore) throws -> EvaluationRun {
        let input = PromptCheckInput(instructions: "Reply in French.", example: .init(input: "Café", expected: "Paris"))
        try PromptCheckInput.Save(project: store.selectedProjectID, input: input).create(name: "Café", in: store)
        let suite = store.suite
        let value = try #require(suite.cases.first)
        var sample = EvaluationSampleResult(caseID: value.id, caseName: value.name, repetition: 1,
            prompt: value.prompt, effectivePrompt: value.prompt, expected: value.expected, response: "Paris.",
            responseWasCaptured: true, status: .failed, score: nil, rationale: "Exact mismatch", durationMilliseconds: 1,
            usage: .init(), judgeDurationMilliseconds: nil, judgeUsage: nil,
            errorCategory: nil, errorMessage: nil, judgeErrorCategory: nil, judgeErrorMessage: nil)
        sample.featureTrace = .init(conversation: .init(turns: [
            .init(id: value.id, kind: .evaluation, prompt: sample.prompt, effectivePrompt: sample.effectivePrompt,
                  response: sample.response, durationMilliseconds: 1, usage: .init())
        ]))
        sample.judgeSubjectContext = .init(subjectInstructions: suite.instructions)
        sample.judgeToolEvidence = .init(text: nil)
        let run = EvaluationRun(id: UUID(), suiteID: suite.id, suiteName: suite.name, suiteVersion: suite.version,
            instructions: suite.instructions, criteria: suite.criteria, scoringMode: .exactMatch, repetitions: suite.repetitions,
            judgePromptVersion: nil, judgePassingScore: nil, plannedSampleCount: 1, plannedCases: suite.cases,
            startedAt: Date(), completedAt: Date(), cancelled: false, terminationReason: nil,
            environment: .init(operatingSystem: "Fixture", locale: "fr", model: "Fixture", modelContextSize: 8192),
            attachments: [], results: [sample],
            execution: .init(behaviorVersion: EvaluationModelConfiguration.currentBehaviorVersion,
                             configuration: suite.modelConfiguration, modelDisplayName: "On device",
                             capabilities: [], toolNames: [], features: suite.features),
            projectID: store.selectedProjectID, suiteDefinition: EvaluationSuiteDefinition(suite: suite))
        store.runs = [run]
        store.selection = .run(run.id)
        return run
    }
}
