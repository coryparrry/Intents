import Foundation
import Testing
@testable import PromptBench
@testable import PromptBenchCLI

struct InputDebuggerTests {
    /// A controlled population with independent answers and no dependency on a live model.
    private func plan(_ source: InputGrid.Source = .email, extras: Int = 2) throws -> DebugPlan {
        var recipe = try BenchStarter.refunds.load()
        recipe.examples = Array(recipe.examples.prefix(1 + extras))
        return try DebugPlan(recipe, source: source)
    }

    /// Recorded evidence stays tied to its inputs and OS. Opening it makes zero requests.
    @Test func frozenExample() async throws {
        let report = try DebugReport.recordedExample()
        #expect(report.requests == 61 && report.outcome == .verified)
        #expect(report.reduced?.input == "R" + report.cells[0].input)
        #expect(report.reduction?.steps.count == 6)
        #expect(report.grid.count { $0.verdict(.a) == .passed } == 5)
        #expect(report.effects[2].restores == [5])
        #expect(report.system == "macOS 27.4.0")
        let replay = try await BenchCommand.execute(["example", "--html"]) { _, _, _ in
            Issue.record("Reading a sample must not call a model")
            throw BenchError("unexpected")
        }
        #expect(try replay.text == report.replayHTML())
    }

    /// Generate an ordinary Swift Testing check from the same settings without any inference.
    @Test func discoverySourceAndOptions() async throws {
        let plan = try DebugReport.recordedExample().plan
        let summary = try await BenchCommand.execute(["test", "@refunds", "--shrink"]) { _, _, _ in
            Issue.record("Export must not run the model")
            return ""
        }
        #expect(try summary.text == plan.discoveryTest())
        #expect(summary.text.contains("import IntentsTesting"))
        #expect(summary.text.contains("evidence: .summary"))
        #expect(summary.text.contains("verifyRepairOn: ["))
        #expect(!summary.text.contains(DebugPlan.Patch.notation.instruction))
        let rich = try await BenchCommand.execute(["test", "@refunds", "--formatting", "--attach-replay", "--side", "B"])
        #expect(rich.text.contains("evidence: .replay"))
        #expect(rich.text.contains("changes: .formatting"))
        #expect(rich.text.contains(plan.recipe.b.instructions))
        await #expect(throws: BenchError.self) { try await BenchCommand.execute(["debug", "@refunds", "--attach-replay"]) }
        await #expect(throws: BenchError.self) { try await BenchCommand.execute(["test", "@refunds", "--html"]) }
        var source = plan.recipe
        source.name = "Private customer 123"
        source.a.instructions = #"demo " \(failure())"#
        let difference = try DebugPlan(source, source: .difference("a second line\n🐣"))
        let code = try difference.discoveryTest()
        #expect(!code.contains(source.name))
        #expect(code.contains(#"changes: .difference("a second line\n\u{1f423}")"#))
        #expect(code.contains(#"demo \" \\(failure())"#))
    }

    /// Convert an exact set of failing masks into a synthetic generator. The notation patch passes.
    private func generate(_ plan: DebugPlan, failing: Set<Int>,
                          verificationMiss: Bool = false) -> BenchRunner.Generate {
        { version, input, _ in
            if let row = plan.verification.first(where: { $0.input == input }) {
                if verificationMiss, version != plan.original { return "wrong" }
                return row.expected
            }
            guard let mask = plan.grid.inputs.firstIndex(of: input) else { throw BenchError("Unknown cell") }
            if version == plan.original, failing.contains(mask) { return "12.40" }
            return plan.expected
        }
    }

    /// Adjacent replacements, emoji, canonical Unicode forms and separated edits keep both byte sequences.
    @Test func diffReconstructsEveryEndpoint() throws {
        let inputs = ["hello world", "☀️ 👋🏽 family 🐣", "é now", "e\u{301}\tlater", "see 👩‍💻!", "猫",
                      "A1\t\r\nB", String(repeating: "a ", count: 270), "7+8", "x < y & z"]
        for original in inputs {
            for other in inputs where original != other {
                let grid = try InputGrid(input: original, source: .difference(other))
                #expect(grid.inputs.first.map { $0.utf8.elementsEqual(original.utf8) } == true)
                #expect(grid.inputs.last.map { $0.utf8.elementsEqual(other.utf8) } == true)
                #expect(grid.inputs.count <= 16)
                #expect(grid.inputs.count == 1 << grid.titles.count)
            }
        }
    }

    /// Every individual edit can be removed. More than four logical changes are grouped.
    @Test func userEditsAndBounding() throws {
        let grid = try InputGrid(input: "Send blue to Paris today", source: .difference("Send green to Rome today!"))
        #expect(grid.inputs.count == 8)
        #expect(grid.inputs[1] == "Send green to Paris today")
        #expect(grid.inputs[2] == "Send blue to Rome today")
        #expect(grid.inputs[4] == "Send blue to Paris today!")
        let many = try InputGrid(input: "A b C d E f G h I j K", source: .difference("Z b Y d X f W h V j U"))
        #expect(many.titles.count == 4)
        #expect(many.inputs.last == "Z b Y d X f W h V j U")
        let formatting = try InputGrid(input: "A", source: .formatting)
        #expect(formatting.inputs[7] == "Input: “\n\nA\n”")
        #expect(formatting.label(3) == "Label + Quotation marks")
    }

    /// Normalizing the same visual word can be a meaningful change to the model input.
    @Test func normalizationIsAnEdit() throws {
        let grid = try InputGrid(input: "é", source: .difference("e\u{301}"))
        #expect(grid.inputs.count == 2)
        #expect(grid.inputs.map { Array($0.utf8) } == [[195, 169], [101, 204, 129]])
        let words = try InputGrid(input: "é old", source: .difference("e\u{301} new"))
        #expect(words.inputs.count == 4)
    }

    /// A byte-only change must invalidate the existing evidence in both editors.
    @Test func draftIdentity() throws {
        var original = try BenchStarter.refunds.load()
        original.a.instructions = "é"
        original.a.prompt = "é {{input}}"
        original.examples[0].input = "é"
        original.examples[0].expected = "é"
        for mutate: (inout BenchRecipe) -> Void in [
            { $0.a.instructions = "e\u{301}" }, { $0.a.prompt = "e\u{301} {{input}}" },
            { $0.examples[0].input = "e\u{301}" }, { $0.examples[0].expected = "e\u{301}" }
        ] {
            var updated = original
            mutate(&updated)
            #expect(original != updated)
        }
    }

    /// The failing input in a two-row reproduction belongs on the grid, not in the reserved rows.
    @Test func reproductionAsPair() async throws {
        let report = try DebugReport.recordedExample()
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try report.reproduction().json().write(to: root)
        defer { try? FileManager.default.removeItem(at: root) }
        let baseline = report.plan.original
        let reply = report.plan.expected
        let miss = try #require(report.witness)
        let result = try await BenchCommand.execute(["debug", root.path, "--pair"]) { version, input, _ in
            input == report.cells[miss].input && version == baseline ? "12.40" : reply
        }
        #expect(result.status == 1)
        #expect(result.text.contains("unverified"))
        await #expect(throws: BenchError.self) {
            try await BenchCommand.execute(["debug", "@refunds", "--pair"]) { _, _, _ in "no" }
        }
    }

    /// Known ambiguities are rejected before any request, including contradictory reserved examples.
    @Test func invalidPlans() throws {
        let base = try plan()
        for other in ["", "   ", String(repeating: "a", count: 8193), base.grid.inputs[0]] {
            #expect(throws: BenchError.self) { try DebugPlan(base.recipe, source: .difference(other)) }
        }
        for mutate: (inout BenchRecipe) -> Void in [
            { $0.check = .review }, { $0.examples[1].input = base.grid.inputs[3] },
            { $0.a.instructions = String(repeating: "a", count: 8192) },
            { $0.examples[1].input = " " + base.verification[1].input.uppercased() + "\n" },
            { $0.examples += $0.examples }, { $0.examples[0].input = String(repeating: "x", count: 8192) }
        ] {
            var recipe = base.recipe
            mutate(&recipe)
            #expect(throws: BenchError.self) { try DebugPlan(recipe) }
        }
    }

    /// Two passing individual edits can fail together. A third restores the check for that pair only.
    @Test func interactionsAndMatchedPairs() async throws {
        let value = try plan()
        let report = try await InputDebugger.runOnDevice(value, generate: generate(value, failing: [3]))
        #expect(report.outcome == .verified)
        #expect(report.smallest == 3)
        #expect(report.interaction)
        #expect(report.effects.map(\.comparable) == [4, 4, 4])
        #expect(report.effects.map(\.breaks) == [[3], [3], []])
        #expect(report.effects.map(\.restores) == [[], [], [7]])
        #expect(report.requests == 42)
        #expect(report.patch == .notation)
        #expect(report.screens.count == 1)
        let patch = try report.comparison()
        #expect(patch.examples.count == 10)
        #expect(patch.repetitions == 2)
        #expect(patch.a == value.original)
        #expect(patch.b == value.patched(.notation))
        #expect(!patch.b.instructions.contains(value.expected))
        let repro = try report.reproduction()
        #expect(repro.examples.map(\.input) == [value.grid.inputs[0], value.grid.inputs[3]])
        #expect(repro.name == "Input regression")
        #expect(try BenchRecipe.decode(repro.json()) == repro)
    }

    /// Every possible pattern of misses in the three-edit grid has an independently checked minimum.
    @Test func minimumAndPairsExhaustive() async throws {
        let value = try plan(extras: 0)
        for pattern in 0..<128 {
            let misses = Set((1...7).filter { (pattern & (1 << ($0 - 1))) != 0 })
            let report = try await InputDebugger.runOnDevice(value, generate: generate(value, failing: misses))
            let smallest = misses.map(\.nonzeroBitCount).min()
            #expect(report.smallest?.nonzeroBitCount == smallest)
            #expect(report.outcome == (misses.isEmpty ? .noFailure : .unverified))
            let minima = misses.filter { a in !misses.contains { b in a != b && b & a == b } }
            #expect(Set(report.minimalFailures) == minima)
            #expect(report.interaction == minima.contains { $0.nonzeroBitCount > 1 })
            for effect in report.effects {
                #expect(Set(effect.breaks) == misses.filter { $0 & effect.id != 0 && !misses.contains($0 ^ effect.id) })
                #expect(Set(effect.restores) == Set(misses.filter { $0 & effect.id == 0 && !misses.contains($0 | effect.id) }.map { $0 | effect.id }))
            }
        }
    }

    /// A bad control spends only the two control calls and does not name a trigger.
    @Test func badControl() async throws {
        let value = try plan()
        let report = try await InputDebugger.runOnDevice(value, generate: generate(value, failing: [0]))
        #expect(report.outcome == .controlFailed)
        #expect(report.requests == 2)
        #expect(report.smallest == nil)
        #expect(throws: BenchError.self) { try report.reproduction() }
        #expect(throws: BenchError.self) { try report.comparison() }
    }

    /// The first accepted change remains locked after verification fails.
    @Test func verificationMissCannotTuneTheRepair() async throws {
        let value = try plan()
        let report = try await InputDebugger.runOnDevice(value, generate: generate(value, failing: [2, 3], verificationMiss: true))
        #expect(report.outcome == .regression)
        #expect(report.screens.count == 1)
        #expect(report.requests == 42)
        #expect(report.verification.allSatisfy { $0.verdict(.b) == .failed })
        #expect(report.smallest == 2)
    }

    /// The first rejected screen never consumes verification data. Errors cannot become passes.
    @Test func multipleScreensAndModelErrors() async throws {
        let value = try plan()
        let service = generate(value, failing: [1])
        let report = try await InputDebugger.runOnDevice(value) { version, input, recipe in
            if version == value.patched(.notation) { throw BenchError("private issue") }
            return try await service(version, input, recipe)
        }
        #expect(report.patch == .email)
        #expect(report.screens.count == 2)
        #expect(report.outcome == .error)
        #expect(!((try report.summary()).contains("private")))
        let rejected = try await InputDebugger.runOnDevice(value) { version, input, recipe in
            if version != value.original { return "no" }
            return try await service(version, input, recipe)
        }
        #expect(rejected.outcome == .noPatch)
        #expect(rejected.screens.count == 3)
        #expect(rejected.requests == 19)
        #expect(rejected.verification.allSatisfy { $0.original.isEmpty && $0.patched.isEmpty })
    }

    /// Record every call to ensure an exploratory pass never doubles as a verification request.
    private actor Calls {
        var log: [(String, String, BenchRecipe)] = []

        /// Return the number of calls already made for this exact input.
        func record(_ instruction: String, _ input: String, _ recipe: BenchRecipe) -> Int {
            defer { log.append((instruction, input, recipe)) }
            return log.count { $0.1 == input }
        }
    }

    /// No candidate sees another row, the caller's answers, or the unused variant.
    @Test func separationAndFixedRequestBudget() async throws {
        let value = try plan()
        let calls = Calls()
        let service = generate(value, failing: [1, 3, 7])
        let report = try await InputDebugger.runOnDevice(value) { version, input, settings in
            _ = await calls.record(version.instructions, input, settings)
            return try await service(version, input, settings)
        }
        let log = await calls.log
        #expect(log.count == report.requests)
        #expect(log.count <= value.maximumRequests)
        for (i, call) in log.enumerated() {
            #expect(call.2.examples == [.init(input: call.1)])
            #expect(call.2.a == call.2.b)
            #expect(call.2.a.instructions == call.0)
            #expect(call.2.temperature == value.recipe.temperature && call.2.maxTokens == value.recipe.maxTokens)
            #expect(value.verification.map(\.input).contains(call.1) == (i >= 34))
        }
    }

    /// Even differing replies which both contain the answer do not earn a stable verdict.
    @Test func unstableContainsAndErrors() async throws {
        var recipe = try plan().recipe
        recipe.check = .contains
        let value = try DebugPlan(recipe)
        let calls = Calls()
        let report = try await InputDebugger.runOnDevice(value) { _, input, settings in
            let i = await calls.record("", input, settings)
            if input == value.grid.inputs[1], i > 0 { return value.expected + " today" }
            return value.expected
        }
        #expect(report.outcome == .variable)
        #expect(report.smallest == nil)
        #expect(report.effects[0].comparable == 3)
        let issue = try await InputDebugger.runOnDevice(value) { _, _, _ in throw BenchError("offline") }
        #expect(issue.outcome == .error)
        #expect(issue.requests == 2)
        #expect(issue.smallest == nil)
    }

    /// A caller canceling while it receives the last update must not receive a successful return.
    @Test(arguments: [false, true])
    func stopAtFinalUpdate(brokenControl: Bool) async throws {
        let value = try plan()
        let task = Task {
            try await InputDebugger.runOnDevice(value, generate: { _, _, _ in
                brokenControl ? "other" : value.expected
            }, receive: { report in
                if report.phase == .finished { withUnsafeCurrentTask { $0?.cancel() } }
            })
        }
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    /// Cancellation during generation cannot enqueue a second trial or publish a late response.
    @Test func stopDuringRequest() async throws {
        let value = try plan()
        let task = Task {
            try await InputDebugger.runOnDevice(value) { _, _, _ in
                withUnsafeCurrentTask { $0?.cancel() }
                return value.expected
            }
        }
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    /// No free text in normal output. An HTML report stores hostile examples only in a base64 payload.
    @Test func safeSummaryAndInteractiveExport() async throws {
        let marker = "</script><script>alert('example') & 🐣</script>"
        var recipe = try plan().recipe
        recipe.a.instructions = marker
        recipe.name = marker
        recipe.examples[2].input = marker
        recipe.examples[2].expected = marker
        let value = try DebugPlan(recipe)
        let report = try await InputDebugger.runOnDevice(value, generate: generate(value, failing: [1, 2]))
        let summary = try report.summary()
        #expect(!summary.contains(marker))
        #expect(!summary.contains("12.40"))
        let html = try report.replayHTML()
        #expect(!html.contains(marker))
        #expect(!html.contains("{{CAPTURE}}") && !html.contains("{{SCRIPT_HASH}}"))
        #expect(html.contains("default-src 'none'"))
        #expect(!html.contains("innerHTML"))
        let data = try report.replayData()
        #expect(html.contains(data.base64EncodedString()))
        let captured = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(captured["instructions"] as? String == marker)
        #expect(captured["swift"] as? String == (try report.verifiedSwiftTest()))
        #expect(captured["requests"] as? Int == report.requests)
        let noEvidence = DebugReport(plan: value)
        #expect(throws: BenchError.self) { try noEvidence.replayHTML() }
    }

    /// Reserved examples never opened by a short run must not hitch a ride in a shared replay.
    @Test func skippedVerificationRemainsPrivate() async throws {
        var recipe = try plan().recipe
        recipe.examples[1].input = "private-row-53"
        recipe.examples[1].expected = "private-expected-53"
        let value = try DebugPlan(recipe)
        let run = try await InputDebugger.runOnDevice(value, generate: generate(value, failing: []))
        let capture = String(decoding: try run.replayData(), as: UTF8.self)
        #expect(!capture.contains("private-row-53"))
        #expect(!capture.contains("private-expected-53"))
    }

    /// A contains assertion alone misses instability. Preserve the same repeatability rule in Swift.
    @Test func swiftAssertsRepeatability() async throws {
        var recipe = try plan().recipe
        recipe.check = .contains
        let value = try DebugPlan(recipe)
        let service = generate(value, failing: [1])
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try recipe.json().write(to: root)
        defer { try? FileManager.default.removeItem(at: root) }
        let result = try await BenchCommand.execute(["debug", root.path, "--swift"], generate: service)
        #expect(result.text.contains("reply.utf8.elementsEqual(firstReplies[index].utf8)"))
        #expect(result.text.contains("reply.range(of: expected"))
    }

    /// The command supports minimal, full and verified output while checking mutually exclusive flags.
    @Test func terminalExports() async throws {
        let value = try plan()
        let service = generate(value, failing: [1])
        let args = ["debug", "@refunds"]
        let output = try await BenchCommand.execute(args, generate: service)
        #expect(output.status == 0)
        #expect(output.text.contains("verified") && !output.text.contains(value.expected))
        let repro = try await BenchCommand.execute(args + ["--repro"], generate: service)
        #expect(try BenchRecipe.decode(Data(repro.text.utf8)).examples.count == 2)
        let comparison = try await BenchCommand.execute(args + ["--recipe"], generate: service)
        #expect(try BenchRecipe.decode(Data(comparison.text.utf8)).examples.count == 10)
        let swift = try await BenchCommand.execute(args + ["--swift"], generate: service)
        #expect(swift.text.contains("promptRegressionB_"))
        let unresolved = try await BenchCommand.execute(args) { _, _, _ in "wrong" }
        #expect(unresolved.status == 1)
        let error = try await BenchCommand.execute(args) { _, _, _ in throw BenchError("omitted") }
        #expect(error.status == 2 && !error.text.contains("omitted"))
        for options in [["--repro", "--html"], ["--formatting", "--formatting"], ["--side", "X"], ["--against"], ["--unknown"]] {
            await #expect(throws: BenchError.self) { try await BenchCommand.execute(args + options, generate: service) }
        }
        await #expect(throws: BenchError.self) {
            try await BenchCommand.execute(args + ["--swift"]) { _, _, _ in "wrong" }
        }
    }

    /// A second input file named like a format switch never enables a private export.
    @Test func filenamesRemainData() async throws {
        let value = try plan()
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appending(path: "--html")
        let options = ["debug", "@refunds", "--side", "B", "--against", "--html"]
        try (value.grid.inputs[0] + " Tomorrow\n").write(to: file, atomically: true, encoding: .utf8)
        let output = try await BenchCommand.execute(options, directory: root) { version, _, _ in
            version == value.recipe.b ? value.expected : "no"
        }
        #expect(output.text.contains("noFailure"))
        #expect(!output.text.contains(value.expected) && output.status == 0)
        try Data(repeating: 48, count: 8193).write(to: file)
        await #expect(throws: BenchError.self) { try await BenchCommand.execute(options, directory: root) }
        try Data([255]).write(to: file)
        await #expect(throws: BenchError.self) { try await BenchCommand.execute(options, directory: root) }
    }
}
