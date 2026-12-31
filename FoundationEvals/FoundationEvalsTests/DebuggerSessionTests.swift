import AppKit
import Foundation
import Testing
@testable import FoundationEvals

/// Non-UI checks for the native store, independent from the portable experiment runner.
@MainActor
struct DebuggerSessionTests {
    /// The bundled sample opens without a call, carries measured evidence and serializes offline.
    @Test func firstVisit() throws {
        let session = DebuggerSession()
        let example = try #require(session.report)
        #expect(session.recorded && !session.editing && !session.busy)
        #expect(session.selected == example.reduced?.id)
        #expect(example.reduction?.toggleTitle == "Add “R”")
        #expect(!session.needsConfirmation)
        #expect(example.outcome == .verified)
        #expect(example.requests == 61)
        #expect(session.draft.shrink)
        #expect(example.reduction?.remaining == 1)
        #expect(example.cells[1].original.first?.reply == "12.40")
        #expect(example.cells[1].patched.first?.reply == "$12.40")
        #expect(try example.verifiedSwiftTest().contains("reply.utf8.elementsEqual(firstReplies[index].utf8)"))
        #expect(try example.replayHTML().contains("Offline replay"))
        #expect(try session.draft.plan().grid.inputs == example.plan.grid.inputs)
    }

    /// Quick checks preserve the investigation and can load the exported small result without any inference.
    @Test func compareMacs() async throws {
        let session = DebuggerSession()
        let state = try #require(session.compareMacs())
        #expect(!session.busy && !session.needsConfirmation)
        let original = state.check.recipe.a
        state.run { variant, input, _ in
            variant == original && input.hasPrefix("R") ? "12.40" : "$12.40"
        }
        #expect(session.busy && !session.searching)
        #expect(state.recordedReply == "12.40")
        session.propose(.draft(.empty))
        #expect(session.pending == nil && session.recorded)
        await state.task?.value
        let local = try #require(state.local)
        #expect(local.reproduced && state.completed == 8 && !session.busy)
        #expect(session.compareMacs() === state && session.needsConfirmation)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        try local.json().write(to: url)
        state.load(url)
        await state.task?.value
        #expect(state.imported == [local])
        state.load(url)
        await state.task?.value
        #expect(state.issue != nil && state.imported == [local])
        state.clearImports()
        #expect(state.imported.isEmpty && state.local == local)
        try Data("{}".utf8).write(to: url)
        state.load(url)
        await state.task?.value
        #expect(state.issue != nil && state.imported.isEmpty && state.local == local)
        session.propose(.draft(.empty))
        #expect(session.pending == .draft(.empty))
        session.replace(with: .draft(.empty))
        #expect(session.comparison == nil && session.compareMacs() == nil)
    }

    /// A new inference could immediately fail or stop, so never drop an existing comparison on the first click.
    @Test func protectQuickCheck() async throws {
        let session = DebuggerSession()
        let state = try #require(session.compareMacs())
        state.run { _, _, _ in "$12.40" }
        await state.task?.value
        let saved = try #require(state.local)
        session.run { _, _, _ in "$12.40" }
        #expect(session.task == nil)
        #expect(session.pending == .search)
        #expect(session.comparison?.local == saved && session.report?.requests == 61)
        session.pending = nil
        #expect(session.compareMacs() === state)
        session.run(discardingComparisons: true) { _, _, _ in "$12.40" }
        #expect(session.comparison == nil && session.searching)
        session.stop()
    }

    /// Pressing Return again must not replace an unsaved local check, even if the next requests all fail.
    @Test(arguments: [false, true])
    func preserveLocalCheckBeforeConfirmation(failing: Bool) async throws {
        let state = try MacCheckSession(.recordedExample())
        state.run { _, _, _ in "$12.40" }
        await state.task?.value
        let prior = try #require(state.local)
        state.run { _, _, _ in
            if failing { throw BenchError("Unavailable") }
            return "other"
        }
        #expect(!state.busy)
        await state.task?.value
        #expect(state.local == prior)
    }

    /// Cancel leaves the old row intact. Explicit acceptance authorizes only one replacement.
    @Test(arguments: [false, true])
    func confirmLocalReplacement(failing: Bool) async throws {
        let state = try MacCheckSession(.recordedExample())
        state.run { _, _, _ in "$12.40" }
        await state.task?.value
        let prior = try #require(state.local)
        state.run { _, _, _ in "unexpected" }
        #expect(state.confirmingRerun && !state.busy)
        state.confirmingRerun = false
        #expect(state.local == prior && state.task == nil)
        state.run { _, _, _ in "unexpected" }
        #expect(state.confirmingRerun)
        state.run(replacingLocal: true) { _, _, _ in
            if failing { throw BenchError("Unavailable") }
            return "other"
        }
        await state.task?.value
        let replacement = try #require(state.local)
        #expect(!state.confirmingRerun && replacement != prior)
        #expect(replacement.verdicts.allSatisfy { $0 == (failing ? .error : .failed) })
        state.run { _, _, _ in "unexpected" }
        #expect(state.confirmingRerun && !state.busy && state.local == replacement)
        state.stop()
        #expect(!state.confirmingRerun)
    }

    /// Workspace cancellation prevents a late check or import from replacing a completed local result.
    @Test func stopQuickCheck() async throws {
        let session = DebuggerSession()
        let state = try #require(session.compareMacs())
        state.run { _, _, _ in "$12.40" }
        await state.task?.value
        let prior = try #require(state.local)
        let (ready, signal) = AsyncStream<Void>.makeStream()
        state.run(replacingLocal: true) { _, _, _ in
            signal.yield()
            try? await Task.sleep(for: .seconds(3))
            return "other"
        }
        let task = try #require(state.task)
        let done = Task { await task.value; signal.finish() }
        for await _ in ready { break }
        session.stop()
        await done.value
        #expect(!session.busy && state.local == prior && !state.isImporting)
        state.load(FileManager.default.temporaryDirectory)
        let read = try #require(state.task)
        session.stop()
        await read.value
        #expect(state.issue == nil && state.local == prior && !state.isImporting)
    }

    /// A reproduction should reopen as a pair, with its second row included in the initial sweep.
    @Test func reopenReproduction() throws {
        let example = try DebugReport.recordedExample()
        let draft = DebuggerDraft(try example.reproduction())
        let plan = try draft.plan()
        #expect(plan.verification.isEmpty)
        #expect(plan.grid.inputs.last == example.reduced?.input)
        #expect(plan.grid.inputs.first == example.cells[0].input)
    }

    /// Reading an exported JSON attachment is a review action. A bad or obsolete read cannot replace other work.
    @Test func importAttachment() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let report = try DebugReport.recordedExample()
        try report.reproduction().json().write(to: url)
        let session = DebuggerSession()
        session.loadReproduction(url)
        #expect(session.importing)
        await session.task?.value
        #expect(session.editing && !session.busy && !session.recorded && session.report == nil)
        #expect(session.draft.changes == .pair)
        #expect(session.draft.other == report.reduced?.input)
        let shortened = try #require(report.reduced?.input)
        #expect(try session.draft.plan().grid.inputs == [report.cells[0].input, shortened])
        session.draft.other = "New input"
        session.loadReproduction(url)
        await session.task?.value
        #expect(session.pending != nil)
        #expect(session.draft.other == "New input")
        session.pending = nil
        try report.comparison().json().write(to: url)
        session.loadReproduction(url)
        await session.task?.value
        #expect(session.issue != nil && session.pending == nil && session.draft.other == "New input")
        session.loadReproduction(url)
        let stale = session.task
        session.replace(with: .example)
        await stale?.value
        #expect(session.recorded && session.issue == nil && !session.importing && session.pending == nil)
    }

    /// Changing normalization after a run must mark the displayed results as older than the draft.
    @Test func byteOnlyChanges() async throws {
        let session = DebuggerSession()
        session.draft.changes = .pair
        session.draft.other = "é"
        session.draft.recipe.examples[0].input = "Café"
        session.run { _, _, _ in "control miss" }
        await session.task?.value
        session.draft.other = "e\u{301}"
        #expect(session.changed)
        session.draft.other = "é"
        #expect(!session.changed)
        session.draft.recipe.examples[0].input = "Cafe\u{301}"
        #expect(session.changed)
    }

    /// No copy from an existing prompt should implicitly copy a cloud provider or start a request.
    @Test func singlePromptBridge() throws {
        let playground = PlaygroundSession()
        playground.draft.instructions = "Extract a city."
        playground.draft.primary = .cloud
        playground.draft.prompt = "Ship to Leeds"
        playground.draft.limit = 320
        playground.draft.temperatureEnabled = true
        playground.draft.temperature = 0.35
        let draft = playground.draft
        playground.investigate(.from(draft), side: .a)
        let session = playground.debugger
        #expect(playground.mode == .debugger)
        #expect(!session.busy && session.editing && !session.recorded)
        #expect(session.report == nil)
        #expect(session.draft.recipe.check == .exact)
        #expect(throws: BenchError.self) { try session.draft.plan() }
        session.draft.recipe.examples[0].expected = "Leeds"
        let plan = try session.draft.plan()
        #expect(plan.original.instructions == draft.instructions)
        #expect(plan.grid.inputs[0] == draft.prompt)
        #expect(plan.recipe.maxTokens == 320 && plan.recipe.temperature == 0.35)
        #expect(playground.draft == draft)
    }

    /// Version selection, promoting a row and switching back to comparison preserve unrelated work.
    @Test func comparisonBridge() throws {
        let playground = PlaygroundSession()
        let input = try BenchStarter.corrections.load()
        playground.bench.replace(with: input)
        playground.bench.recipe.name = "Still editing"
        playground.investigate(input, side: .b)
        let session = playground.debugger
        session.draft.promote(1)
        session.draft.promote(60)
        session.draft.changes = .pair
        session.draft.other = "It should go to Leeds."
        let plan = try session.draft.plan()
        #expect(plan.grid.inputs.first == input.examples[1].input)
        #expect(plan.expected == input.examples[1].expected)
        #expect(plan.verification.first == input.examples.first)
        #expect(plan.original == input.b)
        let sample = try DebugReport.recordedExample().comparison()
        playground.compareInvestigation(sample)
        #expect(playground.mode == .versions && playground.bench.pending == sample)
        #expect(playground.bench.recipe.name == "Still editing")
        #expect(session.draft.other == "It should go to Leeds.")
    }

    /// A fresh run clears the sample first. Edits never affect an existing report or its export.
    @Test func liveSnapshot() async throws {
        let session = DebuggerSession()
        let caseData = try session.draft.plan()
        session.run { version, input, _ in
            if let row = caseData.verification.first(where: { $0.input == input }) { return row.expected }
            return input == caseData.grid.inputs[3] && version == caseData.original ? "12.40" : caseData.expected
        }
        #expect(!session.recorded && session.busy)
        await session.task?.value
        let finished = try #require(session.report)
        #expect(finished.outcome == .verified && session.selected == 3)
        #expect(session.needsConfirmation && !session.changed)
        session.draft.recipe.a.instructions = "Edited after the run"
        #expect(session.changed)
        session.propose(.example)
        #expect(session.pending == .example)
        #expect(try session.report?.comparison().a == caseData.original)
        #expect(try session.report?.reproduction().examples.last?.input == caseData.grid.inputs[3])
        session.replace(with: .example)
        #expect(session.recorded && session.selected == session.report?.reduced?.id && !session.changed)
    }

    /// Stop during an uncooperative request must not publish late data, even after a new generation starts.
    @Test func stopAndRetry() async throws {
        let session = DebuggerSession()
        let (entered, continuation) = AsyncStream<Void>.makeStream()
        session.run { _, _, _ in
            continuation.yield()
            continuation.finish()
            try? await Task.sleep(for: .seconds(1))
            return "late"
        }
        let old = try #require(session.task)
        for await _ in entered { break }
        session.stop()
        #expect(session.report?.outcome == .incomplete)
        #expect(session.busy == false)
        session.run { _, _, _ in "control miss" }
        await session.task?.value
        await old.value
        let latest = try #require(session.report)
        #expect(latest.outcome == .controlFailed)
        #expect(latest.cells[0].original.map(\.reply) == ["control miss", "control miss"])
        #expect(!session.recorded)
    }

    /// Stop after the first pair of matching probe replies. Partial reductions stay available without a full verdict.
    @Test func stopWhileShrinking() async throws {
        actor Probes {
            var count = 0
            /// Count only inputs outside the original grid.
            func next() -> Int { count += 1; return count }
        }
        let session = DebuggerSession()
        let plan = try session.draft.plan()
        let probes = Probes()
        let (started, continuation) = AsyncStream<Void>.makeStream()
        session.run { _, input, _ in
            if plan.grid.inputs.contains(input) { return input == plan.grid.inputs[1] ? "12.40" : plan.expected }
            if await probes.next() == 3 {
                continuation.yield()
                try await Task.sleep(for: .seconds(3))
            }
            return "12.40"
        }
        let run = try #require(session.task)
        let end = Task { await run.value; continuation.finish() }
        for await _ in started { break }
        session.stop()
        await end.value
        #expect(!session.busy && session.report?.outcome == .incomplete)
        #expect(session.report?.reduction?.state == .stopped)
        #expect(session.report?.reduction?.steps.count == 1)
    }

    /// Draft replacement and project changes cannot transfer a reply or proposed input to the next workspace.
    @Test func projectBoundary() async throws {
        let playground = PlaygroundSession()
        playground.mode = .debugger
        let session = playground.debugger
        session.draft.recipe.examples[0].input = "private"
        session.propose(.draft(.empty))
        #expect(session.pending != nil)
        session.pending = nil
        session.run { _, _, _ in "private reply" }
        let old = try #require(session.task)
        playground.clear()
        await old.value
        #expect(playground.mode == .single && playground.debugger !== session)
        #expect(playground.debugger.recorded && playground.debugger.pending == nil)
        #expect(playground.debugger.draft.recipe.examples[0].input != "private")
        #expect(playground.debugger.report?.cells[0].original.first?.reply != "private reply")
    }
}

extension DebuggerSessionTests {
    /// Check the actual pasteboard payload for insertion, deletion and substitution.
    @Test(arguments: ["red blue", "red", "red green"])
    func copiesExactVariant(changed: String) throws {
        let original = changed == "red blue" ? "red" : "red blue"
        let grid = try InputGrid(input: original, source: .difference(changed))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        InputDiffText(grid: grid, mask: grid.inputs.count - 1).copyInput(to: board)
        #expect(board.string(forType: .string) == changed)
    }
}
