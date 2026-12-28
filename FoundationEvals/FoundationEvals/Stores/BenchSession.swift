import Foundation
import Observation

extension BenchRecipe {
    /// Hold scoped access only while reading a bounded, explicitly chosen local file.
    static func importFile(_ url: URL) async -> Result<BenchRecipe, Error> {
        await Task.detached {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            return try BenchRecipe.read(url)
        }.result
    }

    /// Carry exactly the edited version and shared rows into the existing local suite editor.
    func suite(_ side: Side) throws -> EvaluationSuite {
        try validate()
        let value = variant(side)
        var suite = EvaluationSuite()
        suite.name = "\(name) · \(side.rawValue)"
        suite.instructions = value.instructions
        suite.repetitions = repetitions
        suite.modelConfiguration.maximumResponseTokens = maxTokens
        suite.modelConfiguration.temperatureEnabled = temperature != nil
        if let temperature { suite.modelConfiguration.temperature = temperature }
        suite.scoringMode = switch check {
        case .review: .review
        case .exact: .exactMatch
        case .contains: .containsExpected
        }
        suite.cases = examples.enumerated().map { index, example in
            EvaluationCase(name: "Example \(index + 1)", prompt: value.render(example.input), expected: example.expected)
        }
        return suite
    }

    /// Start a plain-text A/B comparison without silently inheriting a cloud model or tools.
    static func from(_ draft: PlaygroundDraft) -> BenchRecipe {
        var result = BenchRecipe()
        result.name = "My prompt"
        result.a.instructions = draft.instructions
        result.b = result.a
        result.examples = [.init(input: draft.prompt, expected: "")]
        result.temperature = draft.temperatureEnabled ? draft.temperature : nil
        result.maxTokens = draft.limit
        result.check = .review
        return result
    }
}

/// A window-local scratchpad. None of these inputs or results are autosaved.
@MainActor @Observable
final class BenchSession {
    var recipe: BenchRecipe
    private var original: BenchRecipe
    private(set) var report: BenchReport?
    private(set) var task: Task<Void, Never>?
    private(set) var importing = false
    private var generation = UUID()
    var pending: BenchRecipe? {
        didSet { onReplacement = nil }
    }
    @ObservationIgnored private var onReplacement: (() -> Void)?
    var issue: String?
    var editing = true
    var running: Bool { task != nil && !importing }
    var busy: Bool { task != nil }
    var changed: Bool { report.map { recipe != $0.recipe } ?? false }
    // A transferred or imported comparison may be the user's only copy, even before its first edit.
    private static let bundled = BenchStarter.allCases.compactMap { try? $0.load() }
    var needsConfirmation: Bool {
        original != recipe || report != nil || (recipe != BenchRecipe() && !Self.bundled.contains(recipe))
    }
    var visibleRecipe: BenchRecipe { editing ? recipe : report?.recipe ?? recipe }
    var validation: String? {
        do { try recipe.validate(); return nil }
        catch { return error.localizedDescription }
    }

    /// Keep the editor available even when a packaged starter is missing.
    init() {
        let initial = (try? BenchStarter.routing.load()) ?? BenchRecipe()
        recipe = initial
        original = initial
    }

    /// Leave the current recipe untouched until replacement is confirmed.
    func propose(_ value: BenchRecipe, onAccepted: (() -> Void)? = nil) {
        guard !busy else { return }
        if needsConfirmation && (value != recipe || report != nil) {
            pending = value
            onReplacement = onAccepted
        } else {
            replace(with: value)
            onAccepted?()
        }
    }

    /// Reset previous evidence and alerts together after the user accepts a recipe.
    func replace(with value: BenchRecipe) {
        let accepted = pending == value ? onReplacement : nil
        stop()
        original = value
        recipe = value
        report = nil
        pending = nil
        issue = nil
        editing = true
        accepted?()
    }

    /// Read only the file explicitly chosen in the importer. Ignore results after leaving the view.
    func load(_ url: URL) {
        guard !busy else { return }
        importing = true
        issue = nil
        let id = UUID()
        generation = id
        task = Task {
            let result = await BenchRecipe.importFile(url)
            guard id == generation else { return }
            task = nil
            importing = false
            switch result {
            case .success(let value): propose(value)
            case .failure(let error): issue = error.localizedDescription
            }
        }
    }

    /// Publish only results belonging to this invocation, never an older cancelled job.
    func run(generate: BenchRunner.Generate? = nil) {
        guard !busy else { return }
        if let validation { issue = validation; return }
        if generate == nil, let reason = BenchRunner.unavailableReason { issue = reason; return }
        let id = UUID()
        generation = id
        let input = recipe
        issue = nil
        report = BenchReport(recipe: input)
        editing = false
        task = Task {
            defer { if generation == id { task = nil } }
            do {
                _ = try await BenchRunner.run(input, generate: generate ?? BenchRunner.generate) { trial in
                    await self.receive(trial, id: id)
                }
            } catch is CancellationError {
                return
            } catch {
                if generation == id { issue = error.localizedDescription }
            }
        }
    }

    /// Keep completed pairs visible while cancelling any outstanding request or file read.
    func stop() {
        generation = UUID()
        task?.cancel()
        task = nil
        importing = false
    }

    /// A stale response must never update the active comparison.
    private func receive(_ trial: BenchTrial, id: UUID) {
        if generation == id { report?.append(trial) }
    }

    /// Save only on explicit selection. Reuse the store's validation, draft preservation and disk transaction.
    func save(_ side: BenchRecipe.Side, project: UUID, in store: EvaluationStore) throws {
        guard project == store.selectedProjectID else {
            throw EvaluationStoreError.invalidSuite("Open the comparison in its original project.")
        }
        let value = try visibleRecipe.suite(side)
        try store.createSuite(name: value.name, playground: value)
        store.caseToReveal = value.cases.first?.id
        store.selection = .suite
    }
}
