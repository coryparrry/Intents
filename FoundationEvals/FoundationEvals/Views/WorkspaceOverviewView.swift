import SwiftUI

struct WorkspaceOverviewView: View {
    @Bindable var store: EvaluationStore
    var tutorial: WorkspaceTutorial?
    var singlePrompt: (() -> Void)?
    var comparePrompts: (() -> Void)?
    var debugInput: (() -> Void)?
    @Environment(DeveloperRunnerStore.self) private var runners
    @State private var savedSummaries: [SuiteOverviewSummary] = []
    @State private var loader = WorkspaceOverviewLoader()
    @AppStorage("appIntentTesting.mode") private var intentMode = "siri"
    @State private var refresh = 0
    @State private var isCreatingSuite = false
    @State private var search = ""
    @State private var attentionOnly = false
    @State private var availableWidth: CGFloat = 900
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isBusy: Bool { store.isRunning || store.isReassessing || store.isProcessingFiles || runners.executingRunID != nil }
    private var records: [EvaluationSuiteRecord] { store.suiteRecords.filter { !$0.isArchived } }
    private var summaries: [SuiteOverviewSummary] { records.compactMap { summary(for: $0) } }

    private typealias SuiteEntry = (summary: SuiteOverviewSummary, tint: Color)

    /// Applies search and attention filtering to the current render's summaries without rebuilding saved history.
    private func visibleRecords(entries: [UUID: SuiteEntry]) -> [EvaluationSuiteRecord] {
        records.filter { record in
            let value = entries[record.id]?.summary
            let name = value?.name ?? record.name
            return (search.isEmpty || name.localizedCaseInsensitiveContains(search))
                && (!attentionOnly || value.map { $0.state.needsAttention } == true)
        }
    }

    /// Builds a live summary for the selected suite while preserving saved repository-change and load-error evidence; other suites use loaded summaries.
    private func summary(for record: EvaluationSuiteRecord) -> SuiteOverviewSummary? {
        if record.id == store.selectedSuiteID {
            var value = SuiteOverviewSummary(record: record, suite: store.suite, currentRevision: store.suiteRevision,
                                             draft: store.draftSuite, runs: store.runs, localState: store.suiteLocalState)
            if let saved = savedSummaries.first(where: { $0.id == record.id }) {
                if saved.repositoryChanged { value.state = .changed; value.repositoryChanged = true }
                if let error = saved.loadError { value.state = .unavailable; value.loadError = error }
            }
            return value
        }
        return savedSummaries.first { $0.id == record.id }
    }

    var body: some View {
        let summaries = summaries
        let isLoaded = summaries.count == records.count
        let hasAnyRun = summaries.contains { $0.lastCheckedAt != nil }
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                if let tutorial, tutorial.showInvitation {
                    TutorialInvitation(tutorial: tutorial)
                }
                if let notice = store.migrationNotice {
                    WorkspaceNotice(.info, message: notice)
                }
                Group {
                    if isLoaded, !hasAnyRun {
                        HomeOnboarding(
                            disabled: isBusy,
                            showingTutorial: tutorial?.showInvitation == true,
                            createExample: { createStarter($0 ? .correctedDestination : .firstCheck) },
                            discover: { store.selection = .discovery },
                            explore: singlePrompt ?? { store.selection = .playground },
                            openSiri: { intentMode = "siri"; store.selection = .appIntentTesting },
                            createStarter: createStarter
                        )
                    } else {
                        HomeHero(summaries: summaries, total: records.count, isLoaded: isLoaded, compact: availableWidth < 720)
                    }
                }
                .transition(.blurReplace)
                gallery(summaries: summaries)
                if hasAnyRun {
                    VStack(alignment: .leading, spacing: 10) {
                        WorkspaceSectionTitle("Recent runs")
                        RecentRunsTimeline(summaries: summaries, disabled: isBusy, open: openRun)
                    }
                    .transition(.opacity)
                }
                DeveloperConnectionBanner()
            }
            .animation(reduceMotion ? nil : WorkspaceStyle.pageMotion, value: isLoaded)
            .animation(reduceMotion ? nil : WorkspaceStyle.pageMotion, value: hasAnyRun)
            .workspacePage()
        }
        .onGeometryChange(for: CGFloat.self) { min($0.size.width, WorkspaceStyle.readableWidth) - 2 * WorkspaceStyle.pagePadding } action: { availableWidth = $0 }
        .navigationTitle("Model evaluations")
        .searchable(text: $search, placement: .toolbar, prompt: "Find a suite")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Refresh", systemImage: "arrow.clockwise") { refresh += 1 }
                    .help("Reload saved results for every suite")
                    .accessibilityLabel("Refresh project")
            }
        }
        .task(id: "\(store.selectedProject.id)-\(store.selectedProject.updatedAt)-\(refresh)") {
            let values = await loader.load(project: store.selectedProject, directory: store.overviewStorageDirectory)
            guard !Task.isCancelled else { return }
            savedSummaries = values
        }
        .onChange(of: store.selectedProjectID) { _, _ in
            savedSummaries = []
            search = ""
            attentionOnly = false
        }
        .onChange(of: scenePhase) { _, phase in if phase == .active { refresh += 1 } }
        .sheet(isPresented: $isCreatingSuite) { NewSuiteView(store: store) }
    }

    private var eyebrow: String {
        guard let repository = store.selectedProject.repository else { return "Overview" }
        return "Overview · " + URL(filePath: repository.rootPath).lastPathComponent
    }

    private var header: some View {
        WorkspacePageHeader(
            store.selectedProject.name,
            eyebrow: eyebrow
        ) {
            if let debugInput {
                let button = Button("Debug input", systemImage: "ant", action: debugInput)
                    .controlSize(.large).fixedSize()
                    .help("Explore a recorded failure or find the smallest edit that breaks your prompt")
                if tutorial?.showInvitation == true { button } else { button.buttonStyle(.borderedProminent) }
            }
            if let comparePrompts, availableWidth >= 715 {
                Button("Compare prompts", systemImage: "rectangle.split.2x1", action: comparePrompts)
                    .controlSize(.large).fixedSize()
                    .help("Try two prompt versions against the same examples on this Mac")
            } else if let comparePrompts {
                Button("Compare prompts", systemImage: "rectangle.split.2x1", action: comparePrompts)
                    .labelStyle(.iconOnly).controlSize(.large).help("Compare prompts")
            }
            Button { isCreatingSuite = true } label: {
                Label("New Suite", systemImage: "plus").labelStyle(.titleAndIcon)
            }
            .buttonStyle(.glass)
            .controlSize(.large)
            .disabled(isBusy)
            .guideControl(.newSuite)
        }
    }

    /// Opens a new editable example without changing the current suite or starting a model request.
    private func createStarter(_ pack: EvaluationStarterPack) {
        do {
            try store.createSuite(name: pack.title, starter: pack)
            store.selection = .suite
        } catch { store.notice = error.localizedDescription }
    }

    /// A filtered empty gallery is conclusive only after the inventory is complete.
    static func awaitingAttentionResults(attentionOnly: Bool, loaded: Int, total: Int) -> Bool {
        attentionOnly && loaded < total
    }

    /// Renders the suite rows from the same summary snapshot used by the overview hero and recent-run timeline.
    private func gallery(summaries: [SuiteOverviewSummary]) -> some View {
        let entries = Dictionary(summaries.enumerated().map { index, summary in
            (summary.id, SuiteEntry(summary, HomeTrendChart.seriesTint(at: index)))
        }, uniquingKeysWith: { first, _ in first })
        let visibleRecords = visibleRecords(entries: entries)
        return VStack(alignment: .leading, spacing: 10) {
            WorkspaceSectionTitle("Suites", count: visibleRecords.count) {
                Picker("Show", selection: $attentionOnly) {
                    Text("All").tag(false)
                    Text("Needs attention").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .accessibilityLabel("Show only suites needing attention")
            }
            if visibleRecords.isEmpty, Self.awaitingAttentionResults(
                attentionOnly: attentionOnly, loaded: summaries.count, total: records.count
            ) {
                ProgressView("Checking suites…").padding()
            } else if visibleRecords.isEmpty, !records.isEmpty {
                WorkspaceEmptyState(symbol: search.isEmpty ? "checkmark.circle" : "magnifyingglass",
                                    title: search.isEmpty ? "Nothing needs attention" : "No matching suites",
                                    detail: search.isEmpty ? "Every suite is passing or waiting for its first run." : "Try another name or clear the search.")
                    .workspaceSurface()
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(visibleRecords.enumerated()), id: \.element.id) { index, record in
                        let entry = entries[record.id]
                        SuiteRow(summary: entry?.summary, seriesTint: entry?.tint ?? .accentColor, name: record.name,
                                 isRunning: store.isRunning && record.id == store.selectedSuiteID,
                                 disabled: isBusy, open: { open(record.id) }, run: { open(record.id, run: true) })
                            .transition(.opacity)
                        if index < visibleRecords.count - 1 {
                            Divider().padding(.leading, 52)
                        }
                    }
                }
                .padding(.vertical, 4)
                .workspaceSurface()
                .animation(reduceMotion ? nil : WorkspaceStyle.stateMotion, value: visibleRecords.map(\.id))
            }
        }
    }

    /// Switches to the requested suite, opens its editor, and optionally starts a run, surfacing failures in the store notice.
    private func open(_ id: UUID, run: Bool = false) {
        do {
            if id != store.selectedSuiteID { try store.switchSuite(id: id) }
            store.selection = .suite
            if run { try runners.startSelectedRun(for: store) }
        } catch { store.notice = error.localizedDescription }
    }

    /// Switches to the suite that owns the run before opening the requested history item, surfacing failures in the store notice.
    private func openRun(_ summary: SuiteOverviewSummary, _ runID: UUID) {
        do {
            if summary.id != store.selectedSuiteID { try store.switchSuite(id: summary.id) }
            store.selection = .run(runID)
        } catch { store.notice = error.localizedDescription }
    }
}
