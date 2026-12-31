#if DEBUG
import SwiftUI

/// Exercises the actual workspace controls in isolated UI tests without a signed cloud provider.
struct ReviewControlFixture: View {
    let scenario: String
    let store: EvaluationStore
    @State private var model: ProductionWorkspaceStore?
    @State private var error: String?
    @State private var refreshing = false
    @State private var ready = false

    var body: some View {
        Group {
            if scenario == "comparison" {
                ComparisonReviewFixture()
            } else if scenario == "cloud" {
                VStack {
                    CloudStatusCard(status: ModelStatus(isAvailable: ready,
                        label: refreshing ? "Checking cloud model" : ready ? "Cloud model ready" : "Cloud metadata needed",
                        detail: "Simulated metadata"), refreshing: refreshing, canRefresh: true) {
                        refreshing = true
                    }
                    if refreshing {
                        Button("Complete refresh") { ready = true; refreshing = false }
                    }
                }
            } else if let error {
                Text(error)
            } else if let model {
                if scenario == "batch" {
                    ProductionJobSheet(model: model, store: store)
                } else {
                    ScrollView {
                        ProductionResultDetailView(model: model)
                            .disclosureGroupStyle(ExpandedReviewStyle())
                            .padding()
                    }
                }
            } else {
                ProgressView().task {
                    do { model = try await prepareBatch() }
                    catch { self.error = error.localizedDescription }
                }
            }
        }
        .padding()
    }

    /// Keep the verdict form visible without relying on the hit area of a macOS disclosure triangle.
    private struct ExpandedReviewStyle: DisclosureGroupStyle {
        /// Render the unmodified review controls directly in the test window.
        func makeBody(configuration: Configuration) -> some View {
            configuration.content
        }
    }

    /// Create real dataset revisions and a saved, assigned result in a fresh temporary directory.
    private func prepareBatch() async throws -> ProductionWorkspaceStore {
        let root = store.overviewStorageDirectory.appending(path: UUID().uuidString)
        let model = ProductionWorkspaceStore(root: root)
        guard let storage = model.storage else { throw CocoaError(.fileWriteUnknown) }
        let source = root.appending(path: "examples.jsonl")
        for (name, count) in scenario == "batch" ? [("First", 2), ("Other", 3)] : [("Review", 1)] {
            let examples = (0..<count).map { "{\"id\":\"case-\($0)\",\"prompt\":\"Example\"}" }
            try examples.joined(separator: "\n").write(to: source, atomically: true, encoding: .utf8)
            model.datasets.append(try storage.importDataset(from: source, name: name, version: "1"))
        }
        guard scenario != "batch", let dataset = model.datasets.first else { return model }
        let context = Data("review-fixture".utf8)
        let digest = ProductionCodec.digest(context)
        var configuration = ProductionJobConfiguration(scoringRevision: digest, executionRevision: digest, executionContext: context)
        configuration.replaySafety = scenario == "error" ? .inference : .sideEffects
        let job = try storage.createJob(name: "Review", datasetRevision: dataset.revision, configuration: configuration)
        let worker = ProductionWorker(id: "review", name: "Fixture", platform: "macOS", operatingSystem: "27",
                                      hardware: "fixture", locale: "en_GB", model: "fixture")
        let outcome: ProductionOutcome = scenario == "error" ? .error : .needsEvidence
        _ = try await ProductionBatchRunner(storage: storage).run(jobID: job.id, worker: worker) {
            .init(requestID: $0.requestID, outcome: outcome, output: "Original", latencyMilliseconds: 10, cost: 0)
        }
        let record = try storage.record(jobID: job.id, slot: 0)
        let request = record.response.requestID
        try storage.appendReview(jobID: job.id, slot: 0, event: .init(requestID: request, reviewer: "Reviewer",
            action: .assign, assignee: "Reviewer", note: "Verify"))
        model.jobs = [job]
        model.selectedJobID = job.id
        model.selectedRecord = record
        model.review = try storage.review(jobID: job.id, requestID: request)
        model.updateReviewDraft(.init(reviewer: "Reviewer", note: "Verified", verifiedOutput: "Confirmed output",
                                      verifiedCost: "0"), jobID: job.id, requestID: request)
        return model
    }
}

/// Run the real comparison controls with one unchanged pair and one regression.
private struct ComparisonReviewFixture: View {
    @State private var copied = false
    @State private var saved = false
    private let report: BenchReport = {
        var recipe = BenchRecipe()
        recipe.name = "Synthetic comparison"
        recipe.b.instructions = "Keep the currency symbol"
        recipe.examples = [.init(input: "Refund one", expected: "$1"), .init(input: "Refund two", expected: "$2")]
        var report = BenchReport(recipe: recipe)
        for (index, row) in recipe.examples.enumerated() {
            for side in BenchRecipe.Side.allCases {
                let misses = index == 1 && side == .b
                report.append(.init(example: index + 1, repetition: 1, side: side,
                                    outcome: misses ? .failed : .passed, milliseconds: 1,
                                    reply: misses ? "2" : row.expected, error: nil))
            }
        }
        return report
    }()

    var body: some View {
        VStack {
            HStack {
                Button("Verify clipboard") {
                    let text = NSPasteboard.general.string(forType: .string)
                    copied = text == report.markdown && text?.contains("4/4 requests") == true
                        && text?.contains("Refund") == false && text?.contains("$2") == false
                }
                if copied { Text("Summary matches") }
                if saved { Text("Saved second example only") }
            }
            ScrollView {
                BenchResults(report: report, running: false) { number in
                    do {
                        let document = try BenchExport(report: report, example: number)
                        let recipe = try BenchRecipe.decode(document.data)
                        saved = document.filename == "example-2.json" && recipe.examples == [report.recipe.examples[1]]
                            && recipe.a == report.recipe.a && recipe.b == report.recipe.b
                    } catch { saved = false }
                }
            }
        }
        .frame(minWidth: 780, minHeight: 580)
    }
}
#endif
