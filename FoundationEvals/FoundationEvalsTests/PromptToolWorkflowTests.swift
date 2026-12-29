import SwiftUI
import Testing
@testable import FoundationEvals

@MainActor
struct PromptToolWorkflowTests {
    /// Pending text, instructions, exact checks and conversation history are copied without saving anything.
    @Test func pendingCase() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = EvaluationStore(supportDirectory: root)
        let row = try #require(store.draftSuite.cases.first)
        store.draftSuite.scoringMode = .exactMatch
        store.draftSuite.cases[0].conversation.setupTurns = [.init(prompt: "First turn")]
        store.editPrompt("Pending text", for: row.id)
        let source = PromptToolSource.editor(store, caseID: row.id, candidate: "New instruction")
        #expect(source.maximumRequests == 4)
        #expect(source.prompts.map(\.input.example.input) == ["Pending text", "Pending text"])
        #expect(source.prompts.map(\.input.instructions) == [store.draftSuite.instructions, "New instruction"])
        #expect(source.prompts.first?.earlier == ["First turn"])
        #expect(source.prompts.first?.input.example.expected == row.expected)
        #expect(store.runs.isEmpty)
    }

    /// Exercise all eight fixture mappings through the native feature validator.
    @Test(arguments: PromptTool.allCases)
    func fixture(_ kind: PromptTool) throws {
        var settings = PromptToolSettings()
        settings.fixtures.enabled = [kind]
        settings.fixtures.replies[kind] = "Frozen"
        let original = EvaluationFeatureConfiguration(tools: [.init(name: "existing", description: "Existing", fixtureResponse: "Original")])
        let saved = try settings.addingFixtures(to: original)
        #expect(saved.tools.count == 2 && saved.tools.first == original.tools.first)
        let added = try #require(saved.tools.last)
        #expect(added.name == kind.info.name && added.parameters.map(\.name) == ["query"])
        #expect(added.mode == .fixture && added.fixtureResponse == "Frozen" && added.endpoint.isEmpty)
        #expect(throws: PromptToolError.self) { try settings.addingFixtures(to: saved) }
        settings.live = true
        #expect(throws: PromptToolError.self) { try settings.addingFixtures(to: original) }
        settings.live = false
        settings.fixtures.failures = [kind]
        #expect(throws: PromptToolError.self) { try settings.addingFixtures(to: original) }
        settings.fixtures.enabled = Set(PromptTool.allCases)
        settings.fixtures.failures = []
        #expect(throws: PromptToolError.self) { try settings.addingFixtures(to: original) }
        #expect(original.tools.count == 1)
    }

    /// Preserve exact bytes and both prompts even when Swift string equality would merge them.
    @Test func recordedAndPlayground() throws {
        let record = PromptToolSource.recorded("é", effective: "e\u{301}", instructions: "Recorded")
        #expect(record.prompts.count == 2)
        let playground = PlaygroundSession()
        playground.draft.turns = [.init(prompt: "Earlier"), .init(prompt: "Second")]
        playground.draft.prompt = "Where is it?"
        playground.draft.instructions = "Use the album tool"
        playground.draft.temperatureEnabled = true
        playground.draft.temperature = 0.25
        let flow = PromptToolWorkflow(.playground(playground.draft))
        let request = try #require(flow.request)
        #expect(request.earlier == ["Earlier", "Second"] && flow.count == 3)
        #expect(request.temperature == 0.25 && request.limit == playground.draft.limit)
        flow.check.input.example.input = "Edited copy"
        #expect(playground.draft.prompt == "Where is it?")
        #expect(playground.responses.isEmpty)
    }

    /// Exercise the comparison algorithm, not just its preview. Real evidence stays outside the portable report.
    @Test func comparison() async throws {
        let owner = BenchSession()
        var recipe = try BenchStarter.routing.load()
        recipe.a.prompt = "First {{input}}"
        recipe.b.prompt = "Second {{input}}"
        recipe.temperature = 0.3
        recipe.repetitions = 2
        owner.recipe = recipe
        let flow = PromptToolWorkflow(.compare(owner.visibleRecipe))
        flow.check.tools.fixtures.enabled = [.photos]
        flow.check.tools.live = true
        flow.run()
        #expect(!flow.check.running)
        try #require(flow.issue == nil)
        flow.run(consent: true, execute: { runner, prompt in
            #expect(prompt.temperature == 0.3)
            return PromptToolResult([], reply: "PRIVATE MARKER", error: nil,
                input: prompt.input, fixtures: runner.settings.fixtures)
        })
        await flow.check.task?.value
        #expect(flow.rows.count == recipe.requestCount && flow.summary != nil)
        #expect(flow.rows.first?.prompt.input.example.input == recipe.a.render(recipe.examples[0].input))
        #expect(flow.rows.last?.result.reply == "PRIVATE MARKER")
        #expect(owner.report == nil)
        #expect(try !String(decoding: owner.visibleRecipe.json(), as: UTF8.self).contains("PRIVATE MARKER"))
        flow.select(1)
        #expect(flow.rows.isEmpty && flow.count == 1)
        #expect(flow.check.input.example.input == recipe.b.render(recipe.examples[0].input))
    }

    /// A recorded replay must preserve exact scoring and let the same input test a visible repair.
    @Test func replayContext() throws {
        let recorded = PromptToolSource.recorded("Original", effective: "Prepared", instructions: "Saved",
                                                 scoring: .exactMatch, expected: "YES")
        #expect(recorded.prompts.map(\.input.example.expected) == ["YES", "YES"])
        let reference = PromptToolSource.recorded("Original", effective: nil, scoring: .modelJudge, expected: "Reference")
        #expect(reference.prompts.first?.input.example.expected == "")
        var report = try #require(DebuggerSession().report)
        report.patch = .precise
        let cell = try #require(report.cells.first)
        let prompts = PromptToolSource.debugCell(report, cell).prompts
        #expect(prompts.map(\.input.instructions) == [report.plan.original.instructions, report.plan.patched(.precise).instructions])
        #expect(prompts.allSatisfy { $0.limit == report.plan.recipe.maxTokens && $0.temperature == report.plan.recipe.temperature })
        #expect(prompts.allSatisfy { $0.input.example.input == report.plan.original.render(cell.input) })
    }

    /// The search and fixed-pair check use separate budgets without replacing the recorded example.
    @Test func debuggerAndPair() async throws {
        let session = DebuggerSession()
        let recorded = try #require(session.report)
        let pair = try MacCheck(recorded)
        for source in [PromptToolSource.debug(session.toolDraft), .mac(pair)] {
            let flow = PromptToolWorkflow(source)
            flow.check.tools.fixtures.enabled = [.photos]
            try #require(flow.issue == nil)
            flow.run(execute: { runner, prompt in
                let output = try? await runner.call(.photos, query: "holiday")
                return PromptToolResult(await runner.recorder.snapshot(), reply: output, error: nil,
                    input: prompt.input, fixtures: runner.settings.fixtures)
            })
            await flow.check.task?.value
            #expect(!flow.rows.isEmpty && flow.rows.count <= flow.count)
            #expect(flow.rows.allSatisfy { $0.result.traces.count == 1 })
            if case .mac = source { #expect(flow.rows.count == pair.requests) }
            #expect(flow.summary != nil && session.report?.requests == recorded.requests)
            #expect(session.recorded && session.comparison == nil)
        }
    }

    /// Dismissal must resolve approval and reject stale output from a noncooperative provider.
    @Test func cancelBatch() async throws {
        let flow = PromptToolWorkflow(.prompts([ToolPrompt("A", "Hello"), ToolPrompt("B", "Later")]))
        flow.check.tools.fixtures.enabled = [.web]
        flow.check.tools.live = true
        flow.run(consent: true, execute: { runner, prompt in
            let approved = await runner.approve("example", "test")
            #expect(!approved)
            return PromptToolResult([], reply: "late", error: nil, input: prompt.input, fixtures: runner.settings.fixtures)
        })
        let job = try #require(flow.check.task)
        for _ in 0..<100 where flow.check.approval == nil { try await Task.sleep(for: .milliseconds(10)) }
        try #require(flow.check.approval != nil)
        flow.invalidate()
        await job.value
        #expect(flow.rows.isEmpty && flow.summary == nil && !flow.check.running)
    }

    /// Inspect a real comparison sheet, the selected case and the new shared picker using synthetic prompts.
    @Test func mounted() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = EvaluationStore(supportDirectory: root)
        let session = PlaygroundSession()
        session.mode = .versions
        let bounds = NSRect(x: 0, y: 0, width: 760, height: 690)
        try await EntryPresentationTests.capture(PlaygroundView(store: store, session: session),
            named: "Tool comparison", bounds: bounds)
        let cases = SuiteCasesView(store: store, selectedCaseID: .constant(store.draftSuite.cases.first?.id),
                                  isImportingCases: .constant(false), availableWidth: 760)
        try await EntryPresentationTests.capture(cases, named: "Tool cases", bounds: bounds)
        let flow = PromptToolWorkflow(.compare(session.bench.recipe))
        flow.check.tools.fixtures.enabled = [.photos]
        try await EntryPresentationTests.capture(PromptToolSheet(flow: flow), named: "Tool batch",
            bounds: NSRect(x: 0, y: 0, width: 630, height: 560))
        #expect(store.runs.isEmpty && session.bench.report == nil)
    }

    /// Exercise actual on-device calls through the same contextual flow used for a Playground conversation.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["INTENTS_TOOLS_LIVE"] == "1"))
    func liveConversation() async throws {
        let session = PlaygroundSession()
        session.draft.turns = [.init(prompt: "Say OK.")]
        session.draft.prompt = "Find my holiday album"
        let flow = PromptToolWorkflow(.playground(session.draft))
        flow.check.tools.fixtures.enabled = [.photos]
        flow.check.tools.fixtures.required = .photos
        flow.run()
        let task = try #require(flow.check.task)
        await task.value
        let result = try #require(flow.rows.last?.result)
        #expect(result.passed == true && result.reply != nil && result.error == nil)
        #expect(result.traces.contains { $0.toolName == "searchAlbums" && $0.output == PromptTool.photos.info.sample })
        #expect(session.responses.isEmpty && session.draft.turns.count == 1)
        try await EntryPresentationTests.capture(PromptToolSheet(flow: flow), named: "Conversation with tools",
            bounds: NSRect(x: 0, y: 0, width: 630, height: 560))
    }
}
