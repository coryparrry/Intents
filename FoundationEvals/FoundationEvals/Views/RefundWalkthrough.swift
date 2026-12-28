import SwiftUI

/// The same four recorded observations can be explored in Help or in a pristine Input debugger.
struct RefundWalkthrough: View {
    let tutorial: WorkspaceTutorial
    let lesson: RefundLesson
    let canNavigate: Bool
    let choose: (WorkspaceTutorial.Destination) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var cell: DebugCell {
        switch tutorial.step {
        case .original: lesson.original
        case .change, .repair: lesson.changed
        case .verify: lesson.separate
        }
    }

    private var title: String {
        switch tutorial.step {
        case .original: "Start with an answer you know"
        case .change: "One letter changed the reply"
        case .repair: "Keep the input. Change the instructions."
        case .verify: "Does the fix work on a new message?"
        }
    }

    private var explanation: String {
        switch tutorial.step {
        case .original:
            "The refund amount needs its dollar sign. An Exact check compares the whole reply with your expected answer."
        case .change:
            "The reply lost its dollar sign. Input debugger shortened an email subject from \(lesson.edit.initial) characters to one that still caused the same miss twice."
        case .repair:
            "Compare the same message before and after one extra instruction. Both attempts now match the expected answer."
        case .verify:
            "Intents held back \(lesson.report.verification.count) messages while choosing the fix. Here’s one of them. The new instructions passed all \(lesson.report.cells.count) inputs twice in this recording."
        }
    }

    private var actionTitle: String {
        switch tutorial.step {
        case .original: lesson.edit.toggleTitle
        case .change: "Try a clearer instruction"
        case .repair: "Check a new message"
        case .verify: "Try my own prompt"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Label("Recorded example", systemImage: "play.rectangle")
                Text("No model needed").foregroundStyle(.secondary)
                Spacer()
                Button(tutorial.step == .verify ? "Open full report" : "Skip to report") { choose(.report) }
                    .buttonStyle(.link).disabled(!canNavigate)
            }.font(.callout)
            progress
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Text(explanation).fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(WorkspaceStyle.secondaryText)
            }
            VStack(alignment: .leading, spacing: 8) {
                switch tutorial.step {
                case .original:
                    detail("Instructions", lesson.report.plan.original.instructions)
                case .change:
                    detail("Instructions · unchanged", lesson.report.plan.original.instructions)
                case .repair:
                    detail("Added to the instructions", lesson.instruction)
                case .verify:
                    Text("Separate check · a message kept out of the search").font(.headline)
                }
                if tutorial.step != .verify {
                    Text(tutorial.step == .original ? "Original input" : "Input with one extra letter").font(.headline)
                }
                if tutorial.step == .change || tutorial.step == .repair {
                    InputDiffText(reduction: lesson.edit, input: cell.input)
                } else {
                    Text(verbatim: cell.input).font(.body.monospaced())
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true).padding(12).workspaceInset()
                }
                HStack(alignment: .top, spacing: 16) {
                    answer("Expected", cell.expected)
                    Divider()
                    answer(showBoth ? "A · Original" : "Recorded reply", cell.original.first?.reply, cell.verdict(.a))
                    if showBoth {
                        Divider()
                        answer("B · With fix", cell.patched.first?.reply, cell.verdict(.b))
                    }
                }
                .fixedSize(horizontal: false, vertical: true).padding(.top, 6)
            }.textSelection(.enabled)
            Divider()
            controls
        }
        .padding(20).workspaceSurface()
        .animation(reduceMotion ? nil : WorkspaceStyle.stateMotion, value: tutorial.step)
    }

    private var showBoth: Bool { tutorial.step == .repair || tutorial.step == .verify }

    private var progress: some View {
        HStack(spacing: 6) {
            ForEach(Array(WorkspaceTutorial.Step.allCases.enumerated()), id: \.offset) { index, step in
                HStack(spacing: 6) {
                    WorkspaceStepNumber(number: index + 1, isDone: index + 1 < tutorial.position, isCurrent: step == tutorial.step)
                    Text(step.label).font(.callout.weight(step == tutorial.step ? .semibold : .regular))
                        .foregroundStyle(step == tutorial.step ? .primary : .secondary)
                    if step != .verify {
                        Rectangle().fill(.separator).frame(maxWidth: .infinity, minHeight: 1, maxHeight: 1)
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(tutorial.position) of \(WorkspaceTutorial.Step.allCases.count), \(tutorial.step.label)")
    }

    /// Show instructions literally, including punctuation.
    private func detail(_ label: String, _ content: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.headline)
            Text(verbatim: content).fixedSize(horizontal: false, vertical: true)
        }.padding(.bottom, 4)
    }

    /// A visible, spoken verdict accompanies each color. Expected text has no score.
    private func answer(_ label: String, _ value: String?, _ verdict: DebugCell.Verdict? = nil) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(.callout).foregroundStyle(.secondary)
            Text(verbatim: value ?? "—").font(.title2.monospaced().weight(.medium))
            if let verdict { ResultStamp(verdict: verdict) }
        }.frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 10) {
            if tutorial.step == .verify {
                Text("Try your own input in the debugger, or open both versions in Compare prompts. You decide when to run them.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 12) {
                if tutorial.step != .original {
                    Button("Back", systemImage: "chevron.left") { tutorial.move(forward: false) }
                        .help(tutorial.step == .change ? "Remove the added letter" : "Previous step")
                }
                Spacer()
                if tutorial.step == .verify {
                    Button("Compare A and B") { choose(.pair) }.disabled(!canNavigate)
                } else {
                    Button("Use my own prompt") { choose(.blank) }.buttonStyle(.link).disabled(!canNavigate)
                }
                Button(actionTitle, systemImage: "arrow.right") {
                    if tutorial.step == .verify { choose(.blank) } else { tutorial.move(forward: true) }
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .disabled(tutorial.step == .verify && !canNavigate)
            }
        }
    }
}

private extension WorkspaceTutorial.Step {
    var label: String {
        switch self {
        case .original: "Original"
        case .change: "Edit input"
        case .repair: "Fix prompt"
        case .verify: "Verify"
        }
    }
}
