import SwiftUI
import UniformTypeIdentifiers

/// Experiments stay in memory until the user explicitly creates a separate suite.
struct PlaygroundView: View {
    @Bindable var store: EvaluationStore
    @Bindable var session: PlaygroundSession
    var tutorial: WorkspaceTutorial?
    @State private var pickingImage = false
    @State private var showingCode = false
    @State private var inferringSchema = false
    @State private var reviewingCloud = false
    @State private var request: PlaygroundSaveRequest?

    @State private var showSettings = false
    @State private var confirmReset = false
    @State private var settingsPane = SettingsPane.generation

    private enum SettingsPane: String, CaseIterable {
        case generation = "Generation settings"
        case schema = "Structured output"
        case tool = "Local tool"
    }

    private var busy: Bool { session.isRunning || session.importing }
    private var empty: Bool { session.draft.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private static let cloudSuite = PlaygroundDraft().suite(for: .cloud)
    private var hasWork: Bool { session.draft != PlaygroundDraft() || !session.responses.isEmpty }

    private var mode: Binding<PlaygroundSession.Mode> {
        Binding {
            if let tutorial, tutorial.walking { return tutorial.mode }
            return session.mode
        } set: { target in
            if let tutorial { tutorial.selectMode(target, in: session) }
            else { session.mode = target }
        }
    }

    private var instruction: TutorialStep? {
        guard let active = tutorial?.active else { return nil }
        if session.mode == .single {
            return active.directions(for: session.draft, running: session.isRunning)
        }
        return active.step
    }

    private var guideTarget: TutorialTarget? {
        if let tutorial, tutorial.active?.guide.tool.mode == session.mode {
            return instruction?.target
        }
        return tutorial?.cursorTarget
    }

    private var placement: TutorialBookmark.Placement {
        guard session.mode == .single, let active = tutorial?.active, let instruction else { return .page }
        return active.placement(for: instruction, busy: busy)
    }

    /// Keep one copy in the same scroll view as its target, including when a guide is resumed.
    @ViewBuilder private func directions(at position: TutorialBookmark.Placement) -> some View {
        if position == placement, let tutorial, let active = tutorial.active, let instruction {
            TutorialDirection(tutorial: tutorial, active: active, step: instruction)
                .id("tutorial-directions")
        }
    }

    /// Scroll by view identity across the nested editor, page and action groups.
    private func page(_ cloudStatus: ModelStatus?) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                WorkspacePageHeader("Playground") {
                    Picker("Playground mode", selection: mode) {
                        Text("Single prompt").tag(PlaygroundSession.Mode.single)
                        Text("Compare prompts").tag(PlaygroundSession.Mode.versions)
                        Text("Input debugger").tag(PlaygroundSession.Mode.debugger)
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                    .tutorialTarget(.compare)
                    .disabled(busy || session.bench.busy || session.debugger.busy)
                }
                .id("playground-header")
                directions(at: .page)
                if let tutorial, tutorial.walking, let lesson = tutorial.lesson {
                    RefundWalkthrough(tutorial: tutorial, lesson: lesson)
                } else if session.mode == .versions {
                    BenchView(store: store, session: session.bench, investigate: session.investigate)
                } else if session.mode == .debugger {
                    InputDebuggerView(session: session.debugger, runningSuite: store.isRunning,
                                      compare: session.compareInvestigation)
                } else {
                    conversation(cloudStatus)
                }
            }
            .workspacePage()
            .tutorialPointer(guideTarget)
        }
    }

    var body: some View {
        let cloudStatus = session.draft.models.contains(.cloud) ? store.modelStatus(for: Self.cloudSuite) : nil
        ScrollViewReader { proxy in
            page(cloudStatus)
                .onChange(of: tutorial?.active, initial: true) { revealDirections(using: proxy) }
                .onChange(of: placement) { revealDirections(using: proxy) }
                .onChange(of: tutorial?.cursorTarget) { _, target in
                    if target != nil { proxy.scrollTo("playground-header", anchor: .top) }
                }
        }
        .onChange(of: session.isRunning) { _, running in
            if !running, session.snapshot == session.draft, session.responses.contains(where: { $0.sample != nil && $0.error == nil }) {
                tutorial?.receivedReply()
            }
        }
        .id(tutorial?.walking == true)
        .navigationTitle("Playground")
        .fileImporter(isPresented: $pickingImage, allowedContentTypes: [.image]) { result in
            do { session.loadImage(try result.get(), store: store) }
            catch where (error as NSError).code == NSUserCancelledError { return }
            catch { store.notice = error.localizedDescription }
        }
        .confirmationDialog("Send this request to Apple’s Private Cloud Compute?", isPresented: $reviewingCloud) {
            Button("Send and run") { session.run(store: store) }
        } message: {
            Text("Instructions, all prompts, any image, output schema and example tool data will be sent to Apple. This uses your quota.")
        }
        .sheet(isPresented: $inferringSchema) {
            PlaygroundJSONSheet(replacing: !session.draft.features.outputFields.isEmpty ||
                                !session.draft.features.outputSchemaDefinitions.isEmpty) { fields in
                session.draft.useSampleFields(fields)
                settingsPane = .schema
                showSettings = true
            }
        }
        .sheet(isPresented: $showingCode) { PlaygroundCodeSheet(draft: session.draft) }
        .sheet(item: $request) { item in PlaygroundSaveSheet(store: store, item: item, tutorial: tutorial) }
        .onDisappear { session.stop(); session.bench.stop(); session.debugger.stop() }
    }

    /// Leave room below the directions for the highlighted field and its buttons.
    private func revealDirections(using proxy: ScrollViewProxy) {
        guard tutorial?.active != nil else { return }
        proxy.scrollTo("tutorial-directions", anchor: UnitPoint(x: 0.5, y: 0.32))
    }

    /// Preserve the conversation and its replies when switching to a comparison.
    @ViewBuilder private func conversation(_ cloudStatus: ModelStatus?) -> some View {
        HStack {
            if let guide = tutorial?.active?.guide, guide.tool == .prompt {
                Label(guide.title, systemImage: "book").font(.callout).foregroundStyle(.secondary)
            } else {
                Text("Enter a message, then run it. Choose Turn into a test to save it in a suite.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button("New conversation", systemImage: "square.and.pencil") { confirmReset = true }
                .disabled(!hasWork || busy)
                .confirmationDialog("Discard this conversation?", isPresented: $confirmReset, titleVisibility: .visible) {
                    Button("Discard conversation", role: .destructive) {
                        session.clearConversation()
                        showSettings = false
                        settingsPane = .generation
                    }
                } message: {
                    Text("This clears the prompts, settings and replies in Playground. Saved tests stay in your project.")
                }
        }
        VStack(alignment: .leading, spacing: 14) {
            modelBar(cloudStatus).disabled(busy)
            if showSettings { settings.disabled(busy) }
            editor.disabled(busy)
            PromptToolAction(.playground(session.draft), features: $session.draft.features)
                .disabled(busy || store.isRunning)
            directions(at: .actions)
            controls(cloudStatus)
        }
        .padding(18).workspaceSurface()
        if !session.responses.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                WorkspaceSectionTitle(session.responses.count == 1 ? "Response" : "Responses") {
                    if session.snapshot != session.draft {
                        Label("Inputs changed. Run again to update.", systemImage: "clock")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
                HStack(alignment: .top, spacing: 12) {
                    ForEach(session.responses) { response in answer(response) }
                }
            }
        }
    }

    /// Show readiness before asking the user to send any data to a cloud model.
    private func modelBar(_ cloudStatus: ModelStatus?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Picker("Model", selection: $session.draft.primary) {
                    ForEach(PlaygroundModel.allCases) { Text($0.rawValue).tag($0) }
                }.labelsHidden().fixedSize().accessibilityLabel("Model")
                Toggle("Compare", isOn: $session.draft.compare).toggleStyle(.switch).controlSize(.small).fixedSize()
                if session.draft.compare {
                    Picker("Compare with", selection: $session.draft.secondary) {
                        ForEach(PlaygroundModel.allCases) { model in
                            Text(model.rawValue).tag(model).disabled(model == session.draft.primary)
                        }
                    }.labelsHidden().fixedSize().accessibilityLabel("Compare with")
                }
                Spacer(minLength: 0)
                ViewThatFits(in: .horizontal) {
                    settingsToggle.fixedSize()
                    settingsToggle.labelStyle(.iconOnly)
                }
            }
            if let cloudStatus {
                HStack(spacing: 10) {
                    Label(cloudStatus.isAvailable ? "Private Cloud Compute sends inputs to Apple and uses quota."
                          : cloudStatus.label, systemImage: "cloud")
                        .font(.callout).help(cloudStatus.detail)
                    Spacer(minLength: 0)
                    if store.canRefreshCloudMetadata {
                        Button("Refresh cloud status") { Task { await store.refreshCloudMetadata() } }
                    } else if store.isRefreshingCloud {
                        ProgressView().controlSize(.small)
                    }
                }
            }
            if !showSettings, !session.draft.settingsSummary.isEmpty {
                Text(session.draft.settingsSummary).font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private var settingsToggle: some View {
        Toggle("Settings", systemImage: "slider.horizontal.3", isOn: $showSettings)
            .toggleStyle(.button).help("Generation settings, structured output and tools").tutorialTarget(.settings)
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 12) {
            Divider()
            TextField("Instructions (optional)", text: $session.draft.instructions, axis: .vertical)
                .lineLimit(1...5).textFieldStyle(.plain)
                .accessibilityLabel("Instructions")
            if !session.draft.turns.isEmpty {
                Text("Earlier prompts run again each time. Replies may change.").font(.callout).foregroundStyle(.secondary)
                ForEach($session.draft.turns) { $turn in
                    HStack {
                        TextField("Earlier prompt", text: $turn.prompt, axis: .vertical)
                            .lineLimit(1...4).textFieldStyle(.roundedBorder)
                        PromptToolAction(.single(turn.prompt, instructions: session.draft.instructions,
                            earlier: session.draft.turns.prefix { $0.id != turn.id }.map(\.prompt)))
                            .labelStyle(.iconOnly)
                        Button("Remove turn", systemImage: "minus.circle") {
                            session.draft.turns.removeAll { $0.id == turn.id }
                        }.labelStyle(.iconOnly).buttonStyle(.borderless)
                    }
                }
            }
            directions(at: .prompt)
            VStack(alignment: .leading, spacing: 12) {
                TextField("Ask the model…", text: $session.draft.prompt, axis: .vertical)
                    .font(.title3).lineLimit(4...10).textFieldStyle(.plain)
                    .accessibilityIdentifier("Playground prompt").tutorialTarget(.prompt)
                if !empty, !busy, session.draft.primary == .general, session.draft.image == nil,
                   session.draft.turns.isEmpty, session.draft.features.tools.isEmpty,
                   session.draft.features.outputFields.isEmpty {
                    PlaygroundBudget(instructions: session.draft.instructions, prompt: session.draft.prompt,
                                     limit: session.draft.limit)
                }
                HStack(spacing: 16) {
                    if session.importing {
                        ProgressView().controlSize(.small).accessibilityLabel("Importing image")
                    } else if let attachment = session.draft.image?.attachment {
                        Button(attachment.name, systemImage: "xmark.circle") { session.draft.image = nil }
                            .lineLimit(1).truncationMode(.middle).help("Remove image")
                    } else {
                        Button("Add image", systemImage: "photo") { pickingImage = true }
                    }
                    Button("Add turn", systemImage: "plus.bubble") {
                        session.draft.turns.append(EvaluationSetupTurn(prompt: session.draft.prompt))
                        session.draft.prompt = ""
                    }.disabled(empty || session.draft.turns.count >= EvaluationConversationConfiguration.maximumSetupTurns)
                        .help("Keep this prompt and write a follow-up").tutorialTarget(.turn)
                    Spacer()
                    if empty {
                        if !showSettings && session.draft.features.outputFields.isEmpty {
                            Button("Start from JSON", systemImage: "curlybraces") { inferringSchema = true }
                        }
                        Button("Try a prompt") { session.draft.prompt = TutorialGuide.starter.prompt }
                    }
                }
                .buttonStyle(.borderless)
            }
            .padding(14).workspaceInset()
        }
    }

    /// Saving and code export remain available even when the selected model cannot run.
    private func controls(_ cloudStatus: ModelStatus?) -> some View {
        HStack(spacing: 12) {
            Button("View Swift", systemImage: "chevron.left.forwardslash.chevron.right") { showingCode = true }
                .disabled((empty && session.draft.features.outputFields.isEmpty) || session.importing).tutorialTarget(.swift)
            Button("Turn into a test", systemImage: "checklist") {
                request = PlaygroundSaveRequest(project: store.selectedProjectID, input: session.draft)
            }.disabled(empty || busy || store.isRunning).tutorialTarget(.saveTest)
            if !empty, session.draft.turns.isEmpty, session.draft.image == nil,
               session.draft.features.tools.isEmpty, session.draft.features.outputFields.isEmpty,
               session.draft.features.outputSchemaDefinitions.isEmpty {
                ViewThatFits(in: .horizontal) {
                    HStack { experimentActions }.fixedSize()
                    Menu("Experiment", systemImage: "slider.horizontal.3") { experimentActions }
                        .fixedSize()
                }.disabled(busy)
            }
            Spacer()
            if session.isRunning {
                Button("Stop", systemImage: "stop.fill") { session.stop() }.tutorialTarget(.runPrompt)
            } else {
                Button(session.draft.compare ? "Run both" : "Run prompt", systemImage: "play.fill") {
                    if cloudStatus != nil { reviewingCloud = true } else { session.run(store: store) }
                }
                .buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.return, modifiers: .command)
                .disabled(empty || session.importing || store.isRunning || cloudStatus?.isAvailable == false).tutorialTarget(.runPrompt)
            }
        }
    }

    @ViewBuilder private var experimentActions: some View {
        Button("Try A/B", systemImage: "rectangle.split.2x1") {
            session.bench.propose(.from(session.draft))
            session.mode = .versions
        }.help("Compare these instructions and prompt on device with the same token limit and temperature")
        Button("Debug input", systemImage: "ant") {
            session.investigate(.from(session.draft), side: .a)
        }.help("Find which edits change the reply on the default on-device model")
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("Settings", selection: $settingsPane) {
                ForEach(SettingsPane.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).labelsHidden()
            switch settingsPane {
            case .generation:
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Toggle("Temperature", isOn: $session.draft.temperatureEnabled)
                        Slider(value: $session.draft.temperature, in: 0...1, step: 0.05)
                            .disabled(!session.draft.temperatureEnabled).accessibilityLabel("Temperature value")
                        Text(session.draft.temperatureEnabled ? session.draft.temperature.formatted() : "Default")
                            .monospacedDigit().frame(minWidth: 50, alignment: .trailing)
                    }
                    HStack {
                        Stepper("Response limit · \(session.draft.limit) tokens", value: $session.draft.limit, in: 128...4096, step: 128)
                        Spacer()
                        Toggle("Stream responses", isOn: $session.draft.features.streamResponse)
                    }
                }
            case .schema:
                Button("Start from JSON…", systemImage: "curlybraces") { inferringSchema = true }
                StructuredOutputEditor(fields: $session.draft.features.outputFields,
                                       definitions: $session.draft.features.outputSchemaDefinitions,
                                       representNilExplicitlyInGeneratedContent: $session.draft.features.outputRepresentNilExplicitlyInGeneratedContent)
            case .tool:
                VStack(alignment: .leading, spacing: 10) {
                    Text("Simulate a tool call with a fixed reply. No external service runs.").foregroundStyle(.secondary)
                    if session.draft.features.tools.isEmpty {
                        Button("Add delivery lookup") {
                            session.draft.features.tools = [.init(name: "deliveryStatus",
                                description: "Get the current delivery status for this order.", fixtureResponse: "Arriving Friday")]
                            if empty { session.draft.prompt = "Use deliveryStatus to tell me when my order will arrive." }
                        }
                    }
                    ForEach($session.draft.features.tools) { $tool in
                        Grid(alignment: .leading, verticalSpacing: 8) {
                            GridRow { Text("Name"); TextField("Tool name", text: $tool.name) }
                            GridRow { Text("Description"); TextField("Description", text: $tool.description) }
                            GridRow { Text("Reply"); TextField("Tool response", text: $tool.fixtureResponse) }
                        }.textFieldStyle(.roundedBorder)
                        Button("Remove tool") {
                            let id = tool.id
                            session.draft.features.tools.removeAll { $0.id == id }
                        }
                    }
                }
            }
        }.padding(14).workspaceInset()
    }

    /// Measured usage is for this request. Unknown image counts and multi-turn totals cannot prove remaining context.
    private func answer(_ response: PlaygroundResponse) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(response.model.rawValue).font(.headline)
                Spacer()
                if session.isRunning && response.sample == nil && response.error == nil {
                    if session.responses.first(where: { $0.sample == nil && $0.error == nil })?.id == response.id {
                        ProgressView().controlSize(.small).accessibilityLabel("Generating response")
                    } else {
                        Text("Waiting").font(.callout).foregroundStyle(.secondary)
                    }
                } else if !response.text.isEmpty {
                    Button("Copy response", systemImage: "doc.on.doc") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(response.text, forType: .string)
                    }.labelStyle(.iconOnly).buttonStyle(.borderless).help("Copy response")
                }
            }
            if let error = response.error { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
            if !response.text.isEmpty { Text(verbatim: response.text).textSelection(.enabled) }
            if let sample = response.sample, response.error == nil {
                Divider()
                let usage = sample.usage
                Text("\(usage.inputTokens) in · \(usage.outputTokens) out · \(sample.durationMilliseconds.formatted(.number.precision(.fractionLength(0)))) ms")
                    .font(.callout).foregroundStyle(.secondary)
                if response.capacity > 0, usage.totalTokens > 0, session.snapshot?.turns.isEmpty == true,
                   session.snapshot?.image == nil, session.snapshot?.features.tools.isEmpty == true {
                    ProgressView(value: Double(min(usage.totalTokens, response.capacity)), total: Double(response.capacity))
                    Text("About \(max(0, response.capacity - usage.totalTokens)) of \(response.capacity) context tokens unused")
                        .font(.caption).foregroundStyle(.secondary)
                }
                ForEach(sample.featureTrace?.customToolCalls ?? []) { call in
                    DisclosureGroup(call.toolName) {
                        Text(verbatim: call.argumentsJSON).textSelection(.enabled)
                        Text(verbatim: call.output ?? call.errorDescription ?? "No output").textSelection(.enabled)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16).workspaceSurface()
    }
}

/// Keep the active snippet and its copy action together when comparing two models.
private struct PlaygroundCodeSheet: View {
    let draft: PlaygroundDraft
    @State private var selected: PlaygroundModel
    @State private var copied = false
    @Environment(\.dismiss) private var dismiss

    /// Start with the model used in the first column.
    init(draft: PlaygroundDraft) {
        self.draft = draft
        _selected = State(initialValue: draft.primary)
    }

    var body: some View {
        let result = Result { try draft.swiftSource(for: selected) }
        let code = try? result.get()
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Swift example").font(.title2.weight(.semibold))
                Spacer()
                if draft.compare {
                    Picker("Model", selection: $selected) {
                        ForEach(draft.models) { Text($0.rawValue).tag($0) }
                    }.labelsHidden().fixedSize().onChange(of: selected) { copied = false }
                } else {
                    Text(selected.rawValue).foregroundStyle(.secondary)
                }
            }
            Text("One complete response per prompt. Add image and tool handling separately.")
                .font(.callout).foregroundStyle(.secondary)
            ScrollView([.horizontal, .vertical]) {
                switch result {
                case .success(let source):
                    Text(verbatim: source).font(.body.monospaced()).textSelection(.enabled).padding(14)
                case .failure(let error):
                    Label(error.localizedDescription, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange).padding(14)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).workspaceInset()
            HStack {
                Button(copied ? "Copied" : "Copy Swift", systemImage: copied ? "checkmark" : "doc.on.doc") {
                    guard let code else { return }
                    NSPasteboard.general.clearContents()
                    copied = NSPasteboard.general.setString(code, forType: .string)
                }.disabled(code == nil)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }.padding(22).frame(width: 640, height: 420)
    }
}

/// A save sheet captures both the request and its intended project before presentation.
struct PlaygroundSaveRequest: Identifiable {
    let id = UUID()
    let project: UUID
    let input: PlaygroundDraft

    /// Rejects a stale destination even if the user switches projects while a sheet is open.
    @MainActor func save(in store: EvaluationStore, model: PlaygroundModel, expected: String, name: String = "") throws {
        guard project == store.selectedProjectID, input.models.contains(model) else {
            throw EvaluationStoreError.invalidSuite("Reopen the test in the original project.")
        }
        let suite = input.suite(for: model, expected: expected)
        try store.createSuite(name: name, playground: suite, image: input.image)
        store.caseToReveal = suite.cases.first?.id
        store.selection = .suite
    }
}

struct PlaygroundSaveSheet: View {
    @Bindable var store: EvaluationStore
    let item: PlaygroundSaveRequest
    let tutorial: WorkspaceTutorial?
    @State private var expected = ""
    @State private var name = ""
    @State private var issue: String?
    @State private var saveModel: PlaygroundModel
    @Environment(\.dismiss) private var dismiss

    /// A new sheet always starts with the current primary model and an empty verified answer.
    init(store: EvaluationStore, item: PlaygroundSaveRequest, tutorial: WorkspaceTutorial? = nil) {
        self.tutorial = tutorial
        self.store = store
        self.item = item
        _saveModel = State(initialValue: item.input.primary)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("New test").font(.title2.weight(.semibold))
            Text("Save these prompts and settings in a new suite in \(store.selectedProject.name).")
                .foregroundStyle(.secondary).lineLimit(3)
            TextField("Playground · \(saveModel.rawValue)", text: $name)
                .textFieldStyle(.roundedBorder).accessibilityLabel("Suite name")
            if item.input.compare {
                Picker("Model", selection: $saveModel) {
                    ForEach(item.input.models) { Text($0.rawValue).tag($0) }
                }
            }
            if let active = tutorial?.active, active.guide == .firstTest, active.index <= 2 {
                Text(TutorialBookmark.isStarter(item.input)
                     ? "Enter \(TutorialGuide.starter.expected) in Verified answer, then click Create test."
                     : "Enter the correct reply to your question in Verified answer, then click Create test.")
                    .font(.headline).fixedSize(horizontal: false, vertical: true)
            }
            TextField("Verified answer (optional)", text: $expected, axis: .vertical)
                .lineLimit(2...6).textFieldStyle(.roundedBorder)
            Text(expected.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                 ? "Collect replies for review. Enter a verified answer to check for an exact match."
                 : "The full reply must match your verified answer.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let issue {
                Label(issue, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }
            HStack {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Create test") {
                    do {
                        try item.save(in: store, model: saveModel, expected: expected, name: name)
                        tutorial?.savedTest(in: store.selectedSuiteID)
                        dismiss()
                    } catch { issue = error.localizedDescription }
                }.keyboardShortcut(.defaultAction).disabled(item.project != store.selectedProjectID)
            }
        }.padding(24).frame(width: 480)
    }
}
