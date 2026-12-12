import SwiftUI

/// A visible trace index uses the same saved runs and report/trace viewer as the sidebar history.
struct WorkspaceTracesView: View {
    @Bindable var store: EvaluationStore
    let openTrace: (UUID) -> Void
    @State private var search = ""
    private var runs: [EvaluationRun] {
        store.runs.filter { run in
            search.isEmpty || run.suiteName.localizedCaseInsensitiveContains(search)
                || run.suiteVersion.localizedCaseInsensitiveContains(search)
                || run.results.contains { $0.caseName.localizedCaseInsensitiveContains(search) }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                WorkspacePageHeader("Traces", subtitle: "Saved runs for \(store.draftSuite.name)")
                if store.runs.isEmpty {
                    WorkspaceEmptyState(
                        symbol: "point.3.connected.trianglepath.dotted",
                        title: "No saved traces yet",
                        detail: "Run this suite to see each step, its inputs and how long it took.",
                        actionTitle: "Open suite",
                        action: { store.selection = .suite }
                    )
                    .workspaceSurface()
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        WorkspacePanelHeader("Saved traces", count: runs.count)
                        WorkspaceSearchField(prompt: "Find a trace", text: $search, identifier: "Search saved traces")
                            .padding(.horizontal, 18).padding(.bottom, 12)
                        Divider()
                        if runs.isEmpty {
                            WorkspaceEmptyState(symbol: "magnifyingglass", title: "No matching traces",
                                detail: "Try another case name or suite version.",
                                actionTitle: "Clear search", action: { search = "" })
                        }
                        ForEach(runs) { run in
                            let recorded = run.results.count { !($0.workflowTrace?.spans.isEmpty ?? true) }
                            Button { openTrace(run.id) } label: {
                                HStack(spacing: 16) {
                                    RunSidebarRow(run: run)
                                    Spacer()
                                    Text(recorded > 0 ? "\(recorded) of \(run.results.count) with timelines" : "No recorded timeline")
                                        .font(.caption).foregroundStyle(.secondary)
                                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 18).padding(.vertical, 14).contentShape(.rect)
                            }
                            .buttonStyle(WorkspaceRowButtonStyle())
                            .accessibilityIdentifier("Open saved trace \(run.id)")
                            Divider()
                        }
                    }.workspaceSurface()
                }
            }.workspacePage()
        }
        .navigationTitle("Traces")
    }
}
