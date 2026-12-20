import SwiftUI

enum SuiteReviewPage: String, WorkspacePane {
    case samples, patterns, judges
    var id: Self { self }
    var title: String { switch self { case .samples: "Samples"; case .patterns: "Patterns"; case .judges: "Judge checks" } }
    var subtitle: String {
        switch self {
        case .samples: "Review captured outputs and explain what matters."
        case .patterns: "Find recurring problems in confirmed human reviews."
        case .judges: "Check judging against reviewed development and held-out examples."
        }
    }
    var symbol: String { switch self { case .samples: "text.bubble"; case .patterns: "square.stack.3d.up"; case .judges: "checkmark.seal" } }
}

struct SuiteReviewView: View {
    @Bindable var store: EvaluationStore
    let showRuns: () -> Void
    let showCases: (UUID) -> Void
    let showCompare: () -> Void
    @State private var page = SuiteReviewPage.samples
    @State private var selectedSampleID: String?
    @State private var selectedTag: String?
    @State private var filter = ReviewSampleFilter.all

    var body: some View {
        WorkspacePaneLayout(heading: "Review", selection: $page) {
            switch page {
            case .samples:
                if store.reviewProjection.samples.isEmpty {
                    WorkspaceEmptyState(symbol: "text.bubble", title: "Choose a saved output",
                                        detail: "Run this suite or collect app responses first. You can then record a verdict for each output.",
                                        actionTitle: "Show runs", action: showRuns)
                        .workspaceSurface()
                } else {
                    ReviewSamplesPane(store: store, selectedID: $selectedSampleID, selectedTag: $selectedTag, filter: $filter,
                                  showCases: showCases, showCompare: showCompare)
                }
            case .patterns:
                ReviewPatternsPane(store: store, showSamples: showSamples) { tag, sample in
                    selectedTag = tag; selectedSampleID = sample.id; filter = .failed; page = .samples
                }
            case .judges:
                ReviewJudgeChecksPane(store: store, showSamples: showSamples)
            }
        }
    }
    /// Restores the full review queue when arriving from an empty follow-up page.
    private func showSamples() {
        selectedTag = nil
        filter = .all
        page = .samples
    }
}

enum ReviewSampleFilter: String, CaseIterable, Identifiable {
    case all, unreviewed, failed, needsEvidence
    var id: Self { self }
    var title: String {
        switch self { case .all: "All samples"; case .unreviewed: "Not reviewed"; case .failed: "Human failures"; case .needsEvidence: "Needs more evidence" }
    }

    /// Applies the current human verdict and tag together; stale annotations must be excluded by the projection first.
    func includes(current: EvaluationReviewAnnotation?, hasCompleteEvidence: Bool, tag: String?) -> Bool {
        let matchesVerdict = switch self {
        case .all: true
        case .unreviewed: current == nil
        case .failed: current?.verdict == .failed
        case .needsEvidence: current?.verdict == .needsEvidence || !hasCompleteEvidence
        }
        return matchesVerdict && (tag == nil || current?.tags.contains(tag!) == true)
    }
}

private struct ReviewSamplesPane: View {
    @Bindable var store: EvaluationStore
    @Binding var selectedID: String?
    @Binding var selectedTag: String?
    @Binding var filter: ReviewSampleFilter
    let showCases: (UUID) -> Void
    let showCompare: () -> Void
    @State private var search = ""
    @State private var diverse = true
    @State private var availableWidth: CGFloat = 900

    /// Filters the current projection without rebuilding source digests or rescanning saved annotations for each row.
    private func filteredSamples(_ projection: EvaluationReviewProjection) -> [EvaluationReviewSample] {
        let ordered = diverse ? store.diverseReviewSamples : projection.samples
        if filter == .all, selectedTag == nil, search.isEmpty { return ordered }
        return ordered.filter { sample in
            let current = projection.currentAnnotationsByID[sample.id]
            return filter.includes(current: current, hasCompleteEvidence: sample.sample.hasCompleteSubjectEvidenceForJudging,
                                   tag: selectedTag)
                && (search.isEmpty || [sample.sample.caseName, sample.sample.prompt, sample.sample.response,
                                      current?.note ?? "", current?.tags.joined(separator: " ") ?? ""].contains {
                    $0.localizedCaseInsensitiveContains(search)
                })
        }
    }

    var body: some View {
        let projection = store.reviewProjection
        let samples = filteredSamples(projection)
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Picker("Review filter", selection: $filter) { ForEach(ReviewSampleFilter.allCases) { Text($0.title).tag($0) } }
                    .fixedSize().accessibilityIdentifier("Review filter")
                Toggle("Diverse order", isOn: $diverse).toggleStyle(.checkbox)
                Spacer()
                Text("\(projection.currentAnnotationsByID.count) of \(projection.samples.count) reviewed")
                    .monospacedDigit().foregroundStyle(.secondary)
            }
            Text("Diverse order mixes cases, models and locales. It does not estimate a production failure rate.")
                .font(.caption).foregroundStyle(.secondary)
            if let selectedTag {
                HStack {
                    WorkspacePill(selectedTag, color: WorkspaceStyle.failure)
                    Button("Clear tag filter") { self.selectedTag = nil }
                }
            }
            let layout = availableWidth >= 680
                ? AnyLayout(HStackLayout(alignment: .top, spacing: 20))
                : AnyLayout(VStackLayout(alignment: .leading, spacing: 20))
            layout {
                sampleList(samples, projection: projection).frame(width: availableWidth >= 680 ? 250 : nil)
                if let sample = samples.first(where: { $0.id == selectedID }) {
                    ReviewSampleEditor(store: store, sample: sample, showCases: showCases, showCompare: showCompare)
                        .id(sample.id + sample.sourceDigest)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else if samples.isEmpty {
                    WorkspaceEmptyState(symbol: "line.3.horizontal.decrease.circle", title: "No matching outputs",
                                        detail: "Clear the search, verdict and tag to see all saved outputs.",
                                        actionTitle: "Clear filters") {
                        search = ""
                        selectedTag = nil
                        filter = .all
                    }.workspaceSurface()
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { availableWidth = $0 }
        .onChange(of: samples.map(\.id), initial: true) { _, ids in
            if selectedID == nil || !ids.contains(selectedID!) { selectedID = ids.first }
        }
    }

    /// Renders the already-filtered rows using the shared latest/current annotation indexes.
    private func sampleList(_ samples: [EvaluationReviewSample], projection: EvaluationReviewProjection) -> some View {
        VStack(spacing: 0) {
            WorkspacePanelHeader("Saved outputs", count: samples.count)
            WorkspaceSearchField(prompt: "Find an output", text: $search, identifier: "Search review samples")
                .padding(.horizontal, 12).padding(.bottom, 10)
            Divider()
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(samples) { sample in
                        let annotation = projection.annotationsByID[sample.id]
                        let current = projection.currentAnnotationsByID[sample.id]
                        Button { selectedID = sample.id } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(sample.sample.caseName).font(.callout.weight(sample.id == selectedID ? .semibold : .medium)).lineLimit(1)
                                Text(sample.sample.prompt).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                Text(current?.verdict.title ?? (annotation == nil ? "Not reviewed" : "Source changed"))
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10).padding(.vertical, 8)
                            .background(sample.id == selectedID ? Color.accentColor.opacity(0.12) : .clear,
                                        in: .rect(cornerRadius: WorkspaceStyle.controlRadius))
                            .overlay(alignment: .leading) {
                                if sample.id == selectedID { Capsule().fill(Color.accentColor).frame(width: 3).padding(.vertical, 9) }
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(sample.sample.caseName), repetition \(sample.sample.repetition), \(current?.verdict.title ?? "not reviewed")")
                        .accessibilityIdentifier("Review sample \(sample.sample.id)")
                        .accessibilityAddTraits(sample.id == selectedID ? .isSelected : [])
                    }
                }.padding(6)
            }.frame(maxHeight: 480)
        }.workspaceSurface()
    }
}
