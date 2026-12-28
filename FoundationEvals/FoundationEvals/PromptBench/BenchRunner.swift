import Foundation
import FoundationModels

/// Coordinates are one-based in reports and in the editor.
public struct BenchTrial: Codable, Equatable, Sendable, Identifiable {
    public enum Outcome: String, Codable, Sendable { case passed, failed, review, error }
    public let example: Int
    public let repetition: Int
    public let side: BenchRecipe.Side
    public let outcome: Outcome
    public let milliseconds: Int
    public let reply: String?
    public let error: String?
    public var id: String { "\(example)-\(repetition)-\(side.rawValue)" }
}

public struct BenchReport: Sendable {
    public struct Summary: Codable, Equatable, Sendable {
        public let completed: Int
        public let passed: Int
        public let failed: Int
        public let errors: Int
        public let review: Int
        public let medianMilliseconds: Int?
        public let variableExamples: Int
    }

    public let recipe: BenchRecipe
    public private(set) var trials: [BenchTrial] = []
    public var complete: Bool { trials.count == recipe.requestCount }

    /// Starts an empty report tied to the exact inputs, even if the editor later changes.
    public init(recipe: BenchRecipe) { self.recipe = recipe }

    /// Appends each completed request in execution order.
    public mutating func append(_ trial: BenchTrial) { trials.append(trial) }

    /// Separates errors and unscored replies from failed checks. Exclude errors from latency.
    public func summary(_ side: BenchRecipe.Side) -> Summary {
        let items = trials.filter { $0.side == side }
        let replies = items.filter { $0.outcome != .error }
        let times = replies.map(\.milliseconds).sorted()
        let middle = times.count / 2
        let median = times.isEmpty ? nil : (times[(times.count - 1) / 2] + times[middle]) / 2
        let variable = Dictionary(grouping: replies, by: \.example).values.count {
            Set($0.compactMap(\.reply)).count > 1
        }
        return Summary(completed: items.count, passed: items.count { $0.outcome == .passed },
                       failed: items.count { $0.outcome == .failed }, errors: items.count { $0.outcome == .error },
                       review: items.count { $0.outcome == .review }, medianMilliseconds: median, variableExamples: variable)
    }

    public enum Change: String, Sendable { case fixed, regressed, changed, same, error, pending }

    /// Compares like-for-like attempts only. Missing and failed requests cannot count as improvements.
    public func change(example: Int, repetition: Int) -> Change {
        Self.classify(trials.filter { $0.example == example && $0.repetition == repetition })
    }

    /// Classify an observed attempt only once both sides have returned, regardless of execution order.
    private static func classify(_ pair: [BenchTrial]) -> Change {
        guard let a = pair.first(where: { $0.side == .a }), let b = pair.first(where: { $0.side == .b }) else {
            return .pending
        }
        switch (a.outcome, b.outcome) {
        case (.error, _), (_, .error): return .error
        case (.failed, .passed): return .fixed
        case (.passed, .failed): return .regressed
        default: return a.reply == b.reply ? .same : .changed
        }
    }

    /// Counts each observed pair once. Unstarted pairs are excluded, either half alone is pending.
    public func count(_ change: Change) -> Int {
        struct Coordinate: Hashable {
            let example: Int
            let repetition: Int
        }
        let pairs = Dictionary(grouping: trials) { Coordinate(example: $0.example, repetition: $0.repetition) }
        return pairs.values.count { Self.classify($0) == change }
    }

    /// Export a minimal reproduction from the run snapshot without other rows, the original name or any replies.
    public func reproduction(example: Int) throws -> BenchRecipe {
        guard example > 0, example <= recipe.examples.count, trials.contains(where: { $0.example == example }) else {
            throw BenchError("Choose an example with a result.")
        }
        var value = recipe
        value.name = "Example \(example)"
        value.examples = [recipe.examples[example - 1]]
        try value.validate()
        return value
    }

    /// Share only counts and timings. Omit names, prompts, answers, failures and file paths.
    public var markdown: String {
        var lines = [
            "### Intents · On-device prompt comparison\(complete ? "" : " (partial)")",
            "\(trials.count)/\(recipe.requestCount) requests · \(recipe.check.rawValue) · \(recipe.repetitions)× per example",
            "", "| Version | Passed | Failed | Review | Errors | Median | Varied examples |",
            "| --- | ---: | ---: | ---: | ---: | ---: | ---: |"
        ]
        for side in BenchRecipe.Side.allCases {
            let value = summary(side)
            let latency = value.medianMilliseconds.map { "\($0) ms" } ?? "—"
            let variation = recipe.repetitions > 1 ? String(value.variableExamples) : "—"
            lines.append("| \(side.rawValue) | \(value.passed) | \(value.failed) | \(value.review) | \(value.errors) | \(latency) | \(variation) |")
        }
        if recipe.check != .review { lines.append("\nB fixed \(count(.fixed)) and regressed on \(count(.regressed)) paired checks.") }
        return lines.joined(separator: "\n")
    }

    /// Default machine-readable output excludes free text. Detailed replies require explicit opt-in.
    public func json(includeReplies: Bool) throws -> Data {
        struct Export: Encodable {
            let version = 1
            let complete: Bool
            let check: BenchRecipe.Check
            let a: Summary
            let b: Summary
            let fixed: Int
            let regressed: Int
            let trials: [BenchTrial]
        }
        let export = Export(complete: complete, check: recipe.check, a: summary(.a), b: summary(.b),
                            fixed: count(.fixed), regressed: count(.regressed), trials: trials.map {
            includeReplies ? $0 : BenchTrial(example: $0.example, repetition: $0.repetition, side: $0.side,
                                             outcome: $0.outcome, milliseconds: $0.milliseconds, reply: nil, error: nil)
        })
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(export)
    }
}

/// One session per trial, run serially. Alternating the starting side distributes warm-up effects.
public enum BenchRunner {
    public typealias Generate = @Sendable (BenchRecipe.Variant, String, BenchRecipe) async throws -> String

    /// No fallback to a network provider if the on-device model is unavailable.
    public static var unavailableReason: String? {
        switch SystemLanguageModel.default.availability {
        case .available: nil
        case .unavailable(.appleIntelligenceNotEnabled): "Turn on Apple Intelligence in System Settings to run locally."
        case .unavailable(.modelNotReady): "The on-device model is still getting ready. Try again after it downloads."
        case .unavailable(.deviceNotEligible): "This device doesn’t support Apple Intelligence."
        default: "The on-device model is unavailable."
        }
    }

    /// Uses the same options as the exported Swift test.
    public static func generate(_ variant: BenchRecipe.Variant, input: String, recipe: BenchRecipe) async throws -> String {
        let session = LanguageModelSession(instructions: variant.instructions)
        let options = GenerationOptions(temperature: recipe.temperature, maximumResponseTokens: recipe.maxTokens)
        return try await session.respond(to: variant.render(input), options: options).content
    }

    /// Validate first and propagate cancellation before publishing any late result.
    public static func run(_ recipe: BenchRecipe, generate: Generate = generate,
                           receive: @Sendable (BenchTrial) async -> Void = { _ in }) async throws -> BenchReport {
        try recipe.validate()
        var report = BenchReport(recipe: recipe)
        for repetition in 1...recipe.repetitions {
            for (index, row) in recipe.examples.enumerated() {
                let sides: [BenchRecipe.Side] = (index + repetition).isMultiple(of: 2) ? [.b, .a] : [.a, .b]
                for side in sides {
                    try Task.checkCancellation()
                    let start = ContinuousClock.now
                    let outcome: BenchTrial.Outcome
                    var reply: String?
                    var issue: String?
                    do {
                        let text = try await generate(recipe.variant(side), row.input, recipe)
                        reply = text
                        outcome = recipe.check.score(text, expected: row.expected)
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        issue = error.localizedDescription
                        outcome = .error
                    }
                    try Task.checkCancellation()
                    let elapsed = (ContinuousClock.now - start).components
                    let ms = Int(elapsed.seconds) * 1000 + Int(elapsed.attoseconds / 1_000_000_000_000_000)
                    let trial = BenchTrial(example: index + 1, repetition: repetition, side: side, outcome: outcome,
                                           milliseconds: ms, reply: reply, error: issue)
                    report.append(trial)
                    await receive(trial)
                    try Task.checkCancellation()
                }
            }
        }
        return report
    }
}
