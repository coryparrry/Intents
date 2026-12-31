import SwiftUI
import Testing
@testable import FoundationEvals

@MainActor
struct PromptToolWorkflowTests {
    /// Compare against the same unbadged view in this render, without depending on OS-specific pixel baselines.
    @Test(arguments: [false, true])
    func generationErrorHasNoVerdictBadge(_ error: Bool) throws {
        var result = PromptToolResult([], reply: error ? nil : "Rome", error: error ? "Unavailable" : nil,
            input: PromptCheckInput(), fixtures: PromptFixtures(enabled: [.photos], required: .photos))
        try #require(result.passed == false)
        let actual = try toolOutputPixels(result)
        result.passed = nil
        let unbadged = try toolOutputPixels(result)
        let badgeHidden = actual == unbadged
        #expect(badgeHidden == error)
    }

    /// Render the production output including the tool count, symbol and reply or generation error.
    private func toolOutputPixels(_ result: PromptToolResult) throws -> Data {
        let renderer = ImageRenderer(content: PromptToolOutput(result: result).frame(width: 420))
        let image = try #require(renderer.cgImage)
        return try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
    }

    /// A good reply cannot hide a missing call. Exercise both orders and mixed outcomes on each side.
    @Test(arguments: BenchRecipe.Check.allCases)
    func requiredCallsInComparison(_ check: BenchRecipe.Check) async throws {
        let recipe = BenchRecipe(name: "Album", check: check, examples:
            ["missing", "wrong query", "correct", "wrong reply", "error"].map {
                .init(input: $0, expected: "Rome")
            }, repetitions: 2)
        let flow = PromptToolWorkflow(.compare(recipe))
        flow.check.tools.fixtures.enabled = [.photos]
        flow.check.tools.fixtures.required = .photos
        flow.check.tools.fixtures.query = "holiday"
        flow.run { runner, prompt in
            let text = prompt.input.example.input
            if text != "missing" && text != "error" {
                _ = try? await runner.call(.photos, query: text == "wrong query" ? "weekend" : "holiday")
            }
            return PromptToolResult(await runner.recorder.snapshot(),
                reply: text == "error" ? nil : text == "wrong reply" ? "London" : "Rome",
                error: text == "error" ? "Unavailable" : nil, input: prompt.input, fixtures: runner.settings.fixtures)
        }
        await flow.check.task?.value
        let summary = try #require(flow.summary)
        #expect(flow.rows.count == recipe.requestCount)
        for side in ["A", "B"] {
            let totals = check == .review ? "4 for review · 4 failed" : "2 passed · 6 failed"
            #expect(summary.contains("\(side) · \(totals) · 2 errors"))
        }
        for row in flow.rows {
            let outcome: String = switch row.prompt.input.example.input {
            case "error": "error"
            case "missing", "wrong query": "failed"
            case "wrong reply" where check != .review: "failed"
            default: check == .review ? "review" : "passed"
            }
            #expect(row.prompt.title.hasSuffix(outcome))
            if outcome != "review" { #expect(row.result.passed == (outcome == "passed")) }
        }
        if check == .exact {
            try await EntryPresentationTests.capture(PromptToolSheet(flow: flow), named: "Combined comparison",
                bounds: NSRect(x: 0, y: 0, width: 630, height: 560))
        }
    }

    /// The debugger and fixed pair still evaluate the actual answers and disclose missing calls separately.
    @Test func requiredCallsInSearch() async throws {
        let session = DebuggerSession()
        let pair = try MacCheck(#require(session.report))
        for source in [PromptToolSource.debug(session.toolDraft), .mac(pair)] {
            let flow = PromptToolWorkflow(source)
            flow.check.tools.fixtures.enabled = [.photos]
            flow.check.tools.fixtures.required = .photos
            flow.run { runner, prompt in
                PromptToolResult([], reply: "Rome", error: nil, input: prompt.input, fixtures: runner.settings.fixtures)
            }
            await flow.check.task?.value
            #expect(!flow.rows.isEmpty && flow.rows.allSatisfy { $0.result.reply == "Rome" && $0.result.passed == false })
            let summary = try #require(flow.summary)
            #expect(summary.contains("Required tool missed on \(flow.rows.count) of \(flow.rows.count)"))
            #expect(summary.contains("Answers"))
        }
    }

    /// A selected conversation includes every setup turn in the same ceiling as a complete batch.
    @Test(arguments: [499, 500, 501, 502])
    func selectedRequestCeiling(_ count: Int) async throws {
        let long = ToolPrompt("Long", "Last", earlier: Array(repeating: "Prior", count: count - 1))
        let small = ToolPrompt("Small", "Hello")
        for prompts in [[long], [long, small]] {
            let flow = PromptToolWorkflow(.prompts(prompts))
            flow.check.tools.fixtures.enabled = [.photos]
            #expect((flow.issue == nil) == (flow.count <= 500))
            flow.select(0)
            #expect((flow.issue == nil) == (count <= 500))
            flow.run { runner, prompt in
                #expect(count <= 500)
                return PromptToolResult([], reply: "OK", error: nil, input: prompt.input, fixtures: runner.settings.fixtures)
            }
            await flow.check.task?.value
            #expect(flow.rows.count == (count <= 500 ? 1 : 0))
            if prompts.count == 2 {
                flow.select(1)
                #expect(flow.count == 1 && flow.issue == nil)
            }
        }
    }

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
        let revised = PromptToolSource.editor(store, caseID: row.id, revisedPrompt: "Shorter")
        let copy = try #require(revised.prompts.first)
        #expect(copy.input.example.input == "Shorter" && copy.input.instructions == store.draftSuite.instructions)
        #expect(copy.earlier == ["First turn"] && copy.input.example.expected == row.expected)
        #expect(store.promptText(for: row.id) == "Pending text")
        #expect(source.maximumRequests == 4)
        #expect(source.prompts.map(\.input.example.input) == ["Pending text", "Pending text"])
        #expect(source.prompts.map(\.input.instructions) == [store.draftSuite.instructions, "New instruction"])
        #expect(source.prompts.first?.earlier == ["First turn"])
        #expect(source.prompts.first?.input.example.expected == row.expected)
        #expect(store.runs.isEmpty)
    }

    /// A mixed import and an individual dataset preview must keep the explicit text usable.
    @Test func mixedProductionInputs() throws {
        var item = EvaluationCase(name: "Native", prompt: "Original", expected: "Old")
        item.conversation.setupTurns = [.init(prompt: "First")]
        let native = ProductionExample(id: item.id.uuidString, prompt: "Last", expected: "New",
                                       input: try ProductionCodec.encode(item))
        let external = ProductionExample(id: "external", prompt: "Which city?", expected: "Rome",
                                         input: Data([0xff, 0, 42]))
        let rows = try [native, external].map { try ToolPrompt.production($0, suite: nil) }
        #expect(rows.count == 2 && rows[0].earlier == ["First"])
        let single = try ToolPrompt.production(external, suite: nil)
        #expect(single == ToolPrompt("external", "Which city?", expected: "Rome"))
        #expect(rows[1] == single)
        #expect(throws: (any Error).self) { try ToolPrompt.production(external, suite: EvaluationSuite()) }
    }

    /// Independent workers need not supply a JSON context or any settings at all.
    @Test(arguments: [Data(), Data([255, 0]), Data("{}".utf8)])
    func opaqueWorkerContext(_ bytes: Data) {
        let example = ProductionExample(id: "row", prompt: "City?", expected: "Rome", input: Data([255]))
        let context = ProductionPromptContext(executionContext: bytes)
        #expect(context.prompt(for: example) == ToolPrompt("row", "City?", expected: "Rome"))
    }

    /// External worker settings still matter when the row has no extra input data.
    @Test func plainWorkerNotice() async throws {
        let context = ProductionPromptContext.external
        let row = ProductionExample(id: "plain", prompt: "Which city?", expected: "Rome")
        let notice = try #require(context.notice)
        #expect(notice.contains("worker settings"))
        let prompt = try #require(context.prompt(for: row))
        let flow = PromptToolWorkflow(.prompts([prompt]))
        let preview = VStack(alignment: .leading, spacing: 0) {
            ProductionPromptAction(examples: [row], context: context).padding(.horizontal, 22)
            Divider().padding(.top, 12)
            PromptToolSheet(flow: flow, inputNotice: notice)
        }
        try await EntryPresentationTests.capture(preview, named: "Plain worker notice",
            bounds: NSRect(x: 0, y: 0, width: 540, height: 680))
    }

    /// Verify the shared import, dataset and result projections, including a command with native-shaped bytes.
    @Test func productionPreviewContexts() async throws {
        var suite = EvaluationSuite()
        suite.instructions = "Frozen settings"
        suite.scoringMode = .exactMatch
        var item = EvaluationCase(name: "Case", prompt: "Original", expected: "Original answer")
        item.conversation.setupTurns = [.init(prompt: "Suite setup")]
        let row = ProductionExample(id: item.id.uuidString, prompt: "Which city?", expected: "Rome",
                                    input: try ProductionCodec.encode(item))
        let binary = ProductionExample(id: "external", prompt: "Which country?", expected: "Italy",
                                       input: Data([255, 1]))
        var configuration = NativeProductionContext(suite: suite, images: [])
        let native = ProductionPromptContext(executionContext: try ProductionCodec.encode(configuration))
        let copy = try #require(native.prompt(for: row))
        #expect(copy.earlier == ["Suite setup"] && copy.input.instructions == "Frozen settings")
        #expect(native.prompt(for: binary) == nil && native.failure.contains("native case"))
        configuration.kind = "command"
        let command = ProductionPromptContext(executionContext: try ProductionCodec.encode(configuration))
        #expect(command.prompt(for: row) == ToolPrompt(row.id, row.prompt, expected: "Rome"))
        #expect(command.prompt(for: binary) == ToolPrompt(binary.id, binary.prompt, expected: "Italy"))
        #expect(command.notice?.contains("Text only") == true)
        let invalid = ProductionPromptContext(executionContext: Data(#"{"kind":"native-suite-v1"}"#.utf8))
        #expect(invalid.prompt(for: row) == nil && invalid.failure.contains("configuration"))
        let mixed = ProductionPromptAction(examples: [row, binary], context: .preview)
        let detail = ProductionPromptAction(examples: [binary], context: command)
        let preview = VStack(alignment: .leading, spacing: 12) {
            Text("Import preview").font(.headline)
            mixed
            Divider()
            Text("External result").font(.headline)
            detail
            Divider()
            Text("Native suite with an incompatible example").font(.headline)
            ProductionPromptAction(examples: [binary], context: native)
        }.padding()
        try await EntryPresentationTests.capture(preview, named: "Production prompt checks",
            bounds: NSRect(x: 0, y: 0, width: 540, height: 355))
        var plain = binary
        plain.input = nil
        #expect(native.prompt(for: plain)?.input.example.input == binary.prompt)
    }

    /// Match the native executor's row overrides while retaining context and local sampling limits.
    @Test func productionReplay() throws {
        var suite = EvaluationSuite()
        suite.scoringMode = .exactMatch
        suite.instructions = "Frozen"
        suite.modelConfiguration.maximumResponseTokens = 333
        suite.modelConfiguration.temperatureEnabled = true
        suite.modelConfiguration.temperature = 0.25
        var item = EvaluationCase(name: "Fixture", prompt: "Replaced", expected: "Old")
        item.conversation.setupTurns = [.init(prompt: "First"), .init(prompt: "Second")]
        var row = ProductionExample(id: "1", prompt: "Final", expected: "Answer", input: try ProductionCodec.encode(item))
        let replay = try ToolPrompt.production(row, suite: suite)
        #expect(replay.earlier == ["First", "Second"])
        #expect(replay.input.instructions == "Frozen" && replay.limit == 333 && replay.temperature == 0.25)
        #expect(replay.input.example.input == "Final" && replay.input.example.expected == "Answer")
        #expect(try ToolPrompt.production(row, suite: nil).input.example.expected == "Answer")
        suite.scoringMode = .modelJudge
        item.conversation.historyPolicy = .resetBeforeFinal
        row.input = try ProductionCodec.encode(item)
        let reset = try ToolPrompt.production(row, suite: suite)
        #expect(reset.earlier.isEmpty && reset.input.example.expected.isEmpty)
        row.input = Data("invalid".utf8)
        #expect(throws: (any Error).self) { try ToolPrompt.production(row, suite: suite) }
    }

    /// Each recorded turn sees only preceding prompts allowed by its history policy.
    @Test func recordedConversation() throws {
        var trace = EvaluationConversationTrace(turns: [
            .init(id: UUID(), kind: .setup, prompt: "One", effectivePrompt: "Sent", durationMilliseconds: 1),
            .init(id: UUID(), kind: .setup, prompt: "Two", durationMilliseconds: 1),
            .init(id: UUID(), kind: .evaluation, prompt: "Final", durationMilliseconds: 1)
        ])
        #expect(trace.toolSetup(before: 0).isEmpty)
        #expect(trace.toolSetup(before: 1) == ["Sent"])
        #expect(trace.finalToolSetup == ["Sent", "Two"])
        trace.historyPolicy = .retainRecentCompleteTurns
        trace.retainedTurnCount = 1
        let source = PromptToolSource.recorded("Final", effective: "Prepared", instructions: "Rule",
                                                earlier: trace.finalToolSetup)
        #expect(source.prompts.map(\.earlier) == [["Two"], ["Two"]])
        trace.historyPolicy = .resetBeforeFinal
        #expect(trace.finalToolSetup.isEmpty && trace.toolSetup(before: 1) == ["Sent"])
        trace.modelHistoryProjection = .init(policy: .reset)
        #expect(trace.toolSetup(before: 1).isEmpty)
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

    /// Earlier turns retain nondefault decoding settings while excluding later prompts and the final answer.
    @Test(arguments: [true, false])
    func earlierTurnSettings(_ enabled: Bool) throws {
        let turns = ["One", "Two", "Three"].map { EvaluationSetupTurn(prompt: $0) }
        var draft = PlaygroundDraft()
        draft.turns = turns
        draft.limit = 333
        draft.temperatureEnabled = enabled
        draft.temperature = 0.25
        var model = EvaluationSuite().modelConfiguration
        model.maximumResponseTokens = draft.limit
        model.temperature = draft.temperature
        model.temperatureEnabled = enabled
        var config = EvaluationConversationConfiguration(setupTurns: turns, historyPolicy: .resetBeforeFinal)
        let earlier = PromptToolSource.playground(draft, through: turns[1])
        let setup = PromptToolSource.setupTurn(turns[1], in: config, instructions: "", model: model)
        let recorded = PromptToolSource.recorded("Two", effective: "Prepared", expected: "Final",
                                                 earlier: ["One"], model: model)
        for request in earlier.prompts + setup.prompts + recorded.prompts {
            #expect(request.earlier == ["One"] && request.input.example.expected.isEmpty)
            #expect(request.limit == 333 && request.temperature == (enabled ? 0.25 : nil))
        }
        #expect(earlier.prompts.first?.input.example.input == "Two")
        config.modelHistoryProjection = .init(policy: .reset)
        #expect(PromptToolSource.setupTurn(turns[1], in: config, instructions: "", model: model).prompts[0].earlier.isEmpty)
        let scored = PromptToolSource.recorded("Final", effective: "Sent", scoring: .exactMatch,
                                               expected: "Yes", model: model)
        #expect(scored.prompts.map(\.input.example.expected) == ["Yes", "Yes"])
    }

    /// Reopening the picker cannot destroy evidence unless a change or an explicit replacement commits.
    @Test func pickerPreservesEvidence() async throws {
        for replace in [true, false] {
            let source: PromptToolSource = replace ? .single("Hello") : .compare(try BenchStarter.routing.load())
            let flow = PromptToolWorkflow(source)
            flow.check.tools.fixtures.enabled = [.photos]
            flow.run { runner, prompt in
                PromptToolResult([], reply: "Recorded", error: nil, input: prompt.input, fixtures: runner.settings.fixtures)
            }
            await flow.check.task?.value
            let count = flow.rows.count
            let summary = flow.summary
            try #require(count > 0)
            if !replace { try #require(summary != nil) }
            let original = flow.check.tools
            var edited = original
            edited.fixtures.enabled.insert(.calendar)
            flow.pickerFinished(changed: flow.check.applyPicker(nil))
            flow.pickerFinished(changed: flow.check.applyPicker(original))
            #expect(flow.rows.count == count && flow.summary == summary)
            #expect(flow.rows.first?.result.reply == "Recorded")
            flow.pickerFinished(changed: flow.check.applyPicker(replace ? original : edited,
                replacing: replace ? flow.check.input : nil))
            #expect(flow.rows.isEmpty && flow.summary == nil && flow.check.toolResult == nil)
        }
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

    /// The paired debugger changes just the text, keeping the anchor's reference.
    @Test func pairedPreviewAnswer() {
        let recipe = BenchRecipe(name: "Pair", check: .exact, examples: [.init(input: "Q", expected: "yes")])
        var draft = DebuggerDraft(recipe, changes: .pair)
        draft.other = "Q?"
        #expect(PromptToolSource.debug(draft).prompts.map(\.input.example.expected) == ["yes", "yes"])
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
