import Foundation

extension DebugReport {
    private static let unavailable = BenchError("The recorded example is missing or out of date. Run this recipe on your Mac instead.")

    /// The example is a frozen on-device run with synthetic input. Never substitute it for live inference.
    public static func recordedExample() throws -> DebugReport {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        guard let url = bundle.url(forResource: "refund-recording", withExtension: "json") else { throw unavailable }
        return try example(from: Data(contentsOf: url))
    }

    /// Ensure the bundled recording still matches the live recipe and the displayed checks.
    static func example(from data: Data) throws -> DebugReport {
        struct Recording: Decodable {
            let version: Int
            let os: String
            let instructions: String
            let prompt: String
            let check: BenchRecipe.Check
            let temperature: Double?
            let maxTokens: Int
            let instruction: String
            let candidates: [String]
            let cells: [DebugCell]
            let screens: [PatchScreen]
            let reduction: DebugReduction
        }
        let capture = try JSONDecoder().decode(Recording.self, from: data)
        let plan = try DebugPlan(BenchStarter.refunds.load(), shrink: true)
        var report = DebugReport(plan: plan)
        let reduction = capture.reduction
        guard let best = reduction.steps.last, best.remaining < reduction.initial,
              best.attempts.count == 2, reduction.calls <= DebugReduction.requestLimit,
              reduction.spans.map({ $0.text(0) }).joined() == plan.grid.inputs[0],
              reduction.spans.map({ $0.text(1) }).joined() == best.input,
              capture.cells.last?.original == best.attempts else { throw unavailable }
        report.cells.append(DebugCell(id: report.cells.count, input: best.input, expected: plan.expected, verification: false))
        report.reduction = reduction
        guard capture.version == 1, capture.instructions == plan.original.instructions,
              capture.prompt == plan.original.prompt, capture.check == plan.recipe.check,
              capture.temperature == plan.recipe.temperature, capture.maxTokens == plan.recipe.maxTokens,
              capture.cells.count == report.cells.count,
              capture.candidates == capture.screens.map({ $0.patch.instruction }),
              let selected = capture.screens.last, selected.passed, selected.patch.instruction == capture.instruction
        else { throw unavailable }
        // The selected patch must have passed the reduced failure and then the control.
        guard let reduced = report.reduced else { throw unavailable }
        for (trial, cell) in zip(selected.attempts, [reduced, report.cells[0]]) {
            guard trial.example == cell.id + 1, trial.side == .b, trial.repetition == 1,
                  trial.error == nil, let reply = trial.reply,
                  plan.recipe.check.score(reply, expected: cell.expected) == .passed else { throw unavailable }
        }
        for (cell, stored) in zip(report.cells, capture.cells) {
            guard cell.id == stored.id, cell.input.utf8.elementsEqual(stored.input.utf8),
                  cell.expected == stored.expected, cell.verification == stored.verification else { throw unavailable }
            for side in BenchRecipe.Side.allCases {
                let attempts = side == .a ? stored.original : stored.patched
                guard attempts.count == 2 else { throw unavailable }
                for (index, trial) in attempts.enumerated() {
                    guard trial.example == cell.id + 1, trial.side == side, trial.repetition == index + 1,
                          let reply = trial.reply, plan.recipe.check.score(reply, expected: cell.expected) == trial.outcome
                    else { throw unavailable }
                }
            }
        }
        report.system = capture.os
        report.cells = capture.cells
        report.screens = capture.screens
        report.patch = selected.patch
        report.phase = .finished
        guard report.outcome == .verified, report.matchesRecordedSteps(reduction) else { throw unavailable }
        return report
    }

    /// Replay only the deterministic input selection, never the model. Check the two replies at every accepted step.
    private func matchesRecordedSteps(_ reduction: DebugReduction) -> Bool {
        guard let smallest, let wrong = cells[smallest].original.first?.reply, let reduced,
              reduction.state == .checked, reduction.steps.count * 2 <= reduction.calls else { return false }
        var search = EditReducer(grid: plan.grid, mask: smallest)
        guard search.active.count == reduction.initial, search.grouped == reduction.grouped else { return false }
        for step in reduction.steps {
            guard step.attempts.count == 2, step.remaining > 0, step.remaining < search.active.count else { return false }
            for (index, trial) in step.attempts.enumerated() {
                guard trial.example == reduced.id + 1, trial.side == .a, trial.repetition == index + 1,
                      trial.outcome == .failed, let text = trial.reply, text.utf8.elementsEqual(wrong.utf8) else { return false }
            }
            var accepted = false
            while let probe = search.next() {
                if probe.edits.count == step.remaining && probe.input.utf8.elementsEqual(step.input.utf8) {
                    search.accept(probe)
                    accepted = true
                    break
                }
            }
            if !accepted { return false }
        }
        return search.spans == reduction.spans
    }
}
