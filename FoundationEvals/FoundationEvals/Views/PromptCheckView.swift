import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// A single local prompt and its exact test contract, independent of the selected suite.
struct PromptCheckView: View {
    @Bindable var check: PromptCheck
    let store: EvaluationStore
    let busy: Bool
    let playground: PlaygroundSession
    @State private var choosingTools = false
    @State private var confirmingLive = false
    @State private var exporting = false
    @State private var document: JSONDocument?
    @State private var fileError: String?
    @State private var saving: PromptCheckInput.Save?
    @State private var source: PromptCheckExport?
    @State private var replacing = false
    @State private var confirmingClear = false
    @State private var availability = BenchRunner.unavailableReason
    @Environment(\.scenePhase) private var phase
    @FocusState private var focus: Field?

    private enum Field { case prompt, instructions, answer }

    /// Use the window's scratchpad for both the check and its handoffs.
    init(playground: PlaygroundSession, store: EvaluationStore, busy: Bool) {
        self.playground = playground
        self.check = playground.check
        self.store = store
        self.busy = busy
    }

    var body: some View {
        let usingTools = !check.tools.enabled.isEmpty
        let problem = usingTools ? check.tools.issue(check.input) : check.input.problem
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Check a prompt").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Prompt tools", systemImage: "wrench.and.screwdriver") { choosingTools = true }
                    .disabled(check.running)
                if !check.hasWork {
                    Button("Use an example", systemImage: "text.badge.plus") { check.fillExample(); focus = .prompt }
                } else {
                    Button("Clear check", systemImage: "xmark.circle") { confirmingClear = true }
                        .buttonStyle(.borderless).disabled(check.running)
                }
            }
            VStack(alignment: .leading, spacing: 12) {
                field("Prompt", "Paste the message you send to the model", $check.input.example.input, .prompt)
                if usingTools {
                    Text(toolSummary).font(.callout.weight(.medium))
                }
                field("Instructions", "Optional system instructions", $check.input.instructions, .instructions)
                field("Expected answer", usingTools ? "Optional exact reply" : "What should the whole reply say?", $check.input.example.expected, .answer)
            }
            .disabled(check.running)
            HStack(spacing: 10) {
                if usingTools {
                    if !check.tools.live {
                        Button("Save simulated check…") {
                            do {
                                document = JSONDocument(data: try check.tools.document(check.input))
                                exporting = true
                            } catch { fileError = error.localizedDescription }
                        }.disabled(problem != nil || check.running)
                    }
                } else {
                    Button("Swift test", systemImage: "chevron.left.forwardslash.chevron.right") {
                        source = PromptCheckExport(input: check.input)
                    }.disabled(problem != nil || check.running)
                    Button("Save as suite…") {
                        saving = .init(project: store.selectedProjectID, input: check.input)
                    }.disabled(problem != nil || busy || check.running)
                }
                Spacer(minLength: 4)
                if check.running {
                    ProgressView().controlSize(.small)
                    Button("Stop") { check.stop() }.keyboardShortcut(.cancelAction)
                } else {
                    Button(usingTools ? "Run with tools" : "Run 3 checks", systemImage: "play.fill") {
                        availability = BenchRunner.unavailableReason
                        guard availability == nil else { return }
                        if !usingTools { check.run() }
                        else if check.tools.live { confirmingLive = true }
                        else { check.runTools() }
                    }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(busy || problem != nil || availability != nil)
                }
            }
            if let availability {
                HStack {
                    Label(availability, systemImage: "info.circle")
                    Spacer()
                    Button("Check again") { self.availability = BenchRunner.unavailableReason }
                }.font(.callout).foregroundStyle(.secondary)
            }
            if usingTools {
                if let problem { Text(problem).foregroundStyle(.secondary) }
                else {
                    Text(check.tools.live ? "One local session · Real results stay in this temporary check."
                         : "One local session · Saving includes prompt fields and simulated settings only.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                if let approval = check.approval {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Send this query?").font(.headline)
                        Text(verbatim: approval.destination)
                        Text(verbatim: String(reflecting: approval.query)).font(.body.monospaced())
                        HStack {
                            Button("Decline") { check.decide(approval.id, allow: false) }
                            Button("Send once") { check.decide(approval.id, allow: true) }
                        }
                    }.padding(10).workspaceInset()
                }
                if let result = check.toolResult { PromptToolOutput(result: result) }
            } else {
                if let problem, check.input != PromptCheckInput() {
                    HStack {
                        Text(problem).foregroundStyle(.secondary)
                        if check.input.exploratoryDraft != nil {
                            Button("Try without scoring in Playground") {
                                if playground.hasConversation { replacing = true }
                                else { explore(replacing: false) }
                            }
                            .disabled(!playground.canLeaveForTutorialAction || check.running)
                            .confirmationDialog("Replace your single prompt?", isPresented: $replacing, titleVisibility: .visible) {
                                Button("Replace conversation", role: .destructive) { explore(replacing: true) }
                                Button("Cancel", role: .cancel) {}
                            } message: {
                                Text("Start an on-device draft with this prompt and instructions. This replaces the current conversation, settings, attachments and replies in Playground.")
                            }
                        }
                    }.font(.callout)
                } else {
                    Text("Temporary · 3 fresh sessions on this Mac · Ignores surrounding whitespace")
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
            if let fileError { Text(fileError).foregroundStyle(.red) }
        }
        .padding(18).workspaceSurface()
        .sheet(isPresented: $choosingTools) { PromptToolsView(check: check) }
        .confirmationDialog("Allow real data for this run?", isPresented: $confirmingLive, titleVisibility: .visible) {
            Button("Allow once") { if !busy { check.runTools(consent: true) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(toolSummary). The model can make up to four calls. Results and the reply will appear on screen. Web and Custom require separate approval before sending.")
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: .json, defaultFilename: "Simulated check") { result in
            if case .failure(let error) = result { fileError = error.localizedDescription }
            else { fileError = nil }
            document = nil
        }
        .onChange(of: phase) { if phase == .active { availability = BenchRunner.unavailableReason } }
        .onDisappear { check.stop() }
        .confirmationDialog("Clear the prompt and replies?", isPresented: $confirmingClear, titleVisibility: .visible) {
            Button("Clear check", role: .destructive) { check.clear(); focus = .prompt }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This clears the temporary check on Overview. Saved suites and Playground drafts stay intact.")
        }
        .sheet(item: $saving) { item in PromptCheckSaveSheet(item: item, store: store) }
        .sheet(item: $source) { item in PromptCheckSourceSheet(export: item) }
    }

    private var toolSummary: String {
        let names = PromptTool.allCases.filter(check.tools.enabled.contains).map(\.rawValue)
        return (check.tools.live ? "Real · " : "Simulated · ") + names.joined(separator: ", ")
    }

    /// Navigate only after a successful transfer. The text check stays intact on Overview.
    private func explore(replacing: Bool) {
        if playground.exploreCheck(replacing: replacing) { store.selection = .playground }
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
                Group {
                    Button("Compare prompts") {
                        playground.compareInvestigation(check.comparison)
                        store.selection = .playground
                    }
                    Button("Debug input") {
                        playground.investigate(check.input.recipe, side: .a)
                        store.selection = .playground
                    }
                }.disabled(!playground.canLeaveForTutorialAction)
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

}

/// The preview, clipboard and file exporter use the same frozen fixture and code generator.
struct PromptCheckExport: Identifiable {
    let id = UUID()
    let input: PromptCheckInput

    /// Keep fixture text out of the suggested filename. The developer can rename the file in the save panel.
    func document(named name: String) throws -> BenchExport {
        var recipe = input.recipe
        recipe.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let code = try recipe.swiftTest(.a)
        return BenchExport(data: Data(code.utf8), type: .swiftSource, filename: "PromptCheckTests.swift")
    }
}

struct PromptCheckSourceSheet: View {
    let export: PromptCheckExport
    @Environment(\.dismiss) private var dismiss
    @State private var name = "Prompt check"
    @State private var showingExport = false
    @State private var message: String?

    var body: some View {
        let document = Result { try export.document(named: name) }
        VStack(alignment: .leading, spacing: 14) {
            Text("Swift Testing").font(.title2.bold())
            Text("Add this file to an Xcode test target with Foundation Models. It includes your prompt, instructions and expected answer. Review them before sharing.")
                .fixedSize(horizontal: false, vertical: true)
            LabeledContent("Test name") {
                TextField("Test name", text: $name).textFieldStyle(.roundedBorder)
            }
            switch document {
            case .failure:
                Text("Use a test name of 1–100 characters.").foregroundStyle(.red)
                Spacer()
            case .success(let file):
                let code = String(decoding: file.data, as: UTF8.self)
                ScrollView {
                    Text(verbatim: code).font(.callout.monospaced()).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true).padding()
                }.workspaceInset()
            }
            if let message { Text(message).font(.callout).textSelection(.enabled) }
            HStack {
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if case .success(let file) = document {
                    Button("Copy Swift test") {
                        NSPasteboard.general.clearContents()
                        message = NSPasteboard.general.setString(String(decoding: file.data, as: UTF8.self), forType: .string)
                            ? "Copied Swift test." : "Couldn’t copy. Select the code or save a file."
                    }
                    Button("Save Swift file…") { showingExport = true }
                        .buttonStyle(.borderedProminent)
                        .fileExporter(isPresented: $showingExport, document: file, contentType: .swiftSource,
                                      defaultFilename: file.filename) { result in
                            switch result {
                            case .success(let url): message = "Saved \(url.lastPathComponent)."
                            case .failure(let error): message = error.localizedDescription
                            }
                        }
                }
            }
        }.padding(24).frame(width: 680, height: 520)
            .onChange(of: name) { message = nil }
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
