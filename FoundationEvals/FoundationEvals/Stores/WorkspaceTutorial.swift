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
              let pair = try? report.reproduction() else { return nil }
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
enum TutorialTool: CaseIterable, Identifiable {
    case prompt, compare, debug, suite, discover, intents, review, batch, traces
    var id: Self { self }

    /// Prioritize the user's current screen when they ask for directions.
    static func current(_ selection: SidebarSelection, mode: PlaygroundSession.Mode) -> Self? {
        switch selection {
        case .overview: nil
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
        case .run: nil
        }
    }

    var destination: SidebarSelection {
        switch self {
        case .prompt, .compare, .debug: .playground
        case .suite: .suite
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

/// The only preference is a step name or a dismissal. The walkthrough has no access to project files.
@Observable @MainActor
final class WorkspaceTutorial {
    enum Section { case walkthrough, tools }
    enum Step: String, CaseIterable { case original, change, repair, verify }
    enum Destination: Equatable { case report, blank, pair, tool(TutorialTool) }

    static let preference = "Intents.refundTutorial.v1"
    private static let dismissed = "closed"
    private let defaults: UserDefaults?
    let lesson: RefundLesson?
    private(set) var step: Step
    private(set) var invited: Bool
    var section = Section.walkthrough
    var presenting = false
    private(set) var pending: Destination?
    private(set) var direction: TutorialTool?

    /// Production supplies its launch defaults. Previews and model tests are ephemeral unless explicitly isolated.
    init(defaults: UserDefaults? = nil, recording: DebugReport? = try? .recordedExample()) {
        self.defaults = defaults
        lesson = recording.flatMap(RefundLesson.init)
        let saved = defaults?.string(forKey: Self.preference)
        step = saved.flatMap(Step.init(rawValue:)) ?? .original
        invited = lesson != nil && saved != Self.dismissed
    }

    var position: Int { Step.allCases.prefix { $0 != step }.count + 1 }
    var canResume: Bool { invited && step != .original }

    /// Only replace an untouched copy of the sample. A transfer, error, live result or edit always wins.
    func shouldTeach(_ session: DebuggerSession) -> Bool {
        invited && session.recorded && !session.prefersReport && !session.editing && !session.busy && !session.needsConfirmation
            && session.pending == nil && session.issue == nil && session.comparison == nil
    }

    /// A replay after dismissal never opts the user back into automatic help.
    func open(_ section: Section = .walkthrough) {
        guard !presenting, pending == nil else { return }
        self.section = lesson == nil ? .tools : section
        presenting = true
    }

    /// Back and forward are bounded. The last step leaves the choice of destination to the user.
    func move(forward: Bool) {
        let index = position - 1 + (forward ? 1 : -1)
        guard Step.allCases.indices.contains(index) else { return }
        step = Step.allCases[index]
        if invited { defaults?.set(step.rawValue, forKey: Self.preference) }
    }

    /// Hide the first-run invitation, keeping manual replay available from Help and the sidebar.
    func finish() {
        invited = false
        step = .original
        direction = nil
        defaults?.set(Self.dismissed, forKey: Self.preference)
    }

    /// Pin the directions only for a tool requested in Help. Following normal sidebar links opts out.
    func guide(to tool: TutorialTool?) {
        direction = tool
    }

    /// Discard the hint when leaving its destination.
    func arrived(at tool: TutorialTool?) {
        if direction != tool { direction = nil }
    }

    /// Wait for the sheet to close before another screen presents a replacement confirmation.
    func request(_ destination: Destination) {
        guard presenting else { return }
        pending = destination
        presenting = false
    }

    /// Dismissal without choosing an action returns to the same workspace and the same drafts.
    func takeRequest() -> Destination? {
        defer { pending = nil }
        return pending
    }
}

extension PlaygroundSession {
    var canLeaveForTutorialAction: Bool {
        !isRunning && !importing && !bench.busy && !debugger.busy && bench.pending == nil && debugger.pending == nil
    }

    /// Route only after an explicit choice. Loading a sample uses the ordinary replacement gates.
    func follow(_ destination: WorkspaceTutorial.Destination, tutorial: WorkspaceTutorial) -> SidebarSelection? {
        guard canLeaveForTutorialAction else { return nil }
        switch destination {
        case .tool(let tool):
            if let target = tool.mode { mode = target }
            if tool == .debug { debugger.prefersReport = true }
            tutorial.guide(to: tool)
            return tool.destination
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
