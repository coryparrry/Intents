import SwiftUI

struct ReviewJudgeChecksPane: View {
    @Bindable var store: EvaluationStore
    let showSamples: () -> Void
    @Environment(\.openSettings) private var openSettings
    @AppStorage("settingsPage") private var settingsPage = "mcp"
    @State private var connectionID: UUID?
    @State private var error: String?
    private var examples: [EvaluationReviewedJudgeExample] { store.suiteLocalState.reviewedJudgeExamples }
    /// Show a warning only on rows sharing contradictory verdicts for one recorded reply.
    static func warning(for example: EvaluationReviewedJudgeExample, conflicts: Set<RetainedJudgeExamples.Key>) -> String? {
        conflicts.contains(example.sourceKey) ? "Conflicting verdicts. Remove the outdated example before replay." : nil
    }

    var body: some View {
        let projection = EvaluationReviewWorkflow.projection(runs: store.runs, suiteID: store.selectedSuiteID,
                                                           state: store.suiteLocalState.review)
        let conflicts = RetainedJudgeExamples.conflicts(in: examples)
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                if store.judgeConnections.isEmpty {
                    Button("Set up a judge in Settings…", systemImage: "gearshape") {
                        settingsPage = "judges"
                        openSettings()
                    }
                }
                Text("Keep examples used to refine your judge in Development. Reserve Held-out test for examples you have not used to tune its rubric. Moving an example moves every repetition and run of the same case.")
                    .font(.callout).foregroundStyle(.secondary)
                HStack {
                    Picker("Judge connection", selection: $connectionID) {
                        Text("Choose a judge").tag(Optional<UUID>.none)
                        ForEach(store.judgeConnections) { Text($0.name).tag(Optional($0.id)) }
                    }
                    Button("Run judge checks") { if let connectionID { store.runJudgeChecks(connectionID: connectionID) } }
                        .buttonStyle(.borderedProminent)
                        .disabled(connectionID == nil || examples.isEmpty || store.isRunning || store.isReassessing)
                    if store.isReassessing { ProgressView().controlSize(.small) }
                }
                Text("Checks replay recorded outputs using the existing evidence-transfer approval. They do not run the app feature again. Results are grouped by scoring contract; error examples remain visible.")
                    .font(.caption).foregroundStyle(.secondary)
            }.padding(18).workspaceSurface()
            if let report = store.latestJudgeCheck {
                Text("Latest check · \(store.judgeConnections.first(where: { $0.id == report.connectionID })?.name ?? "Saved judge")")
                    .font(.headline)
                ForEach(report.calibrationGroups) { group in
                    ReviewCalibrationSummary(group: group)
                }
                let errors = report.results.filter { $0.errorMessage != nil }
                if !errors.isEmpty {
                    DisclosureGroup("Unavailable checks · \(errors.count)") {
                        ForEach(errors) { result in
                            let source = projection.samplesByID["\(result.example.sourceRunID)/\(result.example.sampleID)"]
                            VStack(alignment: .leading, spacing: 6) {
                                Text("\(source?.sample.caseName ?? "Source unavailable") · \((result.example.partition ?? .development).title)")
                                    .font(.callout.weight(.medium))
                                Text("Run \(result.example.sourceRunID.uuidString.prefix(8)) · Sample \(result.example.sampleID.uuidString.prefix(8))")
                                    .font(.caption.monospaced()).foregroundStyle(.secondary)
                                Text(result.errorMessage ?? "Unavailable").font(.callout).textSelection(.enabled)
                                if source != nil {
                                    Button("Open report") { store.selection = .run(result.example.sourceRunID) }.buttonStyle(.borderless)
                                }
                            }.padding(.vertical, 8)
                        }
                    }.padding(18).workspaceSurface()
                }
            }
            if examples.isEmpty {
                WorkspaceEmptyState(symbol: "checkmark.seal", title: "No reviewed judge examples",
                                    detail: "Save a human review in Samples, then use it as a judge check. Existing judgment corrections can also supply examples.",
                                    actionTitle: "Review samples", action: showSamples)
                    .workspaceSurface()
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    WorkspacePanelHeader("Reviewed examples", count: examples.count)
                    ForEach(examples) { example in
                        let sample = projection.samplesByID["\(example.sourceRunID)/\(example.sampleID)"]
                        let source = example.reviewSource == nil ? "Correction" : "Sample review"
                        let assessment = example.sourceAssessmentID.uuidString.prefix(8)
                        let name = sample?.sample.caseName ?? "Source unavailable"
                        let reply = sample.map { "Reply \($0.sample.repetition)" } ?? "Sample \(example.sampleID.uuidString.prefix(8))"
                        HStack(alignment: .top, spacing: 16) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(verbatim: name).font(.callout.weight(.medium))
                                Text("\(reply) · \(source) · Assessment \(assessment)").font(.caption).foregroundStyle(.secondary)
                                if let warning = Self.warning(for: example, conflicts: conflicts) {
                                    Label {
                                        Text(warning)
                                    } icon: {
                                        Image(systemName: "exclamationmark.triangle").foregroundStyle(WorkspaceStyle.warning)
                                    }
                                    .font(.callout).fixedSize(horizontal: false, vertical: true)
                                }
                                Text("Human: \(example.expectedStatus.rawValue) · \(example.reason)")
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(3)
                                    .help(example.reason)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                            Picker("Example group", selection: Binding(
                                get: { example.partition ?? .development },
                                set: { partition in
                                    do { try store.setJudgeCheckPartition(exampleID: example.id, partition: partition) }
                                    catch { self.error = error.localizedDescription }
                                }
                            )) { ForEach(EvaluationJudgeCheckPartition.allCases) { Text($0.title).tag($0) } }
                                .labelsHidden().fixedSize().disabled(store.isReassessing)
                            Button("Remove judge example", systemImage: "trash", role: .destructive) {
                                do { try store.removeJudgeCheckExample(id: example.id) }
                                catch { self.error = error.localizedDescription }
                            }
                            .labelStyle(.iconOnly)
                            .accessibilityIdentifier("Remove judge example")
                            .accessibilityLabel("Remove judge example · \(name) · \(reply) · \(source) · \(example.expectedStatus.rawValue) · Assessment \(assessment)")
                            .disabled(store.isRunning || store.isReassessing || store.isProcessingFiles)
                            .help("Remove this judge check. Its human review and other examples keep their existing groups.")
                        }.padding(.horizontal, 18).padding(.vertical, 12)
                        Divider()
                    }
                }.workspaceSurface()
            }
        }
        .onAppear { connectionID = store.draftSuite.judgeConfiguration.connectionID }
        .alert("Could not update judge examples", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
    }
}

private struct ReviewCalibrationSummary: View {
    let group: EvaluationJudgeCalibrationGroup
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(group.partition.title).font(.headline)
                Spacer()
                Text(group.contractDigest == "unknown" ? "Contract unavailable" : "Contract \(group.contractDigest.prefix(8))")
                    .font(.caption.monospaced()).foregroundStyle(.secondary)
            }
            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 8) {
                GridRow { Text("Correctly accepted successes"); Text(group.correctPasses.formatted()) }
                GridRow { Text("Incorrectly rejected successes"); Text("\(group.falseFailures) / \(group.humanPassCount) human successes") }
                GridRow { Text("Incorrectly accepted failures"); Text("\(group.falsePasses) / \(group.humanFailCount) human failures") }
                GridRow { Text("Correctly rejected failures"); Text(group.correctFailures.formatted()) }
                GridRow { Text("Unavailable or errors"); Text(group.unavailable.formatted()) }
            }.font(.callout)
            Text("False-pass rate: \(rate(group.falsePassRate)) · False-failure rate: \(rate(group.falseFailureRate))")
                .font(.callout.weight(.medium))
            if !group.hasBothClasses {
                Label("Include both human successes and failures to assess this judge. Missing classes have no estimated rate.", systemImage: "info.circle")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text("Counts are examples, not independent cases. Small held-out sets provide limited evidence; these checks do not certify a release.")
                .font(.caption).foregroundStyle(.secondary)
        }.padding(18).workspaceSurface()
    }
    /// Formats an optional fractional score as a percentage, identifying missing evidence as unavailable.
    private func rate(_ value: Double?) -> String {
        value.map { $0.formatted(.percent.precision(.fractionLength(1))) } ?? "Unavailable"
    }
}
