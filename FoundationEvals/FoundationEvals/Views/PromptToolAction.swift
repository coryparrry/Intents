import SwiftUI
import UniformTypeIdentifiers

extension EnvironmentValues {
    @Entry var promptToolProject: UUID?
    @Entry var promptToolSuite: UUID?
}

extension FocusedValues {
    @Entry var openPromptTools: Binding<PromptToolWorkflow?>?
}

/// Resolve the source at click time, including pending edits, then release the session on dismissal.
struct PromptToolAction: View {
    let title: String
    let inputNotice: String?
    let source: () -> PromptToolSource
    var features: Binding<EvaluationFeatureConfiguration>?
    @State private var workflow: PromptToolWorkflow?
    @Environment(\.promptToolProject) private var project
    @Environment(\.promptToolSuite) private var suite

    /// Bind only the optional fixture destination. The source prompt is always a copy.
    init(_ source: @autoclosure @escaping () -> PromptToolSource, title: String = "Prompt tools",
         features: Binding<EvaluationFeatureConfiguration>? = nil, inputNotice: String? = nil) {
        self.title = title
        self.inputNotice = inputNotice
        self.source = source
        self.features = features
    }

    var body: some View {
        Button(title, systemImage: "wrench.and.screwdriver") {
            workflow = PromptToolWorkflow(source())
        }
        .buttonStyle(.bordered)
        .help("Run a temporary on-device copy with real or simulated tools")
        .sheet(item: $workflow) { flow in
            PromptToolSheet(flow: flow, features: features, inputNotice: inputNotice)
        }
        .onChange(of: suite) { workflow?.stop(); workflow = nil }
        .onChange(of: project) { workflow?.stop(); workflow = nil }
        .onDisappear { workflow?.stop(); workflow = nil }
    }
}

struct PromptToolSheet: View {
    let flow: PromptToolWorkflow
    let inputNotice: String?
    var features: Binding<EvaluationFeatureConfiguration>?
    @Environment(\.dismiss) private var dismiss
    @State private var choosing: Bool
    @State private var confirming = false
    @State private var adding = false
    @State private var output: JSONDocument?
    @State private var exporting = false
    @State private var notice: String?

    /// New actions start in the picker. A restored selection can go straight to its editable preview.
    init(flow: PromptToolWorkflow, features: Binding<EvaluationFeatureConfiguration>? = nil, inputNotice: String? = nil) {
        self.flow = flow
        self.inputNotice = inputNotice
        self.features = features
        _choosing = State(initialValue: flow.check.tools.enabled.isEmpty)
    }

    private var check: PromptCheck { flow.check }
    private var canExchange: Bool {
        flow.options.count == 1 && flow.request?.earlier.isEmpty == true &&
            flow.request?.temperature == nil && flow.request?.limit == 512
    }
    private var sources: String {
        let names = PromptTool.allCases.filter(check.tools.enabled.contains).map(\.rawValue)
        return (check.tools.live ? "Real · " : "Simulated · ") + names.joined(separator: ", ")
    }

    var body: some View {
        Group {
            if choosing {
                PromptToolsView(check: check, allowLoad: canExchange, inputNotice: inputNotice) { changed in
                    flow.pickerFinished(changed: changed)
                    if changed {
                        notice = nil
                        choosing = false
                    } else if check.tools.enabled.isEmpty { dismiss() }
                    else { choosing = false }
                }
            } else {
                workspace
            }
        }
        .onDisappear { flow.stop() }
        .interactiveDismissDisabled(check.running)
    }

    private var workspace: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Prompt tools").font(.title2.bold())
                Spacer()
                Button("Change tools", systemImage: "slider.horizontal.3") { choosing = true }.disabled(check.running)
                Button("Done") { flow.stop(); dismiss() }.disabled(check.running)
            }
            Text(check.tools.enabled.isEmpty ? "Choose tools to run a check." : sources).font(.headline)
            Text("Temporary on this Mac. Uses the prompt text and listed turns with the selected tools. Original runs, attachments, saved history and other providers stay separate.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let inputNotice {
                Text(inputNotice).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if flow.hasBatch {
                Picker("Test", selection: Binding(get: { flow.selected }, set: { flow.select($0) })) {
                    Text(flow.source.action).tag(nil as Int?)
                    ForEach(flow.options.indices, id: \.self) { i in
                        Text("\(i + 1) · \(flow.options[i].title)").tag(Optional(i))
                    }
                }.disabled(check.running)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if let request = flow.request {
                        editor(request).disabled(check.running)
                    } else {
                        DisclosureGroup("Review the inputs · \(flow.options.count)") {
                            ForEach(flow.options.indices, id: \.self) { i in
                                prompt(flow.options[i])
                            }
                        }
                    }
                    if let summary = flow.summary { Text(summary).font(.headline) }
                    ForEach(Array(flow.rows.enumerated()), id: \.element.id) { index, row in
                        VStack(alignment: .leading, spacing: 6) {
                            if flow.request == nil {
                                Text("\(index + 1) · \(row.prompt.title)").font(.headline)
                                prompt(row.prompt, title: false)
                            }
                            PromptToolOutput(result: row.result)
                        }.padding(12).workspaceSurface()
                    }
                }.padding(.trailing, 8)
            }
            if let approval = check.approval {
                PromptSendApproval(check: check, approval: approval)
            }
            if let message = notice ?? flow.issue ?? BenchRunner.unavailableReason {
                Text(message).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            footer
        }
        .padding(22).frame(width: 630, height: 560)
        .confirmationDialog("Allow real data for this run?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Allow once") { flow.run(consent: true) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(sources). Up to \(flow.count) model requests with up to four calls per session. Each outgoing query needs separate approval.")
        }
        .confirmationDialog("Add simulated tools to this configuration?", isPresented: $adding, titleVisibility: .visible) {
            Button("Add fixtures") { addFixtures() }
        } message: {
            Text("Names, descriptions and fixed replies become normal tools. They may be saved or sent to the configured provider. Checks, failures and real access are excluded.")
        }
        .fileExporter(isPresented: $exporting, document: output, contentType: .json, defaultFilename: "Simulated check") { result in
            if case .failure(let error) = result { notice = error.localizedDescription }
            output = nil
        }
        .onChange(of: check.input) { flow.invalidate(); notice = nil }
    }

    /// Preview actual template expansion and instruction text, including each earlier turn.
    private func prompt(_ value: ToolPrompt, title: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if title { Text(verbatim: value.title).fontWeight(.medium) }
            if !value.input.instructions.isEmpty { Text(verbatim: value.input.instructions).foregroundStyle(.secondary) }
            ForEach(value.earlier.indices, id: \.self) { i in Text(verbatim: value.earlier[i]).foregroundStyle(.secondary) }
            Text(verbatim: value.input.example.input)
        }.textSelection(.enabled)
    }

    /// Edits stay in the temporary run. Applying fixtures does not write back text.
    private func editor(_ request: ToolPrompt) -> some View {
        @Bindable var check = check
        return VStack(alignment: .leading, spacing: 8) {
            if !request.earlier.isEmpty {
                DisclosureGroup("Earlier prompts · \(request.earlier.count)") {
                    ForEach(request.earlier.indices, id: \.self) { i in Text(verbatim: request.earlier[i]) }
                }
            }
            TextField("Prompt", text: $check.input.example.input, axis: .vertical).lineLimit(2...5)
            TextField("Instructions (optional)", text: $check.input.instructions, axis: .vertical).lineLimit(1...4)
            TextField("Exact reply (optional)", text: $check.input.example.expected, axis: .vertical).lineLimit(1...3)
        }.textFieldStyle(.roundedBorder)
    }

    private var footer: some View {
        HStack {
            if check.running {
                ProgressView().controlSize(.small)
                Text("\(flow.rows.count) completed")
                Spacer()
                Button("Stop") { flow.stop() }.keyboardShortcut(.cancelAction)
            } else {
                if !check.tools.live && !check.tools.enabled.isEmpty {
                    if features != nil {
                        Button("Add fixtures…") { adding = true }
                    }
                    if canExchange {
                        Button("Save check…") {
                            do {
                                output = JSONDocument(data: try check.tools.document(check.input))
                                exporting = true
                            } catch { notice = error.localizedDescription }
                        }.disabled(flow.issue != nil)
                    }
                }
                Spacer()
                Text(flow.count == 1 ? "1 request" : "Up to \(flow.count) requests").font(.caption).foregroundStyle(.secondary)
                Button("Run with tools", systemImage: "play.fill") {
                    notice = nil
                    if check.tools.live { confirming = true } else { flow.run() }
                }
                .buttonStyle(.borderedProminent).keyboardShortcut(.return, modifiers: .command)
                .disabled(flow.issue != nil || BenchRunner.unavailableReason != nil)
            }
        }
    }

    /// Apply one validated value so a failed insertion cannot leave a partially changed suite.
    private func addFixtures() {
        guard let features else { return }
        do {
            features.wrappedValue = try check.tools.addingFixtures(to: features.wrappedValue)
            notice = "Added simulated tools to the configuration."
        } catch { notice = error.localizedDescription }
    }
}

/// Each outgoing query has a distinct approval identifier, including retries.
struct PromptSendApproval: View {
    let check: PromptCheck
    let approval: PromptCheck.Approval

    var body: some View {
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
}

struct PromptToolCommands: Commands {
    @FocusedValue(\.openPromptTools) private var openTools

    var body: some Commands {
        CommandGroup(after: .pasteboard) {
            Button("Prompt tools…") { openTools?.wrappedValue = PromptToolWorkflow(.single("")) }
                .keyboardShortcut("t", modifiers: [.command, .option])
                .disabled(openTools == nil || openTools?.wrappedValue != nil)
        }
    }
}
