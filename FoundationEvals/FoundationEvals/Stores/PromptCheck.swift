import Foundation
import Observation

/// One text-only check. Use byte equality for both the instructions and the fixture.
struct PromptCheckInput: Equatable, Sendable {
    var instructions = ""
    var example = BenchRecipe.Example()

    /// Keep the original text intact, including whitespace and literal template markers.
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.instructions.utf8.elementsEqual(rhs.instructions.utf8) && lhs.example == rhs.example
    }

    var recipe: BenchRecipe {
        let variant = BenchRecipe.Variant(instructions: instructions)
        return BenchRecipe(name: "Prompt check", a: variant, b: variant, check: .exact,
                           examples: [example], repetitions: 3, maxTokens: 256)
    }

    var withinFieldLimits: Bool {
        example.input.utf8.count <= 8192 && instructions.utf8.count <= 8192 && example.expected.utf8.count <= 8192
    }

    var problem: String? {
        if example.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "Enter a prompt." }
        guard withinFieldLimits else {
            return "Keep the prompt, instructions and expected answer within 8 KiB each."
        }
        if example.expected.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "Enter the exact answer you expect." }
        do { try recipe.validate(); return nil }
        catch { return error.localizedDescription }
    }

    /// Offer a text-only on-device draft when an exact answer doesn't fit the developer's task.
    var exploratoryDraft: PlaygroundDraft? {
        guard example.expected.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !example.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              withinFieldLimits else { return nil }
        var draft = PlaygroundDraft()
        draft.prompt = example.input
        draft.instructions = instructions
        draft.limit = recipe.maxTokens
        return draft
    }

    /// Locate the first different grapheme using the same trimming and equality as the exact scorer.
    func difference(in reply: String) -> String? {
        let wanted = example.expected.trimmingCharacters(in: .whitespacesAndNewlines)
        let actual = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = zip(wanted, actual).prefix { $0 == $1 }.count
        let offset = prefix + 1
        switch (wanted.dropFirst(prefix).first, actual.dropFirst(prefix).first) {
        case (nil, nil): return nil
        case (nil, let extra?): return "Extra text at character \(offset) starts with \(Self.describe(extra))."
        case (let missing?, nil): return "Reply ended before \(Self.describe(missing)) at character \(offset)."
        case (let expected?, let received?):
            return "Character \(offset) · expected \(Self.describe(expected)), got \(Self.describe(received))."
        }
    }

    /// Name invisible characters instead of showing two apparently identical replies.
    private static func describe(_ character: Character) -> String {
        switch character {
        case " ": return "a space"
        case ".": return "a period"
        case "\t": return "a tab"
        case "\n", "\r", "\r\n": return "a line break"
        default:
            if character.unicodeScalars.allSatisfy({ $0.properties.isDefaultIgnorableCodePoint || $0.properties.isWhitespace }) {
                return character.unicodeScalars.map { String(format: "U+%04X", $0.value) }.joined(separator: " ")
            }
            return "“\(character)”"
        }
    }

    /// Freeze the destination when the sheet opens. A saved definition has no synthetic run history.
    struct Save: Identifiable {
        let id = UUID()
        let project: UUID
        let input: PromptCheckInput

        /// Recheck the project at commit time, then follow the normal validated suite creation path.
        @MainActor func create(name: String, in store: EvaluationStore) throws {
            guard project == store.selectedProjectID else {
                throw EvaluationStoreError.invalidSuite("Reopen the check in its original project.")
            }
            let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { throw EvaluationStoreError.invalidSuite("Name your suite.") }
            let suite = try input.recipe.suite(.a)
            try store.createSuite(name: title, playground: suite)
            store.caseToReveal = suite.cases.first?.id
            store.selection = .suite
        }
    }
}

extension PlaygroundSession {
    var hasConversation: Bool { draft != PlaygroundDraft() || !responses.isEmpty }

    /// Keep an existing conversation until explicitly replaced, including its provider, tools and replies.
    func exploreCheck(replacing: Bool) -> Bool {
        guard !check.running, canLeaveForTutorialAction, !hasConversation || replacing,
              let fresh = check.input.exploratoryDraft else { return false }
        clearConversation()
        draft = fresh
        mode = .single
        return true
    }
}

/// The last two completed observations are enough to show a before and after without saving prompt text.
@MainActor @Observable
final class PromptCheck {
    struct Result {
        enum Attempt: Equatable {
            case reply(String, matches: Bool)
            case error(String)
        }

        let input: PromptCheckInput
        var attempts: [Attempt] = []
        var complete: Bool { attempts.count == input.recipe.repetitions }
        var matches: Int { attempts.count { if case .reply(_, true) = $0 { true } else { false } } }
        var errors: Int { attempts.count { if case .error = $0 { true } else { false } } }
        var varied: Bool {
            let replies = attempts.compactMap { attempt -> Data? in
                if case .reply(let text, _) = attempt { return Data(text.utf8) }
                return nil
            }
            return Set(replies).count > 1
        }
        var summary: String {
            let replies = attempts.count - errors
            let failures = errors == 1 ? "1 error" : "\(errors) errors"
            if replies == 0 { return errors == 0 ? "Waiting for a reply" : failures }
            let score = "\(matches) of \(replies) matched"
            return errors == 0 ? score : "\(score) · \(failures)"
        }
    }

    var input = PromptCheckInput() {
        didSet { if input != oldValue { invalidateTools() } }
    }
    var tools = PromptToolSettings() {
        didSet { invalidateTools() }
    }
    private(set) var toolResult: PromptToolResult?
    struct Approval: Identifiable {
        let id = UUID()
        let destination: String
        let query: String
        let decision: CheckedContinuation<Bool, Never>
    }
    private(set) var approval: Approval?

    /// Resolve only the prompt currently presented, including on stop and project replacement.
    func decide(_ id: UUID, allow: Bool) {
        guard let request = approval, request.id == id else { return }
        approval = nil
        request.decision.resume(returning: allow)
    }

    /// Decline parallel or stale requests instead of reusing consent.
    private func request(_ destination: String, _ query: String, token: UUID) async -> Bool {
        guard token == generation, approval == nil, !Task.isCancelled else { return false }
        return await withCheckedContinuation {
            approval = Approval(destination: destination, query: query, decision: $0)
        }
    }

    /// Drop live evidence on any settings or input edit.
    private func invalidateTools() {
        if approval != nil || running && result == nil { stop() }
        toolResult = nil
    }

    /// Run a single frozen check after explicit live consent, separate from text-only comparisons.
    func runTools(consent: Bool = false, lookup: @escaping PromptLookup = LivePromptTools.read,
                  execute: @escaping @Sendable (PromptToolRunner, PromptCheckInput) async -> PromptToolResult = { await $0.run($1) }) {
        guard !running, tools.issue(input) == nil, !tools.live || consent else { return }
        let token = UUID()
        generation = token
        let frozen = input
        let runner = PromptToolRunner(settings: tools, approve: { [weak self] destination, query in
            await self?.request(destination, query, token: token) ?? false
        }, lookup: lookup)
        result = nil
        previous = nil
        toolResult = nil
        task = Task {
            let run = await execute(runner, frozen)
            guard generation == token, !Task.isCancelled else { return }
            toolResult = run
            task = nil
        }
    }

    var shownOverHistory = false
    var hasWork: Bool { tools != PromptToolSettings() || toolResult != nil || input != PromptCheckInput() || result != nil || previous != nil }
    private(set) var result: Result?
    private(set) var previous: Result?
    private(set) var task: Task<Void, Never>?
    private var generation = UUID()
    var running: Bool { task != nil }
    var current: Result? { result?.input == input ? result : nil }
    var prior: Result? {
        guard current?.complete == true, previous?.input.example == input.example else { return nil }
        return previous
    }

    /// Offer a starting fixture only when it cannot replace anything the developer entered.
    func fillExample() {
        guard !running, input == PromptCheckInput() else { return }
        let starter = TutorialGuide.starter
        input.example = .init(input: starter.prompt, expected: starter.expected)
    }

    /// Commit staged settings only on confirmation. An explicit import replaces even identical settings.
    @discardableResult
    func applyPicker(_ selection: PromptToolSettings?, replacing input: PromptCheckInput? = nil) -> Bool {
        guard let selection else { return false }
        if let input {
            clear()
            self.input = input
        } else if tools == selection {
            return false
        }
        tools = selection
        return true
    }

    /// Clear the scratchpad only after the developer has confirmed the loss of its replies.
    func clear() {
        stop()
        tools = PromptToolSettings()
        input = PromptCheckInput()
        result = nil
        previous = nil
    }

    /// Populate A and B from two instruction edits only when both used this exact fixture.
    var comparison: BenchRecipe {
        var recipe = input.recipe
        if let last = result?.complete == true ? result : previous, last.input.example == input.example {
            recipe.a.instructions = last.input.instructions
        }
        if let prior { recipe.a.instructions = prior.input.instructions }
        return recipe
    }

    /// Make one fresh on-device request per attempt. Do not run both sides of an A/B recipe.
    func run(generate: @escaping BenchRunner.Generate = BenchRunner.generate) {
        guard !running, tools.enabled.isEmpty, input.problem == nil else { return }
        if let result, result.complete { previous = result }
        let recipe = input.recipe
        let row = input.example
        result = Result(input: input)
        let token = UUID()
        generation = token
        task = Task {
            defer { if generation == token { task = nil } }
            for _ in 0..<recipe.repetitions {
                guard generation == token, !Task.isCancelled else { return }
                let attempt: Result.Attempt
                do {
                    let reply = try await generate(recipe.a, row.input, recipe)
                    let matched = recipe.check.score(reply, expected: row.expected) == .passed
                    attempt = .reply(reply, matches: matched)
                } catch is CancellationError {
                    return
                } catch {
                    attempt = .error(error.localizedDescription)
                }
                guard generation == token, !Task.isCancelled else { return }
                result?.attempts.append(attempt)
            }
        }
    }

    /// Keep partial attempts visible but invalidate any in-flight completion, even after a restart.
    func stop() {
        generation = UUID()
        if let approval { decide(approval.id, allow: false) }
        task?.cancel()
        task = nil
    }
}
