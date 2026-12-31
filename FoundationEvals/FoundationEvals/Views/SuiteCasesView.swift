import SwiftUI

struct SuiteCasesView: View {
    @Bindable var store: EvaluationStore
    @Binding var selectedCaseID: UUID?
    @Binding var isImportingCases: Bool
    let availableWidth: CGFloat
    @State private var search = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var isBusy: Bool { store.isRunning || store.isReassessing || store.isProcessingFiles }
    private var visibleCases: [EvaluationCase] {
        store.draftSuite.cases.filter {
            search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)
                || $0.prompt.localizedCaseInsensitiveContains(search)
        }
    }
    private var latestRun: EvaluationRun? { store.latestSuiteCheck }

    private var selectedCaseIndex: Int? {
        guard let selectedCaseID, visibleCases.contains(where: { $0.id == selectedCaseID }) else { return nil }
        return store.draftSuite.cases.firstIndex(where: { $0.id == selectedCaseID })
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            caseList
                .frame(width: min(288, max(210, availableWidth * 0.29)))
                .frame(maxHeight: .infinity)
                .background(Color.primary.opacity(0.018))
            Divider()
            ZStack(alignment: .topLeading) {
                Group {
                    if let index = selectedCaseIndex {
                        let caseID = store.draftSuite.cases[index].id
                        ScrollView {
                            EvaluationCaseEditor(
                                store: store,
                                evaluationCase: $store.draftSuite.cases[index],
                                prompt: Binding(get: { store.promptText(for: caseID) }, set: { store.editPrompt($0, for: caseID) }),
                                scoringMode: store.draftSuite.scoringMode,
                                latestRun: latestRun,
                                verdict: verdict(for: caseID),
                                openRun: { store.selection = .run($0) },
                                canDelete: store.draftSuite.cases.count > 1,
                                isDisabled: isBusy,
                                duplicate: {
                                    let previousCount = store.draftSuite.cases.count
                                    store.duplicateCase(id: caseID)
                                    if store.draftSuite.cases.count > previousCount { selectedCaseID = store.draftSuite.cases[index + 1].id }
                                },
                                remove: {
                                    store.removeCase(id: caseID)
                                    selectedCaseID = store.draftSuite.cases.first?.id
                                }
                            )
                            .padding(availableWidth < 760 ? 16 : 22)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .id(caseID) // Each case opens at the top of the editor.
                        .accessibilityIdentifier("Case editor scroll")
                    } else if store.draftSuite.cases.isEmpty {
                        WorkspaceEmptyState(symbol: "text.bubble", title: "Add your first case",
                                            detail: "A case is a prompt and, when scoring needs it, an expected answer.",
                                            actionTitle: "Add a case", actionSymbol: "plus", action: addCase)
                            .disabled(isBusy)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        WorkspaceEmptyState(symbol: "text.bubble", title: "Select a test case", detail: "Choose a case to edit its prompt and expected response.")
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .workspacePageTransition(value: selectedCaseID)
        }
        .workspaceSurface()
        .onChange(of: search) { _, _ in
            if !visibleCases.contains(where: { $0.id == selectedCaseID }) {
                selectedCaseID = visibleCases.first?.id
            }
        }
        .onChange(of: store.draftSuite.cases) { _, _ in
            if let selectedCaseID, !visibleCases.contains(where: { $0.id == selectedCaseID }) {
                search = ""
            }
        }
    }

    private var caseList: some View {
        VStack(alignment: .leading, spacing: 0) {
            WorkspacePanelHeader("Cases", count: store.draftSuite.cases.count)
            WorkspaceSearchField(prompt: "Find a case", text: $search, identifier: "Search cases")
                .padding(.horizontal, 12).padding(.bottom, 12)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(Array(visibleCases.enumerated()), id: \.element.id) { entry in
                            let evaluationCase = entry.element
                            let title = evaluationCase.name.isEmpty ? "Untitled case" : evaluationCase.name
                            let verdict = verdict(for: evaluationCase.id)
                            Button { selectedCaseID = evaluationCase.id } label: {
                                SuiteCaseRow(
                                    title: title,
                                    prompt: evaluationCase.prompt,
                                    mark: verdict.mark,
                                    isSelected: selectedCaseID == evaluationCase.id
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(caseAccessibilityLabel(title: title, prompt: evaluationCase.prompt, position: entry.offset + 1))
                            .accessibilityValue(verdict.title)
                            .help(verdict.title)
                            .accessibilityIdentifier("Select case \(evaluationCase.id)")
                            .accessibilityAddTraits(selectedCaseID == evaluationCase.id ? .isSelected : [])
                            .id(evaluationCase.id)
                        }
                        if visibleCases.isEmpty {
                            Text("No matching cases")
                                .font(.callout).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity).padding(.vertical, 22)
                        }
                    }
                    .padding(6)
                }
                // Keep the selected case visible, such as one just added at the end of a long list.
                .task(id: selectedCaseID) {
                    guard let id = selectedCaseID else { return }
                    if !visibleCases.contains(where: { $0.id == id }) { search = "" }
                    await Task.yield()
                    guard !Task.isCancelled, selectedCaseID == id else { return }
                    withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) { proxy.scrollTo(id) }
                }
            }
            .frame(maxHeight: .infinity)
            Divider()
            HStack(spacing: 8) {
                if store.draftSuite.hasDocumentCases {
                    DocumentSuiteExportButton(suite: store.draftSuite, telemetry: store.telemetry).labelStyle(.iconOnly).disabled(isBusy)
                }
                Button("Add Case", systemImage: "plus", action: addCase)
                    .labelStyle(.titleAndIcon)
                    .buttonStyle(.borderless)
                    .fontWeight(.medium)
                    .disabled(isBusy)
                Spacer()
                Button("Import Cases", systemImage: "square.and.arrow.down") { isImportingCases = true }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("Import cases from a file")
                    .guideControl(.importCases)
                    .disabled(isBusy)
            }
            .font(.callout)
            .padding(.horizontal, 14).padding(.vertical, 10)
        }
    }

    /// Builds the case verdict from the latest run while accounting for current revision and unsaved draft changes.
    private func verdict(for caseID: UUID) -> CaseVerdict {
        CaseVerdict(run: latestRun, caseID: caseID, currentRevision: store.suiteRevision,
                    hasDraft: store.draftSuite != store.suite)
    }

    /// Combines case position and title with a whitespace-normalized prompt excerpt of up to 80 characters for accessibility.
    private func caseAccessibilityLabel(title: String, prompt: String, position: Int) -> String {
        let excerpt = prompt.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return excerpt.isEmpty
            ? "Case \(position): \(title)"
            : "Case \(position): \(title). \(String(excerpt.prefix(80)))"
    }

    /// Clears search, asks the store to add a case, and selects the new last case only if the count increased.
    private func addCase() {
        let previousCount = store.draftSuite.cases.count
        search = ""
        store.addCase()
        if store.draftSuite.cases.count > previousCount { selectedCaseID = store.draftSuite.cases.last?.id }
    }
}

/// The latest run's outcome for one case, across its repetitions.
struct CaseVerdict {
    let results: [EvaluationSampleResult]
    let isOutOfDate: Bool
    let isIncomplete: Bool

    /// Collects results for this case and marks them stale after revision or draft changes, or incomplete when repetitions are missing.
    init(run: EvaluationRun?, caseID: UUID, currentRevision: String? = nil, hasDraft: Bool = false) {
        let caseResults = run?.effectiveResults.filter { $0.caseID == caseID } ?? []
        results = caseResults
        isOutOfDate = run != nil && (hasDraft || currentRevision.map { $0 != run?.suiteRevision } == true)
        isIncomplete = run.map { caseResults.count < $0.repetitions } ?? false
    }

    var mark: WorkspaceStatusMark.State {
        if results.isEmpty { return .idle }
        if isOutOfDate || isIncomplete { return .attention }
        if results.contains(where: { $0.status == .failed }) { return .failed }
        if results.contains(where: { $0.status == .error || $0.errorMessage != nil }) { return .attention }
        if results.allSatisfy({ $0.status == .passed }) { return .passed }
        return .idle
    }

    var title: String {
        if results.isEmpty { return "Not run" }
        if isOutOfDate { return "Out of date" }
        if isIncomplete { return "Incomplete" }
        return switch mark {
        case .passed: results.count > 1 ? "Passed all \(results.count) attempts" : "Passed"
        case .failed:
            results.count > 1
                ? "Failed \(results.count(where: { $0.status == .failed })) of \(results.count) attempts"
                : "Failed"
        case .attention: "Needs review"
        case .idle, .running: "Not scored"
        }
    }
}

/// A case laid out as the exchange it tests: what you ask, what you expect,
/// and what the model actually said in the latest run.
private struct EvaluationCaseEditor: View {
    @Bindable var store: EvaluationStore
    @Binding var evaluationCase: EvaluationCase
    @Binding var prompt: String
    let scoringMode: ScoringMode
    let latestRun: EvaluationRun?
    let verdict: CaseVerdict
    let openRun: (UUID) -> Void
    let canDelete: Bool
    let isDisabled: Bool
    let duplicate: () -> Void
    let remove: () -> Void
    @State private var isConfirmingDeletion = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center) {
                TextField("Case name", text: $evaluationCase.name)
                    .font(.title2.weight(.semibold))
                    .textFieldStyle(.plain)
                    .help("Rename this case")
                    .accessibilityLabel("Case name")
                Spacer()
                Menu("Case actions", systemImage: "ellipsis") {
                    caseActions
                }
                .accessibilityActions { caseActions }
                .labelStyle(.iconOnly)
                .menuStyle(.button)
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .menuIndicator(.hidden)
                .help("Case actions")
            }

            CaseField("Prompt", symbol: "text.bubble") {
                PromptTextEditor(
                    text: $prompt,
                    label: "Prompt for \(evaluationCase.name.isEmpty ? "untitled case" : evaluationCase.name)"
                )
                .id(evaluationCase.id)
                .workspaceTextWell(minHeight: 82)
            }

            PromptToolAction(.editor(store, caseID: evaluationCase.id), features: $store.draftSuite.features)
                .disabled(isDisabled)

            if scoringMode != .review {
                CaseField(scoringMode.expectedLabel, symbol: "equal.square") {
                    TextEditor(text: $evaluationCase.expected)
                        .accessibilityLabel(scoringMode.expectedLabel)
                        .accessibilityIdentifier("Scoring expected text")
                        .font(.body)
                        .workspaceTextWell(minHeight: 54)
                    Text(scoringMode.expectedHelp).font(.caption).foregroundStyle(.secondary)
                }
            }

            LatestResponsePanel(verdict: verdict, run: latestRun, openRun: openRun)

            DocumentEvidenceReview(evaluationCase: $evaluationCase)

            DisclosureGroup {
                VStack(alignment: .leading, spacing: 14) {
                    PromptQuickActionsSection(prompt: $prompt, previewSource: {
                        .editor(store, caseID: evaluationCase.id, revisedPrompt: $0)
                    }, isDisabled: isDisabled)
                        .id(evaluationCase.id)
                    SuiteOptionalSection(title: "Field checks", detail: "\(evaluationCase.fieldAssertions?.count ?? 0) checks for structured responses") {
                        FieldAssertionsEditor(assertions: $evaluationCase.fieldAssertions, scoringMode: scoringMode)
                    }
                    ConversationConfigurationEditor(
                        configuration: $evaluationCase.conversation,
                        isDisabled: isDisabled, instructions: store.draftSuite.instructions,
                        model: store.draftSuite.modelConfiguration
                    )
                }
                .padding(.top, 12)
            } label: {
                Text("More options")
                    .font(.callout.weight(.semibold)).foregroundStyle(.secondary)
            }
            .disclosureGroupStyle(.automatic)
        }
        .disabled(isDisabled)
        .confirmationDialog(
            "Delete \(evaluationCase.name.isEmpty ? "this case" : evaluationCase.name)?",
            isPresented: $isConfirmingDeletion,
            titleVisibility: .visible
        ) {
            Button("Delete Case", role: .destructive, action: remove)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes its prompt and scoring value from the suite.")
        }
    }

    @ViewBuilder
    private var caseActions: some View {
        Button("Duplicate Case", systemImage: "plus.square.on.square") {
            guard !isDisabled else { return }
            duplicate()
        }
        Divider()
        Button("Delete Case", systemImage: "trash", role: .destructive) {
            guard !isDisabled, canDelete else { return }
            isConfirmingDeletion = true
        }
        .disabled(!canDelete)
    }
}

/// A labelled part of a case, such as its prompt or the answer you expect back.
private struct CaseField<Content: View, Accessory: View>: View {
    let title: String
    let symbol: String
    let detail: String?
    @ViewBuilder let accessory: Accessory
    @ViewBuilder let content: Content

    /// Creates a labeled case field with optional detail, evaluating its accessory and content builders once.
    init(_ title: String, symbol: String, detail: String? = nil,
         @ViewBuilder accessory: () -> Accessory = { EmptyView() },
         @ViewBuilder content: () -> Content) {
        self.title = title
        self.symbol = symbol
        self.detail = detail
        self.accessory = accessory()
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: symbol)
                    .foregroundStyle(.tint)
                    .frame(width: 16)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline).foregroundStyle(.primary)
                    if let detail, !detail.isEmpty, detail != title {
                        Text(detail).font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                accessory
            }
            .accessibilityElement(children: .combine)
            content
        }
    }
}

/// What the model said for this case in the latest run, with its verdict and reasoning.
private struct LatestResponsePanel: View {
    let verdict: CaseVerdict
    let run: EvaluationRun?
    let openRun: (UUID) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var sample: EvaluationSampleResult? {
        verdict.results.first { $0.status == .failed }
            ?? verdict.results.first { $0.status == .error || $0.errorMessage != nil }
            ?? verdict.results.first
    }

    var body: some View {
        CaseField("Latest response", symbol: "text.quote", detail: run.map { $0.startedAt.formatted(.relative(presentation: .named)) }) {
            if let run, sample != nil {
                Button("Open Run") { openRun(run.id) }
                    .buttonStyle(.link)
                    .font(.subheadline)
            }
        } content: {
            if let sample {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        WorkspaceStatusMark(state: verdict.mark, size: 18)
                        Text(verdict.title).font(.callout.weight(.semibold))
                        if let score = sample.score {
                            Text("Score \(score)/4").font(.callout).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                    if verdict.isOutOfDate {
                        Text("This response belongs to an earlier version. Run the suite again to check your changes.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    WorkspaceExpandableText(
                        sample.errorMessage.map(AttributedString.init) ?? .workspaceMarkdown(sample.response),
                        lineLimit: 4, label: "response"
                    )
                    .font(.body).lineSpacing(2)
                    if let rationale = sample.rationale, !rationale.isEmpty {
                        Divider()
                        VStack(alignment: .leading, spacing: 4) {
                            Text(sample.status == .passed ? "Why it passed" : "Why it was marked this way")
                                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            WorkspaceExpandableText(AttributedString(rationale), lineLimit: 3, label: "reasoning")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .workspaceInset(radius: 12)
                .transition(.blurReplace)
            } else {
                HStack(spacing: 10) {
                    Image(systemName: "text.bubble").foregroundStyle(.tertiary)
                    Text(run == nil ? "Select Run to see the response here." : "This case wasn’t part of the latest run.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 16).padding(.vertical, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .workspaceInset(radius: 12)
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: sample?.id)
    }
}

private struct SuiteCaseRow: View {
    let title: String
    let prompt: String
    let mark: WorkspaceStatusMark.State
    let isSelected: Bool
    @State private var isHovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            WorkspaceStatusMark(state: mark, size: 14)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.body.weight(isSelected ? .semibold : .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(prompt.isEmpty ? "Add a prompt…" : prompt)
                    .font(.callout).foregroundStyle(WorkspaceStyle.secondaryText).lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10).padding(.vertical, 9)
        .background(background, in: .rect(cornerRadius: WorkspaceStyle.controlRadius, style: .continuous))
        .overlay(alignment: .leading) {
            if isSelected {
                Capsule().fill(.tint).frame(width: 3).padding(.vertical, 9)
            }
        }
        .contentShape(.rect)
        .onHover { isHovering = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: isHovering)
    }

    private var background: Color {
        if isSelected { return Color.accentColor.opacity(0.13) }
        return isHovering ? Color.primary.opacity(0.04) : .clear
    }
}
