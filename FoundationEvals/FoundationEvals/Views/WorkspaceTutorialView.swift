import SwiftUI

/// Help targets the frontmost workspace, including when its sidebar is collapsed.
struct TutorialCommands: Commands {
    @FocusedValue(WorkspaceTutorial.self) private var tutorial

    var body: some Commands {
        CommandGroup(after: .help) {
            Button("Intents Tutorials") { tutorial?.open(.tools) }
                .disabled(tutorial == nil || tutorial?.pending != nil)
            Button("Recorded Refund Example") { tutorial?.open(.walkthrough) }
                .disabled(tutorial?.lesson == nil || tutorial?.pending != nil)
        }
    }
}

/// Lead with real work. The independent, model-free recording is an optional practice exercise.
struct TutorialInvitation: View {
    let tutorial: WorkspaceTutorial

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "book.pages").font(.title2).foregroundStyle(.tint).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(tutorial.bookmark?.guide.title ?? "Run your first test")
                    .font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                if let saved = tutorial.bookmark {
                    Text("Step \(saved.index + 1) of \(saved.guide.steps.count) · \(saved.step.action)")
                } else {
                    Text("Try a prompt, save the answer you expect and check a real reply.")
                }
                HStack(spacing: 16) {
                    Button("All tutorials") { tutorial.open(.tools) }
                    if tutorial.lesson != nil {
                        Button(tutorial.canResume ? "Resume example" : "Recorded example") { tutorial.open(.walkthrough) }
                            .help("Inspect a refund failure without running a model")
                    }
                }.buttonStyle(.link)
            }
            Spacer(minLength: 0)
            Button(tutorial.bookmark == nil ? "Start tutorial" : "Resume tutorial") {
                tutorial.open(tutorial.bookmark == nil ? .start(.firstTest) : .resume)
            }
            .buttonStyle(.borderedProminent).controlSize(.large).fixedSize()
            Button("Hide tutorial invitation", systemImage: "xmark") { tutorial.hideInvitation() }
                .labelStyle(.iconOnly).buttonStyle(.borderless)
                .help("Hide this invitation. Reopen Tutorials from the sidebar or Help.")
        }
        .padding(16).workspaceSurface()
    }
}

/// The index and read-ahead pages live in the workspace, leaving the sidebar available.
struct WorkspaceTutorialView: View {
    let tutorial: WorkspaceTutorial
    let canNavigate: Bool
    @State private var query = ""
    @State private var filter: TutorialTool?
    @State private var preview: TutorialGuide?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let preview {
                HStack {
                    Button("All tutorials", systemImage: "chevron.left") { self.preview = nil }
                    Spacer()
                    Button("Start guide") { tutorial.open(.start(preview)) }
                        .buttonStyle(.borderedProminent).disabled(!canNavigate)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Text(preview.title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                        Text(preview.prerequisite).foregroundStyle(.secondary)
                        ForEach(preview.steps.indices, id: \.self) { index in
                            let step = preview.steps[index]
                            VStack(alignment: .leading, spacing: 6) {
                                Text("\(index + 1). \(step.action)").font(.headline)
                                Text(step.detail)
                                Text(step.check).foregroundStyle(WorkspaceStyle.secondaryText)
                            }.frame(maxWidth: .infinity, alignment: .leading).padding(14).workspaceSurface()
                        }
                    }.textSelection(.enabled).padding(.bottom)
                }
            } else {
                WorkspacePageHeader("Tutorials") {
                    if tutorial.lesson != nil {
                        Button(tutorial.canResume ? "Resume example" : "Recorded example") { tutorial.open(.walkthrough) }
                            .disabled(!canNavigate)
                    }
                    Button("Return to work") { tutorial.open(.returnToWork) }
                }
                HStack {
                    TextField("Search tasks, controls and settings", text: $query)
                        .textFieldStyle(.roundedBorder).accessibilityIdentifier("Search tutorials")
                    Picker("Topic", selection: $filter) {
                        Text("All topics").tag(nil as TutorialTool?)
                        ForEach(TutorialTool.allCases) { Text($0.rawValue).tag(Optional($0)) }
                    }.labelsHidden().fixedSize()
                }
                if let saved = tutorial.bookmark {
                    HStack {
                        Text("Step \(saved.index + 1) · \(saved.guide.title)").font(.headline)
                        Spacer()
                        Button("Resume tutorial") { tutorial.open(.resume) }.disabled(!canNavigate)
                    }.padding(12).workspaceInset()
                }
                catalog
            }
        }
        .workspacePage()
        .navigationTitle("Tutorials")
    }

    private var catalog: some View {
        let matches = TutorialGuide.all.filter { (filter == nil || filter == $0.tool) && $0.matches(query) }
        let origin = tutorial.toolOrigin
        let topics = [origin].compactMap { $0 } + TutorialTool.allCases.filter { $0 != origin }
        return ScrollView {
            if matches.isEmpty {
                ContentUnavailableView {
                    Label("No matching tutorials", systemImage: "magnifyingglass")
                } actions: {
                    Button("Clear filters") { query = ""; filter = nil }
                }
            } else {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(topics) { topic in
                        let guides = matches.filter { $0.tool == topic }
                        if !guides.isEmpty {
                            Text(topic.rawValue).font(.title3.weight(.semibold)).padding(.top, 4)
                                .accessibilityAddTraits(.isHeader)
                            VStack(spacing: 0) {
                                ForEach(guides) { guide in
                                    if guide.id != guides.first?.id { Divider() }
                                    row(guide)
                                }
                            }.workspaceSurface()
                        }
                    }
                }.padding(.bottom)
            }
        }.id(filter?.rawValue.appending(query) ?? query)
    }

    /// Show prerequisites and let the learner inspect every step before changing screens.
    private func row(_ guide: TutorialGuide) -> some View {
        HStack(spacing: 14) {
            Button { preview = guide } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(guide.title).font(.headline)
                    Text(guide.prerequisite).foregroundStyle(WorkspaceStyle.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("View \(guide.steps.count) steps").font(.callout).foregroundStyle(.tint)
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
            }.buttonStyle(.plain).accessibilityHint("Read all steps")
            Button("Start") { tutorial.open(.start(guide)) }
                .disabled(!canNavigate).accessibilityLabel("Start \(guide.title)")
        }.padding(14)
    }
}

/// Guidance survives navigation between tools. Only the user changes settings or starts requests.
struct TutorialDirection: View {
    let tutorial: WorkspaceTutorial
    let active: TutorialBookmark
    let playground: PlaygroundSession
    @State private var collapsed = false

    private var guide: TutorialGuide { active.guide }
    private var index: Int { active.index }
    private var last: Bool { index == guide.steps.count - 1 }

    private var checkpoint: String {
        if guide == .firstTest && index <= 1 && playground.isRunning {
            return "Wait for the reply. Stop interrupts the request."
        }
        return active.step.check
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Menu("Step \(index + 1) of \(guide.steps.count)") {
                    Text(guide.title)
                    ForEach(guide.steps.indices, id: \.self) { number in
                        Button("\(number + 1). \(guide.steps[number].action)") {
                            tutorial.show(guide, at: number)
                        }
                    }
                    Divider()
                    Button("All tutorials") { tutorial.open(.tools) }
                }.menuStyle(.borderlessButton).fixedSize()
                Text(active.step.action).font(.headline).accessibilityAddTraits(.isHeader)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button(collapsed ? "Show instructions" : "Hide instructions",
                       systemImage: collapsed ? "chevron.up" : "chevron.down") { collapsed.toggle() }
                    .labelStyle(.iconOnly).buttonStyle(.borderless)
                    .help(collapsed ? "Show instructions" : "Hide instructions")
                Button("Pause tutorial", systemImage: "pause") { tutorial.closeGuide(completed: false) }
                    .labelStyle(.iconOnly).buttonStyle(.borderless).help("Pause tutorial and keep your place")
                if index > 0 {
                    Button("Back") { tutorial.show(guide, at: index - 1) }
                }
                Button(last ? "Done" : "Next") {
                    if last { tutorial.closeGuide(completed: true) }
                    else { tutorial.show(guide, at: index + 1) }
                }.buttonStyle(.borderedProminent)
            }
            if !collapsed {
                VStack(alignment: .leading, spacing: 4) {
                    Text(active.step.detail)
                    Text(checkpoint).font(.callout).foregroundStyle(WorkspaceStyle.secondaryText)
                }
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .workspaceSurface()
        .padding(.horizontal, WorkspaceStyle.pagePadding)
        .padding(.top, 6).padding(.bottom, 12)
        .frame(maxWidth: WorkspaceStyle.readableWidth)
        .frame(maxWidth: .infinity)
        .onChange(of: active) { collapsed = false }
    }
}
