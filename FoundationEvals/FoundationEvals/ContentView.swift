import AppKit
import SwiftUI

struct ContentView: View {
    @Bindable var store: EvaluationStore
    @State private var productionWorkspace: ProductionWorkspaceStore
    @State private var appControl: EvaluationAppControl
    @Environment(DeveloperRunnerStore.self) private var runners
    @Environment(\.controlActiveState) private var windowActivity
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var discovery = ProjectDiscovery()
    @State private var playground = PlaygroundSession()
    @Environment(\.openSettings) private var openSettings
    @State private var tutorial: WorkspaceTutorial
    @State private var promptTools: PromptToolWorkflow?
    @State private var traceRunID: UUID?

    /// Creates the workspace view with shared app control and production state, constructing control when none is supplied.
    init(store: EvaluationStore, control: EvaluationAppControl? = nil, tutorial: WorkspaceTutorial = WorkspaceTutorial()) {
        self.store = store
        _tutorial = State(initialValue: tutorial)
        let control = control ?? EvaluationAppControl(store: store)
        _appControl = State(initialValue: control)
        _productionWorkspace = State(initialValue: control.production)
    }

    var body: some View {
        // Pin the layout to the window so tall pages scroll instead of growing the window past the screen.
        GeometryReader { geometry in
            workspaceNavigation
                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
        }
        .frame(minWidth: 1_000, minHeight: 700)
        .toolbar(removing: .title)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .background { SuiteAutosaveObserver(store: store) }
        .focusedSceneValue(tutorial)
        .environment(\.promptToolProject, store.selectedProjectID)
        .environment(\.promptToolSuite, store.selectedSuiteID)
        .focusedSceneValue(\.openPromptTools, $promptTools)
        .sheet(item: $promptTools) { PromptToolSheet(flow: $0) }
        .environment(\.guideControl, tutorial.active?.step.target)
        .onChange(of: discovery.scanning || !playground.canLeaveForTutorialAction) { _, busy in
            if !busy { tutorial.blocked = false }
        }
        .onChange(of: tutorial.pending) { openTutorialChoice() }
        .onChange(of: store.selectedProjectID) {
            promptTools?.stop()
            promptTools = nil
            tutorial.changedProject()
            playground.clear()
            discovery.clear()
        }
        .onChange(of: store.telemetry?.isEnabled) { _, _ in recordScreen() }
        .onChange(of: store.selection, initial: true) { _, selection in
            tutorial.navigated(to: selection)
            if case .run(let id) = selection, let run = store.run(with: id) { tutorial.openedReport(for: run.suiteID) }
            if selection != .suite { store.caseToReveal = nil }
            if let traceRunID, selection != .run(traceRunID) { self.traceRunID = nil }
            recordScreen()
        }
        .onChange(of: windowActivity, initial: true) { _, activity in
            if activity == .key { recordScreen() }
        }
        .onChange(of: runners.activeRuns) { previous, current in
            for status in current.values where [.failed, .timedOut, .disconnected].contains(status.phase) {
                guard previous[status.id] != status else { continue }
                let sampleMessage = store.run(with: status.id)?.results.last { $0.errorMessage != nil }?.errorMessage
                store.notice = DeveloperRunPresentation.failureMessage(for: status, sampleMessage: sampleMessage)
            }
        }
        .alert(
            "Intents",
            isPresented: Binding(
                get: { store.notice != nil },
                set: { if !$0 { store.notice = nil } }
            )
        ) {
            Button("OK") { store.notice = nil }
        } message: {
            Text(store.notice ?? "")
        }
    }

    /// Navigate this window only. Existing editors still own any replacement confirmation.
    private func openTutorialChoice() {
        guard let action = tutorial.takeRequest(),
              let selection = playground.follow(action, tutorial: tutorial, from: store.selection, discovery: discovery) else { return }
        if tutorial.active?.guide.tool == .settings { openSettings() }
        if case .run(let id) = selection, store.run(with: id) == nil {
            store.selection = .suite
        } else {
            store.selection = selection
        }
    }

    /// Records the selected workspace screen only while this window is key.
    private func recordScreen() {
        guard windowActivity == .key else { return }
        store.telemetry?.screen(TelemetryScreen(selection: store.selection))
    }

    private var showsWorkspaceStatus: Bool {
        store.isRunning || runners.executingRunID != nil || store.hasUnsavedCompletedRun
    }

    private var workspaceNavigation: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            WorkspaceSidebar(store: store, tutorial: tutorial)
                .navigationSplitViewColumnWidth(min: 220, ideal: 250, max: 320)
        } detail: {
            // Keep wrapped directions out of AppKit's minimum split-view height calculation.
            // The detail column proposes its real viewport after accounting for the toolbar.
            GeometryReader { viewport in
                workspaceDetail
                    .frame(width: viewport.size.width, height: viewport.size.height, alignment: .top)
            }
        }
    }

    private var workspaceDetail: some View {
        VStack(spacing: 0) {
            if tutorial.blocked && (discovery.scanning || !playground.canLeaveForTutorialAction) {
                HStack {
                    Text(discovery.scanning
                         ? "Wait for Project discovery to finish scanning before opening Tutorials."
                         : "Finish or stop your Playground task before opening Tutorials.")
                    Spacer()
                    Button("Dismiss") { tutorial.blocked = false }
                }.padding()
            }
            GeometryReader { geometry in
                ZStack(alignment: .topLeading) { detail }
                    .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
                    .workspacePageTransition(value: WorkspacePageLocation(
                        selection: store.selection, suiteID: store.selectedSuiteID
                    ))
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
            .scrollEdgeEffectStyle(.hard, for: .bottom)
            if let active = tutorial.active, store.selection != .playground {
                TutorialDirection(tutorial: tutorial, active: active, step: active.step)
                    .padding(.horizontal, WorkspaceStyle.pagePadding)
                    .padding(.top, 6).padding(.bottom, 12)
                    .frame(maxWidth: WorkspaceStyle.readableWidth)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)
                    .padding(.bottom, showsWorkspaceStatus ? 66 : 0)
            }
        }
        .safeAreaPadding(.bottom, showsWorkspaceStatus && (tutorial.active == nil || store.selection == .playground) ? 66 : 0)
        .overlay(alignment: .bottom) {
            if showsWorkspaceStatus {
                WorkbenchStatusBar(store: store)
                    .glassEffect(.regular, in: .capsule)
                    .padding(.horizontal, 28).padding(.bottom, 14)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("Workspace status")
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : WorkspaceStyle.stateMotion, value: showsWorkspaceStatus)
        .background {
            WorkspaceStyle.detailBackground
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch store.selection {
        case .overview:
            if tutorial.showingTools {
                WorkspaceTutorialView(tutorial: tutorial, canNavigate: playground.canLeaveForTutorialAction)
            } else {
                WorkspaceOverviewView(store: store, tutorial: tutorial, playground: playground)
                    .id(store.selectedProjectID)
            }
        case .discovery:
            ProjectDiscoveryView(model: discovery, store: store, playground: playground).id(store.selectedProjectID)
        case .playground:
            PlaygroundView(store: store, session: playground, tutorial: tutorial).id(store.selectedProjectID)
        case .suite, .evaluations:
            SuiteEditorView(store: store)
                .disclosureGroupStyle(FullWidthDisclosureStyle())
        case .batchRuns:
            ProductionWorkspaceView(model: productionWorkspace, store: store)
        case .traces:
            WorkspaceTracesView(store: store) { id in
                traceRunID = id
                store.selection = .run(id)
            }
        case .appIntentTesting:
            MacIntentTestingView(model: appControl.appIntentTesting)
        case .run(let id):
            if let run = store.run(with: id) {
                RunDetailView(
                    run: run,
                    store: store,
                    check: playground.check,
                    opensTrace: traceRunID == id,
                    baselineRuns: store.runs.filter {
                        $0.id != run.id
                            && $0.suiteID == run.suiteID
                            && $0.startedAt < run.startedAt
                    }
                ) { caseID in
                    store.caseToReveal = caseID
                    store.selection = .suite
                }
                .disclosureGroupStyle(FullWidthDisclosureStyle())
            } else {
                ContentUnavailableView(
                    "Run Not Found",
                    systemImage: "exclamationmark.triangle",
                    description: Text("The saved run may have been removed.")
                )
            }
        }
    }
}

private struct WorkspacePageLocation: Equatable, Sendable {
    let selection: SidebarSelection
    let suiteID: UUID
}
