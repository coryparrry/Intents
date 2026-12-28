import SwiftUI

/// Help targets the frontmost workspace, including when its sidebar is collapsed.
struct TutorialCommands: Commands {
    @FocusedValue(WorkspaceTutorial.self) private var tutorial

    var body: some Commands {
        CommandGroup(after: .help) {
            Button("Intents Tutorial") { tutorial?.open() }
                .disabled(tutorial == nil || tutorial?.pending != nil)
            Button("Find a Tool") { tutorial?.open(.tools) }
                .disabled(tutorial == nil || tutorial?.pending != nil)
        }
    }
}

/// One invitation stays available until skipped or completed, even in projects with saved results.
struct TutorialInvitation: View {
    let tutorial: WorkspaceTutorial

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "book.pages").font(.title2).foregroundStyle(.tint)
                .frame(width: 40, height: 40)
                .background(Color.accentColor.opacity(0.10), in: .rect(cornerRadius: 10))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(tutorial.canResume ? "Continue your walkthrough" : "New to Intents?")
                    .font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Text(tutorial.canResume
                     ? "Step \(tutorial.position) of 4 · Pick up the recorded example where you left off."
                     : "Use Input debugger and Compare prompts to fix a missing dollar sign. No model needed.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button("Find a tool") { tutorial.open(.tools) }.buttonStyle(.link)
            }
            Spacer(minLength: 0)
            Button(tutorial.canResume ? "Resume tutorial" : "Start tutorial") { tutorial.open() }
                .buttonStyle(.borderedProminent).controlSize(.large).fixedSize()
            Button("Hide tutorial invitation", systemImage: "xmark") { tutorial.finish() }
                .labelStyle(.iconOnly).buttonStyle(.borderless)
                .help("Hide this introduction. Reopen the tutorial from the sidebar or Help.")
        }
        .padding(16).workspaceSurface()
    }
}

/// The tool index keeps the sidebar available and routes each choice through the workspace.
struct WorkspaceTutorialView: View {
    let tutorial: WorkspaceTutorial
    let canNavigate: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                WorkspacePageHeader("Find a tool") {
                    if tutorial.lesson != nil {
                        Button(tutorial.canResume ? "Resume tutorial" : "Start tutorial") { tutorial.open() }
                    }
                    Button("Back to overview") { tutorial.pause() }
                }
                directions
            }.workspacePage()
        }
        .navigationTitle("Find a tool")
    }

    private var directions: some View {
        VStack(alignment: .leading, spacing: 12) {
            if tutorial.lesson == nil {
                Label("The recorded walkthrough is unavailable. You can still open any tool.", systemImage: "info.circle")
            }
            Text("What do you want to do?").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
            Text("Playground is for experiments. A suite saves your instructions, inputs and checks so you can run them again.")
                .fixedSize(horizontal: false, vertical: true).foregroundStyle(.secondary)
            if let current = tutorial.toolOrigin {
                Text("Return to your tool").font(.headline)
                row(current).workspaceSurface()
                Text("Other tools").font(.headline)
            }
            VStack(spacing: 0) {
                let tools = TutorialTool.allCases.filter { $0 != tutorial.toolOrigin }
                ForEach(tools) { tool in
                    if tool != tools.first { Divider().padding(.leading, 48) }
                    row(tool)
                }
            }.workspaceSurface()
        }
    }

    /// Each direction names the actual destination and one action available there.
    private func row(_ tool: TutorialTool) -> some View {
        Button { tutorial.open(.tool(tool)) } label: {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: tool.symbol).frame(width: 22).font(.title3).foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 4) {
                    Text(tool.title).font(.headline)
                    Text(tool.instruction).foregroundStyle(WorkspaceStyle.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }
            .padding(14).contentShape(.rect)
        }
        .buttonStyle(WorkspaceRowButtonStyle()).disabled(!canNavigate)
        .accessibilityHint("Open \(tool.title)")
    }
}

/// Keep the requested instructions beside the real controls until the user leaves this tool.
struct TutorialDirection: View {
    let tool: TutorialTool
    let tutorial: WorkspaceTutorial
    let playground: PlaygroundSession

    private var next: String {
        switch tool {
        case .prompt where playground.isRunning:
            "Watch the reply below. Stop ends the current request and keeps any partial output."
        case .prompt where playground.snapshot == playground.draft && playground.responses.contains(where: { $0.sample != nil }):
            "Choose Turn into a test to keep this prompt. Enter a known answer to check future replies."
        case .compare where playground.bench.busy:
            "Wait for the results or choose Stop to end the comparison."
        case .compare where !playground.bench.editing:
            "Inspect each pair of replies. To save a version, open Use in project and choose Create suite from A or B."
        case .debug where playground.debugger.searching:
            "Follow the recorded attempts as the search runs. Stop keeps the partial results."
        case .debug where playground.debugger.editing:
            "Keep the answer fixed as you change the input. Add a separate check to verify a fix, then choose Find a failure."
        case .debug where !playground.debugger.recorded && playground.debugger.report?.phase == .finished:
            "Choose a tile to inspect both replies. Open Use results to see the available exports."
        case .debug where !playground.debugger.recorded:
            "The search stopped early. Inspect the completed attempts or choose Edit inputs to change the experiment."
        default: tool.instruction
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "book").foregroundStyle(.tint).accessibilityHidden(true)
            Text(next).font(.callout).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button("Find a tool") { tutorial.open(.tools) }.buttonStyle(.link).fixedSize()
            Button("Dismiss directions", systemImage: "xmark") { tutorial.guide(to: nil) }
                .labelStyle(.iconOnly).buttonStyle(.borderless).help("Dismiss directions")
        }
        .padding(.horizontal, WorkspaceStyle.pagePadding).padding(.vertical, 12)
        .background(Color.accentColor.opacity(0.07))
        .accessibilityElement(children: .contain)
    }
}

private extension TutorialTool {
    var title: String {
        switch self {
        case .prompt: "Try a prompt · Playground"
        case .compare: "Compare two versions · Compare prompts"
        case .debug: "Find which input broke a reply · Input debugger"
        case .suite: "Run saved tests · Current suite"
        case .discover: "Find prompts in Swift · Project discovery"
        case .intents: "Test Siri · App Intents"
        case .review: "Check individual answers · Review outputs"
        case .batch: "Evaluate a dataset · Batch runs"
        case .traces: "Inspect a saved run · Traces"
        }
    }

    var instruction: String {
        switch self {
        case .prompt:
            "In Single prompt, enter a message and choose Run prompt. Choose Turn into a test to keep it in a new suite."
        case .compare:
            "Edit A and B above the same examples. Preview each prompt, then run both. Use in project can save either version as a suite."
        case .debug:
            "Choose Start → My prompt. Enter an input and an expected answer, choose edits, then select Find a failure."
        case .suite:
            "A case pairs an input with the answer you want. Review the cases in this suite, then run them to save a result."
        case .discover:
            "Choose a local project or folder. Preview a match to bring a prompt into Playground."
        case .intents:
            "Choose Siri Studio, then select a built Mac app. The guided setup walks you through your first conversation."
        case .review:
            "In Samples, choose a saved reply, add your verdict and a note, then choose Save review."
        case .batch:
            "In Datasets, choose Freeze current suite or import JSONL examples to prepare a repeatable batch."
        case .traces:
            "Open a saved run for the current suite to see its steps, inputs and timings."
        }
    }

    var symbol: String {
        switch self {
        case .prompt: "text.bubble"
        case .compare: "rectangle.split.2x1"
        case .debug: "ant"
        case .suite: "doc.text"
        case .discover: ProjectDiscovery.symbol
        case .intents: "app.badge.checkmark"
        case .review: "checklist"
        case .batch: "square.stack.3d.down.right"
        case .traces: "point.3.connected.trianglepath.dotted"
        }
    }
}
