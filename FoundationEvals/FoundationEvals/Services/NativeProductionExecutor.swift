import Foundation
import FoundationModels

struct NativeProductionContext: Codable, Sendable {
    var kind = "native-suite-v1"
    var suite: EvaluationSuite
    var images: [Image]
    var requiresSemanticJudge: Bool? = nil

    /// Derive the grading contract from the selected dataset, which can differ from the editor's cases.
    static func bindingDataset(_ configuration: ProductionJobConfiguration, storage: ProductionStorage,
                               revision: String) throws -> ProductionJobConfiguration {
        var context = try ProductionCodec.decode(Self.self, configuration.executionContext)
        guard context.suite.scoringMode == .modelJudge else { return configuration }
        let reader = try ProductionDatasetReader(storage: storage, revision: revision)
        var needsJudge = false
        for position in 0..<reader.dataset.count {
            let input = try reader.example(at: position).input
            var effective = context.suite
            if let input { effective.cases = [try ProductionCodec.decode(EvaluationCase.self, input)] }
            if effective.needsModelJudge { needsJudge = true; break }
        }
        context.requiresSemanticJudge = needsJudge
        var frozen = configuration
        frozen.executionContext = try ProductionCodec.encode(context)
        frozen.executionRevision = ProductionCodec.digest(frozen.executionContext)
        frozen.scoringRevision = try context.scoringRevision(needsJudge: needsJudge)
        return frozen
    }

    /// Only semantic same-model grading depends on the subject's model identity.
    func scoringRevision(needsJudge: Bool) throws -> String {
        struct Scoring: Codable {
            var mode: ScoringMode
            var criteria: String
            var judge: EvaluationJudgeConfiguration
            var features: EvaluationFeatureConfiguration
            var subjectJudge: EvaluationModelConfiguration?
            var promptVersion: String?
        }
        let scoring = Scoring(mode: suite.scoringMode, criteria: suite.criteria, judge: suite.judgeConfiguration,
                              features: suite.features,
                              subjectJudge: needsJudge && !suite.judgeConfiguration.usesExternalConnection ? suite.modelConfiguration : nil,
                              promptVersion: needsJudge ? EvaluationRunner.judgePromptVersion : nil)
        return ProductionCodec.digest(try ProductionCodec.encode(scoring))
    }

    var reportedModel: String {
        suite.modelConfiguration.provider == .onDevice
            ? "On-device · \(suite.modelConfiguration.systemModel.variant.displayName)"
            : suite.modelConfiguration.provider.title
    }
    /// Reports total attempt cost only when subject-model charges are known; custom HTTP subject costs remain unavailable.
    /// An external judge also requires a reported judge cost, while other supported native attempts report zero.
    func reportedCost(judgeCost: EvaluationCost?) -> Double? {
        // Custom subject-model charges are not captured by the native runner.
        // A known judge charge alone cannot establish the total attempt cost.
        guard suite.modelConfiguration.provider != .customHTTP else { return nil }
        guard suite.judgeConfiguration.usesExternalConnection else { return 0 }
        return judgeCost?.availability == .known ? judgeCost?.usd : nil
    }
    struct Image: Codable, Sendable { var label: String; var bytes: Data }
}

actor NativeProductionExecutor {
    let context: NativeProductionContext
    let executionRevision: String
    let judge: EvaluationResolvedJudgeConnection?
    let runner = EvaluationRunner(batchTokenCounter: EvaluationCachedPromptInputTokenCounter())
    let imageDirectory: URL
    let images: [ImageEvaluationInput]
    /// Freezes one native job context and prepares its image inputs and job-scoped runner.
    init(context: NativeProductionContext, executionRevision: String, judge: EvaluationResolvedJudgeConnection?) throws {
        self.context = context; self.executionRevision = executionRevision; self.judge = judge
        imageDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("production-images-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: imageDirectory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var values: [ImageEvaluationInput] = []
        do {
            for (index,image) in context.images.enumerated() {
                let url = imageDirectory.appendingPathComponent("\(index).image")
                try image.bytes.write(to: url); values.append(.init(label: image.label, url: url))
            }
        } catch { try? FileManager.default.removeItem(at: imageDirectory); throw error }
        images = values
    }
    /// Removes this executor's temporary image directory, ignoring cleanup failures.
    deinit { try? FileManager.default.removeItem(at: imageDirectory) }
    /// Executes one frozen native slot and returns its output, verdict, timing, bounded trace and available cost.
    /// Throws on revision mismatch, invalid scored input, absent evidence or oversized trace.
    func execute(_ request: ProductionRequest) async throws -> ProductionResponse {
        guard request.configuration.executionRevision == executionRevision else {
            throw ProductionFailure.integrity("Native worker setup differs from this frozen job.")
        }
        var suite = context.suite
        var example = try request.example.input.map { try ProductionCodec.decode(EvaluationCase.self, $0) }
            ?? EvaluationCase(name: request.example.id, prompt: request.example.prompt, expected: request.example.expected ?? "")
        example.id = request.requestID; example.prompt = request.example.prompt; example.expected = request.example.expected ?? ""
        suite.cases = [example]; suite.repetitions = 1
        guard !suite.scoringMode.needsExpected || !example.expected.isEmpty else {
            throw ProductionFailure.invalid("Scored text examples need an expected answer.")
        }
        guard !suite.needsModelJudge || !suite.judgeConfiguration.usesExternalConnection || judge != nil else {
            throw ProductionFailure.invalid("Semantic grading requires the approved independent judge.")
        }
        try Task.checkCancellation()
        guard request.deadline > Date() else { throw ProductionRequestDeadline.Exceeded() }
        let run = await runner.run(id: request.requestID, suiteRevision: request.jobRevision, startedAt: Date(),
                                   suite: suite, images: images, externalJudge: judge, progress: { _,_,_ in })
        guard let result = run.results.first else { throw ProductionFailure.unavailable("Native runner returned no evidence.") }
        let artifact: Data?
        do { artifact = try ProductionCodec.encode(run) }
        catch {
            guard run.terminationReason != nil else { throw error }
            artifact = nil
        }
        let explanation = result.errorMessage ?? result.judgeErrorMessage ?? result.rationale
        let stopping = run.terminationReason != nil
        let bounded = (artifact?.count ?? .max) <= ProductionStorageLimits.artifactBytes
            && result.response.utf8.count <= ProductionStorageLimits.outputBytes
            && (explanation?.utf8.count ?? 0) <= ProductionStorageLimits.explanationBytes
        guard bounded || stopping else {
            throw ProductionFailure.invalid("Trace exceeds the per-result evidence limit. Use a developer worker with a bounded trace.")
        }
        let outcome = ProductionOutcome(rawValue: result.status.rawValue) ?? .error
        // Paid/external judge costs remain unknown unless the provider supplies them.
        let cost = context.reportedCost(judgeCost: result.judgeCost)
        var response = ProductionResponse(requestID: request.requestID, outcome: bounded ? outcome : .error,
            output: bounded ? result.response : "",
            explanation: bounded ? explanation : (artifact == nil
                ? "Native execution stopped. The original evidence could not be encoded."
                : "Native execution stopped. The original evidence exceeded the result limit."),
            latencyMilliseconds: result.durationMilliseconds, cost: cost, artifact: bounded ? artifact : nil)
        if result.judgeCost?.availability == .estimated { response.estimatedCost = result.judgeCost?.usd }
        if stopping { response.pauseBatch = true }
        return response
    }
}
