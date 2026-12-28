import Foundation
import Testing
@testable import FoundationEvals

/// Exercise the same transitions as the walkthrough without creating any windows or model requests.
@MainActor
struct TutorialTests {
    /// Direct navigation must show the debugger, while an explicit tutorial asks the workspace to navigate.
    @Test func workspaceEntry() {
        let tutorial = WorkspaceTutorial()
        let session = PlaygroundSession()
        #expect(!tutorial.shouldTeach(session.debugger))
        tutorial.open()
        #expect(tutorial.takeRequest() != nil)
    }

    /// Recorded observations and the two-row export must tell the same story.
    @Test func recording() throws {
        let tutorial = WorkspaceTutorial()
        let lesson = try #require(tutorial.lesson)
        #expect(lesson.original.input == "Could you refund $12.40 for the broken mug?")
        #expect(lesson.original.expected == "$12.40")
        #expect(lesson.original.original.map(\.reply) == ["$12.40", "$12.40"])
        #expect(lesson.changed.input == "R" + lesson.original.input)
        #expect(lesson.changed.original.map(\.reply) == ["12.40", "12.40"])
        #expect(lesson.changed.patched.map(\.reply) == ["$12.40", "$12.40"])
        #expect(lesson.edit.toggleTitle == "Add “R”")
        #expect(lesson.edit.initial == 32)
        #expect(lesson.separate.verification)
        #expect(lesson.separate.expected == "$6.85")
        #expect(lesson.separate.original.first?.reply == "6.85")
        #expect(lesson.separate.patched.first?.reply == "$6.85")
        #expect(lesson.report.cells.count == 11 && lesson.report.verification.count == 2)
        #expect(lesson.report.cells.allSatisfy { $0.verdict(.b) == .passed })
        #expect(lesson.pair.examples.map(\.input) == [lesson.original.input, lesson.changed.input])
        #expect(lesson.pair.b.instructions == lesson.pair.a.instructions + " " + lesson.instruction)
        #expect(lesson.pair.requestCount == 8)
        try lesson.pair.validate()
    }

    /// Only a step name is retained. Acknowledging the guide opts out of further automatic invitations.
    @Test func progressAcrossLaunches() throws {
        let domain = "Intents.TutorialTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let welcome = WorkspaceTutorial(defaults: defaults)
        #expect(welcome.invited && !welcome.canResume && welcome.position == 1)
        #expect(defaults.object(forKey: WorkspaceTutorial.preference) == nil)
        welcome.move(forward: false)
        #expect(welcome.step == .original)
        welcome.move(forward: true)
        welcome.move(forward: true)
        let resumed = WorkspaceTutorial(defaults: defaults)
        #expect(resumed.canResume && resumed.step == .repair && resumed.position == 3)
        #expect(defaults.string(forKey: WorkspaceTutorial.preference) == "repair")
        resumed.move(forward: false)
        #expect(resumed.step == .change)
        for _ in 0..<5 { resumed.move(forward: true) }
        #expect(resumed.step == .verify && resumed.position == 4)
        resumed.finish()
        let replay = WorkspaceTutorial(defaults: defaults)
        #expect(!replay.invited && replay.step == .original)
        replay.open()
        replay.move(forward: true)
        #expect(replay.presenting && replay.step == .change)
        #expect(!WorkspaceTutorial(defaults: defaults).invited)
        defaults.set("obsolete-progress", forKey: WorkspaceTutorial.preference)
        #expect(WorkspaceTutorial(defaults: defaults).step == .original)
    }

    /// The native debugger's error, editing, import and replacement paths take priority over the walk-through.
    @Test func firstVisit() throws {
        let tutorial = WorkspaceTutorial()
        let scratch = PlaygroundSession()
        let debugger = scratch.debugger
        #expect(tutorial.shouldTeach(debugger))
        debugger.editing = true
        #expect(!tutorial.shouldTeach(debugger))
        debugger.editing = false
        debugger.issue = "Read failed"
        #expect(!tutorial.shouldTeach(debugger))
        debugger.issue = nil
        debugger.draft.recipe.a.instructions = "Keep this draft"
        #expect(!tutorial.shouldTeach(debugger))
        debugger.propose(.example)
        #expect(!tutorial.shouldTeach(debugger))
        #expect(scratch.follow(.blank, tutorial: tutorial) == nil)
        #expect(debugger.pending == .example)
        #expect(tutorial.invited)
        debugger.pending = nil
        debugger.replace(with: .draft(.empty))
        #expect(!tutorial.shouldTeach(debugger))
        scratch.clear()
        #expect(tutorial.shouldTeach(scratch.debugger))
        _ = try #require(scratch.debugger.compareMacs())
        #expect(!tutorial.shouldTeach(scratch.debugger))
        tutorial.finish()
        #expect(!tutorial.shouldTeach(DebuggerSession()))
    }

    /// Leaving the guide and opening a different tool do not rewrite any draft.
    @Test func dismissalAndDirections() throws {
        let tutorial = WorkspaceTutorial()
        let scratch = PlaygroundSession()
        scratch.draft.prompt = "My prompt"
        scratch.debugger.draft.recipe.a.instructions = "In progress"
        scratch.bench.recipe.name = "Current experiment"
        tutorial.open()
        tutorial.move(forward: true)
        tutorial.presenting = false
        #expect(tutorial.takeRequest() == nil)
        #expect(tutorial.canResume)
        tutorial.request(.blank)
        #expect(tutorial.takeRequest() == nil)
        for tool in TutorialTool.allCases {
            tutorial.open(.tools)
            tutorial.request(.tool(tool))
            let route = try #require(tutorial.takeRequest())
            #expect(!tutorial.presenting && tutorial.takeRequest() == nil)
            let actual = try #require(scratch.follow(route, tutorial: tutorial))
            #expect(actual == tool.destination)
            #expect(TutorialTool.current(actual, mode: scratch.mode) == tool)
            tutorial.arrived(at: tool)
            #expect(tutorial.direction == tool)
            tutorial.arrived(at: nil)
            #expect(tutorial.direction == nil)
        }
        #expect(scratch.draft.prompt == "My prompt")
        #expect(scratch.debugger.draft.recipe.a.instructions == "In progress")
        #expect(scratch.bench.recipe.name == "Current experiment")
        #expect(tutorial.canResume && tutorial.step == .change)
        #expect(!scratch.debugger.busy && !scratch.isRunning && !scratch.bench.busy)
    }

    /// Defaults must lead to the actual sample or editors. No example is run automatically.
    @Test func handoffs() throws {
        let scratch = PlaygroundSession()
        let tutorial = WorkspaceTutorial()
        #expect(scratch.follow(.report, tutorial: tutorial) == .playground)
        #expect(scratch.mode == .debugger && scratch.debugger.recorded)
        #expect(!tutorial.shouldTeach(scratch.debugger))
        #expect(scratch.debugger.selected == tutorial.lesson?.changed.id)
        #expect(scratch.follow(.pair, tutorial: tutorial) == .playground)
        #expect(scratch.mode == .versions && scratch.bench.recipe == tutorial.lesson?.pair)
        #expect(scratch.bench.editing && scratch.bench.report == nil && !scratch.bench.busy)
        #expect(scratch.follow(.blank, tutorial: tutorial) == .playground)
        #expect(scratch.mode == .debugger && scratch.debugger.draft == .empty)
        #expect(scratch.debugger.editing && scratch.debugger.report == nil && !scratch.debugger.busy)
        #expect(scratch.bench.recipe == tutorial.lesson?.pair)
    }

    /// Choosing an example from Help cannot skip the editors' replacement confirmations.
    @Test func preserveDrafts() throws {
        let scratch = PlaygroundSession()
        let tutorial = WorkspaceTutorial()
        scratch.bench.recipe.name = "Keep comparison"
        scratch.debugger.draft.recipe.a.instructions = "Keep investigation"
        tutorial.move(forward: true)
        tutorial.move(forward: true)
        #expect(scratch.follow(.pair, tutorial: tutorial) == .playground)
        #expect(scratch.bench.pending == tutorial.lesson?.pair)
        #expect(scratch.follow(.report, tutorial: tutorial) == nil)
        #expect(scratch.bench.recipe.name == "Keep comparison")
        scratch.bench.pending = nil
        #expect(tutorial.canResume && tutorial.step == .repair)
        #expect(scratch.follow(.report, tutorial: tutorial) == .playground)
        #expect(scratch.debugger.pending == .example)
        scratch.debugger.pending = nil
        #expect(tutorial.canResume && tutorial.step == .repair)
        #expect(scratch.follow(.blank, tutorial: tutorial) == .playground)
        #expect(scratch.debugger.pending == .draft(.empty))
        #expect(scratch.debugger.draft.recipe.a.instructions == "Keep investigation")
        scratch.debugger.replace(with: try #require(scratch.debugger.pending))
        #expect(!tutorial.invited && scratch.debugger.draft == .empty)
    }

    /// The comparison editor consumes completion only for the selected recipe, never after cancellation.
    @Test func acceptedPair() throws {
        let scratch = PlaygroundSession()
        let tutorial = WorkspaceTutorial()
        tutorial.move(forward: true)
        scratch.bench.recipe.name = "Keep this"
        _ = scratch.follow(.pair, tutorial: tutorial)
        #expect(tutorial.canResume)
        scratch.bench.pending = nil
        scratch.bench.replace(with: try #require(tutorial.lesson?.pair))
        #expect(tutorial.canResume)
        scratch.bench.recipe.name = "Keep this too"
        _ = scratch.follow(.pair, tutorial: tutorial)
        scratch.bench.replace(with: try #require(scratch.bench.pending))
        #expect(!tutorial.invited && scratch.bench.recipe == tutorial.lesson?.pair)
    }

    /// A transferred prompt remains valuable even after its source conversation has been cleared.
    @Test func protectTransferredComparison() throws {
        let scratch = PlaygroundSession()
        let tutorial = WorkspaceTutorial()
        scratch.draft.prompt = "Only copy of an unsaved prompt"
        let transfer = BenchRecipe.from(scratch.draft)
        scratch.bench.propose(transfer)
        scratch.clearConversation()
        #expect(scratch.bench.recipe == transfer)
        _ = scratch.follow(.pair, tutorial: tutorial)
        #expect(scratch.bench.recipe == transfer)
        #expect(scratch.bench.pending == tutorial.lesson?.pair)
        #expect(tutorial.invited)
    }

    /// A saved report has its own screen. Tool directions must not conflate it with the trace index.
    @Test func reportLocation() {
        #expect(TutorialTool.current(.run(UUID()), mode: .single) == nil)
        #expect(TutorialTool.current(.overview, mode: .versions) == nil)
    }

    /// The tool index remains functional if the asset is missing or does not match the explanation.
    @Test func unavailableRecording() throws {
        let tutorial = WorkspaceTutorial(recording: nil)
        tutorial.open()
        #expect(!tutorial.invited && tutorial.presenting && tutorial.section == .tools)
        let scratch = PlaygroundSession()
        #expect(!tutorial.shouldTeach(scratch.debugger))
        #expect(scratch.follow(.pair, tutorial: tutorial) == nil)
        #expect(scratch.follow(.tool(.compare), tutorial: tutorial) == .playground)
        let empty = DebugReport(plan: try #require(scratch.debugger.report).plan)
        #expect(RefundLesson(empty) == nil)
    }

    /// Review is a comparison option only. Never send someone looking for it in Input debugger.
    @Test func missingAnswerDirections() {
        var draft = DebuggerDraft.empty
        draft.recipe.examples[0].input = "What is the total?"
        let problem = DebuggerPreview(draft).problem
        #expect(problem?.contains("expected answer") == true)
        #expect(problem?.contains("Review") == false)
        draft.recipe.examples[0].expected = "$12.40"
        draft.recipe.examples.append(.init(input: "What did you pay?"))
        #expect(DebuggerPreview(draft).problem?.contains("Review") == false)
    }
}
