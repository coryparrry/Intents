import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum ResultFilter: String, CaseIterable, Identifiable {
    case all
    case passed
    case failed
    case issues
    case corrected

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .all: "All"
        case .passed: "Passed"
        case .failed: "Failed"
        case .issues: "Issues"
        case .corrected: "Corrected"
        }
    }

    /// Keep ordinary reports compact and never leave a picker pointing at a missing choice.
    static func available(for corrections: RunCorrections) -> [Self] {
        allCases.filter { $0 != .corrected || !corrections.byReply.isEmpty }
    }

    /// Tests a result against this filter, treating errors, unscored results, and judge failures as issues.
    func includes(_ result: EvaluationSampleResult, corrections: RunCorrections) -> Bool {
        switch self {
        case .all:
            true
        case .passed:
            result.status == .passed
        case .failed:
            result.status == .failed
        case .issues:
            result.status == .error || result.status == .unscored || result.judgeErrorMessage != nil
        case .corrected:
            corrections.byReply[result.id] != nil
        }
    }
}

private enum RunPage: CaseIterable, Hashable, Identifiable, Sendable {
    case report, workflow, performance

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .report: "Report"
        case .workflow: "Workflow trace"
        case .performance: "Performance"
        }
    }
}

struct RunDetailView: View {
    let run: EvaluationRun
    @Bindable var store: EvaluationStore
    let check: PromptCheck
    let baselineRuns: [EvaluationRun]
    let openCase: (UUID) -> Void
    @State private var exportDocument = JSONDocument()
    @State private var exportTelemetry = TelemetryFileExportController()
    @State private var isExporting = false
    @State private var exportError: String?
    @State private var selectedSampleID: UUID?
    @State private var pendingApproval: RunCorrections?
    @State private var selectedPage = RunPage.report
    @State private var selectedBaselineID: UUID?

    /// Seeds the comparison baseline and accepts a route back to the current case editor.
    init(run: EvaluationRun, store: EvaluationStore, check: PromptCheck, opensTrace: Bool = false,
         baselineRuns: [EvaluationRun], openCase: @escaping (UUID) -> Void) {
        self.run = run
        self.store = store
        self.check = check
        self.baselineRuns = baselineRuns
        self.openCase = openCase
        _selectedPage = State(initialValue: opensTrace ? .workflow : .report)
        _selectedBaselineID = State(initialValue: RunBaselineSelection.defaultID(for: run, candidates: baselineRuns))
    }

    var body: some View {
        let corrections = review(for: run)
        ZStack(alignment: .topLeading) {
            Group {
                switch selectedPage {
                case .report:
                    report(corrections)
                case .workflow:
                    WorkflowTraceView(run: run, sampleID: $selectedSampleID)
                        .id(run.id)
                case .performance:
                    performance
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Keep AppKit-backed report/trace controls out of an outgoing layout pass.
        .workspacePageTransition(value: selectedPage)
        .navigationTitle(run.suiteName)
        .onChange(of: corrections) { previous, current in
            pendingApproval = nil
            if previous.scope != current.scope { selectedSampleID = run.results.first?.id }
        }
        .onChange(of: run.id) { _, _ in
            selectedBaselineID = RunBaselineSelection.defaultID(for: run, candidates: baselineRuns)
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Run view", selection: $selectedPage) {
                    ForEach(RunPage.allCases) { page in
                        Text(page.title).tag(page)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .accessibilityIdentifier("Run view")
            }
            ToolbarItem(placement: .primaryAction) {
                WorkspaceResetControl(store: store)
            }
            ToolbarItem(placement: .primaryAction) {
                if selectedPage == .report {
                    Button("Approve as baseline", systemImage: "checkmark.seal") { pendingApproval = corrections }
                        .help("Choose this run as the reference for future release checks")
                        .disabled(store.isRunning || store.isReassessing || store.isProcessingFiles || isApprovedAssessment)
                        .accessibilityIdentifier("Approve as baseline")
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Export Run as JSON", systemImage: "square.and.arrow.up") {
                    do {
                        exportDocument = try exportTelemetry.prepare(.resultExport, telemetry: store.telemetry) { try JSONDocument(run: run) }
                        isExporting = true
                    } catch {
                        exportError = error.localizedDescription
                    }
                }
                .help("Export run data, including prompts and responses. Check for sensitive content before sharing.")
            }
        }
        .alert("Use this run as the suite baseline?", isPresented: Binding(
            get: { pendingApproval != nil }, set: { if !$0 { pendingApproval = nil } }
        ), presenting: pendingApproval) { reviewed in
            Button("Cancel", role: .cancel) {}
            Button("Use as baseline") { approveAsBaseline(reviewed) }
        } message: { reviewed in
            let report = RunReportPresentation(run: run, corrections: reviewed)
            Text(report.decisionMessage("\(run.suiteName) · \(run.startedAt.formatted()) · \(run.passedCount) of \(run.scoredCount) scored responses passed. This replaces the current reference for release checks. Approval alone does not mean the release checks passed."))
        }
        .fileExporter(
            isPresented: $isExporting,
            document: exportDocument,
            contentTypes: [.json],
            defaultFilename: "\(safeFilename(run.suiteName))-\(run.suiteVersion)-\(run.id.uuidString.prefix(8)).json",
            onCompletion: { result in
                exportTelemetry.complete(result)
                if case .failure(let error) = result { exportError = error.localizedDescription }
        }, onCancellation: { exportTelemetry.cancel() })
        .onDisappear { exportTelemetry.cancel() }
        .environment(\.workflowTelemetry, store.telemetry)
        .alert("Could not export run", isPresented: Binding(
            get: { exportError != nil }, set: { if !$0 { exportError = nil } }
        )) {
            Button("OK") { exportError = nil }
        } message: { Text(exportError ?? "") }
    }

    /// Read only the human annotations that still belong to this workspace and assessment.
    private func review(for value: EvaluationRun) -> RunCorrections {
        RunCorrections(run: value, projectID: store.selectedProjectID,
                       suiteID: store.selectedSuiteID, state: store.suiteLocalState)
    }

    /// Use one snapshot of the selected assessment for the headline, reply filter and release guidance.
    private func report(_ corrections: RunCorrections) -> some View {
        let presentation = RunReportPresentation(run: run, corrections: corrections)
        let caseID = presentation.editableFailedCase(in: store.draftSuite)
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    RunOverviewHeader(run: run)
                    if let execution = run.developerExecution {
                        DeveloperExecutionSummary(execution: execution)
                    }
                    RunReportSummary(presentation: presentation, editCase: caseID.map { id in { openCase(id) } })
                    WorkspaceFlowLayout(spacing: 16, lineSpacing: 8) {
                        Button("Review and release", systemImage: "checkmark.seal") {
                            proxy.scrollTo("release", anchor: .top)
                        }.accessibilityIdentifier("Jump to release checks")
                        Button("Inspect trace", systemImage: "point.3.connected.trianglepath.dotted") { selectedPage = .workflow }
                        Button("Compare performance", systemImage: "chart.xyaxis.line") { selectedPage = .performance }
                    }.buttonStyle(.borderless).foregroundStyle(Color.accentColor)
                    ResultsSection(run: run, store: store, check: check, corrections: corrections, selectedResultID: $selectedSampleID)
                        .id(corrections.scope)
                    RunConfigurationSection(run: run)
                        .padding(.top, 6)
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Review and release")
                            .font(.headline)
                            .accessibilityAddTraits(.isHeader)
                        RunWorkflowPanel(store: store, run: run, corrections: corrections)
                    }
                    .accessibilityIdentifier("Run review and release section")
                    .id("release")
                }
                .workspacePage()
            }
            .accessibilityIdentifier("Run report scroll")
        }
    }

    private var performance: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                RunOverviewHeader(run: run)
                RunSectionLabel("Performance and comparison")
                RunSummaryDashboard(run: run)
                RunAnalysisSection(run: run, baselineRuns: baselineRuns, selection: $selectedBaselineID)
            }
            .workspacePage()
        }
        .accessibilityIdentifier("Run performance scroll")
    }

    private var selectedAssessmentID: UUID? {
        guard let selectedID = run.selectedAssessmentID else { return run.assessments?.last?.id }
        return run.assessments?.first { $0.id == selectedID }?.id
    }

    private var isApprovedAssessment: Bool {
        store.activeBaselineApproval?.runID == run.id
            && store.activeBaselineApproval?.assessmentID == selectedAssessmentID
    }

    /// Approves the assessment selected for this run as its baseline.
    private func approveAsBaseline(_ reviewed: RunCorrections) {
        guard store.selection == .run(reviewed.scope.runID),
              let current = store.run(with: reviewed.scope.runID), review(for: current) == reviewed else {
            store.notice = "The run or its review changed. Check it again before approving."
            return
        }
        do {
            try store.approveBaseline(runID: reviewed.scope.runID, assessmentID: reviewed.scope.assessmentID)
        } catch {
            store.notice = error.localizedDescription
        }
    }

    /// Replaces filename characters outside ASCII letters, digits, underscores, and hyphens with a hyphen.
    private func safeFilename(_ value: String) -> String {
        value.replacingOccurrences(of: "[^A-Za-z0-9_-]+", with: "-", options: .regularExpression)
    }
}

private struct RunOverviewHeader: View {
    let run: EvaluationRun

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(run.startedAt, format: .dateTime.weekday(.wide).day().month(.wide).hour().minute())
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Text(run.suiteName)
                        .font(.largeTitle.weight(.bold))
                        .lineLimit(2)
                }
                Spacer(minLength: 16)
                RunStatusBadge(run: run)
            }
            WorkspaceFlowLayout(spacing: 16, lineSpacing: 6) {
                WorkspaceMetaLabel(run.suiteVersion, symbol: "tag")
                WorkspaceMetaLabel(run.reportScoringMode.title, symbol: "checkmark.seal")
                WorkspaceMetaLabel(run.execution?.modelDisplayName ?? run.environment.model, symbol: "cpu")
                WorkspaceMetaLabel(scorerSummary, symbol: "person.badge.shield.checkmark")
                WorkspaceMetaLabel(
                    run.totalDuration.formatted(.units(allowed: [.minutes, .seconds], width: .abbreviated)),
                    symbol: "timer"
                )
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .accessibilityElement(children: .combine)
        }
    }

    private var scorerSummary: String {
        let names = Set(run.effectiveResults.map { $0.scorerSummary(scoringMode: run.reportScoringMode) })
        if names.count == 1, let name = names.first {
            return run.reportScoringMode == .modelJudge ? "Judged by \(name)" : "Scored by \(name)"
        }
        if names.count > 1 {
            return run.reportScoringMode == .modelJudge ? "Judged by multiple models" : "Scored by multiple scorers"
        }
        return run.reportScoringMode == .modelJudge ? "AI rubric" : run.reportScoringMode.title
    }
}

private struct RunStatusBadge: View {
    let run: EvaluationRun

    private var title: LocalizedStringResource {
        if run.cancelled { return "Cancelled" }
        if run.stoppedEarly { return "Stopped early" }
        if run.errorCount > 0 { return "Completed with issues" }
        if run.failedCount > 0 { return "Completed with failures" }
        return "Completed"
    }

    private var symbol: String {
        if run.cancelled { return "stop.circle.fill" }
        if run.stoppedEarly || run.errorCount > 0 { return "exclamationmark.circle.fill" }
        if run.failedCount > 0 { return "xmark.circle.fill" }
        return "checkmark.circle.fill"
    }

    private var color: Color {
        if run.cancelled || run.stoppedEarly { return WorkspaceStyle.warning }
        if run.errorCount > 0 { return WorkspaceStyle.warning }
        return run.failedCount > 0 ? WorkspaceStyle.failure : WorkspaceStyle.success
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, color)
            Text(title).foregroundStyle(.primary)
        }
        .font(.callout.weight(.semibold))
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.fill.tertiary, in: .capsule)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityIdentifier("Run status")
    }
}

/// A collapsible section heading at the foot of the run report.
private struct RunSectionLabel: View {
    let title: String

    /// Creates a run section label with the supplied title.
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
    }
}

private struct RunConfigurationSection: View {
    let run: EvaluationRun

    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 14) {
                LabeledText(label: "Instructions", text: run.instructions.isEmpty ? "None" : run.instructions)
                if let execution = run.execution {
                    let configuration = execution.configuration
                    LabeledText(
                        label: "Model provider",
                        text: "\(execution.modelDisplayName) · \(configuration.provider.title)"
                    )
                    LabeledText(
                        label: "Reasoning and generation",
                        text: "Reasoning \(configuration.reasoningLevel.title) · \(configuration.samplingSummary) · temperature \(configuration.temperatureEnabled ? configuration.temperature.formatted(.number.precision(.fractionLength(2))) : "automatic") · maximum \(configuration.maximumResponseTokens) response tokens"
                    )
                    LabeledText(
                        label: "Context and references",
                        text: contextSummary(execution: execution)
                    )
                    LabeledText(
                        label: "Execution contract",
                        text: "\(execution.behaviorVersion) · capabilities: \(execution.capabilities.joined(separator: ", ")) · tools: \(execution.toolNames.isEmpty ? "none" : execution.toolNames.joined(separator: ", "))"
                    )
                    if let features = execution.features {
                        FeatureConfigurationSummary(configuration: features)
                    }
                }
                if let assessment = run.selectedAssessment {
                    LabeledText(label: "Assessment rubric", text: assessment.rubric)
                    LabeledText(label: "Selected judge", text: assessment.judge.displayName)
                    LabeledText(
                        label: "Assessment scoring",
                        text: "Prompt \(assessment.promptVersion) · scores \(assessment.passingScore)–4 pass"
                    )
                } else if run.scoringMode == .modelJudge {
                    LabeledText(label: "AI rubric requirements", text: run.criteria)
                    LabeledText(
                        label: "AI judge",
                        text: "Prompt \(run.judgePromptVersion ?? "legacy") · scores \(run.judgePassingScore ?? EvaluationSuite.judgePassingScore)–4 pass · selected provider with fixed greedy decoding and tools off"
                    )
                }
                LabeledText(
                    label: "Environment",
                    text: "\(run.environment.model) · \(run.environment.modelContextSize) token context · \(run.environment.operatingSystem) · \(run.environment.locale)"
                )
                if !run.attachments.isEmpty {
                    LabeledText(
                        label: "Shared reference files",
                        text: run.attachments.map {
                            "\($0.name) (\($0.kind.rawValue), \($0.byteCount) bytes, SHA-256 \($0.sha256))"
                        }.joined(separator: "\n")
                    )
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .workspaceSurface()
            .padding(.top, 12)
        } label: {
            RunSectionLabel("Run configuration")
        }
    }

    /// Summarizes requested and effective context limits, token reserves, counting evidence, and the saved context/reference policies.
    private func contextSummary(execution: EvaluationExecutionTrace) -> String {
        let configuration = execution.configuration
        let requested = configuration.maximumInputTokens.map { "\($0) tokens" } ?? "automatic"
        let effective = execution.effectiveInputTokenLimit.map { " · effective \($0) tokens" } ?? ""
        let toolReserve = execution.reservedToolOutputTokens.flatMap { $0 > 0 ? " · tool reserve \($0) tokens" : nil } ?? ""
        let judgeReserve = execution.reservedJudgeOverheadTokens.flatMap { $0 > 0 ? " · judge reserve \($0) tokens" : nil } ?? ""
        let counting = execution.inputTokenCountingMethod.map { " · \($0)" } ?? ""
        let imageCounting = execution.imageInputTokenCountAvailable == false
            ? " · image input token count unavailable"
            : ""
        return "Requested \(requested)\(effective)\(toolReserve)\(judgeReserve)\(counting)\(imageCounting) · \(configuration.contextPolicy.title) · \(configuration.referenceMode.title)"
    }
}

private struct ResultsSection: View {
    let run: EvaluationRun
    let store: EvaluationStore
    let check: PromptCheck
    let corrections: RunCorrections
    @State private var filter = ResultFilter.all
    @State private var searchText = ""
    @Binding var selectedResultID: UUID?
    @State private var showsExtraColumns = false

    private var results: [EvaluationSampleResult] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return run.effectiveResults.filter { result in
            filter.includes(result, corrections: corrections)
                && (query.isEmpty
                    || result.caseName.localizedCaseInsensitiveContains(query)
                    || result.prompt.localizedCaseInsensitiveContains(query)
                    || result.response.localizedCaseInsensitiveContains(query)
                    || result.reasoningText?.localizedCaseInsensitiveContains(query) == true
                    || result.judgeReasoningText?.localizedCaseInsensitiveContains(query) == true
                    || result.errorMessage?.localizedCaseInsensitiveContains(query) == true
                    || result.scorerSummary(scoringMode: run.reportScoringMode).localizedCaseInsensitiveContains(query))
        }
    }

    private var isFiltering: Bool {
        filter != .all || !searchText.isEmpty
    }

    private var selectedResult: EvaluationSampleResult? {
        guard let selectedResultID else { return results.first }
        return results.first(where: { $0.id == selectedResultID }) ?? results.first
    }

    /// Build the selected reply's correction view only for an eligible saved response.
    private func judgment(for result: EvaluationSampleResult) -> ReplyJudgmentView? {
        guard let target = JudgmentTarget.savedReply(in: run, id: result.id, store: store) else { return nil }
        return ReplyJudgmentView(store: store, target: target)
    }

    /// Carry a supported historical failure to the window's existing temporary check.
    private func recheck(for result: EvaluationSampleResult) -> RecheckPromptButton? {
        guard run.suiteID == store.selectedSuiteID, run.projectID == store.selectedProjectID,
              store.runs.contains(where: { $0.id == run.id }),
              let source = SavedPromptCheck(run: run, sampleID: result.id) else { return nil }
        return RecheckPromptButton(source: source, store: store, check: check, selected: $selectedResultID)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) {
                    resultsHeading
                    Spacer(minLength: 0)
                    if !run.results.isEmpty {
                        resultPicker.pickerStyle(.segmented).fixedSize()
                        resultSearch
                    }
                }
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        resultsHeading
                        Spacer(minLength: 0)
                        if !run.results.isEmpty { resultSearch }
                    }
                    if !run.results.isEmpty {
                        ViewThatFits(in: .horizontal) {
                            resultPicker.pickerStyle(.segmented).fixedSize()
                            resultPicker.pickerStyle(.menu)
                        }
                    }
                }
            }
            .padding(.horizontal, 18).padding(.vertical, 14)
            Divider()

            if run.results.isEmpty {
                ContentUnavailableView(
                    run.cancelled ? "Cancelled Before Results" : "No Results Collected",
                    systemImage: run.cancelled ? "stop.circle" : "tray",
                    description: Text(run.cancelled
                        ? "This run was cancelled before a response was collected. Start a new run from the Suite Editor."
                        : "This run did not collect any responses. Review its configuration and start a new run from the Suite Editor.")
                )
                .frame(maxWidth: .infinity, minHeight: 220)
            } else if results.isEmpty {
                ContentUnavailableView(
                    "No Matching Results",
                    systemImage: "line.3.horizontal.decrease.circle",
                    description: Text("Change the filter or search text to see more results.")
                )
                .frame(maxWidth: .infinity, minHeight: 220)
            } else {
                Table(results, selection: Binding(
                    get: { selectedResultID },
                    set: { selectedResultID = $0 ?? results.first?.id }
                )) {
                    TableColumn("Case") { result in
                        Text(run.repetitions > 1 && !showsExtraColumns
                             ? "Reply \(result.repetition) · \(result.caseName)" : result.caseName)
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(1)
                            .help(result.caseName)
                    }
                    .width(min: 160, ideal: 210)
                    TableColumn("Outcome") { result in
                        ResultStatusLabel(result: result)
                    }
                    .width(min: 90, ideal: 110)
                    if showsExtraColumns {
                        TableColumn("Scorer") { result in
                            Text(result.scorerSummary(scoringMode: run.reportScoringMode))
                                .lineLimit(1)
                                .help(result.scorerSummary(scoringMode: run.reportScoringMode))
                        }
                        .width(min: 140, ideal: 160)
                    }
                    TableColumn("Score") { result in
                        Text(result.score.map { "\($0) / 4" } ?? "—")
                            .monospacedDigit()
                            .foregroundStyle(result.score == nil ? Color.secondary : Color.primary)
                    }
                    .width(70)
                    if showsExtraColumns {
                        TableColumn("Latency") { result in
                            Text(Duration.milliseconds(result.durationMilliseconds)
                                .formatted(.units(allowed: [.seconds, .milliseconds], width: .abbreviated)))
                                .monospacedDigit()
                        }
                        .width(min: 90, ideal: 110)
                        TableColumn("Tokens") { result in
                            Text(result.usage.totalTokens.formatted())
                                .monospacedDigit()
                        }
                        .width(75)
                        TableColumn("Repetition") { result in
                            Text("\(result.repetition) / \(run.repetitions)")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        .width(80)
                    }
                }
                .id(showsExtraColumns)
                .tableStyle(.inset(alternatesRowBackgrounds: false))
                .scrollContentBackground(.hidden)
                .scrollIndicators(.visible, axes: .horizontal)
                .frame(height: min(320, CGFloat(results.count) * 25 + 34))
                .accessibilityIdentifier("Result list")
                .accessibilityHint(showsExtraColumns ? "Scroll horizontally to see all result columns." : "Use More columns to show scorer, latency, tokens, and repetition.")

                if let selectedResult {
                    Divider()
                    EvaluationResultDetail(
                        result: selectedResult,
                        scoringMode: run.reportScoringMode,
                        repetitions: run.repetitions,
                        subjectModelName: run.execution?.modelDisplayName ?? run.environment.model,
                        modelConfiguration: run.execution?.configuration ?? run.suiteDefinition?.modelConfiguration,
                        instructions: run.instructions,
                        judgment: judgment(for: selectedResult),
                        recheck: recheck(for: selectedResult)
                    )
                    .id(selectedResult.id)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
                }
            }
        }
        .workspaceSurface()
        .onAppear {
            repairEditorSelection(selectedResultID, ids: results.map(\.id)) { selectedResultID = $0 }
        }
        .onChange(of: results.map(\.id)) { _, _ in
            repairEditorSelection(selectedResultID, ids: results.map(\.id)) { selectedResultID = $0 }
        }
        .onChange(of: corrections.byReply.isEmpty) { _, empty in
            if empty, filter == .corrected { clearFilters() }
        }
    }

    private var resultsHeading: some View {
        HStack(spacing: 8) {
            Text("Results").font(.headline).accessibilityAddTraits(.isHeader)
            Text(isFiltering ? "\(results.count) of \(run.results.count)" : "\(run.results.count)")
                .font(.subheadline.weight(.medium).monospacedDigit())
                .foregroundStyle(.secondary)
            if !run.results.isEmpty {
                Button(showsExtraColumns ? "Fewer columns" : "More columns") { showsExtraColumns.toggle() }
                    .buttonStyle(.borderless)
                    .font(.caption)
            }
        }
        .fixedSize()
    }

    private var resultPicker: some View {
        Picker("Result filter", selection: $filter) {
            ForEach(ResultFilter.available(for: corrections)) { filter in Text(filter.title).tag(filter) }
        }
        .labelsHidden()
    }

    private var resultSearch: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.tertiary)
            TextField("Search results", text: $searchText)
                .textFieldStyle(.plain)
                .accessibilityLabel("Search case, prompt, or response")
                .accessibilityIdentifier("Search results")
            if isFiltering {
                Button("Clear filters", systemImage: "xmark.circle.fill") { clearFilters() }
                    .labelStyle(.iconOnly).buttonStyle(.plain)
                    .foregroundStyle(.tertiary)
                    .accessibilityIdentifier("Clear result filters")
            }
        }
        .font(.callout)
        .padding(.horizontal, 9).padding(.vertical, 6)
        .frame(minWidth: 128, idealWidth: 210, maxWidth: 210)
        .workspaceInset(radius: 7)
    }

    /// Restores the all-results filter and clears the search query.
    private func clearFilters() {
        filter = .all
        searchText = ""
    }
}

private struct ResultStatusLabel: View {
    let result: EvaluationSampleResult

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: statusSymbol)
                .symbolRenderingMode(result.status == .unscored ? .monochrome : .palette)
                .foregroundStyle(result.status == .unscored ? AnyShapeStyle(.secondary) : AnyShapeStyle(.white), statusColor)
            Text(statusTitle).foregroundStyle(.primary)
        }
        .font(.callout)
        .accessibilityElement(children: .combine)
    }

    private var statusTitle: String {
        switch result.status {
        case .passed: "Passed"
        case .failed: "Failed"
        case .unscored: "Unscored"
        case .error: "Error"
        }
    }

    private var statusSymbol: String {
        switch result.status {
        case .passed: "checkmark.circle.fill"
        case .failed: "xmark.circle.fill"
        case .unscored: "circle.dotted"
        case .error: "exclamationmark.triangle.fill"
        }
    }

    private var statusColor: Color {
        switch result.status {
        case .passed: WorkspaceStyle.success
        case .failed: WorkspaceStyle.failure
        case .error: WorkspaceStyle.warning
        case .unscored: .secondary
        }
    }
}

struct EvaluationResultDetail: View {
    let result: EvaluationSampleResult
    let scoringMode: ScoringMode
    let repetitions: Int
    let subjectModelName: String
    let modelConfiguration: EvaluationModelConfiguration?
    var instructions: String = ""
    var judgment: ReplyJudgmentView? = nil
    var recheck: RecheckPromptButton? = nil
    @State private var hasCopiedResponse = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ResultCardHeader(
                result: result,
                repetitions: repetitions,
                subjectModelName: subjectModelName,
                scorerSummary: result.scorerSummary(scoringMode: scoringMode),
                judgedByModel: scoringMode == .modelJudge && result.judgeIdentity?.requestedModelID != "none"
            )

            Divider()

            if let errorMessage = result.errorMessage {
                ErrorBanner(
                    title: "Response failed",
                    message: errorMessage,
                    category: result.errorCategory
                )
            }
            if let refusal = result.refusal {
                RefusalExplanationView(trace: refusal)
            }

            PromptToolAction(.recorded(result.prompt, effective: result.effectivePrompt, instructions: instructions,
                                       scoring: scoringMode, expected: result.expected,
                                       earlier: result.featureTrace?.conversation?.finalToolSetup ?? [], model: modelConfiguration))
            LabeledText(label: "Prompt", text: result.prompt)

            if let effectivePrompt = result.effectivePrompt, effectivePrompt != result.prompt {
                LabeledText(label: "Effective model input", text: effectivePrompt)
            }

            if !result.expected.isEmpty {
                LabeledText(label: "Expected or reference answer", text: result.expected)
            }

            ResponseTextBlock(
                response: result.response,
                hasCopied: hasCopiedResponse,
                copy: copyResponse
            )

            if result.reasoningText != nil || result.usage.reasoningTokens > 0 {
                ReasoningTraceSection(
                    title: "Response reasoning",
                    text: result.reasoningText,
                    tokenCount: result.usage.reasoningTokens
                )
            }

            if let judgment {
                judgment
            } else if let recheck {
                recheck
            } else if let rationale = result.rationale {
                LabeledText(
                    label: "Scoring rationale",
                    text: rationale
                )
            }

            if result.judgeReasoningText != nil || (result.judgeUsage?.reasoningTokens ?? 0) > 0 {
                ReasoningTraceSection(
                    title: "AI judge reasoning",
                    text: result.judgeReasoningText,
                    tokenCount: result.judgeUsage?.reasoningTokens ?? 0
                )
            }

            if let judgeErrorMessage = result.judgeErrorMessage {
                ErrorBanner(
                    title: "AI scoring failed",
                    message: judgeErrorMessage,
                    category: result.judgeErrorCategory
                )
            }
            if let refusal = result.judgeTrace?.refusal {
                RefusalExplanationView(trace: refusal, title: "Why the judge refused")
            }

            // Supporting evidence reads as one compact group of expandable rows.
            VStack(alignment: .leading, spacing: 2) {
                DisclosureGroup("Response details") {
                    VStack(alignment: .leading, spacing: 10) {
                        LabeledText(label: "Generated by", text: subjectModelName)
                        LabeledText(label: "Scored by", text: result.scorerSummary(scoringMode: scoringMode))
                        LabeledContent("Response time", value: Duration.milliseconds(result.durationMilliseconds)
                            .formatted(.units(allowed: [.seconds, .milliseconds], width: .abbreviated)))
                        LabeledContent("Total tokens", value: result.usage.totalTokens.formatted())
                        if let effectivePrompt = result.effectivePrompt, effectivePrompt != result.prompt {
                            LabeledText(label: "Effective model input", text: effectivePrompt)
                        }
                    }.font(.callout).padding(.top, 8)
                }
                SampleTraceSection(result: result)
                if let assertions = result.fieldAssertionResults, !assertions.isEmpty {
                    FieldAssertionEvidenceSection(results: assertions)
                }
                if let trace = result.featureTrace { FeatureTraceSection(trace: trace, instructions: instructions,
                    model: modelConfiguration, scoring: scoringMode, expected: result.expected) }
                if let transcript = result.featureTrace?.transcript {
                    TranscriptFeedbackSection(
                        trace: transcript,
                        configuration: modelConfiguration,
                        caseName: result.caseName,
                        repetition: result.repetition
                    )
                }
                if let trace = result.judgeTrace { JudgeEvidenceSection(trace: trace) }
            }
            .padding(.top, 4)
        }
        .textSelection(.enabled)
    }

    /// Copies the selected response to the general pasteboard and marks the copy action as completed.
    private func copyResponse() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(result.response, forType: .string)
        hasCopiedResponse = true
    }
}

private struct ReasoningTraceSection: View {
    let title: LocalizedStringResource
    let text: String?
    let tokenCount: Int

    var body: some View {
        DisclosureGroup(title) {
            Text(text ?? "The model used \(tokenCount) reasoning tokens, but did not expose readable reasoning for this response.")
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8)
        }
        .font(.callout)
    }
}

struct ResultCardHeader: View {
    let result: EvaluationSampleResult
    let repetitions: Int
    let subjectModelName: String
    let scorerSummary: String
    let judgedByModel: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            WorkspaceStatusMark(state: mark, size: 24)

            VStack(alignment: .leading, spacing: 2) {
                Text(result.caseName)
                    .font(.title3.weight(.semibold))
                if repetitions > 1 {
                    Text("Repetition \(result.repetition) of \(repetitions)")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Text("Generated by \(subjectModelName)")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(subjectModelName)
                Text(judgedByModel ? "Judged by \(scorerSummary)" : "Scored by \(scorerSummary)")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(scorerSummary)
                    .accessibilityIdentifier("Result scorer")
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .trailing, spacing: 2) {
                if let score = result.score {
                    Text("\(score) / 4")
                        .font(.title3.weight(.semibold).monospacedDigit())
                }
                Text(statusTitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: true, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private var mark: WorkspaceStatusMark.State {
        switch result.status {
        case .passed: .passed
        case .failed: .failed
        case .error: .attention
        case .unscored: .idle
        }
    }

    private var statusTitle: String {
        switch result.status {
        case .passed: "Passed"
        case .failed: "Failed"
        case .unscored: "Unscored"
        case .error: "Error"
        }
    }
}

private struct ResponseTextBlock: View {
    let response: String
    let hasCopied: Bool
    let copy: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("Response")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if !response.isEmpty {
                    Button(
                        hasCopied ? "Copied" : "Copy Response",
                        systemImage: hasCopied ? "checkmark" : "doc.on.doc",
                        action: copy
                    )
                    .buttonStyle(.borderless)
                }
            }
            Group {
                if response.isEmpty {
                    Text("No response was captured.").foregroundStyle(.secondary)
                } else {
                    Text(AttributedString.workspaceMarkdown(response))
                }
            }
            .lineSpacing(2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .workspaceInset(radius: 12)
        }
    }
}

private struct ErrorBanner: View {
    let title: String
    let message: String
    let category: String?

    var body: some View {
        WorkspaceNotice(.failure, title: title, message: category.map { "\(message)\n\($0)" } ?? message)
    }
}

struct LabeledText: View {
    let label: LocalizedStringResource
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(text)
                .font(.body)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
