import Foundation
import PromptBench
import Testing
@testable import IntentsTesting

struct IntentsTestingTests {
    /// App code receives the rendered request and exact options, independently for each generated input.
    @Test func applicationClosure() async throws {
        let (events, recorder) = AsyncStream<PromptRequest>.makeStream()
        try await expectStablePrompt("Choose a label", input: "one", expected: "alpha",
                                     changes: .difference("two"), template: "Question {{input}}",
                                     temperature: 0.4, maximumResponseTokens: 512) { request in
            recorder.yield(request)
            return "alpha"
        }
        recorder.finish()
        var prompts = [String]()
        for await request in events {
            #expect(request.instructions == "Choose a label")
            #expect(request.maximumResponseTokens == 512)
            #expect(request.temperature == 0.4)
            #expect(request.prompt == "Question " + request.input)
            prompts.append(request.prompt)
        }
        #expect(prompts == ["Question one", "Question one", "Question two", "Question two"])
    }

    /// A verified candidate is still a failing check of the original implementation.
    @Test func candidateIsNotTheOriginal() async throws {
        let report = try DebugReport.recordedExample()
        let normal = try #require(try PromptFailure(report, evidence: .summary))
        #expect(normal.message.contains("original prompt failed twice"))
        #expect(!normal.message.contains("12.40"))
        #expect(normal.attachments.map(\.name) == ["input-check.json"])
        #expect(!normal.attachments[0].text.contains("12.40"))
        let rich = try #require(try PromptFailure(report, evidence: .replay))
        #expect(rich.attachments.map(\.name) == ["input-check.json", "input-replay.html", "input-reproduction.json"])
        #expect(try rich.attachments[1].text == report.replayHTML())
        #expect(try BenchRecipe.decode(Data(rich.attachments[2].text.utf8)) == report.reproduction())
    }

    /// A custom feature can use an arbitrary implementation. Never export the built-in session as its equivalent.
    @Test func customFeatureReplay() async throws {
        let plan = try DebugPlan(BenchStarter.refunds.load())
        let result = try await InputDebugger.run(plan) { variant, input, _ in
            if let row = plan.verification.first(where: { $0.input == input }) { return row.expected }
            return variant == plan.original && input == plan.grid.inputs[1] ? "12.40" : plan.expected
        }
        #expect(result.outcome == .verified && result.usesAppCode)
        #expect(throws: BenchError.self) { try MacCheck(result) }
        #expect(throws: BenchError.self) { try result.verifiedSwiftTest() }
        let failure = try #require(try PromptFailure(result, evidence: .replay))
        #expect(failure.attachments.count == 3)
        #expect(failure.attachments.last?.name == "app-input-fixtures.json")
        #expect(try result.reproduction().name.contains("app code"))
        #expect(try result.comparison().name.contains("app code"))
        let clean = try await InputDebugger.run(plan) { _, _, _ in plan.expected }
        #expect(try PromptFailure(clean, evidence: .replay) == nil)
    }

    /// No issue or default attachment should include a body, an expected value or a thrown error.
    @Test func omittedErrorsAndText() async throws {
        let plan = try DebugPlan(BenchStarter.refunds.load())
        let result = try await InputDebugger.run(plan) { _, _, _ in throw BenchError("private error") }
        let issue = try #require(try PromptFailure(result, evidence: .summary))
        #expect(!issue.message.contains("private error"))
        #expect(!issue.attachments[0].text.contains("private error"))
        #expect(issue.attachments.count == 1)
        #expect(try PromptFailure(result, evidence: .replay)?.attachments.count == 2)
    }

    /// Invalid configurations fail before an expensive user-supplied generator can run.
    @Test func invalidInput() async throws {
        await #expect(throws: BenchError.self) {
            try await expectStablePrompt("label", input: "one", expected: "") { _ in
                Issue.record("Unexpected invocation")
                return "label"
            }
        }
    }
}
