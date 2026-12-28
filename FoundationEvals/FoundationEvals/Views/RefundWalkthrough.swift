import SwiftUI

/// Instruction and progress live between the Playground picker and the controls they explain.
struct RefundWalkthrough: View {
    @Bindable var tutorial: WorkspaceTutorial
    let lesson: RefundLesson
    @State private var attempt = 1

    private var heading: String {
        switch tutorial.step {
        case .original: "Switch on Add “R” below"
        case .change: "Select Compare prompts above"
        case .repair: "Choose Postage to check a new message"
        case .verify: "The fix worked on a second message"
        }
    }

    private var explanation: String {
        switch tutorial.step {
        case .original:
            "The reply matches \(lesson.original.expected). Change one letter and watch the Exact check."
        case .change:
            "Both replies lost the dollar sign. Compare two instructions on this same input."
        case .repair:
            "B keeps the dollar sign. See if the same instruction works for a different refund."
        case .verify:
            "This email was kept out of the search. B returned \(lesson.separate.expected) twice. Try your own prompt or inspect the full recording."
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            guidance
            if tutorial.mode == .debugger {
                DebuggerResults(report: lesson.report, running: false, selected: $tutorial.selectedInput, guided: true)
            } else {
                comparison
            }
            if tutorial.step == .verify {
                HStack(spacing: 12) {
                    Button("Edit A and B") { tutorial.open(.pair) }
                    Spacer()
                    Button("Try my own prompt", systemImage: "pencil") { tutorial.open(.blank) }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
    }

    private var guidance: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 10) {
                Label("Recorded tutorial", systemImage: "book")
                    .font(.callout.weight(.medium)).foregroundStyle(.tint)
                Text("Step \(tutorial.position) of 4").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                ProgressView(value: Double(tutorial.position), total: 4)
                    .frame(maxWidth: 112).accessibilityHidden(true)
                Spacer()
                Button("Open full report") { tutorial.open(.report) }.buttonStyle(.link)
                if tutorial.step == .verify {
                    Button("Done") { tutorial.finish() }
                } else {
                    Button("Pause tutorial") { tutorial.pause() }
                }
            }
            Text(heading).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
            Text(explanation).foregroundStyle(WorkspaceStyle.secondaryText).fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .background(Color.accentColor.opacity(0.07), in: .rect(cornerRadius: 12))
    }

    private var comparison: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Picker("Message", selection: $tutorial.selectedExample) {
                    Text("Broken mug").tag(lesson.changed.id)
                    Text("Postage").tag(lesson.separate.id)
                }.pickerStyle(.segmented).fixedSize()
                Spacer()
                Picker("Attempt", selection: $attempt) {
                    Text("1").tag(1)
                    Text("2").tag(2)
                }.pickerStyle(.segmented).fixedSize()
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("B adds one instruction").font(.headline)
                Text(verbatim: lesson.instruction).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(12).workspaceInset()
            if let pair = BenchResults.rows(in: lesson.comparison, matching: .all).first(where: {
                $0.index == tutorial.selectedExample && $0.repetition == attempt
            }) {
                BenchPairRow(recipe: lesson.comparison.recipe, pair: pair,
                             title: tutorial.step == .verify ? "Held-out message" : "Changed input")
            }
        }
    }
}
