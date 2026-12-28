import SwiftUI

/// Selects a short cohort list while keeping search and the expanded view bounded.
enum ProductionCohortDisplay {
    static let initialLimit = 6
    static let maximumLimit = 100

    /// Sorts all cohort names before filtering, so searches can find names beyond the initial rows.
    static func visibleKeys(_ keys: [String], search: String, expanded: Bool) -> [String] {
        let matches = keys.sorted().filter { search.isEmpty || $0.localizedCaseInsensitiveContains(search) }
        return Array(matches.prefix(search.isEmpty && !expanded ? initialLimit : maximumLimit))
    }
}

enum ProductionCostDisplay {
    /// Formats the recorded cost and the number of responses with missing charges.
    static func summary(amount: Double, completed: Int, missing: Int) -> String {
        let total = amount == 0 && missing == completed ? "Unavailable" : String(format: "$%.4f", amount)
        if missing > 0 { return "\(total) · partial · \(missing) missing" }
        return completed == 0 && amount > 0 ? "\(total) · partial" : total
    }
}

struct ProductionReportPane: View {
    @Bindable var model: ProductionWorkspaceStore
    @State private var search = ""
    @State private var showsMoreCohorts = false
    @State private var approvalReport: ProductionReport?
    @State private var approvalNote = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let report = model.report {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text(report.job.name).font(.title3.weight(.semibold))
                        Spacer()
                        Button("Manage batch") { model.pane = .jobs }
                        Button("View results") { model.pane = .review }
                    }
                    Divider()
                    HStack(alignment: .top, spacing: 12) {
                        WorkspaceStatusMark(state: report.phase != "completed" || report.exitCode == 20 ? .attention :
                                                report.exitCode == 0 ? .passed : .failed, size: 26)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(gateName(report.exitCode)).font(.headline)
                            Text("\(report.phase.capitalized) · \(report.completed) of \(report.planned) saved · Minimum pass rate \(rate(report.job.configuration.gate.minimumPassRate))")
                                .foregroundStyle(.secondary)
                            ForEach(report.issues, id: \.self) { Text($0).font(.callout) }
                        }
                    }
                    WorkspaceFlowLayout(spacing: 26, lineSpacing: 10) {
                        WorkspaceFigure(title: "Scored pass rate", value: rate(report.counts.passRate))
                        WorkspaceFigure(title: "Passed", value: report.counts.passed.formatted())
                        WorkspaceFigure(title: "Failed", value: report.counts.failed.formatted())
                        WorkspaceFigure(title: "Errors", value: report.counts.errors.formatted())
                        WorkspaceFigure(title: "Unscored", value: report.counts.unscored.formatted())
                        WorkspaceFigure(title: "Uncertain", value: report.counts.uncertain.formatted())
                    }
                    Text("\(report.counts.distinctSources) distinct sources · Only passes and failures count toward the rate. Repeated trials can come from the same source.")
                        .font(.callout).foregroundStyle(.secondary)
                    Text(ProductionResultPresentation.sourcePassRateSummary(report))
                        .font(.callout).accessibilityIdentifier("Batch source pass rate")
                    Text(report.samplingNotice).font(.callout).foregroundStyle(.secondary)
                    LabeledContent("P95 latency", value: report.p95UpperMilliseconds.map { String(format: "%.0f ms (upper estimate)", $0) } ?? "Unavailable")
                    LabeledContent("Reported cost", value: ProductionCostDisplay.summary(
                        amount: report.reportedCost, completed: report.completed, missing: report.missingCostCount))
                    if let estimates = report.estimatedCostCount, estimates > 0 {
                        Text("\(estimates) results include judge estimates. Estimates are excluded from the verified total.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if let before = report.baselinePassRate {
                        Text(ProductionResultPresentation.baselineComparison(before: before, after: report.counts.passRate)).font(.callout)
                    }
                    Divider()
                    if report.baselineApproval == nil {
                        Text(approvalGuidance(report)).font(.callout).foregroundStyle(.secondary)
                    }
                    HStack {
                        Button("Export evidence…") { model.export() }.buttonStyle(.bordered)
                        Button("Approve as baseline…", systemImage: "checkmark.seal") {
                            approvalNote = ""; approvalReport = report
                        }.buttonStyle(.bordered).disabled(report.baselineEligible != true || report.baselineApproval != nil || model.runningJobID != nil)
                    }
                    if let approval = report.baselineApproval {
                        Text("Baseline approved \(approval.approvedAt.formatted()) · \(approval.note)").font(.caption).foregroundStyle(.secondary)
                    }
                }.padding(18).workspaceSurface()
                VStack(alignment: .leading, spacing: 0) {
                    WorkspacePanelHeader("Cohorts", count: report.cohorts.count)
                    WorkspaceSearchField(prompt: "Find a cohort", text: $search, identifier: "Search batch cohorts").padding(.horizontal,18).padding(.bottom,12)
                    Divider()
                    let keys = ProductionCohortDisplay.visibleKeys(Array(report.cohorts.keys), search: search, expanded: showsMoreCohorts)
                    if keys.isEmpty {
                        Text(search.isEmpty ? "This batch has no groups to compare." : "No groups match this search.")
                            .foregroundStyle(.secondary).padding(18)
                    }
                    ForEach(keys, id: \.self) { key in
                        if let cohort = report.cohorts[key] {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) { Text(key).font(.callout.weight(.medium)); Text("\(cohort.samples) trials · \(cohort.distinctSources) sources · \(cohort.errors) errors · \(cohort.unscored + cohort.uncertain) need review").font(.caption).foregroundStyle(.secondary) }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 3) {
                                    Text(rate(cohort.passRate)).font(.callout.monospacedDigit())
                                    if let before = report.baselineCohortPassRates?[key], let after = cohort.passRate {
                                        Text(String(format: "%+.1f points", (after-before)*100)).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }.padding(18); Divider()
                        }
                    }
                    if search.isEmpty && report.cohorts.count > ProductionCohortDisplay.initialLimit {
                        Button(showsMoreCohorts ? "Show fewer cohorts" : "Show more cohorts") { showsMoreCohorts.toggle() }
                            .buttonStyle(.borderless).padding(18)
                    }
                    if report.cohorts.count > ProductionCohortDisplay.maximumLimit && (showsMoreCohorts || !search.isEmpty) {
                        Text("Showing up to 100 matching cohorts. Search to narrow the list; exports contain every cohort.").font(.caption).foregroundStyle(.secondary).padding(18)
                    }
                }.workspaceSurface()
            } else {
                WorkspaceEmptyState(symbol: "chart.bar", title: "Select a batch",
                    detail: "Choose a saved batch in Jobs to inspect its release gates and cohort results.",
                    actionTitle: "Show Jobs", action: { model.pane = .jobs })
                    .workspaceSurface()
            }
        }
        .onChange(of: model.report?.job.id) { _, _ in
            showsMoreCohorts = false
            search = ""
        }
        .alert("Approve this evidence as a baseline?", isPresented: Binding(get: { approvalReport != nil }, set: { if !$0 { approvalReport = nil } })) {
            TextField("Review note", text: $approvalNote)
            Button("Cancel", role: .cancel) { approvalReport = nil }
            Button("Approve baseline") {
                if let frozen = approvalReport { model.approveBaseline(frozen, note: approvalNote) }
                approvalReport = nil
            }.disabled(approvalNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } message: {
            Text("Approval applies to this batch's saved results and review history. Further reviews or control changes require approval again.")
        }
    }
    /// Describes baseline eligibility separately from comparison with an older baseline.
    private func approvalGuidance(_ report: ProductionReport) -> String {
        if model.runningJobID != nil { return "Wait for the running batch to finish before approving evidence." }
        if report.baselineEligible != true {
            return "Approval needs a completed batch with no errors, no active work and passing checks on its own results."
        }
        return "Approval saves this evidence as a reference for future comparisons. It does not approve a release."
    }

    /// Formats a fractional score as a percentage, using an unscored label when absent.
    private func rate(_ value: Double?) -> String { value.map { String(format: "%.1f%%", $0*100) } ?? "Unscored" }
    /// Translates production exit codes into their release-policy or execution-gate outcome labels.
    private func gateName(_ value: Int) -> String { switch value { case 0: "Release policy satisfied"; case 10: "Quality gate failed"; case 20: "Incomplete evidence"; default: "Execution gate failed" } }
}
