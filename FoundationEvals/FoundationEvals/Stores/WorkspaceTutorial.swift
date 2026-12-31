import Foundation
import Observation

/// Only the bundled, checked run can supply the tutorial. A live investigation is never a lesson.
struct RefundLesson {
    let report: DebugReport
    let original: DebugCell
    let changed: DebugCell
    let separate: DebugCell
    let edit: DebugReduction
    let instruction: String
    let pair: BenchRecipe
    let comparison: BenchReport

    /// Keep the explanation and buttons honest if the recording changes in a future release.
    init?(_ report: DebugReport) {
        guard report.outcome == .verified, report.plan.recipe.check == .exact,
              let original = report.grid.first, original.verdict(.a) == .passed,
              let edit = report.reduction, !edit.grouped, edit.remaining == 1,
              let changed = report.reduced, changed.input == "R" + original.input,
              changed.expected == original.expected, changed.verdict(.a) == .failed,
              changed.original.first?.reply == String(original.expected.dropFirst()),
              original.expected.first == "$", changed.verdict(.b) == .passed,
              let separate = report.verification.first(where: { $0.verdict(.a) == .failed }),
              separate.verdict(.b) == .passed, let patch = report.patch,
              let pair = try? report.reproduction(),
              let recipe = try? report.plan.regression(patch: patch, reduced: changed.input) else { return nil }
        // Use the complete recording's coordinates. The two-input export excludes verification rows.
        var comparison = BenchReport(recipe: recipe)
        for cell in report.cells {
            guard recipe.examples.indices.contains(cell.id), recipe.examples[cell.id].input == cell.input,
                  recipe.examples[cell.id].expected == cell.expected else { return nil }
            for trial in cell.original + cell.patched { comparison.append(trial) }
        }
        guard comparison.complete else { return nil }
        self.comparison = comparison
        self.report = report
        self.original = original
        self.changed = changed
        self.separate = separate
        self.edit = edit
        self.instruction = patch.instruction
        self.pair = pair
    }
}

/// The task picker navigates to existing tools without replacing their contents.
enum TutorialTool: String, CaseIterable, Identifiable {
    case prompt = "Single prompt"
    case compare = "Compare prompts"
    case debug = "Input debugger"
    case discover = "Project discovery"
    case overview = "Projects and suites"
    case suite = "Cases, setup and runs"
    case results = "Saved reports"
    case traces = "Traces"
    case review = "Review outputs"
    case batch = "Batch runs"
    case intents = "App Intents"
    case settings = "Settings"
    var id: Self { self }

    /// Prioritize the user's current screen when they ask for directions.
    static func current(_ selection: SidebarSelection, mode: PlaygroundSession.Mode) -> Self {
        switch selection {
        case .overview: .overview
        case .playground:
            switch mode {
            case .single: .prompt
            case .versions: .compare
            case .debugger: .debug
            }
        case .suite: .suite
        case .discovery: .discover
        case .appIntentTesting: .intents
        case .evaluations: .review
        case .batchRuns: .batch
        case .traces: .traces
        case .run: .results
        }
    }

    /// Only the in-memory report that opened the library may be reopened. Never guess a run.
    func destination(from source: SidebarSelection) -> SidebarSelection {
        switch self {
        case .prompt, .compare, .debug: .playground
        case .suite: .suite
        case .overview: .overview
        case .results:
            if case .run = source { source } else { .suite }
        case .settings: source
        case .discover: .discovery
        case .intents: .appIntentTesting
        case .review: .evaluations
        case .batch: .batchRuns
        case .traces: .traces
        }
    }

    var mode: PlaygroundSession.Mode? {
        switch self {
        case .prompt: .single
        case .compare: .versions
        case .debug: .debugger
        default: nil
        }
    }
}

/// A bookmark never contains a prompt, project, run identifier or evidence of a successful action.
struct TutorialBookmark: Equatable {
    let guide: TutorialGuide
    let index: Int
    var step: TutorialStep { guide.steps[index] }

    /// Validate both the stored ID and offset against the installed catalog.
    init?(_ guide: TutorialGuide, index: Int) {
        guard guide.steps.indices.contains(index) else { return nil }
        self.guide = guide
        self.index = index
    }
}

/// The recording and the user's current how-to guide have independent progress.
@Observable @MainActor
final class WorkspaceTutorial {
    enum Step: String, CaseIterable { case original, change, repair, verify }
    enum Destination: Equatable { case walkthrough, tools, report, blank, pair, start(TutorialGuide), resume, returnToWork }

    static let preference = "Intents.refundTutorial.v1"
    private static let dismissed = "closed"
    private let defaults: UserDefaults?
    let lesson: RefundLesson?
    private(set) var step: Step
    private(set) var invited: Bool
    private(set) var walking = false
    private(set) var showingTools = false
    private(set) var toolOrigin: TutorialTool?
    var blocked = false
    private(set) var pending: Destination?
    private static let bookmarkKey = "Intents.featureTutorial.v1"
    private(set) var bookmark: TutorialBookmark?
    private var guiding = false
    private var practiceSuiteID: UUID?
    private(set) var origin: SidebarSelection?
    var active: TutorialBookmark? { guiding ? bookmark : nil }
    private(set) var invitationHidden: Bool
    var showInvitation: Bool { !guiding && !invitationHidden }

    /// Dismissing the card leaves both kinds of progress available through Help.
    func hideInvitation() {
        invitationHidden = true
        defaults?.set(true, forKey: "Intents.hideTutorialInvitation")
    }

    /// Production supplies its launch defaults. Previews and model tests are ephemeral unless explicitly isolated.
    init(defaults: UserDefaults? = nil, recording: DebugReport? = try? .recordedExample()) {
        self.defaults = defaults
        lesson = recording.flatMap(RefundLesson.init)
        let saved = defaults?.string(forKey: Self.preference)
        step = saved.flatMap(Step.init(rawValue:)) ?? .original
        invited = lesson != nil && saved != Self.dismissed
        invitationHidden = saved == Self.dismissed || defaults?.bool(forKey: "Intents.hideTutorialInvitation") == true
        if let entry = defaults?.dictionary(forKey: Self.bookmarkKey) as? [String: Int],
           entry.count == 1, let (id, index) = entry.first,
           let guide = TutorialGuide.all.first(where: { $0.id == id }) {
            bookmark = TutorialBookmark(guide, index: index)
        }
    }

    var position: Int { Step.allCases.prefix { $0 != step }.count + 1 }
    var canResume: Bool { invited && step != .original }

    /// Queue entry for the owning window. Navigation stays in the workspace, including the fallback.
    func open(_ destination: Destination = .walkthrough) {
        guard pending == nil else { return }
        pending = destination == .walkthrough && lesson == nil ? .tools : destination
    }

    /// Consume each navigation intent once, even when the workspace cannot accept the handoff.
    func takeRequest() -> Destination? {
        defer { pending = nil }
        return pending
    }

    /// Display guidance alongside the selected tool without touching the user's Playground session.
    fileprivate func begin() {
        walking = lesson != nil
    }

    /// The index is an ordinary workspace page. Keep the starting tool first in the list.
    fileprivate func showTools(from tool: TutorialTool, selection: SidebarSelection) {
        origin = selection
        toolOrigin = tool
        showingTools = true
    }

    /// Retain the step for resumption but never carry an active guide to another project.
    func pause() {
        walking = false
        guiding = false
        origin = nil
        showingTools = false
        toolOrigin = nil
        pending = nil
        blocked = false
    }

    /// Keep only workspace-wide project instructions across a switch. Clear all transient return routes.
    func changedProject() {
        practiceSuiteID = nil
        let managingProjects = active?.guide.id == "projects"
        pause()
        guiding = managingProjects
    }

    /// Sidebar navigation ends the active exercise without marking it complete.
    func navigated(to selection: SidebarSelection) {
        if (walking && selection != .playground) || (showingTools && selection != .overview) { pause() }
        blocked = false
    }

    var mode: PlaygroundSession.Mode {
        step == .original || step == .change ? .debugger : .versions
    }

    /// The same debugger toggle controls the real selected cell and the tutorial progress.
    var selectedInput: Int? {
        get { step == .original ? lesson?.original.id : lesson?.changed.id }
        set {
            guard walking, mode == .debugger, let lesson else { return }
            if newValue == lesson.original.id { advance(to: .original) }
            if newValue == lesson.changed.id { advance(to: .change) }
        }
    }

    /// Moving between the two recorded messages keeps both original attempts available.
    var selectedExample: Int {
        get { step == .verify ? lesson?.separate.id ?? 0 : lesson?.changed.id ?? 0 }
        set {
            guard walking, mode == .versions, let lesson else { return }
            if newValue == lesson.changed.id { advance(to: .repair) }
            if newValue == lesson.separate.id { advance(to: .verify) }
        }
    }

    /// Use the ordinary Playground picker. A different task leaves the recording behind.
    func selectMode(_ target: PlaygroundSession.Mode, in session: PlaygroundSession) {
        guard walking else { session.mode = target; return }
        guard target != mode else { return }
        switch target {
        case .debugger: advance(to: .change)
        case .versions where step == .change: advance(to: .repair)
        default:
            pause()
            session.mode = target
        }
    }

    /// A manual replay after dismissal never opts someone back into automatic invitations.
    private func advance(to target: Step) {
        step = target
        if invited { defaults?.set(step.rawValue, forKey: Self.preference) }
    }

    /// Hide the first-run invitation, keeping manual replay available from Help and the sidebar.
    func finish() {
        pause()
        hideInvitation()
        invited = false
        step = .original
        defaults?.set(Self.dismissed, forKey: Self.preference)
    }

    /// Persist one explicit checkpoint. Going backwards never reverses actions in an editor.
    func show(_ guide: TutorialGuide, at index: Int = 0) {
        guard let next = TutorialBookmark(guide, index: index) else { return }
        if guide != .firstTest || index < 3 { practiceSuiteID = nil }
        bookmark = next
        guiding = true
        defaults?.set([guide.id: index], forKey: Self.bookmarkKey)
    }

    /// Keep the active exercise synchronized with the saved report without assuming a verdict.
    func openedReport(for suiteID: UUID) {
        if active?.guide == .firstTest && active?.index == 3 && practiceSuiteID == suiteID {
            show(.firstTest, at: 4)
        }
    }

    /// Keep the saved place for Pause and forget it after Done.
    func closeGuide(completed: Bool) {
        guiding = false
        if completed {
            if bookmark?.guide == .firstTest { hideInvitation() }
            bookmark = nil
            defaults?.removeObject(forKey: Self.bookmarkKey)
        }
    }

    /// A fresh response for the current draft makes the save step relevant.
    func receivedReply() {
        if let active, active.guide == .firstTest, active.index <= 1 { show(.firstTest, at: 2) }
    }

    /// Track only this accepted save in memory. Opening an unrelated report cannot advance the exercise.
    func savedTest(in suiteID: UUID) {
        guard let active, active.guide == .firstTest, active.index <= 2 else { return }
        practiceSuiteID = suiteID
        show(.firstTest, at: 3)
    }
}

extension PlaygroundSession {
    var canLeaveForTutorialAction: Bool {
        !isRunning && !importing && !bench.busy && !debugger.busy && bench.pending == nil && debugger.pending == nil
    }

    /// Route only after an explicit choice. Loading a sample uses the ordinary replacement gates.
    func follow(_ destination: WorkspaceTutorial.Destination, tutorial: WorkspaceTutorial,
                from selection: SidebarSelection = .overview, discovery: ProjectDiscovery? = nil) -> SidebarSelection? {
        guard discovery?.scanning != true, canLeaveForTutorialAction else {
            tutorial.blocked = true
            return nil
        }
        let source = tutorial.origin ?? selection
        let origin = TutorialTool.current(source, mode: tutorial.walking ? tutorial.mode : mode)
        tutorial.pause()
        switch destination {
        case .walkthrough:
            guard tutorial.lesson != nil else { return nil }
            tutorial.begin()
        case .tools:
            tutorial.showTools(from: origin, selection: source)
            return .overview
        case .returnToWork:
            return source
        case .resume:
            guard let saved = tutorial.bookmark else { return source }
            tutorial.show(saved.guide, at: saved.index)
            if saved.guide == .firstTest && saved.index >= 3 { return source }
            if let target = saved.guide.tool.mode { mode = target }
            return saved.guide.tool.destination(from: source)
        case .start(let guide):
            if let target = guide.tool.mode { mode = target }
            tutorial.show(guide)
            return guide.tool.destination(from: source)
        case .report:
            debugger.propose(.example, onAccepted: tutorial.finish)
            mode = .debugger
        case .blank:
            debugger.propose(.draft(.empty), onAccepted: tutorial.finish)
            mode = .debugger
        case .pair:
            guard let lesson = tutorial.lesson else { return nil }
            bench.propose(lesson.pair, onAccepted: tutorial.finish)
            mode = .versions
        }
        return .playground
    }
}
