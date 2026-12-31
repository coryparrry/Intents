import Foundation
import Testing
@testable import PromptBench
@testable import PromptBenchCLI

struct PromptBenchTests {
    /// Every shipped starter must survive editing and import without losing its settings.
    @Test(arguments: BenchStarter.allCases)
    func roundTrip(starter: BenchStarter) throws {
        let recipe = try starter.load()
        #expect(try BenchRecipe.decode(recipe.json()) == recipe)
        #expect(recipe.requestCount == 6)
    }

    /// Reject bad versions, missing fields, oversized data, blank expectations and unsupported budgets before running.
    @Test func validation() throws {
        let valid = try BenchStarter.routing.load()
        for mutate: (inout BenchRecipe) -> Void in [
            { $0.version = 2 }, { $0.name = "" }, { $0.examples = [] },
            { $0.examples = Array(repeating: .init(), count: 21) },
            { $0.repetitions = 0 }, { $0.repetitions = Int.max },
            { $0.maxTokens = 127 }, { $0.maxTokens = 4097 }, { $0.temperature = .nan },
            { $0.a.prompt = "{{input}} {{input}}" }, { $0.b.prompt = "missing input" },
            { $0.examples[0].input = "\n" }, { $0.examples[0].expected = "  " },
            { $0.examples[0].expected = String(repeating: "🙂", count: 2049) }
        ] {
            var bad = valid
            mutate(&bad)
            #expect(throws: BenchError.self) { try bad.validate() }
        }
        #expect(throws: BenchError.self) { try BenchRecipe.decode(Data("{}".utf8)) }
        #expect(throws: BenchError.self) { try BenchRecipe.decode(Data(repeating: 32, count: BenchRecipe.maximumBytes + 1)) }
    }

    /// Literal data cannot introduce extra substitutions, Swift expressions or source lines.
    @Test func literals() throws {
        var recipe = try BenchStarter.corrections.load()
        recipe.a.prompt = "Look: {{input}}."
        recipe.a.instructions = "\"\n\\(fatalError())\u{0}"
        recipe.examples = [.init(input: "x {{input}} 👋", expected: "A\r\n\t\"\\")]
        #expect(recipe.a.render(recipe.examples[0].input) == "Look: x {{input}} 👋.")
        let swift = try recipe.swiftTest(.a)
        #expect(swift.contains(#"\"\n"#))
        #expect(swift.contains(#"\\(fatalError())\u{0}"#))
        #expect(swift.contains(#"Look: x {{input}} \u{1f44b}."#))
        #expect(swift.contains(#"A\r\n\t\"\\"#))
        #expect(throws: BenchError.self) { try BenchStarter.rewriting.load().swiftTest(.b) }
    }

    /// Multiple generated tests in the same target must have different, stable declarations.
    @Test func distinctNames() throws {
        let routing = try BenchStarter.routing.load()
        let corrections = try BenchStarter.corrections.load()
        let first = try routing.swiftTest(.b)
        let second = try corrections.swiftTest(.b)
        let declaration = try #require(first.split(separator: "\n").first { $0.hasPrefix("func ") })
        #expect(!second.contains(declaration))
        #expect(try BenchRecipe.decode(routing.json()).swiftTest(.b) == first)
    }

    /// A file named like a built-in requires an explicit source choice.
    @Test func ambiguousRecipe() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        try BenchStarter.rewriting.load().json().write(to: root.appending(path: "routing"))
        #expect(throws: BenchError.self) { try BenchCommand.resolve("routing", directory: root) }
        #expect(try BenchCommand.resolve("./routing", directory: root).check == .review)
        #expect(try BenchCommand.resolve("@routing", directory: root).check == .exact)
    }

    /// A filename matching a switch cannot opt into disclosure or change the report format.
    @Test(arguments: ["--replies", "--markdown"])
    func flagLikeFilename(name: String) async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        try BenchStarter.rewriting.load().json().write(to: root.appending(path: name))
        let result = try await BenchCommand.execute(["run", name], directory: root) { _, _, _ in "secret text" }
        #expect(result.text.hasPrefix("{"))
        #expect(!result.text.contains("secret text"))
    }

    /// A failure, fix, regression, or generation error on one row must never influence its neighbours.
    @Test func pairsAndPrivacy() async throws {
        var recipe = try BenchStarter.routing.load()
        recipe.name = "Private project"
        recipe.a.instructions = "A"
        recipe.b.instructions = "B"
        recipe.examples = [.init(input: "left", expected: "ok"), .init(input: "right", expected: "ok"),
                           .init(input: "problem", expected: "ok")]
        recipe.repetitions = 2
        let report = try await BenchRunner.run(recipe) { variant, input, _ in
            if input == "problem" { throw BenchError("private exception") }
            return (input == "left") == (variant.instructions == "A") ? " ok\n" : "private reply"
        }
        #expect(report.complete)
        #expect(report.trials.map(\.side) == [.a, .b, .b, .a, .a, .b, .b, .a, .a, .b, .b, .a])
        #expect(report.count(.fixed) == 2 && report.count(.regressed) == 2 && report.count(.error) == 2)
        #expect(report.summary(.a).errors == 2)
        #expect(report.summary(.b).passed == 2)
        #expect(report.summary(.a).failed == 2)
        let json = String(decoding: try report.json(includeReplies: false), as: UTF8.self)
        for text in [json, report.markdown] {
            #expect(!text.localizedCaseInsensitiveContains("private"))
            #expect(!text.contains("left"))
        }
        let details = String(decoding: try report.json(includeReplies: true), as: UTF8.self)
        #expect(details.contains("private reply") && details.contains("private exception"))
    }

    /// Only the selected inputs travel with a reproduction. Retain settings, never other rows or model output.
    @Test func reproduction() async throws {
        var recipe = try BenchStarter.routing.load()
        recipe.name = "private name"
        recipe.examples[0].input = "unrelated"
        recipe.repetitions = 2
        let report = try await BenchRunner.run(recipe) { _, _, _ in "private output" }
        let mini = try report.reproduction(example: 2)
        #expect(mini.a == recipe.a && mini.b == recipe.b && mini.examples == [recipe.examples[1]])
        #expect(mini.requestCount == 4)
        let json = String(decoding: try mini.json(), as: UTF8.self)
        #expect(!json.contains("private") && !json.contains("unrelated"))
        #expect(try BenchRecipe.decode(mini.json()) == mini)
        #expect(throws: BenchError.self) { try report.reproduction(example: 0) }
        #expect(throws: BenchError.self) { try BenchReport(recipe: recipe).reproduction(example: 1) }
    }

    /// A review has no score, even if the replies differ. Variation compares repetitions of the same side only.
    @Test func repeatedReview() throws {
        var recipe = try BenchStarter.rewriting.load()
        recipe.repetitions = 2
        var report = BenchReport(recipe: recipe)
        for (attempt, text) in ["one", "two"].enumerated() {
            report.append(.init(example: 1, repetition: attempt + 1, side: .a, outcome: .review,
                                milliseconds: 100 + 10 * attempt, reply: text, error: nil))
        }
        #expect(!report.complete)
        #expect(report.summary(.a).variableExamples == 1)
        #expect(report.summary(.a).medianMilliseconds == 105)
        #expect(report.summary(.b).medianMilliseconds == nil)
        #expect(report.change(example: 1, repetition: 1) == .pending)
        #expect(report.markdown.contains("partial"))
        #expect(recipe.check.score("anything", expected: "") == .review)
        #expect(BenchRecipe.Check.contains.score("it is a café", expected: "CAFE") == .passed)
    }

    /// Count a half-finished pair even when the first response belongs to B.
    @Test func partialCountsIncludeEitherStartingSide() throws {
        var report = BenchReport(recipe: try BenchStarter.routing.load())
        #expect(report.count(.pending) == 0)
        for (index, side) in BenchRecipe.Side.allCases.enumerated() {
            report.append(.init(example: index + 1, repetition: 1, side: side, outcome: .passed,
                                milliseconds: 10, reply: "ok", error: nil))
            #expect(report.count(.pending) == index + 1)
        }
        for (index, side) in BenchRecipe.Side.allCases.reversed().enumerated() {
            report.append(.init(example: index + 1, repetition: 1, side: side, outcome: .passed,
                                milliseconds: 12, reply: "ok", error: nil))
            #expect(report.count(.same) == index + 1)
            #expect(report.count(.pending) == 1 - index)
        }
    }

    /// Both runners must propagate cancellation from the last delivered observation.
    @Test func cancellationInLastCallback() async throws {
        let recipe = try BenchStarter.routing.load()
        let lastSide: BenchRecipe.Side = (recipe.examples.count - 1 + recipe.repetitions).isMultiple(of: 2) ? .a : .b
        let bench = Task {
            try await BenchRunner.run(recipe, generate: { _, _, _ in "ok" }, receive: { trial in
                if trial.example == recipe.examples.count && trial.repetition == recipe.repetitions && trial.side == lastSide {
                    withUnsafeCurrentTask { $0?.cancel() }
                }
            })
        }
        await #expect(throws: CancellationError.self) { try await bench.value }
        let debugger = Task {
            try await InputDebugger.run(DebugPlan(BenchStarter.refunds.load()), generate: { _, _, _ in "ok" }, receive: { report in
                if report.phase == .finished { withUnsafeCurrentTask { $0?.cancel() } }
            })
        }
        await #expect(throws: CancellationError.self) { try await debugger.value }
    }

    /// Cancellation after generation and before delivery drops late replies.
    @Test func cancelled() async throws {
        let recipe = try BenchStarter.routing.load()
        let task = Task {
            try await BenchRunner.run(recipe, generate: { _, _, _ in
                withUnsafeCurrentTask { $0?.cancel() }
                return "late"
            }, receive: { _ in Issue.record("Unexpected publication after cancellation") })
        }
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    /// Review is unscored, a failed candidate exits 1, and operational errors take priority.
    @Test func cli() async throws {
        let example = try await BenchCommand.execute(["show", "routing"])
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try Data(example.text.utf8).write(to: file)
        #expect(try await BenchCommand.execute(["check", file.path]).status == 0)
        #expect(try await BenchCommand.execute(["list"]).text.contains("corrections"))
        #expect(try await BenchCommand.execute(["swift", file.path, "B"]).text.contains("@Test"))
        let failed = try await BenchCommand.execute(["run", file.path]) { _, _, _ in "wrong" }
        #expect(failed.status == 1 && !failed.text.contains("wrong"))
        let table = try await BenchCommand.execute(["run", "routing", "--markdown"]) { _, _, _ in "secret reply" }
        #expect(table.status == 1 && table.text.contains("| Version |") && !table.text.contains("secret reply"))
        let review = try await BenchCommand.execute(["run", "rewriting", "--replies"]) { _, _, _ in "personal" }
        #expect(review.status == 0 && review.text.contains("personal"))
        let error = try await BenchCommand.execute(["run", "routing"]) { _, _, _ in throw BenchError("private") }
        #expect(error.status == 2 && !error.text.contains("private"))
        await #expect(throws: BenchError.self) { try await BenchCommand.execute(["run", "routing", "--unknown"]) }
    }
}
