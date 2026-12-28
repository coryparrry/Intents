import Foundation
import Testing
@testable import PromptBench
@testable import PromptBenchCLI

struct InputReductionTests {
    /// Each screening attempt must substantiate its pass for the specific input used by the live search.
    @Test(arguments: [0, 1], ["reply", "example", "side", "repetition", "error"])
    func recordedScreenIdentity(index: Int, field: String) throws {
        let data = try DebugReport.recordedExample().replayData()
        var capture = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        var screens = try #require(capture["screens"] as? [[String: Any]])
        var attempts = try #require(screens[0]["attempts"] as? [[String: Any]])
        switch field {
        case "example": attempts[index][field] = attempts[1 - index][field]
        case "side": attempts[index][field] = "A"
        case "repetition": attempts[index][field] = 2
        default: attempts[index][field] = "wrong"
        }
        screens[0]["attempts"] = attempts
        capture["screens"] = screens
        let invalid = try JSONSerialization.data(withJSONObject: capture)
        #expect(throws: BenchError.self) { try DebugReport.example(from: invalid) }
    }

    /// Replacing an intermediate candidate or either of its replies invalidates the bundled recording.
    @Test func recordedStepsAreChecked() throws {
        let data = try DebugReport.recordedExample().replayData()
        #expect(try DebugReport.example(from: data).requests == 61)
        for key in ["input", "remaining", "attempts", "reply", "calls"] {
            var capture = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
            var reduction = try #require(capture["reduction"] as? [String: Any])
            var steps = try #require(reduction["steps"] as? [[String: Any]])
            var replies = try #require(steps[1]["attempts"] as? [[String: Any]])
            switch key {
            case "input": steps[1][key] = "forged input"
            case "remaining": steps[1][key] = 33
            case "attempts": steps[1][key] = [replies[0]]
            case "reply": replies[0]["reply"] = "other"; steps[1]["attempts"] = replies
            default: reduction["calls"] = 1
            }
            reduction["steps"] = steps
            capture["reduction"] = reduction
            let invalid = try JSONSerialization.data(withJSONObject: capture)
            #expect(throws: BenchError.self) { try DebugReport.example(from: invalid) }
        }
    }

    /// In-word insertions and deletions leave the original prefix, suffix and any shared islands intact.
    @Test func preservesWordInteriors() throws {
        for pair in [("abc", "Xabc"), ("abcd", "abYcd"), ("abcXdef", "abcdef"), ("éclair", "éYclair")] {
            let grid = try InputGrid(input: pair.0, source: .difference(pair.1))
            let reducer = EditReducer(grid: grid, mask: grid.inputs.count - 1)
            #expect(reducer.active.count == 1)
            #expect(reducer.spans.map { $0.text(1) }.joined() == pair.1)
            #expect(reducer.spans.map { $0.text(0) }.joined() == pair.0)
        }
        let grid = try InputGrid(input: "abcde", source: .difference("XabcYde"))
        var reducer = EditReducer(grid: grid, mask: grid.inputs.count - 1)
        #expect(reducer.active.count == 2)
        #expect(reducer.next()?.input == "abcYde")
        #expect(reducer.next()?.input == "Xabcde")
    }

    /// A byte-level difference between attempts must block a claim of byte-exact reproduction.
    @Test func canonicalReplyChanges() throws {
        var cell = DebugCell(id: 0, input: "example", expected: "other", verification: false)
        for (i, text) in ["é", "e\u{301}"].enumerated() {
            cell.original.append(.init(example: 1, repetition: i + 1, side: .a, outcome: .failed,
                                       milliseconds: 0, reply: text, error: nil))
        }
        #expect(cell.verdict(.a) == .variable)
    }

    /// Identical regression rows can encode distinct discovery and verification sets.
    @Test func symbolsSeparateSearchFromVerification() throws {
        /// Keep the scoring contract constant while changing the search endpoint and holdouts.
        func plan(_ endpoint: String, holdouts: [String]) throws -> DebugPlan {
            try DebugPlan(instructions: "Classify", input: "Send blue to Paris", expected: "ship",
                          changes: .difference(endpoint), verification: holdouts.map { ($0, "ship") },
                          template: "{{input}}", check: .exact, temperature: nil, maximumResponseTokens: 256)
        }
        let first = try plan("Send green to Paris", holdouts: ["Send blue to Rome", "Send green to Rome"])
        let second = try plan("Send green to Rome", holdouts: [])
        #expect(try first.regression(patch: nil) == second.regression(patch: nil))
        let declarations = try [first, second].map { plan in
            try #require(plan.discoveryTest().split(separator: "\n").first { $0.hasPrefix("func ") })
        }
        #expect(declarations[0] != declarations[1])
    }

    /// Different generated test behaviors must coexist in one Swift target.
    @Test func testSymbolsIncludeOptions() throws {
        let recipe = try BenchStarter.refunds.load()
        var names = Set<String>()
        for shrink in [false, true] {
            for replay in [false, true] {
                let plan = try DebugPlan(recipe, shrink: shrink)
                let code = try plan.discoveryTest(attachReplay: replay)
                names.insert(try #require(code.components(separatedBy: "\n").first { $0.hasPrefix("func ") }))
            }
        }
        #expect(names.count == 4)
    }

    /// Confirmed reductions preserve the exact wrong reply. One changed character can be the whole trigger.
    @Test func oneCharacter() async throws {
        let plan = try DebugPlan(BenchStarter.refunds.load(), shrink: true)
        let report = try await InputDebugger.runOnDevice(plan) { version, input, _ in
            if let row = plan.verification.first(where: { $0.input == input }) { return row.expected }
            if version == plan.original && input.contains("R") { return "12.40" }
            return plan.expected
        }
        let reduced = try #require(report.reduced)
        let search = try #require(report.reduction)
        #expect(report.outcome == .verified)
        #expect(search.remaining == 1 && search.state == .checked)
        #expect(search.spans.map { $0.text(0) }.joined() == plan.grid.inputs[0])
        #expect(search.spans.map { $0.text(1) }.joined() == reduced.input)
        #expect(reduced.input == "R" + plan.grid.inputs[0])
        #expect(reduced.original.count == 2 && reduced.patched.count == 2)
        #expect(report.grid.count == 8 && report.verification.count == 2)
        #expect(report.requests == search.calls + 44)
        #expect(report.requests <= plan.maximumRequests)
        #expect(try report.comparison().examples.count == 11)
        #expect(try report.reproduction().examples[1].input == reduced.input)
        #expect(try report.verifiedSwiftTest().contains(reduced.input))
        let summary = try report.summary()
        #expect(!summary.contains("12.40") && summary.contains("remainingEdits"))
        #expect(try plan.discoveryTest().contains("shrink: true"))
    }

    /// Avoid turning a different wrong reply into evidence for the original problem.
    @Test func wrongFailureDoesNotCount() async throws {
        let plan = try DebugPlan(BenchStarter.refunds.load(), shrink: true)
        let report = try await InputDebugger.runOnDevice(plan) { version, input, _ in
            if let row = plan.verification.first(where: { $0.input == input }) { return row.expected }
            guard version == plan.original else { return plan.expected }
            if input == plan.grid.inputs[1] { return "12.40" }
            if plan.grid.inputs.contains(input) { return plan.expected }
            return "entirely different miss"
        }
        #expect(report.reduced == nil)
        #expect(report.reduction?.calls == DebugReduction.requestLimit)
        #expect(report.reduction?.state == .budget)
        #expect(report.requests == 42 + DebugReduction.requestLimit)
        #expect(try report.reproduction().examples[1].input == plan.grid.inputs[1])
    }

    /// An offline lesson must be able to show the precise input that ran, even for a deletion.
    @Test func recordedDeletion() async throws {
        var recipe = try BenchStarter.refunds.load()
        recipe.examples[0].input = "abcXYdef"
        let plan = try DebugPlan(recipe, source: .difference("abcdef"), shrink: true)
        let report = try await InputDebugger.runOnDevice(plan) { version, input, _ in
            if let row = plan.verification.first(where: { $0.input == input }) { return row.expected }
            if version == plan.original && !input.contains("X") { return "12.40" }
            return plan.expected
        }
        let capture = try #require(try JSONSerialization.jsonObject(with: report.replayData()) as? [String: Any])
        let reduced = try #require(capture["reducedIndex"] as? Int)
        let cells = try #require(capture["cells"] as? [[String: Any]])
        let search = try #require(capture["reduction"] as? [String: Any])
        let spans = try #require(search["spans"] as? [[String: Any]])
        let observed = try #require(cells[reduced]["input"] as? String)
        let payload = spans.compactMap { $0["after"] as? String }.joined()
        #expect(report.outcome == .verified)
        #expect(observed == "abcYdef" && observed == payload)
        #expect(spans.contains { $0["before"] as? String == "X" && $0["after"] as? String == "" })
        #expect(cells.filter { $0["verification"] as? Bool == true }.count == 2)
    }

    /// One lucky wrong reply followed by the expected answer is not repeatable.
    @Test func inconsistentProbe() async throws {
        actor Seen {
            var inputs = Set<String>()
            /// Report whether the candidate has occurred before.
            func first(_ input: String) -> Bool { inputs.insert(input).inserted }
        }
        let seen = Seen()
        let plan = try DebugPlan(BenchStarter.refunds.load(), shrink: true)
        let report = try await InputDebugger.runOnDevice(plan) { version, input, _ in
            if let row = plan.verification.first(where: { $0.input == input }) { return row.expected }
            guard version == plan.original else { return plan.expected }
            if input == plan.grid.inputs[1] { return "12.40" }
            if plan.grid.inputs.contains(input) { return plan.expected }
            return await seen.first(input) ? "12.40" : plan.expected
        }
        #expect(report.reduced == nil)
        #expect(report.reduction?.state == .budget)
    }

    /// A distinct verification row that happens to be the first proposed reduction remains out of the search.
    @Test func protectedVerificationInput() async throws {
        var recipe = try BenchStarter.refunds.load()
        let grid = try InputGrid(input: recipe.examples[0].input, source: .email)
        var search = EditReducer(grid: grid, mask: 1)
        let protected = try #require(search.next()?.input)
        recipe.examples[1].input = protected
        let plan = try DebugPlan(recipe, shrink: true)
        #expect(!plan.permitsReduction(protected))
        let report = try await InputDebugger.runOnDevice(plan) { version, input, _ in
            if input == protected { Issue.record("A reserved example reached the search") }
            if version != plan.original { return "no" }
            return input == plan.grid.inputs[0] ? plan.expected : "12.40"
        }
        #expect(report.outcome == .noPatch && report.patch == nil)
        #expect(report.reduction?.state == .restricted)
        #expect(report.verification.allSatisfy { $0.original.isEmpty })
        #expect(report.requests <= plan.maximumRequests)
        let captured = try #require(try JSONSerialization.jsonObject(with: report.replayData()) as? [String: Any])
        let cells = try #require(captured["cells"] as? [[String: Any]])
        #expect(cells.count == 9)
        #expect(captured["reducedIndex"] as? Int == cells.indices.last)
    }

    /// The selected change must also pass fresh checks on the shortened input.
    @Test func reducedRepairRegression() async throws {
        actor Calls {
            var number = 0
            /// Only the preliminary screen passes for the reduced input.
            func answer() -> String {
                number += 1
                return number == 1 ? "$12.40" : "wrong"
            }
        }
        let checks = Calls()
        let plan = try DebugPlan(BenchStarter.refunds.load(), shrink: true)
        let report = try await InputDebugger.runOnDevice(plan) { version, input, _ in
            if let row = plan.verification.first(where: { $0.input == input }) { return row.expected }
            if version == plan.original && input.contains("R") { return "12.40" }
            if version != plan.original && input == "R" + plan.grid.inputs[0] { return await checks.answer() }
            return plan.expected
        }
        #expect(report.outcome == .regression)
        #expect(report.grid.allSatisfy { $0.verdict(.b) == .passed })
        #expect(report.reduced?.verdict(.b) == .failed)
        #expect(throws: BenchError.self) { try report.verifiedSwiftTest() }
    }

    /// Errors cannot qualify a repair. Stopping a probe cancels the entire investigation.
    @Test func interruptedSearch() async throws {
        let plan = try DebugPlan(BenchStarter.refunds.load(), shrink: true)
        for cancel in [true, false] {
            let generate: BenchRunner.Generate = { version, input, _ in
                if let row = plan.verification.first(where: { $0.input == input }) { return row.expected }
                if !plan.grid.inputs.contains(input) {
                    if cancel { throw CancellationError() }
                    throw BenchError("private error")
                }
                return version == plan.original && input == plan.grid.inputs[1] ? "12.40" : plan.expected
            }
            if cancel {
                await #expect(throws: CancellationError.self) { try await InputDebugger.runOnDevice(plan, generate: generate) }
            } else {
                let report = try await InputDebugger.runOnDevice(plan, generate: generate)
                #expect(report.outcome == .error)
                #expect(report.reduction?.state == .error)
                #expect(report.reduced == nil)
            }
        }
    }

    /// A reduction may restore deleted text or revert a replacement. The same boundary applies to large inputs.
    @Test func reversalAndUnicode() throws {
        for pair in [("x👩‍💻y", "x👩‍💻Zy"), ("abcXYZ", "abc"), ("👋🏾mug", "cup"),
                     ("input", String(repeating: "Q", count: 1000))] {
            let grid = try InputGrid(input: pair.0, source: .difference(pair.1))
            var search = EditReducer(grid: grid, mask: grid.inputs.count - 1)
            #expect(search.spans.map { $0.text(1) }.joined() == pair.1)
            #expect(search.grouped == (pair.1.count > 256))
            while let candidate = search.next() {
                let size = search.active.count
                search.accept(candidate)
                #expect(search.active.count < size)
                #expect(search.spans.map { $0.text(1) }.joined() == candidate.input)
                #expect(search.spans.map { $0.text(0) }.joined() == pair.0)
            }
            #expect(search.active.count == 1)
        }
    }
}
