import AppKit
import SwiftUI

/// A single local prompt and its exact test contract, independent of the selected suite.
struct PromptCheckView: View {
    @Bindable var check: PromptCheck
    let store: EvaluationStore
    let busy: Bool
    let compare: (BenchRecipe) -> Void
    let debug: (BenchRecipe) -> Void
    @State private var saving: PromptCheckInput.Save?
    @State private var source: String?
    @State private var copied = false
    @State private var confirmingClear = false
    @State private var availability = BenchRunner.unavailableReason
    @Environment(\.scenePhase) private var phase
    @FocusState private var focus: Field?

    private enum Field { case prompt, instructions, answer }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Check a prompt").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                if check.input == PromptCheckInput() {
                    Button("Use an example", systemImage: "text.badge.plus") { check.fillExample(); focus = .prompt }
                } else {
                    Button("Clear check", systemImage: "xmark.circle") { confirmingClear = true }
                        .buttonStyle(.borderless).disabled(check.running)
                }
            }
            VStack(alignment: .leading, spacing: 12) {
                field("Prompt", "Paste the message you send to the model", $check.input.example.input, .prompt)
                field("Instructions", "Optional system instructions", $check.input.instructions, .instructions)
                field("Expected answer", "What should the whole reply say?", $check.input.example.expected, .answer)
            }
            .disabled(check.running)
            HStack(spacing: 10) {
                Button("Swift test", systemImage: "chevron.left.forwardslash.chevron.right") {
                    do { copied = false; source = try check.input.recipe.swiftTest(.a) }
                    catch { store.notice = error.localizedDescription }
                }.disabled(check.input.problem != nil || check.running)
                Button("Save as suite…") {
                    saving = .init(project: store.selectedProjectID, input: check.input)
                }.disabled(check.input.problem != nil || busy || check.running)
                Spacer(minLength: 4)
                if check.running {
                    ProgressView().controlSize(.small)
                    Button("Stop") { check.stop() }.keyboardShortcut(.cancelAction)
                } else {
                    Button("Run 3 checks", systemImage: "play.fill") {
                        availability = BenchRunner.unavailableReason
                        guard availability == nil else { return }
                        check.run()
                    }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(busy || check.input.problem != nil || availability != nil)
                }
            }
            if let availability {
                HStack {
                    Label(availability, systemImage: "info.circle")
                    Spacer()
                    Button("Check again") { self.availability = BenchRunner.unavailableReason }
                }.font(.callout).foregroundStyle(.secondary)
            }
            if let problem = check.input.problem, check.input != PromptCheckInput() {
                Text(problem).font(.callout).foregroundStyle(.secondary)
            } else {
                Text("On this Mac · 3 fresh sessions · Exact match after trimming whitespace")
                    .font(.callout).foregroundStyle(.secondary)
            }
            if let result = check.current {
                Divider()
                outcomes(result)
            } else if check.result != nil {
                Label("Edits haven’t run yet. Swift test and Save use your current text.", systemImage: "pencil")
                    .foregroundStyle(.secondary).font(.callout)
            }
        }
        .padding(18).workspaceSurface()
        .onChange(of: phase) { if phase == .active { availability = BenchRunner.unavailableReason } }
        .onDisappear { check.stop() }
        .confirmationDialog("Clear the prompt and replies?", isPresented: $confirmingClear, titleVisibility: .visible) {
            Button("Clear check", role: .destructive) { check.clear(); focus = .prompt }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This clears the temporary check on Overview. Saved suites and Playground drafts stay intact.")
        }
        .sheet(item: $saving) { item in PromptCheckSaveSheet(item: item, store: store) }
        .sheet(isPresented: Binding(get: { source != nil }, set: { if !$0 { source = nil } })) {
            if let source { codeSheet(source) }
        }
    }

    /// Keep multiline input compact and distinguish the check fields from the Playground editor.
    private func field(_ title: String, _ hint: String, _ text: Binding<String>, _ id: Field) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.subheadline.weight(.medium))
            TextField(hint, text: text, axis: .vertical)
                .textFieldStyle(.plain).autocorrectionDisabled().focused($focus, equals: id)
                .lineLimit(id == .prompt ? 2...5 : 1...4)
                .accessibilityLabel(title).accessibilityIdentifier("Check " + title)
                .padding(9).workspaceInset()
        }
    }

    /// Distinguish a partial run from completed replies and expose each error separately.
    @ViewBuilder private func outcomes(_ result: PromptCheck.Result) -> some View {
        let count = result.attempts.count
        let heading = check.running ? "Checking · \(count) of 3 complete" :
            (result.complete ? result.summary : "Stopped · \(count) of 3 complete")
        HStack {
            Text(heading).font(.headline).accessibilityAddTraits(.isHeader)
            if result.varied { Text("Raw replies varied").foregroundStyle(.secondary) }
            Spacer()
            if !check.running {
                Button("Compare prompts") { compare(check.comparison) }
                Button("Debug input") { debug(check.input.recipe) }
            }
        }
        if let earlier = check.prior {
            let same = earlier.input.instructions.utf8.elementsEqual(result.input.instructions.utf8)
            Text("Previous check · \(same ? "Same instructions" : "Different instructions") · \(earlier.summary)")
                .font(.callout).foregroundStyle(.secondary)
        }
        ForEach(Array(result.attempts.enumerated()), id: \.offset) { index, attempt in
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(index + 1)").monospacedDigit().foregroundStyle(.secondary)
                switch attempt {
                case .reply(let reply, let matches):
                    Label(matches ? "Match" : "Miss", systemImage: matches ? "checkmark.circle" : "xmark.circle")
                        .foregroundStyle(matches ? Color.green : Color.red)
                    VStack(alignment: .leading, spacing: 3) {
                        if reply.isEmpty {
                            Text("Empty reply").italic().foregroundStyle(.secondary)
                        } else {
                            Text(verbatim: reply).textSelection(.enabled)
                        }
                        if !matches, let hint = result.input.difference(in: reply) {
                            Text(verbatim: hint).font(.callout).foregroundStyle(.secondary)
                        }
                    }
                case .error(let message):
                    Label("Error", systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    Text(verbatim: message).textSelection(.enabled)
                }
            }.fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Show all fixture text before the only operation that writes to the general pasteboard.
    private func codeSheet(_ source: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Swift Testing").font(.title2.bold())
            Text("Add this file to an Xcode test target with Foundation Models. It includes your prompt, instructions and expected answer. Review them before sharing.")
                .fixedSize(horizontal: false, vertical: true)
            ScrollView([.vertical, .horizontal]) {
                Text(verbatim: source).font(.body.monospaced()).textSelection(.enabled).padding()
            }.workspaceInset()
            HStack {
                Button("Done") { self.source = nil }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(copied ? "Copied" : "Copy Swift test") {
                    NSPasteboard.general.clearContents()
                    copied = NSPasteboard.general.setString(source, forType: .string)
                }.buttonStyle(.borderedProminent)
            }
        }.padding(24).frame(width: 680, height: 490)
    }
}

private struct PromptCheckSaveSheet: View {
    let item: PromptCheckInput.Save
    let store: EvaluationStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var issue: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Save as suite").font(.title2.bold())
            Text("Save the prompt, instructions and exact answer in \(store.selectedProject.name). Run the suite to start its history.")
                .fixedSize(horizontal: false, vertical: true)
            TextField("Suite name", text: $name).textFieldStyle(.roundedBorder)
            if let issue { Text(issue).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Create suite") {
                    do { try item.create(name: name, in: store); dismiss() }
                    catch { issue = error.localizedDescription }
                }.keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || store.selectedProjectID != item.project)
            }
        }.padding(24).frame(width: 440)
    }
}
