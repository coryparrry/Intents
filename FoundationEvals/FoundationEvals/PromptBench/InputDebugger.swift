import Foundation

/// Serial, cancellable on-device experiments. Selection and verification use separate calls.
public struct InputDebugger: Sendable {
    public typealias Update = @Sendable (DebugReport) async -> Void

    private var report: DebugReport
    private let generate: BenchRunner.Generate
    private let receive: Update

    /// A supplied response function represents app code and cannot be replayed by a standalone model script.
    public static func run(_ plan: DebugPlan, generate: BenchRunner.Generate? = nil,
                           receive: @escaping Update = { _ in }) async throws -> DebugReport {
        try await evaluate(plan, usingAppCode: generate != nil, generate: generate ?? BenchRunner.generate, receive: receive)
    }

    #if SWIFT_PACKAGE
    /// Only the built-in CLI and its tests can substitute a deterministic stand-in for the device model.
    package static func runOnDevice(_ plan: DebugPlan, generate: @escaping BenchRunner.Generate,
                                    receive: @escaping Update = { _ in }) async throws -> DebugReport {
        try await evaluate(plan, usingAppCode: false, generate: generate, receive: receive)
    }
    #endif

    /// Test the control first. A broken control cannot establish that any input edit caused a miss.
    private static func evaluate(_ plan: DebugPlan, usingAppCode: Bool, generate: @escaping BenchRunner.Generate,
                                 receive: @escaping Update) async throws -> DebugReport {
        var run = Self(report: DebugReport(plan: plan), generate: generate, receive: receive)
        run.report.usesAppCode = usingAppCode
        try await run.explore()
        try Task.checkCancellation()
        run.report.phase = .finished
        await receive(run.report)
        try Task.checkCancellation()
        return run.report
    }

    /// The second sweep reverses the order to spread any system warm-up effects.
    private mutating func explore() async throws {
        try await measure(0, .a)
        try await measure(0, .a)
        guard report.cells[0].verdict(.a) == .passed else { return }
        report.phase = .exploring
        let rest = Array(report.grid.indices.dropFirst())
        for i in rest + rest.reversed() { try await measure(i, .a) }
        guard let trigger = report.smallest else { return }
        if report.plan.shrink { try await reduce(trigger) }
        guard let failure = report.witness,
              let reply = report.cells[failure].original.first?.reply else { return }
        report.phase = .screening
        for patch in report.plan.candidates(reply: reply) {
            report.screens.append(PatchScreen(patch: patch))
            for index in [failure, 0] {
                let trial = try await request(index, side: .b, patch: patch, repetition: 1)
                report.screens[report.screens.count - 1].attempts.append(trial)
                if trial.outcome != .passed { break }
            }
            if report.screens.last?.passed == true {
                report.patch = patch
                break
            }
        }
        guard report.patch != nil else { return }
        // Never try another patch after opening the verification examples.
        report.phase = .replaying
        var grid = Array(report.grid.indices)
        if let reduced = report.reduced { grid.append(reduced.id) }
        for i in grid + grid.reversed() { try await measure(i, .b) }
        report.phase = .verifying
        let extra = Array(report.verification.indices)
        for i in extra { try await measure(i, .a); try await measure(i, .b) }
        for i in extra.reversed() { try await measure(i, .b); try await measure(i, .a) }
    }

    /// Accept a smaller change only when two fresh attempts reproduce the same wrong reply byte for byte.
    private mutating func reduce(_ index: Int) async throws {
        guard let miss = report.cells[index].original.first?.reply else { return }
        let plan = report.plan
        report.phase = .shrinking
        var search = EditReducer(grid: plan.grid, mask: index)
        var reduction = DebugReduction(initial: search.active.count, grouped: search.grouped)
        var restricted = false
        var seen = Set(plan.grid.inputs.map { Data($0.utf8) })
        outer: while let candidate = search.next() {
            try Task.checkCancellation()
            if reduction.calls >= DebugReduction.requestLimit { reduction.state = .budget; break }
            guard seen.insert(Data(candidate.input.utf8)).inserted else { continue }
            guard plan.permitsReduction(candidate.input) else { restricted = true; continue }
            var attempts = [BenchTrial]()
            for repetition in 1...2 {
                guard reduction.calls < DebugReduction.requestLimit else { reduction.state = .budget; break outer }
                report.reduction = reduction
                let trial = try await request(index, side: .a, patch: nil, repetition: repetition, probe: candidate.input)
                reduction.calls += 1
                if trial.outcome == .error { reduction.state = .error; break outer }
                guard trial.outcome == .failed, let text = trial.reply, text.utf8.elementsEqual(miss.utf8) else { continue outer }
                attempts.append(trial)
            }
            search.accept(candidate)
            reduction.steps.append(.init(input: candidate.input, remaining: search.active.count, attempts: attempts))
        }
        if reduction.state == .searching { reduction.state = restricted ? .restricted : .checked }
        reduction.spans = search.spans
        report.reduction = reduction
        if let best = reduction.steps.last {
            report.cells.append(DebugCell(id: report.cells.count, input: best.input, expected: plan.expected,
                                          verification: false, original: best.attempts))
        }
    }

    /// Preserve each trial in its own cell, apart from preliminary selection calls.
    private mutating func measure(_ index: Int, _ side: BenchRecipe.Side) async throws {
        let cell = report.cells[index]
        let repetition = (side == .a ? cell.original.count : cell.patched.count) + 1
        let trial = try await request(index, side: side, patch: side == .a ? nil : report.patch, repetition: repetition)
        if side == .a { report.cells[index].original.append(trial) }
        else { report.cells[index].patched.append(trial) }
    }

    /// Hand the generator only the active prompt, current input and decoding settings.
    private mutating func request(_ index: Int, side: BenchRecipe.Side, patch: DebugPlan.Patch?,
                                  repetition: Int, probe: String? = nil) async throws -> BenchTrial {
        try Task.checkCancellation()
        report.activeCell = index
        await receive(report)
        try Task.checkCancellation()
        let cell = report.cells[index]
        let input = probe ?? cell.input
        let plan = report.plan
        let variant = patch.map { plan.patched($0) } ?? plan.original
        let settings = BenchRecipe(name: "Input check", a: variant, b: variant, check: .review,
                                   examples: [.init(input: input)], maxTokens: plan.recipe.maxTokens,
                                   temperature: plan.recipe.temperature)
        let start = ContinuousClock.now
        let outcome: BenchTrial.Outcome
        var reply: String?
        var issue: String?
        do {
            let text = try await generate(variant, input, settings)
            reply = text
            outcome = plan.recipe.check.score(text, expected: cell.expected)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            issue = error.localizedDescription
            outcome = .error
        }
        try Task.checkCancellation()
        let elapsed = (ContinuousClock.now - start).components
        let ms = Int(elapsed.seconds) * 1000 + Int(elapsed.attoseconds / 1_000_000_000_000_000)
        return BenchTrial(example: (probe == nil ? index : report.cells.count) + 1,
                          repetition: repetition, side: side, outcome: outcome,
                          milliseconds: ms, reply: reply, error: issue)
    }
}
