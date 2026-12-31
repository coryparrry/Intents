import SwiftUI

struct RunWorkflowPanel: View {
    @Bindable var store: EvaluationStore
    let run: EvaluationRun
    let corrections: RunCorrections
    @State private var correctionSample: JudgmentTarget?
    @State private var releaseReportRunID: UUID?

    private var selectedAssessment: EvaluationAssessment? { run.selectedAssessment }

    private var isApprovedAssessment: Bool {
        store.activeBaselineApproval?.runID == run.id
            && store.activeBaselineApproval?.assessmentID == selectedAssessment?.id
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                WorkspaceIcon(symbol: "person.badge.shield.checkmark", size: 26)
                Text("Check this run against the release policy, or reassess its saved responses with a judge.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 12) {
                if let assessments = run.assessments, !assessments.isEmpty {
                    Picker("Selected assessment", selection: Binding(
                        get: { run.selectedAssessmentID ?? assessments[assessments.count - 1].id },
                        set: { id in
                            do { try store.selectAssessment(runID: run.id, assessmentID: id) }
                            catch { store.notice = error.localizedDescription }
                        }
                    )) {
                        ForEach(assessments) { assessment in
                            Text("\(assessment.judge.displayName) · \(assessment.createdAt.formatted(date: .abbreviated, time: .shortened))")
                                .tag(assessment.id)
                        }
                    }

                    if let assessment = selectedAssessment {
                        DisclosureGroup("Assessment details") {
                          Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 5) {
                            GridRow { Text("Origin"); Text(assessment.origin.rawValue) }
                            GridRow { Text("Prompt"); Text(assessment.promptVersion) }
                            GridRow { Text("Judge"); Text(assessment.judge.displayName) }
                            GridRow { Text("Errors"); Text(assessment.errorCount.formatted()) }
                            GridRow {
                                Text("Judge cost")
                                Text(assessment.cost.usd.map { $0.formatted(.currency(code: "USD")) }
                                     ?? assessment.cost.explanation)
                            }
                        }
                          .font(.callout)
                          .padding(.top, 8)
                        }

                        let targets = JudgmentTarget.choices(in: run, projectID: store.selectedProjectID)
                        if !targets.isEmpty {
                            Menu("Correct a judgment") {
                                ForEach(targets) { target in
                                    Button(target.title) { correctionSample = target }
                                }
                            }
                            .accessibilityIdentifier("Correct a judgment")
                        }
                    }
                } else {
                    Text("This run has no separately stored assessment. Legacy run scores remain unchanged.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                HStack {
                    Menu("Reassess saved responses") {
                        ForEach(store.judgeConnections) { connection in
                            Button(connection.name) { store.reassessRun(id: run.id, connectionID: connection.id) }
                        }
                    }
                    .disabled(store.judgeConnections.isEmpty || store.isReassessing)
                    if store.isReassessing { ProgressView().controlSize(.small) }

                    Button("Release report", systemImage: "shippingbox.and.arrow.backward") {
                        releaseReportRunID = run.id
                    }
                    Spacer()
                    if isApprovedAssessment {
                        Label("Approved baseline", systemImage: "checkmark.seal.fill")
                            .foregroundStyle(.green)
                    }
                }
                .disabled(store.isRunning || store.isReassessing || store.isProcessingFiles)

                if releaseReportRunID == run.id {
                    let report = store.releaseCheckReport(runID: run.id)
                    let presentation = RunReportPresentation(run: run, corrections: corrections)
                    WorkspaceNotice(report.outcome == .passed && corrections.disputedPasses == 0 ? .success : .warning,
                                    title: report.summary, message: presentation.decisionMessage(releaseGuidance(report.outcome)))
                    Text(EvaluationReleaseCheckEvaluator.markdown(report))
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .padding(10)
                        .workspaceInset(radius: 7)
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .workspaceSurface()
        .sheet(item: $correctionSample) { sample in
            JudgmentCorrectionView(store: store, target: sample)
        }
    }
    /// Interprets the stored policy result without changing the evidence or the approved reference.
    private func releaseGuidance(_ outcome: EvaluationReleaseCheckExit) -> String {
        switch outcome {
        case .passed: "This run meets the configured checks. Review coverage before shipping."
        case .regression: "Inspect the failed requirements below. If a baseline is available, compare the affected cases."
        case .incompleteOrIncompatibleEvidence: "Check what’s missing below before making a release decision."
        case .executionError: "Inspect the workflow trace for errors and rerun after correcting them."
        }
    }
}
