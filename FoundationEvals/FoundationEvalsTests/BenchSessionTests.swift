import Foundation
import Testing
@testable import FoundationEvals

@MainActor
struct BenchSessionTests {
    /// The picker must pair alternating request order and keep errors separate from failed checks.
    @Test func resultFilters() throws {
        var report = BenchReport(recipe: try BenchStarter.refunds.load())
        let trials: [(Int, BenchRecipe.Side, BenchTrial.Outcome, String?)] = [
            (1, .a, .passed, "correct"), (1, .b, .failed, "wrong"),
            (2, .b, .passed, "fixed"), (2, .a, .failed, "wrong"),
            (3, .a, .error, nil), (3, .b, .passed, "correct"),
        ]
        for (index, side, outcome, reply) in trials {
            report.append(.init(example: index, repetition: 1, side: side, outcome: outcome,
                                milliseconds: 1, reply: reply, error: reply == nil ? "Offline" : nil))
        }
        let expected: [BenchResults.Filter: [Int]] = [
            .all: [0, 1, 2], .different: [0, 1], .failures: [0, 1], .regressions: [0], .errors: [2],
        ]
        for filter in BenchResults.Filter.allCases {
            let rows = BenchResults.rows(in: report, matching: filter)
            #expect(rows.map { $0.index } == expected[filter])
        }
    }

    /// Verify resources from the actual app bundle, independent of SwiftPM's resource accessor.
    @Test(arguments: BenchStarter.allCases)
    func bundledExamples(starter: BenchStarter) throws {
        let recipe = try starter.load()
        #expect(recipe.examples.count == 3)
        #expect(recipe.requestCount == 6)
    }

    /// All scoring modes and settings survive the normal suite persistence path, without synthetic runs.
    @Test(arguments: BenchRecipe.Check.allCases, BenchRecipe.Side.allCases)
    func persistence(check: BenchRecipe.Check, side: BenchRecipe.Side) throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = EvaluationStore(supportDirectory: root)
        let original = store.suite
        let session = BenchSession()
        session.recipe.a.prompt = "A {{input}}"
        session.recipe.b.prompt = "{{input}} B"
        session.recipe.temperature = 0.25
        session.recipe.maxTokens = 384
        session.recipe.check = check
        session.recipe.repetitions = 3
        try session.save(side, project: store.selectedProjectID, in: store)
        let reopened = EvaluationStore(supportDirectory: root)
        let suite = reopened.suite
        let variant = session.recipe.variant(side)
        #expect(store.selection == .suite && store.caseToReveal == suite.cases.first?.id)
        #expect(suite.modelConfiguration.provider == .onDevice)
        #expect(suite.modelConfiguration.temperatureEnabled && suite.modelConfiguration.temperature == 0.25)
        #expect(suite.modelConfiguration.maximumResponseTokens == 384)
        #expect(suite.repetitions == 3)
        #expect(suite.instructions == variant.instructions)
        #expect(suite.cases.map(\.prompt) == session.recipe.examples.map { variant.render($0.input) })
        #expect(suite.cases.map(\.expected) == session.recipe.examples.map(\.expected))
        #expect(reopened.runs.isEmpty)
        for reply in [" café ", "cafe", "I like cafe", ""] {
            let metric = MetricScorer.evaluate(mode: suite.scoringMode, expected: "café", response: reply)
            let status: EvaluationResultStatus = switch check.score(reply, expected: "café") {
            case .passed: .passed
            case .failed: .failed
            default: .unscored
            }
            #expect(metric.status == status)
        }
        try reopened.switchSuite(id: original.id)
        #expect(reopened.suite == original)
    }

    /// A stale response from a cancelled run cannot be published after a replacement.
    @Test func cancellationAndReplacement() async throws {
        let session = BenchSession()
        session.run { _, _, _ in
            try? await Task.sleep(for: .milliseconds(200))
            return "stale"
        }
        let old = session.task
        await Task.yield()
        session.stop()
        #expect(session.report?.complete == false && !session.running)
        session.replace(with: try BenchStarter.rewriting.load())
        session.run { _, _, _ in "fresh" }
        await session.task?.value
        await old?.value
        let report = try #require(session.report)
        #expect(report.complete)
        #expect(report.trials.allSatisfy { $0.reply == "fresh" && $0.outcome == .review })
        #expect(!session.running && !session.changed)
        session.recipe.b.instructions = "Try something else"
        #expect(session.changed)
        #expect(report.recipe.b.instructions != session.recipe.b.instructions)
    }

    /// An explicit replacement decision must precede clearing an edited recipe or report.
    @Test func independentScratchpads() throws {
        let session = PlaygroundSession()
        session.draft.primary = .cloud
        session.draft.prompt = "Only text"
        session.draft.instructions = "Instructions"
        let input = BenchRecipe.from(session.draft)
        #expect(input.examples.first?.input == "Only text")
        #expect(input.a.instructions == "Instructions" && input.a == input.b)
        #expect(try input.suite(.a).modelConfiguration.provider == .onDevice)
        session.bench.recipe.name = "Keep this"
        session.bench.propose(input)
        #expect(session.bench.pending == input && session.bench.recipe.name == "Keep this")
        session.bench.replace(with: input)
        session.mode = .versions
        session.clearConversation()
        #expect(session.bench.recipe == input)
        session.clear()
        #expect(session.bench.recipe != input && session.mode == .single)
    }

    /// The visible report must always export its own inputs, even after a swap in the editor.
    @Test func saveVisibleVersion() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = EvaluationStore(supportDirectory: root)
        let session = BenchSession()
        let original = session.recipe
        session.run { _, _, _ in "sample" }
        await session.task?.value
        session.editing = true
        session.recipe.b = original.a
        session.editing = false
        try session.save(.b, project: store.selectedProjectID, in: store)
        #expect(store.suite.instructions == original.b.instructions)
        session.editing = true
        try session.save(.b, project: store.selectedProjectID, in: store)
        #expect(store.suite.instructions == original.a.instructions)
    }

    /// A save action opened in project A must not put its prompts into project B.
    @Test func staleDestination() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = EvaluationStore(supportDirectory: root)
        let session = BenchSession()
        let expectedProject = store.selectedProjectID
        let first = store.suiteRecords.count
        try store.createProject(name: "Other")
        let second = store.suiteRecords.count
        #expect(throws: (any Error).self) { try session.save(.a, project: expectedProject, in: store) }
        #expect(store.suiteRecords.count == second)
        try store.switchProject(id: expectedProject)
        #expect(store.suiteRecords.count == first)
    }

    /// File import must never overwrite the new project, even when the old file was valid.
    @Test func cancelledImport() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        try BenchStarter.privacy.load().json().write(to: url)
        let session = BenchSession()
        session.load(url)
        let old = session.task
        session.stop()
        let fresh = try BenchStarter.corrections.load()
        session.replace(with: fresh)
        await old?.value
        #expect(session.recipe == fresh && session.pending == nil && session.issue == nil)
        session.load(url)
        await session.task?.value
        #expect(try session.recipe == BenchStarter.privacy.load())
    }
}
