import Foundation
import Observation

/// Freeze just the text and generation settings. A tool run has no link back to the originating report.
struct ToolPrompt: Sendable, Equatable {
    static let requestLimit = 500
    var title: String
    var input: PromptCheckInput
    var earlier: [String]
    var temperature: Double?
    var limit: Int

    /// Preserve literal input including whitespace. Only an exact reference is an expected answer.
    init(_ title: String, _ prompt: String, instructions: String = "", expected: String = "",
         earlier: [String] = [], temperature: Double? = nil, limit: Int = 512) {
        self.title = title
        input = PromptCheckInput(instructions: instructions, example: .init(input: prompt, expected: expected))
        self.earlier = earlier
        self.temperature = temperature
        self.limit = limit
    }

    /// Carry draft decoding options into a text-only copy without inheriting a provider.
    init(_ title: String, _ prompt: String, instructions: String, expected: String,
         earlier: [String] = [], model: EvaluationModelConfiguration) {
        self.init(title, prompt, instructions: instructions, expected: expected, earlier: earlier,
                  temperature: model.temperatureEnabled ? model.temperature : nil, limit: model.maximumResponseTokens)
    }

    /// A production row overrides the encoded case's prompt and answer, as in NativeProductionExecutor.
    static func production(_ row: ProductionExample, suite: EvaluationSuite?) throws -> Self {
        guard let suite else {
            // Suite snapshots carry the case ID as the row ID. Other imports may contain arbitrary bytes.
            let item = row.input.flatMap { try? ProductionCodec.decode(EvaluationCase.self, $0) }
            let earlier = item.flatMap { $0.id == UUID(uuidString: row.id) ? $0.conversation.toolSetup : nil }
            return .init(row.id, row.prompt, expected: row.expected ?? "", earlier: earlier ?? [])
        }
        let earlier = try row.input.map { try ProductionCodec.decode(EvaluationCase.self, $0).conversation.toolSetup } ?? []
        let expected = suite.scoringMode == .exactMatch ? row.expected ?? "" : ""
        return .init(row.id, row.prompt, instructions: suite.instructions, expected: expected,
                     earlier: earlier, model: suite.modelConfiguration)
    }

    /// Use the variant's own template, just as the command-line comparison does.
    init(_ variant: BenchRecipe.Variant, _ text: String, _ recipe: BenchRecipe) {
        self.init("Request", variant.render(text), instructions: variant.instructions,
                  temperature: recipe.temperature, limit: recipe.maxTokens)
    }

    /// A conversation uses the same session and one shared call budget across all turns.
    func issue(_ settings: PromptToolSettings) -> String? {
        guard earlier.count < Self.requestLimit else {
            return "Reduce the conversation to \(Self.requestLimit) requests including setup turns."
        }
        if let problem = settings.issue(input) { return problem }
        for text in earlier {
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "Fill in every earlier prompt." }
            if text.utf8.count > 8192 { return "Keep earlier prompts within 8 KiB each." }
        }
        return nil
    }
}

/// An external worker owns its payload even when the bytes happen to look like a native case.
enum ProductionPromptContext {
    case preview
    case external
    case native(EvaluationSuite)
    case invalid

    /// Inspect the discriminator before accepting any suite supplied with a job.
    init(executionContext: Data) {
        struct Header: Decodable { let kind: String }
        guard let header = try? ProductionCodec.decode(Header.self, executionContext) else {
            self = .invalid
            return
        }
        guard header.kind == "native-suite-v1" else { self = .external; return }
        guard let context = try? ProductionCodec.decode(NativeProductionContext.self, executionContext) else {
            self = .invalid
            return
        }
        self = .native(context.suite)
    }

    var notice: String? {
        switch self {
        case .external: "Text only. Prompt tools use the prompt and reference answer without the worker’s input data."
        case .preview: "Prompt tools use text and recognized suite setup turns. Other input data stays out of the check."
        case .native, .invalid: nil
        }
    }

    var failure: String {
        if case .invalid = self { return "Prompt tools can’t read the saved job configuration." }
        return "Prompt tools need a valid native case for this suite."
    }

    /// A failed native projection must remain distinct from a failed dataset read.
    func prompt(for row: ProductionExample) -> ToolPrompt? {
        switch self {
        case .preview: try? ToolPrompt.production(row, suite: nil)
        case .external: ToolPrompt(row.id, row.prompt, expected: row.expected ?? "")
        case .native(let suite): try? ToolPrompt.production(row, suite: suite)
        case .invalid: nil
        }
    }
}

/// Apply the saved history limits before replay. Never copy responses or restored transcripts.
private func retainedPrompts(_ prompts: [String], policy: EvaluationHistoryPolicy, count: Int?,
                             projection: EvaluationModelHistoryProjection?) -> [String] {
    var limit = prompts.count
    switch policy {
    case .keepAll: break
    case .resetBeforeFinal: return []
    case .retainRecentCompleteTurns: limit = min(limit, max(0, count ?? 0))
    }
    switch projection?.policy {
    case .reset: return []
    case .retainRecentCompleteTurns: limit = min(limit, max(0, projection?.retainedTurnCount ?? 0))
    default: break
    }
    return Array(prompts.suffix(limit))
}

extension EvaluationConversationConfiguration {
    /// Resolve the setup prompts visible at the final request.
    var toolSetup: [String] {
        retainedPrompts(setupTurns.map(\.prompt), policy: historyPolicy, count: retainedTurnCount,
                        projection: modelHistoryProjection)
    }
}

extension EvaluationConversationTrace {
    /// Setup requests precede the final reset or retention step. Exclude the selected turn itself.
    func toolSetup(before index: Int) -> [String] {
        let policy: EvaluationHistoryPolicy = turns.indices.contains(index) && turns[index].kind == .setup ? .keepAll : historyPolicy
        return retainedPrompts(turns.prefix(index).map { $0.effectivePrompt ?? $0.prompt },
                               policy: policy, count: retainedTurnCount, projection: modelHistoryProjection)
    }

    /// Retain the context that preceded the scored request even in traces without a final turn.
    var finalToolSetup: [String] {
        toolSetup(before: turns.firstIndex { $0.kind == .evaluation } ?? turns.count)
    }
}

enum PromptToolSource: Sendable {
    case prompts([ToolPrompt])
    case compare(BenchRecipe)
    case debug(DebuggerDraft)
    case mac(MacCheck)

    /// Keep a blank prompt editable when invoked from the window menu or a new suite.
    static func single(_ text: String, instructions: String = "", expected: String = "",
                       earlier: [String] = []) -> Self {
        .prompts([ToolPrompt("Prompt", text, instructions: instructions, expected: expected, earlier: earlier)])
    }

    /// Preview the pending editor buffer, which can be newer than the last autosave.
    @MainActor static func editor(_ store: EvaluationStore, caseID: UUID? = nil, candidate: String? = nil,
                                  revisedPrompt: String? = nil) -> Self {
        var suite = store.draftSuite
        if let caseID { suite.cases.removeAll { $0.id != caseID } }
        for index in suite.cases.indices {
            suite.cases[index].prompt = revisedPrompt ?? store.promptText(for: suite.cases[index].id)
        }
        return .suite(suite, candidate: candidate)
    }

    /// Use authored text only. Never restore archived transcripts, attachments or provider connections.
    static func suite(_ suite: EvaluationSuite, candidate: String? = nil) -> Self {
        let model = suite.modelConfiguration
        let rows = suite.cases.flatMap { row -> [ToolPrompt] in
            let original = ToolPrompt(row.name, row.prompt, instructions: suite.instructions,
                expected: suite.scoringMode == .exactMatch ? row.expected : "",
                earlier: row.conversation.toolSetup, model: model)
            guard let candidate else { return [original] }
            var proposed = original
            proposed.title = "\(row.name) · Proposed"
            proposed.input.instructions = candidate
            return [original, proposed]
        }
        return rows.isEmpty ? .single("", instructions: candidate ?? suite.instructions) : .prompts(rows)
    }

    /// Test the exact conversation being edited, without inheriting a cloud provider or an image.
    static func playground(_ draft: PlaygroundDraft, through turn: EvaluationSetupTurn? = nil) -> Self {
        let earlier = draft.turns.prefix { $0.id != turn?.id }.map(\.prompt)
        return .prompts([ToolPrompt("Playground", turn?.prompt ?? draft.prompt, instructions: draft.instructions,
            earlier: earlier, temperature: draft.temperatureEnabled ? draft.temperature : nil, limit: draft.limit)])
    }

    /// A setup turn runs before any final-only reset. Apply its model-facing projection.
    static func setupTurn(_ turn: EvaluationSetupTurn, in conversation: EvaluationConversationConfiguration,
                          instructions: String, model: EvaluationModelConfiguration) -> Self {
        let earlier = retainedPrompts(conversation.setupTurns.prefix { $0.id != turn.id }.map(\.prompt),
            policy: .keepAll, count: nil, projection: conversation.modelHistoryProjection)
        return .prompts([ToolPrompt("Setup", turn.prompt, instructions: instructions, expected: "",
                                    earlier: earlier, model: model)])
    }

    /// Offer both authored and prepared text without assuming identical normalization.
    static func recorded(_ prompt: String, effective: String?, instructions: String = "",
                         scoring: ScoringMode? = nil, expected: String = "", earlier: [String] = [],
                         model: EvaluationModelConfiguration? = nil) -> Self {
        let answer = scoring == .exactMatch ? expected : ""
        let distinct = effective.flatMap { $0.utf8.elementsEqual(prompt.utf8) ? nil : $0 }
        var original = ToolPrompt(distinct == nil ? "Prompt" : "Original", prompt, instructions: instructions,
                                  expected: answer, earlier: earlier)
        if let model {
            original.limit = model.maximumResponseTokens
            original.temperature = model.temperatureEnabled ? model.temperature : nil
        }
        guard let distinct else { return .prompts([original]) }
        var prepared = original
        prepared.title = "Effective input"
        prepared.input.example.input = distinct
        return .prompts([original, prepared])
    }

    /// Replay the selected observed input with the displayed repair and the original generation settings.
    static func debugCell(_ report: DebugReport, _ cell: DebugCell) -> Self {
        let plan = report.plan
        var variants = [plan.original]
        if let patch = report.patch { variants.append(plan.patched(patch)) }
        return .prompts(variants.enumerated().map { index, variant in
            var row = ToolPrompt(variant, cell.input, plan.recipe)
            row.title = index == 0 ? "Original" : "Candidate instructions"
            if plan.recipe.check == .exact { row.input.example.expected = cell.expected }
            return row
        })
    }

    var prompts: [ToolPrompt] {
        switch self {
        case .prompts(let rows): return rows
        case .compare(let recipe): return Self.preview(recipe)
        case .debug(let draft):
            var rows = Self.preview(draft.recipe, sides: [.a])
            if draft.changes == .pair {
                var other = ToolPrompt(draft.recipe.a, draft.other, draft.recipe)
                other.input.example.expected = rows.first?.input.example.expected ?? ""
                rows.append(other)
            }
            return rows
        case .mac(let check): return Self.preview(check.recipe, sides: check.hasChange ? [.a, .b] : [.a])
        }
    }

    /// Show the exact rendered examples before a batch or a single exploratory run.
    private static func preview(_ recipe: BenchRecipe, sides: [BenchRecipe.Side] = [.a, .b]) -> [ToolPrompt] {
        recipe.examples.enumerated().flatMap { index, row in
            sides.map { side in
                var request = ToolPrompt(recipe.variant(side), row.input, recipe)
                request.title = "\(side.rawValue) · Example \(index + 1)"
                if recipe.check == .exact { request.input.example.expected = row.expected }
                return request
            }
        }
    }

    var maximumRequests: Int {
        switch self {
        case .prompts(let rows): rows.reduce(0) { $0 + $1.earlier.count + 1 }
        case .compare(let recipe): recipe.requestCount
        case .debug(let draft): DebuggerPreview(draft).maximumRequests ?? 0
        case .mac(let check): check.requests
        }
    }

    var action: String {
        switch self {
        case .prompts: "Run all"
        case .compare: "Compare prompts"
        case .debug: "Find a failure"
        case .mac: "Check pair locally"
        }
    }

    /// Check the complete workload before granting access to any source.
    func issue(_ settings: PromptToolSettings) -> String? {
        do {
            switch self {
            case .compare(let recipe): try recipe.validate()
            case .debug(let draft): _ = try draft.plan()
            default: break
            }
        } catch { return error.localizedDescription }
        guard maximumRequests > 0 else { return "Add a prompt." }
        if maximumRequests > ToolPrompt.requestLimit {
            return "Select an individual prompt or reduce the run to \(ToolPrompt.requestLimit) requests."
        }
        return prompts.lazy.compactMap { $0.issue(settings) }.first
    }
}

extension PromptToolSettings {
    /// Convert only explicit, successful simulations to the app's existing fixture format, atomically.
    func addingFixtures(to existing: EvaluationFeatureConfiguration) throws -> EvaluationFeatureConfiguration {
        guard !live, !enabled.isEmpty, fixtures.failures.isDisjoint(with: enabled),
              fixtures.active(simulated: true).issue == nil else {
            throw PromptToolError("Only successful simulated responses can be added to a saved configuration.")
        }
        var next = existing
        for kind in PromptTool.allCases where enabled.contains(kind) {
            let name = kind == .custom ? fixtures.customName : kind.info.name
            let help = kind == .custom ? fixtures.customHelp : kind.info.help
            guard !next.tools.contains(where: { $0.name == name }) else {
                throw PromptToolError("A tool named \(name) already exists. Edit its fixture in Settings or Setup.")
            }
            next.tools.append(.init(name: name, description: help,
                parameters: [.init(name: "query", description: "A keyword, topic or empty string when no keyword is needed.")],
                fixtureResponse: fixtures.reply(kind)))
        }
        if let issue = next.validationIssue { throw PromptToolError(issue) }
        return next
    }
}

/// Keep tool results out of normal export paths and the saved evaluation history.
@MainActor @Observable final class PromptToolWorkflow: Identifiable {
    typealias Execute = @Sendable (PromptToolRunner, ToolPrompt) async -> PromptToolResult
    struct Row: Identifiable {
        let id = UUID()
        var prompt: ToolPrompt
        var result: PromptToolResult
        var comparisonSide: BenchRecipe.Side?
        var comparisonOutcome: BenchTrial.Outcome?
    }

    let source: PromptToolSource
    let options: [ToolPrompt]
    let check = PromptCheck()
    private(set) var rows: [Row] = []
    private(set) var summary: String?
    private(set) var selected: Int?
    private var token = UUID()

    /// Start batch workflows on the original algorithm and ordinary prompts on the editable text.
    init(_ source: PromptToolSource) {
        self.source = source
        options = source.prompts
        if case .prompts = source, options.count == 1 { selected = 0 }
        if let first = options.first { check.input = first.input }
    }

    var hasBatch: Bool {
        if case .prompts = source { return options.count > 1 }
        return true
    }
    var request: ToolPrompt? {
        guard let selected, options.indices.contains(selected) else { return nil }
        var value = options[selected]
        value.input = check.input
        return value
    }
    var count: Int { request.map { $0.earlier.count + 1 } ?? source.maximumRequests }
    var issue: String? {
        if let request { return request.issue(check.tools) }
        return source.issue(check.tools)
    }

    /// Switch between the original batch and a single rendered example without mutating the source.
    func select(_ index: Int?) {
        guard !check.running, index.map(options.indices.contains) ?? true else { return }
        selected = index
        check.input = options.isEmpty ? PromptCheckInput() : options[index ?? 0].input
        invalidate()
    }

    /// Inspecting settings or cancelling an edit leaves completed temporary evidence intact.
    func pickerFinished(changed: Bool) {
        if changed { invalidate() }
    }

    /// A stale callback cannot append to a different workflow or an edited prompt.
    func invalidate() {
        stop()
        rows = []
        summary = nil
    }

    /// Dismiss any outstanding approval before discarding this view's temporary data.
    func stop() {
        token = UUID()
        check.stop()
    }

    /// Use the same consent and cancellation boundary for a single prompt, comparison and investigation.
    func run(consent: Bool = false, execute: @escaping Execute = { await $0.run($1.input, earlier: $1.earlier,
        temperature: $1.temperature, limit: $1.limit) }) {
        guard !check.running, issue == nil, !check.tools.live || consent else { return }
        invalidate()
        let id = token
        let workload = request.map { PromptToolSource.prompts([$0]) } ?? source
        check.runTools(consent: consent, execute: { [weak self] runner, input in
            let fallback = PromptToolResult([], reply: nil, error: "Stopped", input: input, fixtures: runner.settings.fixtures)
            guard let self else { return fallback }
            return await self.perform(workload, runner: runner, id: id, execute: execute) ?? fallback
        })
    }

    /// Use the real ordering, repetition, mutation and stop rules without creating exportable reports.
    private func perform(_ workload: PromptToolSource, runner: PromptToolRunner, id: UUID,
                         execute: @escaping Execute) async -> PromptToolResult? {
        let generate: BenchRunner.Generate = { [weak self] variant, text, recipe in
            guard let self else { throw CancellationError() }
            let result = try await self.performOne(ToolPrompt(variant, text, recipe), runner, id, execute)
            guard let reply = result.reply else { throw PromptToolError(result.error ?? "No reply") }
            return reply
        }
        do {
            let message: String?
            switch workload {
            case .prompts(let prompts):
                for prompt in prompts { _ = try await performOne(prompt, runner, id, execute) }
                message = nil
            case .compare(let recipe):
                _ = try await BenchRunner.run(recipe, generate: generate) { [weak self] trial in
                    await self?.label(trial, id: id)
                }
                message = BenchRecipe.Side.allCases.map(comparisonSummary).joined(separator: "\n")
            case .debug(let draft):
                let report = try await InputDebugger.run(draft.plan(), generate: generate) { _ in }
                message = searchSummary(report.outcome.title, settings: runner.settings)
            case .mac(let pair):
                let result = try await pair.run(generate: generate)
                message = searchSummary(result.verdicts.map(\.title).joined(separator: " · "), settings: runner.settings)
            }
            if id == token { summary = message }
        } catch {
            if id == token { summary = error.localizedDescription }
        }
        return id == token ? rows.last?.result : nil
    }

    /// BenchRunner awaits this callback before starting the next generation. Combine both checks on that row.
    private func label(_ trial: BenchTrial, id: UUID) {
        guard token == id, !rows.isEmpty else { return }
        let index = rows.count - 1
        let missedTool = rows[index].result.passed == false && trial.outcome != .error
        let outcome: BenchTrial.Outcome = missedTool ? .failed : trial.outcome
        rows[index].comparisonSide = trial.side
        rows[index].comparisonOutcome = outcome
        rows[index].result.passed = outcome == .review ? nil : outcome == .passed
        rows[index].prompt.title = "\(trial.side.rawValue) · Example \(trial.example) · Attempt \(trial.repetition) · \(outcome.rawValue)"
    }

    /// Use the same combined verdict for the visible row and totals, including mixed review and missed calls.
    private func comparisonSummary(_ side: BenchRecipe.Side) -> String {
        let outcomes = rows.filter { $0.comparisonSide == side }.compactMap(\.comparisonOutcome)
        let reviews = outcomes.count { $0 == .review }
        let scored = reviews > 0 ? "\(reviews) for review" : "\(outcomes.count { $0 == .passed }) passed"
        return "\(side.rawValue) · \(scored) · \(outcomes.count { $0 == .failed }) failed · \(outcomes.count { $0 == .error }) errors"
    }

    /// Preserve the debugger's answer-based search and show tool checks separately from generation errors.
    private func searchSummary(_ answers: String, settings: PromptToolSettings) -> String {
        guard settings.fixtures.required != nil else { return answers }
        let replies = rows.filter { $0.result.error == nil && $0.result.reply != nil }
        let misses = replies.count { $0.result.passed == false }
        return "Answers · \(answers)\nRequired tool missed on \(misses) of \(replies.count) replies · \(rows.count - replies.count) errors"
    }

    /// Create a fresh session and call budget for each request, preserving turns within a conversation.
    private func performOne(_ prompt: ToolPrompt, _ template: PromptToolRunner, _ id: UUID,
                            _ execute: Execute) async throws -> PromptToolResult {
        guard token == id, !Task.isCancelled else { throw CancellationError() }
        let runner = PromptToolRunner(settings: template.settings, approve: template.approve, lookup: template.lookup)
        let result = await execute(runner, prompt)
        guard token == id, !Task.isCancelled else { throw CancellationError() }
        rows.append(Row(prompt: prompt, result: result))
        return result
    }
}
