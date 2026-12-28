import SwiftUI

/// Render a single immutable run. All labels, checks, and inputs come from that run's snapshot.
struct BenchResults: View {
    let report: BenchReport
    let running: Bool
    let saveExample: (Int) -> Void
    @State private var copied = false
    @State private var filter = Filter.all

    enum Filter: String, CaseIterable {
        case all = "All pairs"
        case different = "Different replies"
        case failures = "Failed checks"
        case regressions = "Regressions"
        case errors = "Errors"
    }

    private var recipe: BenchRecipe { report.recipe }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(verbatim: recipe.name).font(.title2.bold()).lineLimit(2)
                Spacer()
                Text("\(report.trials.count) of \(recipe.requestCount) requests").monospacedDigit().foregroundStyle(.secondary)
            }
            if running {
                ProgressView(value: Double(report.trials.count), total: Double(recipe.requestCount))
                    .accessibilityLabel("Completed requests")
            } else if !report.complete {
                Label("Stopped early. Only completed requests are shown.", systemImage: "pause.circle")
                    .foregroundStyle(.orange)
            }
            HStack(alignment: .top, spacing: 12) {
                summary(.a)
                summary(.b)
            }
            if recipe.check != .review {
                Text("B fixed \(report.count(.fixed)) · \(report.count(.regressed)) regressions · \(report.count(.error)) pairs with errors")
                    .font(.callout.weight(.medium))
            } else {
                Text("Review only · No automatic verdicts").font(.callout).foregroundStyle(.secondary)
            }
        }.padding(16).workspaceSurface()
            .onChange(of: running) { copied = false; filter = .all }

        WorkspaceSectionTitle("Replies") {
            if !running, !report.trials.isEmpty {
                Button(copied ? "Copied" : "Copy summary", systemImage: copied ? "checkmark" : "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    copied = NSPasteboard.general.setString(report.markdown, forType: .string)
                }.help("Copy Markdown with counts and timings only. No inputs, replies or error text.")
            }
            Picker("Show", selection: $filter) {
                ForEach(Filter.allCases, id: \.self) { mode in
                    if recipe.check != .review || (mode != .failures && mode != .regressions) {
                        Text(mode.rawValue).tag(mode)
                    }
                }
            }.labelsHidden().fixedSize().accessibilityIdentifier("Comparison filter")
        }
        let pairs = Self.rows(in: report, matching: filter)
        if pairs.isEmpty {
            if running {
                ProgressView("Waiting for matching replies…").controlSize(.small)
            } else {
                Text("No matching replies.").foregroundStyle(.secondary)
            }
        } else {
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(pairs) { pair in
                    BenchPairRow(recipe: recipe, pair: pair, running: running, saveExample: saveExample)
                }
            }
        }
    }

    /// Show descriptive counts in place of a winning percentage on partial or tiny samples.
    private func summary(_ side: BenchRecipe.Side) -> some View {
        let value = report.summary(side)
        let version = recipe.variant(side)
        return VStack(alignment: .leading, spacing: 8) {
            BenchSideLabel(side: side)
            Text(recipe.check == .review ? "\(value.review) for review" : "\(value.passed) passed · \(value.failed) failed")
                .font(.title3.weight(.semibold)).monospacedDigit()
            if value.errors > 0 {
                Label("\(value.errors) errors", systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
            if let latency = value.medianMilliseconds {
                Text("Median \(latency) ms").font(.callout).foregroundStyle(.secondary)
            }
            if recipe.repetitions > 1 {
                Text("\(value.variableExamples) examples with varied replies").font(.callout)
            }
            DisclosureGroup("Prompt \(side.rawValue)") {
                VStack(alignment: .leading, spacing: 6) {
                    if !version.instructions.isEmpty { Text(verbatim: version.instructions) }
                    Text(verbatim: version.prompt).font(.body.monospaced())
                }.textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            }
        }.padding(12).frame(maxWidth: .infinity, alignment: .leading).workspaceInset()
    }

    struct Pair: Identifiable {
        let index: Int
        let repetition: Int
        let a: BenchTrial?
        let b: BenchTrial?
        let change: BenchReport.Change
        var id: String { "\(index)-\(repetition)" }
    }

    /// Pair by example and repetition despite alternating execution order.
    static func rows(in report: BenchReport, matching filter: Filter) -> [Pair] {
        let recipe = report.recipe
        var result: [Pair] = []
        for attempt in 1...recipe.repetitions {
            for index in recipe.examples.indices {
                let trials = report.trials.filter { $0.example == index + 1 && $0.repetition == attempt }
                guard !trials.isEmpty else { continue }
                let change = report.change(example: index + 1, repetition: attempt)
                let a = trials.first { $0.side == .a }, b = trials.first { $0.side == .b }
                switch filter {
                case .different: guard let left = a?.reply, let right = b?.reply, left != right else { continue }
                case .failures: guard trials.contains(where: { $0.outcome == .failed }) else { continue }
                case .regressions: guard change == .regressed else { continue }
                case .errors: guard trials.contains(where: { $0.outcome == .error }) else { continue }
                case .all: break
                }
                result.append(Pair(index: index, repetition: attempt, a: a, b: b, change: change))
            }
        }
        return result
    }

}

/// Keep the same input, expected answer, timings and A/B verdicts in the report and in practice.
struct BenchPairRow: View {
    let recipe: BenchRecipe
    let pair: BenchResults.Pair
    var running = false
    var title: String?
    var saveExample: ((Int) -> Void)?

    var body: some View {
        let row = recipe.examples[pair.index]
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title ?? "Example \(pair.index + 1)").font(.headline)
                if recipe.repetitions > 1 { Text("Attempt \(pair.repetition)").foregroundStyle(.secondary) }
                Spacer()
                switch pair.change {
                case .fixed: Label("Fixed", systemImage: "arrow.up.right").foregroundStyle(WorkspaceStyle.success)
                case .regressed: Label("Regression", systemImage: "arrow.down.right").foregroundStyle(WorkspaceStyle.failure)
                case .same: Text("Same reply").foregroundStyle(.secondary)
                case .changed: Text("Different replies").foregroundStyle(.secondary)
                case .error, .pending: EmptyView()
                }
                if !running, let saveExample {
                    Button("Save example…", systemImage: "square.and.arrow.down") { saveExample(pair.index + 1) }
                        .buttonStyle(.borderless)
                        .help("Export both prompts and this input and reference as JSON. Other rows and replies are excluded.")
                }
            }
            Text(verbatim: row.input).textSelection(.enabled)
            if recipe.check == .review && !row.expected.isEmpty {
                Text("Reference · \(row.expected)").foregroundStyle(.secondary).textSelection(.enabled)
            } else if recipe.check != .review {
                Text("\(recipe.check == .exact ? "Expected" : "Must contain") · \(row.expected)")
                    .foregroundStyle(.secondary).textSelection(.enabled)
            }
            Divider()
            HStack(alignment: .top, spacing: 16) {
                reply(pair.a, side: .a)
                reply(pair.b, side: .b)
            }
        }.padding(16).workspaceSurface()
    }

    /// An unstarted request, an error and a completed empty response are distinct states.
    private func reply(_ trial: BenchTrial?, side: BenchRecipe.Side) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(side.rawValue).bold()
                if let trial {
                    switch trial.outcome {
                    case .passed: Label("Passed", systemImage: "checkmark.circle").foregroundStyle(WorkspaceStyle.success)
                    case .failed: Label("Failed", systemImage: "xmark.circle").foregroundStyle(WorkspaceStyle.failure)
                    case .error: Label("Error", systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    case .review: Text("Review").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("\(trial.milliseconds) ms").monospacedDigit().foregroundStyle(.secondary)
                } else {
                    Text(running ? "Waiting" : "No result").foregroundStyle(.secondary)
                }
            }.font(.callout)
            if let trial {
                let text = trial.error ?? trial.reply ?? ""
                Text(verbatim: text.isEmpty ? "Empty reply" : text).textSelection(.enabled)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
