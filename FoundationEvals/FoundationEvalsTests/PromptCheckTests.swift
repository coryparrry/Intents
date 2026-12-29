import Foundation
import SwiftUI
import Testing
import UniformTypeIdentifiers
@testable import FoundationEvals

@MainActor
struct PromptCheckTests {
    /// Exercise the actual Overview runner on a synthetic fixture. Report observed matches separately from transport health.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["INTENTS_PROMPT_CHECK_LIVE"] == "1",
                   "Requires a ready Apple Intelligence model and explicit local opt-in."))
    func liveDeliveryCheck() async throws {
        let check = PromptCheck()
        check.fillExample()
        check.run()
        let job = try #require(check.task)
        await job.value
        let run = try #require(check.current)
        #expect(run.complete && run.attempts.count == 3 && run.errors == 0)
        for case .reply(let reply, let matches) in run.attempts {
            #expect(matches == (reply.trimmingCharacters(in: .whitespacesAndNewlines) == "Paris"))
        }
        Attachment.record(Data(run.summary.utf8), named: "Live delivery count.txt")
        let file = try PromptCheckExport(input: run.input).document(named: "Final delivery city")
        Attachment.record(file.data, named: "DeliveryCheck.swift")
    }

    /// Use only the public example inputs. Run both instructions live, without requiring a particular model mistake.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["INTENTS_PROMPT_CHECK_LIVE"] == "1",
                   "Requires six on-device requests and explicit opt-in."))
    func liveRefundComparison() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = EvaluationStore(supportDirectory: root)
        let pair = try #require(WorkspaceTutorial().lesson?.pair)
        let session = PlaygroundSession()
        let check = session.check
        check.input.example = try #require(pair.examples.last)
        #expect(check.input.example.input == "RCould you refund $12.40 for the broken mug?")
        #expect(check.input.example.expected == "$12.40")
        for (label, variant) in [("Original", pair.a), ("Revised", pair.b)] {
            check.input.instructions = variant.instructions
            #expect(check.current == nil)
            check.run()
            let job = try #require(check.task)
            await job.value
            let result = try #require(check.current)
            try #require(result.complete && result.errors == 0)
            for case .reply(let text, let matches) in result.attempts {
                #expect(matches == (text.trimmingCharacters(in: .whitespacesAndNewlines) == "$12.40"))
                #expect((result.input.difference(in: text) == nil) == matches)
            }
            let file = try PromptCheckExport(input: result.input).document(named: "Refund amount")
            Attachment.record(file.data, named: "Refund\(label).swift")
            Attachment.record(Data(result.summary.utf8), named: "Refund \(label) count.txt")
            try await EntryPresentationTests.capture(
                PromptCheckView(playground: session, store: store, busy: false).padding(),
                named: "Refund \(label)", bounds: NSRect(x: 0, y: 0, width: 740, height: 610)
            )
        }
        #expect(check.prior?.input.instructions == pair.a.instructions)
        #expect(check.comparison.a == pair.a && check.comparison.b == pair.b)
        #expect(store.runs.isEmpty)
    }

    /// Vary all three attempt outcomes independently. A mismatch is different from a missing reply.
    @Test(arguments: 0..<27)
    func combinations(code: Int) async throws {
        let check = PromptCheck()
        check.fillExample()
        let fixture = check.input
        let states = [code % 3, code / 3 % 3, code / 9]
        let cursor = AsyncStream.makeStream(of: Int.self)
        for state in states { cursor.continuation.yield(state) }
        cursor.continuation.finish()
        check.run { variant, prompt, recipe in
            #expect(variant == fixture.recipe.a && prompt == fixture.example.input)
            #expect(recipe.repetitions == 3 && recipe.temperature == nil && recipe.maxTokens == 256)
            var iterator = cursor.stream.makeAsyncIterator()
            switch await iterator.next() {
            case 0: return "  \(fixture.example.expected)\n"
            case 1: return "Paris."
            case 2: throw BenchError("Test failure")
            default: Issue.record("Extra request"); return ""
            }
        }
        let job = try #require(check.task)
        await job.value
        let result = try #require(check.current)
        #expect(!check.running && result.complete && result.attempts.count == 3)
        #expect(result.matches == states.count { $0 == 0 })
        #expect(result.errors == states.count { $0 == 2 })
        #expect(result.varied == (states.contains(0) && states.contains(1)))
        if result.errors > 0 { #expect(result.summary.contains("error")) }
        if result.errors == 3 { #expect(result.summary == "3 errors") }
    }

    /// Only instruction edits retain comparable observations, including visually identical Unicode.
    @Test(arguments: [true, false])
    func compareAndEdit(editExpected: Bool) async throws {
        let check = PromptCheck()
        check.input = .init(instructions: "First", example: .init(input: "é", expected: "é"))
        check.run { _, _, _ in "Miss" }
        await check.task?.value
        check.input.instructions = "Second"
        #expect(check.current == nil)
        #expect(check.comparison.a.instructions == "First")
        #expect(check.comparison.b.instructions == "Second")
        check.run { _, _, _ in "é" }
        await check.task?.value
        #expect(check.current?.matches == 3 && check.prior?.matches == 0)
        #expect(check.comparison.a.instructions == "First")
        if editExpected { check.input.example.expected = "e\u{301}" }
        else { check.input.example.input = "e\u{301}" }
        #expect(check.current == nil && check.prior == nil)
        check.run { _, _, _ in "é" }
        await check.task?.value
        #expect(check.prior == nil)
        #expect(check.comparison.a == check.comparison.b)
    }

    /// The explanation follows the shared scorer for composed text, surrounding space and punctuation.
    @Test(arguments: ["Paris", "Paris.", " Par\nis ", "Pari", "Par\u{200B}is", "e\u{301}", "é", "👩‍💻🇫🇷", "", " \t"])
    func differences(reply: String) {
        for expected in ["Paris", "é", "👩‍💻🇫🇷", "Par is"] {
            let input = PromptCheckInput(example: .init(input: "Q", expected: expected))
            let matches = input.recipe.check.score(reply, expected: expected) == .passed
            #expect((input.difference(in: reply) == nil) == matches)
            if expected == "Paris", reply == "Paris." {
                #expect(input.difference(in: reply) == "Extra text at character 6 starts with a period.")
            }
            if expected == "Paris", reply.contains("\u{200B}") {
                #expect(input.difference(in: reply)?.contains("U+200B") == true)
            }
        }
    }

    /// The file the developer saves is the same named, escaped Swift test that they preview.
    @Test func exportDocument() throws {
        let check = PromptCheck()
        check.fillExample()
        let export = PromptCheckExport(input: check.input)
        check.clear()
        let name = "Final \"city\" \\(delivery)"
        let file = try export.document(named: " \(name)  ")
        var recipe = export.input.recipe
        recipe.name = name
        let code = try recipe.swiftTest(.a)
        #expect(file.data == Data(code.utf8))
        #expect(file.filename == "PromptCheckTests.swift")
        #expect(file.type == .swiftSource)
        #expect(code.contains(BenchRecipe.literal(name + " · A")))
        #expect(code.contains("Paris"))
        for bad in ["   ", String(repeating: "n", count: 101)] {
            #expect(throws: BenchError.self) { try export.document(named: bad) }
        }
    }

    /// Open-ended tasks can leave Overview without losing an existing conversation or inheriting its model.
    @Test func openEndedPrompt() {
        let session = PlaygroundSession()
        let check = session.check
        #expect(!session.exploreCheck(replacing: false))
        check.input.example.input = "Write release notes"
        check.input.instructions = "Use bullets"
        session.draft.prompt = "Do not overwrite"
        session.draft.primary = .cloud
        let original = session.draft
        #expect(!session.exploreCheck(replacing: false))
        #expect(session.draft == original)
        session.mode = .versions
        #expect(session.exploreCheck(replacing: true))
        #expect(session.draft.prompt == "Write release notes" && session.draft.instructions == "Use bullets")
        #expect(session.draft.primary == .general && session.draft.limit == 256)
        #expect(session.mode == .single && !session.isRunning && session.responses.isEmpty)
        #expect(check.input.example.input == session.draft.prompt)
        check.input.example.expected = "Exact"
        #expect(!session.exploreCheck(replacing: true))
        check.input.example = .init(input: String(repeating: "é", count: 4097))
        #expect(!session.exploreCheck(replacing: true))
    }

    /// The first in-flight request deliberately ignores cancellation until after the second run.
    @Test func stopAndRestart() async throws {
        let check = PromptCheck()
        check.fillExample()
        let gate = AsyncStream.makeStream(of: CheckedContinuation<String, Never>.self)
        check.run { _, _, _ in
            await withCheckedContinuation { gate.continuation.yield($0) }
        }
        let old = try #require(check.task)
        var wait = gate.stream.makeAsyncIterator()
        let first = try #require(await wait.next())
        first.resume(returning: "Paris")
        let pending = try #require(await wait.next())
        check.run { _, _, _ in Issue.record("Overlapping run"); return "" }
        check.stop()
        #expect(!check.running && check.current?.complete == false && check.current?.matches == 1)
        check.run { _, _, _ in "Lyon" }
        await check.task?.value
        pending.resume(returning: "Paris")
        gate.continuation.finish()
        await old.value
        #expect(check.current?.complete == true && check.current?.matches == 0 && check.prior == nil)
        check.clear()
        #expect(check.input == PromptCheckInput() && check.result == nil && check.previous == nil)
    }

    /// Refuse blank and oversized fields before scheduling requests or creating executable source.
    @Test(arguments: ["", " \n\t", String(repeating: "é", count: 4097)])
    func invalidFields(value: String) throws {
        for row in [BenchRecipe.Example(input: value, expected: "A"), .init(input: "Q", expected: value)] {
            let check = PromptCheck()
            check.input.example = row
            #expect(check.input.problem != nil)
            check.run { _, _, _ in Issue.record("Invalid request"); return "" }
            #expect(check.task == nil && check.result == nil)
            #expect(throws: BenchError.self) { try check.input.recipe.swiftTest(.a) }
        }
    }

    /// A text fixture containing source punctuation remains data through export and a real store reopen.
    @Test func saveAndReopen() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = EvaluationStore(supportDirectory: root)
        let input = PromptCheckInput(instructions: "Just the city.\nNo punctuation.",
                                     example: .init(input: "Send \"{{input}}\" to \\(Paris)", expected: "Paris"))
        let source = try input.recipe.swiftTest(.a)
        #expect(source.contains(BenchRecipe.literal(input.example.input)))
        #expect(source.contains(BenchRecipe.literal(input.instructions)))
        #expect(source.contains("1...3") && source.contains("maximumResponseTokens: 256"))
        #expect(source.contains("import Testing") && !source.contains("IntentsTesting"))
        let save = PromptCheckInput.Save(project: store.selectedProjectID, input: input)
        try save.create(name: " Delivery ", in: store)
        let reopened = EvaluationStore(supportDirectory: root)
        #expect(reopened.suite.name == "Delivery" && reopened.runs.isEmpty)
        #expect(reopened.suite.instructions == input.instructions)
        #expect(reopened.suite.cases.first?.prompt == input.example.input)
        #expect(reopened.suite.cases.first?.expected == input.example.expected)
        #expect(reopened.suite.scoringMode == .exactMatch && reopened.suite.repetitions == 3)
        #expect(!reopened.suite.modelConfiguration.temperatureEnabled)
        #expect(reopened.suite.modelConfiguration.maximumResponseTokens == 256)
        #expect(reopened.suite.modelConfiguration.provider == .onDevice)
        _ = try store.createProject(name: "Other")
        let original = store.suite
        #expect(throws: EvaluationStoreError.self) { try save.create(name: "Wrong destination", in: store) }
        #expect(store.suite == original)
    }

    /// Both destinations protect existing edits. Switching projects clears only window scratch work.
    @Test func transferAndClear() {
        let session = PlaygroundSession()
        let check = session.check
        check.fillExample()
        check.input.instructions = "Edited"
        let input = check.input
        check.fillExample()
        #expect(check.input == input)
        session.bench.recipe.name = "My comparison"
        session.compareInvestigation(check.comparison)
        #expect(session.bench.recipe.name == "My comparison" && session.bench.pending == input.recipe)
        session.bench.pending = nil
        session.debugger.draft.recipe.a.instructions = "Keep me"
        session.investigate(input.recipe, side: .a)
        #expect(session.debugger.draft.recipe.a.instructions == "Keep me")
        #expect(session.debugger.pending == .draft(DebuggerDraft(input.recipe)))
        session.clear()
        #expect(session.check !== check && session.check.input == PromptCheckInput())
        #expect(!SidebarSelection.overview.allowsSuiteRunCommand && SidebarSelection.suite.allowsSuiteRunCommand)
    }
}
