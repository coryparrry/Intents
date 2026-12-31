import CoreGraphics
import Foundation
import Testing
@testable import FoundationEvals

/// Exercise the same transitions as the walkthrough without creating any windows or model requests.
@MainActor
struct TutorialTests {
    /// Direct navigation shows the debugger. An explicit invitation selects Playground and preserves drafts.
    @Test func workspaceEntry() throws {
        let tutorial = WorkspaceTutorial()
        let session = PlaygroundSession()
        session.draft.prompt = "Keep this"
        session.bench.recipe.name = "My experiment"
        session.debugger.draft.recipe.a.instructions = "My instructions"
        let prior = session.debugger.selected
        #expect(!tutorial.walking && tutorial.cursorTarget == nil)
        tutorial.open()
        let request = try #require(tutorial.takeRequest())
        #expect(request == .walkthrough && tutorial.takeRequest() == nil)
        #expect(session.follow(request, tutorial: tutorial) == .playground)
        #expect(tutorial.walking && tutorial.mode == .debugger && tutorial.selectedInput == 0)
        let lesson = try #require(tutorial.lesson)
        #expect(tutorial.cursorTarget == .edit)
        tutorial.selectedInput = lesson.changed.id
        #expect(tutorial.step == .change && tutorial.cursorTarget == .compare)
        tutorial.selectMode(.versions, in: session)
        #expect(tutorial.step == .repair && tutorial.mode == .versions && tutorial.cursorTarget == .postage)
        tutorial.selectedExample = lesson.separate.id
        #expect(tutorial.step == .verify && tutorial.cursorTarget == .done)
        tutorial.selectedExample = lesson.changed.id
        #expect(tutorial.step == .repair && tutorial.cursorTarget == .postage)
        tutorial.selectMode(.debugger, in: session)
        #expect(tutorial.step == .change && tutorial.cursorTarget == .compare)
        tutorial.selectedInput = 0
        #expect(tutorial.step == .original)
        tutorial.selectedInput = lesson.separate.id
        #expect(tutorial.step == .original)
        tutorial.navigated(to: .overview)
        #expect(!tutorial.walking && tutorial.cursorTarget == nil)
        #expect(session.draft.prompt == "Keep this" && session.mode == .single)
        #expect(session.bench.recipe.name == "My experiment" && session.debugger.selected == prior)
        #expect(session.debugger.draft.recipe.a.instructions == "My instructions")
        #expect(!session.debugger.busy && !session.isRunning && !session.bench.busy)
    }

    /// Follow the selected segment when the control moves, changes size or uses right-to-left layout.
    @Test func pointerGeometry() {
        for bounds in [CGRect(x: 170, y: 35, width: 402, height: 26), CGRect(x: 7, y: 89, width: 171, height: 22)] {
            for mirrored in [false, true] {
                let compare = TutorialTarget.compare.frame(in: bounds, rightToLeft: mirrored)
                #expect(compare.midX == bounds.midX && compare.width == bounds.width / 3)
                let postage = TutorialTarget.postage.frame(in: bounds, rightToLeft: mirrored)
                #expect(postage.width == bounds.width / 2)
                #expect(postage.minX == (mirrored ? bounds.minX : bounds.midX))
                for action in [TutorialTarget.edit, .compare, .postage, .done] {
                    let frame = action.frame(in: bounds, rightToLeft: mirrored)
                    if action == .edit || action == .done { #expect(frame == bounds) }
                    let tip = action.tip(in: frame, rightToLeft: mirrored)
                    #expect(frame.contains(tip))
                    #expect(mirrored ? tip.x < frame.midX : tip.x > frame.midX)
                }
            }
        }
    }

    /// Verify every displayed pair against the full report, including the held-out message absent from the export.
    @Test func comparisonRows() throws {
        let lesson = try #require(WorkspaceTutorial().lesson)
        let rows = BenchResults.rows(in: lesson.comparison, matching: .all)
        #expect(lesson.comparison.complete && rows.count == lesson.report.cells.count * 2)
        for cell in [lesson.changed, lesson.separate] {
            let example = lesson.comparison.recipe.examples[cell.id]
            #expect(example.input == cell.input && example.expected == cell.expected)
            let matching = rows.filter { $0.index == cell.id }
            #expect(matching.map { $0.repetition } == [1, 2])
            #expect(matching.compactMap { $0.a } == cell.original)
            #expect(matching.compactMap { $0.b } == cell.patched)
            #expect(matching.allSatisfy { $0.change == .fixed })
        }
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
        let session = PlaygroundSession()
        let lesson = try #require(welcome.lesson)
        _ = session.follow(.walkthrough, tutorial: welcome)
        welcome.selectedInput = lesson.changed.id
        welcome.selectMode(.versions, in: session)
        welcome.pause()
        #expect(welcome.cursorTarget == nil)
        let resumed = WorkspaceTutorial(defaults: defaults)
        #expect(!resumed.walking && resumed.canResume && resumed.step == .repair && resumed.position == 3)
        #expect(defaults.string(forKey: WorkspaceTutorial.preference) == "repair")
        _ = session.follow(.walkthrough, tutorial: resumed)
        #expect(resumed.cursorTarget == .postage)
        #expect(resumed.mode == .versions && resumed.selectedExample == lesson.changed.id)
        resumed.selectedExample = lesson.separate.id
        #expect(resumed.step == .verify && resumed.position == 4)
        resumed.finish()
        #expect(resumed.cursorTarget == nil)
        let replay = WorkspaceTutorial(defaults: defaults)
        #expect(!replay.invited && replay.step == .original)
        #expect(resumed.showInvitation && replay.showInvitation)
        _ = session.follow(.walkthrough, tutorial: replay)
        replay.selectedInput = lesson.changed.id
        #expect(replay.walking && replay.step == .change)
        #expect(!WorkspaceTutorial(defaults: defaults).invited)
        defaults.set("obsolete-progress", forKey: WorkspaceTutorial.preference)
        #expect(WorkspaceTutorial(defaults: defaults).step == .original)
    }

    /// Pending replacement and project changes take priority over tutorial navigation.
    @Test func firstVisit() throws {
        let tutorial = WorkspaceTutorial()
        let scratch = PlaygroundSession()
        let debugger = scratch.debugger
        debugger.draft.recipe.a.instructions = "Keep this draft"
        debugger.propose(.example)
        #expect(scratch.follow(.walkthrough, tutorial: tutorial) == nil)
        #expect(tutorial.blocked && !tutorial.walking && debugger.pending == .example)
        #expect(scratch.follow(.blank, tutorial: tutorial) == nil)
        debugger.pending = nil
        #expect(scratch.follow(.walkthrough, tutorial: tutorial) == .playground)
        #expect(!tutorial.blocked && tutorial.walking)
        tutorial.selectedInput = try #require(tutorial.lesson).changed.id
        tutorial.open(.blank)
        tutorial.pause()
        scratch.clear()
        #expect(tutorial.takeRequest() == nil && !tutorial.walking && tutorial.canResume)
        #expect(scratch.debugger.recorded && !scratch.debugger.editing)
    }

    /// Entering from Help must not start a lesson over a search or cancel a running model task.
    @Test func busyDebuggerKeepsItsSearch() async throws {
        let tutorial = WorkspaceTutorial()
        let session = PlaygroundSession()
        session.mode = .debugger
        session.debugger.run { _, _, _ in "synthetic" }
        let search = try #require(session.debugger.task)
        #expect(session.follow(.walkthrough, tutorial: tutorial, from: .playground) == nil)
        #expect(tutorial.blocked && !tutorial.walking)
        #expect(session.debugger.searching && !search.isCancelled)
        session.debugger.stop()
        await search.value
        #expect(session.follow(.walkthrough, tutorial: tutorial) == .playground)
        #expect(tutorial.walking && !tutorial.blocked)
    }

    /// Leaving the guide and opening a different tool do not rewrite any draft.
    @Test func dismissalAndDirections() throws {
        let tutorial = WorkspaceTutorial()
        let scratch = PlaygroundSession()
        scratch.draft.prompt = "My prompt"
        scratch.debugger.draft.recipe.a.instructions = "In progress"
        scratch.bench.recipe.name = "Current experiment"
        _ = scratch.follow(.walkthrough, tutorial: tutorial)
        tutorial.selectedInput = try #require(tutorial.lesson).changed.id
        tutorial.navigated(to: .suite)
        #expect(tutorial.canResume && !tutorial.walking)
        for guide in TutorialGuide.all {
            let tool = guide.tool
            #expect(scratch.follow(.tools, tutorial: tutorial, from: .suite) == .overview)
            #expect(tutorial.showingTools && tutorial.toolOrigin == .suite)
            tutorial.open(.start(guide))
            let route = try #require(tutorial.takeRequest())
            #expect(tutorial.takeRequest() == nil)
            let actual = try #require(scratch.follow(route, tutorial: tutorial))
            #expect(actual == tool.destination(from: .suite))
            #expect(tutorial.active?.guide == guide)
            tutorial.navigated(to: .suite)
            #expect(tutorial.active?.index == 0)
            tutorial.closeGuide(completed: false)
            #expect(tutorial.active == nil && tutorial.bookmark?.guide == guide)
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
        #expect(!tutorial.walking)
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
        _ = scratch.follow(.walkthrough, tutorial: tutorial)
        tutorial.selectedInput = try #require(tutorial.lesson).changed.id
        tutorial.selectMode(.versions, in: scratch)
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
        _ = scratch.follow(.walkthrough, tutorial: tutorial)
        tutorial.selectedInput = try #require(tutorial.lesson).changed.id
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
        #expect(TutorialTool.current(.run(UUID()), mode: .single) == .results)
        #expect(TutorialTool.current(.overview, mode: .versions) == .overview)
    }

    /// The tool index remains functional if the asset is missing or does not match the explanation.
    @Test func unavailableRecording() throws {
        let tutorial = WorkspaceTutorial(recording: nil)
        tutorial.open()
        #expect(!tutorial.invited && tutorial.takeRequest() == .tools)
        let scratch = PlaygroundSession()
        #expect(!tutorial.walking)
        #expect(scratch.follow(.pair, tutorial: tutorial) == nil)
        #expect(scratch.follow(.start(.firstTest), tutorial: tutorial) == .playground)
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

    /// The lesson must teach the same question and exact answer as the visible Try a prompt button.
    @Test func firstGuideTeachesStarter() throws {
        let lesson = TutorialGuide.firstTest.steps
        let sample = try #require(EvaluationStarterPack.firstCheck.makeSuite().cases.first)
        #expect(lesson[0].detail.contains("Ask the model"))
        #expect(lesson[0].detail.contains("Try a prompt"))
        #expect(lesson[0].check.contains(sample.prompt))
        #expect(lesson[0].check.contains("Next"))
        #expect(lesson[0].check.contains(sample.expected))
        #expect(lesson[2].detail.contains(sample.expected))
        #expect(lesson[4].detail.contains(sample.expected))
    }

    /// Guidance follows edits without advancing the bookmark or assuming that a custom question has a known answer.
    @Test func promptDirectionsFollowDraft() throws {
        let start = try #require(TutorialBookmark(.firstTest, index: 0))
        let run = try #require(TutorialBookmark(.firstTest, index: 1))
        let save = try #require(TutorialBookmark(.firstTest, index: 2))
        var draft = PlaygroundDraft()
        draft.prompt = "   "
        #expect(start.directions(for: draft, running: false).target == .prompt)
        #expect(run.directions(for: draft, running: false).target == .prompt)
        draft.prompt = TutorialGuide.starter.prompt
        #expect(start.directions(for: draft, running: false).detail.contains("Next"))
        #expect(run.directions(for: draft, running: false).target == .runPrompt)
        #expect(run.directions(for: draft, running: true).check.contains("Stop"))
        #expect(save.directions(for: draft, running: false).check.contains(TutorialGuide.starter.expected))
        draft.instructions = "Return the original city"
        #expect(!TutorialBookmark.isStarter(draft))
        draft.instructions = ""
        draft.prompt = "What is two plus two?"
        for bookmark in [start, run, save] {
            let task = bookmark.directions(for: draft, running: false)
            #expect(!(task.detail + task.check).contains(TutorialGuide.starter.expected))
        }
        draft.compare = true
        #expect(run.directions(for: draft, running: false).detail.contains("Compare"))
        #expect(run.directions(for: draft, running: false).target == nil)
        #expect(save.directions(for: draft, running: false).target == .saveTest)
    }

    /// A direct run from step one must keep the guide out of the disabled editor, beside Stop.
    @Test func busyPromptKeepsGuideControlsEnabled() throws {
        var draft = PlaygroundDraft()
        draft.prompt = String(repeating: "Long question ", count: 200)
        for index in 0...2 {
            let active = try #require(TutorialBookmark(.firstTest, index: index))
            let idle = active.directions(for: draft, running: false)
            let running = active.directions(for: draft, running: true)
            #expect(active.placement(for: idle, busy: false) == (index == 0 ? .prompt : .actions))
            #expect(running.target == .runPrompt)
            #expect(active.placement(for: running, busy: true) == .actions)
            #expect(active.placement(for: idle, busy: true) == .actions)
        }
    }

    /// Finishing an unrelated lesson leaves the first test available.
    @Test func unrelatedGuideDoesNotDismissInvitation() throws {
        let tutorial = WorkspaceTutorial()
        tutorial.show(try #require(TutorialGuide.all.first { $0.tool == .settings }))
        tutorial.closeGuide(completed: true)
        #expect(tutorial.showInvitation)
    }

    /// Each workspace is represented and the common control names remain discoverable.
    @Test func catalogCoverage() {
        let guides = TutorialGuide.all
        #expect(Set(guides.map(\.tool)) == Set(TutorialTool.allCases))
        #expect(Set(guides.map(\.id)).count == guides.count)
        #expect(Set(guides.map(\.title)).count == guides.count)
        for guide in guides {
            #expect(!guide.prerequisite.isEmpty && guide.steps.count >= 3)
            #expect(guide.matches("  "))
            for step in guide.steps {
                #expect(!step.action.isEmpty && !step.detail.isEmpty && !step.check.isEmpty)
            }
        }
        for (id, query) in ["direct": "direct ACTION", "discover": "swift preview",
                            "fields": "json pointer", "report": "edit case", "document": "PDF",
                            "siri": "Siri Studio", "traces": "expand spans", "dataset": "freeze current",
                            "judge-checks": "held-out judge", "privacy": "diagnostic report",
                            "release": "APPROVE baseline", "json": "copy @generable", "mcp": "Codex"] {
            #expect(guides.contains { $0.id == id && $0.matches(query) })
        }
        #expect(!guides.contains { $0.matches("SQZnotacontrol") })
        for id in ["conversation", "turns"] {
            #expect(guides.first { $0.id == id }?.steps.contains { $0.detail.contains("More options → Conversation setup") } == true)
        }
        #expect(guides.first { $0.id == "fields" }?.steps.contains { $0.detail.contains("More options → Field checks") } == true)
        #expect(guides.first { $0.id == "review" }?.steps.last?.target == .promote)
        #expect(guides.first { $0.id == "patterns" }?.steps.first?.target == .saveReview)
    }

    /// The index can return to today's report. Bookmarks cannot open a report from a different session.
    @Test func returnToReport() throws {
        let session = PlaygroundSession()
        let tutorial = WorkspaceTutorial()
        let report = SidebarSelection.run(UUID())
        let guide = try #require(TutorialGuide.all.first { $0.id == "report" })
        #expect(session.follow(.tools, tutorial: tutorial, from: report) == .overview)
        #expect(tutorial.toolOrigin == .results)
        #expect(session.follow(.returnToWork, tutorial: tutorial) == report)
        _ = session.follow(.tools, tutorial: tutorial, from: report)
        #expect(session.follow(.start(guide), tutorial: tutorial) == report)
        tutorial.pause()
        #expect(tutorial.origin == nil && tutorial.active == nil)
        #expect(session.follow(.resume, tutorial: tutorial) == .suite)
    }

    /// Progress is independent of the recording. Ignore unknown identifiers and invalid step offsets.
    @Test func guideBookmarks() throws {
        let domain = "Intents.GuideTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let session = PlaygroundSession()
        let tutorial = WorkspaceTutorial(defaults: defaults, recording: nil)
        #expect(tutorial.showInvitation && !tutorial.invited)
        #expect(session.follow(.start(.firstTest), tutorial: tutorial) == .playground)
        #expect(tutorial.active?.step.target == .prompt)
        tutorial.show(.firstTest, at: -1)
        #expect(tutorial.active?.index == 0)
        tutorial.show(.firstTest, at: 1)
        #expect(tutorial.active?.step.target == .runPrompt)
        tutorial.receivedReply()
        #expect(tutorial.active?.step.target == .saveTest)
        tutorial.closeGuide(completed: false)
        tutorial.savedTest(in: UUID())
        #expect(tutorial.active == nil && tutorial.bookmark?.index == 2)
        let resumed = WorkspaceTutorial(defaults: defaults)
        #expect(resumed.active == nil && resumed.bookmark?.index == 2)
        #expect(session.follow(.resume, tutorial: resumed) == .playground)
        let savedSuite = UUID()
        resumed.savedTest(in: savedSuite)
        resumed.navigated(to: .suite)
        #expect(resumed.active?.index == 3)
        resumed.openedReport(for: UUID())
        #expect(resumed.active?.index == 3)
        resumed.openedReport(for: savedSuite)
        resumed.show(.firstTest, at: 5)
        #expect(resumed.active?.index == 4)
        resumed.closeGuide(completed: true)
        #expect(resumed.bookmark == nil && !resumed.showInvitation)
        #expect(WorkspaceTutorial(defaults: defaults).bookmark == nil)
        for invalid in [["first-test": -1], ["first-test": Int.max], ["retired": 0], ["json": 0, "run": 1]] {
            defaults.set(invalid, forKey: "Intents.featureTutorial.v1")
            #expect(WorkspaceTutorial(defaults: defaults).bookmark == nil)
        }
    }

    /// Project management crosses projects by design. Other guide state must pause at this boundary.
    @Test func projectChange() throws {
        let tutorial = WorkspaceTutorial()
        let projects = try #require(TutorialGuide.all.first { $0.id == "projects" })
        tutorial.show(projects)
        tutorial.changedProject()
        #expect(tutorial.active?.guide == projects)
        tutorial.show(.firstTest)
        tutorial.changedProject()
        #expect(tutorial.active == nil && tutorial.bookmark?.guide == .firstTest)
    }

    /// Never steal focus from a pending replacement or turn the refund recording into a user draft.
    @Test func guideRespectsPendingWork() throws {
        let session = PlaygroundSession()
        let tutorial = WorkspaceTutorial()
        session.mode = .versions
        session.debugger.pending = .example
        #expect(session.follow(.start(.firstTest), tutorial: tutorial) == nil)
        #expect(session.mode == .versions && tutorial.active == nil && tutorial.blocked)
        session.debugger.pending = nil
        _ = session.follow(.start(.firstTest), tutorial: tutorial)
        _ = session.follow(.walkthrough, tutorial: tutorial)
        #expect(tutorial.walking && tutorial.active == nil)
        _ = session.follow(.resume, tutorial: tutorial)
        #expect(tutorial.active?.guide == .firstTest && !tutorial.walking)
    }

    /// Reproduce the workspace handoff while discovery owns an asynchronous scan.
    @Test func protectScan() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let discovery = ProjectDiscovery()
        let tutorial = WorkspaceTutorial()
        let session = PlaygroundSession()
        discovery.inspect(directory)
        defer { discovery.clear() }
        #expect(discovery.scanning)
        let route = session.follow(.tools, tutorial: tutorial, from: .discovery, discovery: discovery)
        #expect(route == nil)
        #expect(!tutorial.showingTools && tutorial.blocked)
        #expect(session.follow(.walkthrough, tutorial: tutorial, from: .discovery, discovery: discovery) == nil)
        #expect(discovery.scanning && discovery.selection == directory)
        discovery.clear()
        #expect(session.follow(.tools, tutorial: tutorial, from: .discovery, discovery: discovery) == .overview)
        #expect(tutorial.showingTools && !tutorial.blocked)
    }
}
