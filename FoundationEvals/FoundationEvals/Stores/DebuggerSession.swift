import Foundation
import Observation

/// Independent, editable inputs. The debugger never writes back to the source conversation or recipe.
struct DebuggerDraft: Equatable, Sendable {
    enum Changes: String, CaseIterable {
        case email = "Email thread"
        case formatting = "Formatting"
        case pair = "Two inputs"
    }

    var recipe: BenchRecipe
    var changes: Changes
    var other = ""
    var shrink = false

    /// Only the selected version participates. A review-only recipe still needs an answer.
    init(_ source: BenchRecipe, side: BenchRecipe.Side = .a, changes: Changes? = nil) {
        recipe = source
        recipe.a = source.variant(side)
        recipe.b = recipe.a
        recipe.repetitions = 2
        if recipe.check == .review { recipe.check = .exact }
        self.changes = changes ?? .formatting
        if changes == nil, let second = source.pairedInput {
            self.changes = .pair
            other = second
            recipe.examples.removeLast()
        }
    }

    /// Match the exact bytes used for the original request and any pasted second input.
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.recipe == rhs.recipe && lhs.changes == rhs.changes && lhs.shrink == rhs.shrink
            && lhs.other.utf8.elementsEqual(rhs.other.utf8)
    }

    static var empty: Self { Self(BenchRecipe(name: "Input regression", maxTokens: 256, temperature: 0)) }

    var source: InputGrid.Source {
        switch changes {
        case .email: .email
        case .formatting: .formatting
        case .pair: .difference(other)
        }
    }

    /// The edited prompt is the baseline, including the template and decoding settings.
    func plan() throws -> DebugPlan {
        var current = recipe
        current.b = current.a
        return try DebugPlan(current, source: source, shrink: shrink)
    }

    /// A new anchor exchanges places with the old one. No rows are discarded.
    mutating func promote(_ index: Int) {
        guard recipe.examples.indices.contains(index) else { return }
        recipe.examples.swapAt(0, index)
    }
}

/// One debounced validation supplies the bounds, edit preview, and run button.
struct DebuggerPreview: Sendable {
    let draft: DebuggerDraft
    let grid: InputGrid?
    let maximumRequests: Int?
    let problem: String?

    /// Leave the grid visible when only the answer or verification rows are incomplete.
    init(_ draft: DebuggerDraft) {
        self.draft = draft
        do {
            let plan = try draft.plan()
            grid = plan.grid
            maximumRequests = plan.maximumRequests
            problem = nil
        } catch {
            grid = try? InputGrid(input: draft.recipe.examples.first?.input ?? "", source: draft.source)
            maximumRequests = nil
            problem = Self.direction(for: draft) ?? error.localizedDescription
        }
    }

    /// Name the visible fields in this editor. The shared recipe validator also serves review-only comparisons.
    private static func direction(for draft: DebuggerDraft) -> String? {
        for (index, row) in draft.recipe.examples.enumerated() {
            if row.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return index == 0 ? "Start with an original input and its expected answer."
                                  : "Enter the input for separate check \(index) or remove that check."
            }
            if row.expected.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return index == 0 ? "Enter the expected answer for the original input."
                                  : "Enter the expected answer for separate check \(index) or remove that check."
            }
        }
        return nil
    }
}

@Observable @MainActor
final class DebuggerSession {
    enum Replacement: Equatable { case draft(DebuggerDraft), example, search }

    var draft: DebuggerDraft = .empty
    var pending: Replacement? {
        didSet { onReplacement = nil }
    }
    @ObservationIgnored private var onReplacement: (() -> Void)?
    var issue: String?
    var editing = true
    var selected: Int?
    private(set) var report: DebugReport?
    private(set) var comparison: MacCheckSession?
    private(set) var recorded = false
    private(set) var importing = false
    private(set) var task: Task<Void, Never>?
    private var generation = UUID()
    private var snapshot: DebuggerDraft?
    var toolDraft: DebuggerDraft { editing ? draft : snapshot ?? draft }
    var busy: Bool { task != nil || comparison?.busy == true }
    var searching: Bool { task != nil && !importing }
    var changed: Bool { snapshot.map { draft != $0 } ?? false }
    var needsConfirmation: Bool {
        comparison?.hasResults == true || (report != nil && !recorded) || changed || (report == nil && draft != .empty)
    }

    /// The first visit is usable without a model. The example is always explicitly labeled.
    init() { replace(with: .example) }

    /// Preserve work across navigation until the user confirms the replacement.
    func propose(_ next: Replacement, onAccepted: (() -> Void)? = nil) {
        guard !busy else { return }
        if needsConfirmation {
            pending = next
            onReplacement = onAccepted
        } else {
            replace(with: next)
            if issue == nil { onAccepted?() }
        }
    }

    /// Load the example only on explicit selection or the initial visit, never after a failed inference.
    func replace(with next: Replacement) {
        let accepted = pending == next ? onReplacement : nil
        let example: DebugReport?
        let nextDraft: DebuggerDraft
        switch next {
        case .search:
            pending = nil
            run(discardingComparisons: true)
            return
        case .example:
            do {
                let value = try DebugReport.recordedExample()
                var initial = DebuggerDraft(value.plan.recipe, changes: .email)
                initial.shrink = value.plan.shrink
                nextDraft = initial
                example = value
            } catch {
                issue = error.localizedDescription
                pending = nil
                return
            }
        case .draft(let value):
            nextDraft = value
            example = nil
        }
        stop()
        draft = nextDraft
        snapshot = example == nil ? nil : nextDraft
        pending = nil
        report = example
        comparison = nil
        recorded = example != nil
        editing = example == nil
        selected = example?.witness
        issue = nil
        accepted?()
    }

    /// Cancel an in-flight request. Keep prior observations inspectable, with no completion verdict.
    func stop() {
        comparison?.stop()
        generation = UUID()
        task?.cancel()
        task = nil
        importing = false
        if report?.reduction?.state == .searching {
            report?.reduction?.state = .stopped
        }
    }

    /// Reopen comparisons for this investigation without consuming another request.
    func compareMacs() -> MacCheckSession? {
        guard !busy, let report else { return nil }
        do {
            if comparison == nil { comparison = try MacCheckSession(report) }
            return comparison
        } catch {
            issue = error.localizedDescription
            return nil
        }
    }

    /// Open a pair from Swift Testing or the CLI for review. No code or model is invoked by the import.
    func loadReproduction(_ url: URL) {
        guard !busy else { return }
        let token = UUID()
        generation = token
        importing = true
        issue = nil
        task = Task {
            let result = await BenchRecipe.importFile(url)
            guard generation == token else { return }
            importing = false
            task = nil
            do {
                let recipe = try result.get()
                guard recipe.pairedInput != nil else {
                    throw BenchError("Choose a two-input reproduction with one expected answer. Open other JSON recipes in Compare prompts.")
                }
                let value = DebuggerDraft(recipe)
                _ = try value.plan()
                propose(.draft(value))
            } catch { issue = error.localizedDescription }
        }
    }

    /// Start from a frozen draft. Edits in other modes and old tasks cannot mutate this result.
    func run(discardingComparisons: Bool = false, generate: BenchRunner.Generate? = nil) {
        guard !busy else { return }
        if !discardingComparisons, comparison?.hasResults == true {
            pending = .search
            return
        }
        let plan: DebugPlan
        do { plan = try draft.plan() }
        catch { issue = error.localizedDescription; return }
        if generate == nil, let reason = BenchRunner.unavailableReason { issue = reason; return }
        let token = UUID()
        generation = token
        report = DebugReport(plan: plan)
        comparison = nil
        snapshot = draft
        recorded = false
        issue = nil
        editing = false
        selected = nil
        task = Task {
            defer { if generation == token { task = nil } }
            do {
                _ = try await InputDebugger.run(plan, generate: generate) { value in
                    await self.receive(value, token: token)
                }
            } catch is CancellationError {
                return
            } catch {
                if generation == token { issue = error.localizedDescription }
            }
        }
    }

    /// Follow the run until a user chooses a cell. The smallest failure is the default at completion.
    private func receive(_ value: DebugReport, token: UUID) {
        guard generation == token else { return }
        report = value
        if selected == nil, value.phase == .finished { selected = value.witness ?? 0 }
    }
}
