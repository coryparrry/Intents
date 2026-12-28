import Foundation

struct EvaluationCase: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var prompt: String
    var expected: String
    var conversation = EvaluationConversationConfiguration()
    var fieldAssertions: [EvaluationFieldAssertion]? = nil
    var reviewSource: EvaluationRegressionSource? = nil
    var criteriaOverride: [String]? = nil
    var documentEvidence: EvaluationDocumentEvidence? = nil

    /// Creates a case with optional conversation setup and field assertions; review provenance is assigned separately.
    init(
        id: UUID = UUID(),
        name: String,
        prompt: String,
        expected: String,
        conversation: EvaluationConversationConfiguration = .init(),
        fieldAssertions: [EvaluationFieldAssertion]? = nil
    ) {
        self.id = id
        self.name = name
        self.prompt = prompt
        self.expected = expected
        self.conversation = conversation
        self.fieldAssertions = fieldAssertions
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, prompt, expected, conversation, fieldAssertions, reviewSource, criteriaOverride, documentEvidence
    }

    private struct VersionedPrompt: Codable {
        var format = "document-case-v1"
        var text: String
    }

    /// Encode document cases with an explicit versioned prompt so legacy readers cannot silently discard evidence.
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        // Pre-feature readers require a String here and must fail instead of dropping evidence.
        if documentEvidence != nil || criteriaOverride != nil {
            try container.encode(VersionedPrompt(text: prompt), forKey: .prompt)
        } else {
            try container.encode(prompt, forKey: .prompt)
        }
        try container.encode(expected, forKey: .expected)
        try container.encode(conversation, forKey: .conversation)
        try container.encodeIfPresent(fieldAssertions, forKey: .fieldAssertions)
        try container.encodeIfPresent(reviewSource, forKey: .reviewSource)
        try container.encodeIfPresent(criteriaOverride, forKey: .criteriaOverride)
        try container.encodeIfPresent(documentEvidence, forKey: .documentEvidence)
    }

    /// Decodes required case text, generating an absent ID and defaulting absent conversation settings for older suite files.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try container.decode(String.self, forKey: .name)
        criteriaOverride = try container.decodeIfPresent([String].self, forKey: .criteriaOverride)
        documentEvidence = try container.decodeIfPresent(EvaluationDocumentEvidence.self, forKey: .documentEvidence)
        if criteriaOverride != nil || documentEvidence != nil {
            let versioned = try container.decode(VersionedPrompt.self, forKey: .prompt)
            guard versioned.format == "document-case-v1" else {
                throw DecodingError.dataCorruptedError(forKey: .prompt, in: container,
                    debugDescription: "This case requires a newer version of Intents.")
            }
            prompt = versioned.text
        } else {
            prompt = try container.decode(String.self, forKey: .prompt)
        }
        expected = try container.decode(String.self, forKey: .expected)
        conversation = try container.decodeIfPresent(EvaluationConversationConfiguration.self, forKey: .conversation)
            ?? EvaluationConversationConfiguration()
        fieldAssertions = try container.decodeIfPresent([EvaluationFieldAssertion].self, forKey: .fieldAssertions)
        reviewSource = try container.decodeIfPresent(EvaluationRegressionSource.self, forKey: .reviewSource)
    }
}

enum EvaluationAttachmentKind: String, Codable, Sendable {
    case text
    case image
}

struct EvaluationAttachment: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var name: String
    var kind: EvaluationAttachmentKind
    var text: String?
    var storedFilename: String?
    var byteCount: Int
    var sha256: String
}

struct EvaluationAttachmentImportResult: Codable, Sendable {
    var attachment: EvaluationAttachment
    var truncated: Bool
    var duplicate: Bool
    var revision: String
}

enum EvaluationModelProvider: String, Codable, CaseIterable, Identifiable, Sendable {
    case onDevice
    case privateCloudCompute
    case customHTTP
    case coreAI

    var id: Self { self }

    var title: String {
        switch self {
        case .onDevice: "On device"
        case .privateCloudCompute: "Private Cloud Compute"
        case .customHTTP: "Custom local HTTP model"
        case .coreAI: "Core AI model"
        }
    }

    var detail: String {
        switch self {
        case .onDevice:
            "Keeps prompts on this Mac. The current system model supports tools but not explicit reasoning levels."
        case .privateCloudCompute:
            "Supports explicit reasoning and a larger context. Requires a network connection, available quota, and Apple's managed entitlement."
        case .customHTTP:
            "Uses the local inference service you configure. Its declared capabilities and context limit must match that service."
        case .coreAI:
            "Loads a local Core AI language model resource folder exported for Apple's runtime."
        }
    }
}

enum EvaluationReasoningLevel: String, Codable, CaseIterable, Identifiable, Sendable {
    case automatic
    case light
    case moderate
    case deep
    case custom

    var id: Self { self }

    var title: String {
        switch self {
        case .automatic: "Automatic"
        case .light: "Light"
        case .moderate: "Moderate"
        case .deep: "Deep"
        case .custom: "Custom provider value"
        }
    }
}

enum EvaluationSamplingMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case automatic
    case greedy
    case topK
    case probability

    var id: Self { self }

    var title: String {
        switch self {
        case .automatic: "Automatic"
        case .greedy: "Greedy"
        case .topK: "Random · top K"
        case .probability: "Random · probability"
        }
    }
}

enum EvaluationReferenceMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case inline
    case lookupTool

    var id: Self { self }

    var title: String {
        switch self {
        case .inline: "Include in prompt"
        case .lookupTool: "Search with tool"
        }
    }
}

enum EvaluationContextPolicy: String, Codable, CaseIterable, Identifiable, Sendable {
    case fitReferences
    case requireFullInput

    var id: Self { self }

    var title: String {
        switch self {
        case .fitReferences: "Fit reference text"
        case .requireFullInput: "Require full input"
        }
    }
}

struct EvaluationModelConfiguration: Codable, Equatable, Sendable {
    static let currentBehaviorVersion = "foundation-evals-v9"

    var provider: EvaluationModelProvider = .onDevice
    var reasoningLevel: EvaluationReasoningLevel = .automatic
    var samplingMode: EvaluationSamplingMode = .automatic
    var temperatureEnabled = false
    var temperature = 0.7
    var seedEnabled = false
    var seed: UInt64 = 42
    var topK = 40
    var probabilityThreshold = 0.9
    var maximumResponseTokens = 1_024
    var maximumInputTokens: Int? = nil
    var referenceMode: EvaluationReferenceMode = .inline
    var contextPolicy: EvaluationContextPolicy = .fitReferences
    var maximumToolCalls = 2
    var customization: EvaluationModelCustomization? = nil
    var customProvider: EvaluationCustomProviderConfiguration? = nil
    var coreAI: EvaluationCoreAIConfiguration? = nil
}

/// Persisted suite inputs and scoring configuration; older documents decode missing fields from the starter suite.
struct EvaluationSuite: Codable, Equatable, Sendable {
    static let legacyDefaultCriteria = "The response is correct, relevant, and follows the instructions."
    static let judgePassingScore = 3
    static let defaultRubric = """
        The response is factually correct or consistent with the supplied reference answer.
        The response directly answers the prompt without irrelevant material.
        The response follows every requested format, tone, and length constraint.
        """

    var id = UUID()
    var name = "My Foundation Model Eval"
    var version = "v1"
    var instructions = "Answer accurately and concisely."
    var criteria = EvaluationSuite.defaultRubric
    var scoringMode = ScoringMode.modelJudge
    var repetitions = 1
    var modelConfiguration = EvaluationModelConfiguration()
    var features = EvaluationFeatureConfiguration()
    var cases = [
        EvaluationCase(
            name: "Example",
            prompt: "Explain why the sky appears blue in two sentences.",
            expected: "Sunlight contains many wavelengths, and air molecules scatter shorter blue wavelengths more strongly than longer red ones. This Rayleigh scattering sends more blue light toward our eyes across the sky."
        )
    ]
    var attachments: [EvaluationAttachment] = []
    var judgeConfiguration = EvaluationJudgeConfiguration()
    var releasePolicy = EvaluationReleasePolicy()

    var needsModelJudge: Bool {
        scoringMode == .modelJudge && (cases.isEmpty ? [rubricCriteria] : cases.map { effectiveCriteria(for: $0) })
            .joined().contains { EvaluationExactCriterion.expectedText(in: $0) == nil }
    }

    var usesSubjectModelForJudging: Bool {
        needsModelJudge && !judgeConfiguration.usesExternalConnection
    }

    var rubricCriteria: [String] {
        criteria
            .split(whereSeparator: \Character.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    /// Creates the starter suite with its example case, default rubric, and local model settings.
    init() {}

    private enum CodingKeys: String, CodingKey {
        case id, name, version, instructions, criteria, scoringMode, repetitions, modelConfiguration, features, cases, attachments
        case judgeConfiguration, releasePolicy
    }

    /// Decodes each suite field with starter-suite fallbacks for missing keys; malformed present values still fail decoding.
    init(from decoder: Decoder) throws {
        let defaults = EvaluationSuite()
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? defaults.id
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? defaults.name
        version = try container.decodeIfPresent(String.self, forKey: .version) ?? defaults.version
        instructions = try container.decodeIfPresent(String.self, forKey: .instructions) ?? defaults.instructions
        criteria = try container.decodeIfPresent(String.self, forKey: .criteria) ?? defaults.criteria
        scoringMode = try container.decodeIfPresent(ScoringMode.self, forKey: .scoringMode) ?? defaults.scoringMode
        repetitions = try container.decodeIfPresent(Int.self, forKey: .repetitions) ?? defaults.repetitions
        modelConfiguration = try container.decodeIfPresent(EvaluationModelConfiguration.self, forKey: .modelConfiguration)
            ?? defaults.modelConfiguration
        features = try container.decodeIfPresent(EvaluationFeatureConfiguration.self, forKey: .features) ?? defaults.features
        cases = try container.decodeIfPresent([EvaluationCase].self, forKey: .cases) ?? defaults.cases
        attachments = try container.decodeIfPresent([EvaluationAttachment].self, forKey: .attachments) ?? defaults.attachments
        judgeConfiguration = try container.decodeIfPresent(EvaluationJudgeConfiguration.self, forKey: .judgeConfiguration)
            ?? defaults.judgeConfiguration
        releasePolicy = try container.decodeIfPresent(EvaluationReleasePolicy.self, forKey: .releasePolicy)
            ?? defaults.releasePolicy
    }
}

/// Per-request token categories; totals include input and output while cached and reasoning tokens remain separate breakdowns.
struct EvaluationUsage: Codable, Sendable {
    var inputTokens = 0
    var cachedInputTokens = 0
    var outputTokens = 0
    var reasoningTokens = 0

    var totalTokens: Int { inputTokens.saturatedAdding(outputTokens) }

    /// Accumulates each token category independently with saturation on integer overflow.
    mutating func add(_ other: Self) {
        inputTokens = inputTokens.saturatedAdding(other.inputTokens)
        cachedInputTokens = cachedInputTokens.saturatedAdding(other.cachedInputTokens)
        outputTokens = outputTokens.saturatedAdding(other.outputTokens)
        reasoningTokens = reasoningTokens.saturatedAdding(other.reasoningTokens)
    }
}

extension Int {
    /// Adds signed integers, clamping overflow to the corresponding representable bound.
    func saturatedAdding(_ other: Int) -> Int {
        let (sum, overflowed) = addingReportingOverflow(other)
        guard overflowed else { return sum }
        return other >= 0 ? .max : .min
    }

    /// Multiplies nonnegative operands with saturation at Int.max, returning zero if either operand is negative.
    func nonnegativeSaturatedMultiplying(_ other: Int) -> Int {
        guard self >= 0, other >= 0 else { return 0 }
        let (product, overflowed) = multipliedReportingOverflow(by: other)
        return overflowed ? .max : product
    }
}

struct EvaluationSampleTiming: Codable, Sendable {
    var preparationMilliseconds: Double?
    var generationMilliseconds: Double?
    var scoringMilliseconds: Double?
}

/// Optional typed evidence returned by a developer-owned feature runner. Keeping this
/// payload additive preserves older saved evaluations while allowing feature reports
/// to retain the exact production value and metadata returned by an app feature.
struct EvaluationStructuredFeatureEvidence: Codable, Sendable {
    var encodedValue: Data?
    var encodedValueTypeName: String?
    var metadata: [String: String]
}

/// Saved subject output and execution evidence with optional judge, feature, conversation, and reassessment inputs.
struct EvaluationSampleResult: Identifiable, Codable, Sendable {
    var id = UUID()
    var caseID: UUID
    var caseName: String
    var repetition: Int
    var prompt: String
    var effectivePrompt: String?
    var expected: String
    var response: String
    /// A completed subject generation may legitimately return empty text.
    /// Nil preserves the encoding and evidence rules of legacy saved samples.
    var responseWasCaptured: Bool? = nil
    var reasoningText: String? = nil
    var status: EvaluationResultStatus
    var score: Int?
    var rationale: String?
    var durationMilliseconds: Double
    var usage: EvaluationUsage
    var judgeDurationMilliseconds: Double?
    var judgeUsage: EvaluationUsage?
    var judgeReasoningText: String? = nil
    var errorCategory: String?
    var errorMessage: String?
    var judgeErrorCategory: String?
    var judgeErrorMessage: String?
    var toolCalls: [EvaluationToolCallTrace]? = nil
    var timing: EvaluationSampleTiming? = nil
    var featureTrace: EvaluationFeatureTrace? = nil
    var judgeTrace: EvaluationJudgeTrace? = nil
    var judgeIdentity: EvaluationJudgeIdentity? = nil
    var judgeCost: EvaluationCost? = nil
    var fieldAssertionResults: [EvaluationFieldAssertionResult]? = nil
    var refusal: EvaluationRefusalTrace? = nil
    var imageInputTokenCountAvailable: Bool? = nil
    var workflowTrace: EvaluationWorkflowTrace? = nil
    var structuredFeatureEvidence: EvaluationStructuredFeatureEvidence? = nil
    var judgeSubjectContext: EvaluationJudgeSubjectContext? = nil
    var judgeToolEvidence: EvaluationJudgeToolEvidence? = nil

    var hasCompleteSubjectEvidenceForJudging: Bool {
        errorCategory == nil
            && errorMessage == nil
            && (responseWasCaptured == true
                || !response.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    /// Describes the recorded judge identity and routing when available, otherwise naming the configured local or model scorer.
    func scorerSummary(scoringMode: ScoringMode) -> String {
        if let identity = judgeIdentity {
            if identity.requestedModelID == "none" { return identity.connectionName }
            var text = identity.displayName
            if let reported = identity.reportedModelID,
               !identity.requestedModelID.isEmpty,
               reported != identity.requestedModelID {
                text = "\(identity.connectionName) · \(reported) (requested \(identity.requestedModelID))"
            }
            if let provider = identity.provider, !provider.isEmpty, provider != "local" {
                text += " · \(provider)"
            }
            return text
        }
        switch scoringMode {
        case .exactMatch: return "Exact text (local)"
        case .containsExpected: return "Contains text (local)"
        case .review:
            if let assertions = fieldAssertionResults, !assertions.isEmpty {
                return "JSON field assertions (local)"
            }
            return "Collect only (unscored)"
        case .modelJudge: return "AI rubric"
        }
    }
}

struct EvaluationToolCallTrace: Codable, Sendable {
    var toolName: String
    var callIndex: Int
    var matchedFiles: [String]
    var outputCharacterCount: Int
    var outcome: String
    var durationMilliseconds: Double? = nil
}

struct EvaluationAttachmentTrace: Codable, Sendable {
    var name: String
    var kind: EvaluationAttachmentKind
    var byteCount: Int
    var sha256: String
}

struct EvaluationEnvironment: Codable, Sendable {
    var operatingSystem: String
    var locale: String
    var model: String
    var modelContextSize: Int
}

struct EvaluationExecutionTrace: Codable, Sendable {
    var behaviorVersion: String
    var configuration: EvaluationModelConfiguration
    var modelDisplayName: String
    var capabilities: [String]
    var toolNames: [String]
    var effectiveInputTokenLimit: Int? = nil
    var reservedToolOutputTokens: Int? = nil
    var reservedJudgeOverheadTokens: Int? = nil
    var inputTokenCountingMethod: String? = nil
    var imageInputTokenCountAvailable: Bool? = nil
    var features: EvaluationFeatureConfiguration? = nil
}

struct EvaluationDeveloperExecution: Codable, Equatable, Sendable {
    var runnerID: UUID
    var runnerName: String
    var platform: String
    var operatingSystem: String
    var hardwareModel: String
    var appBundleIdentifier: String
    var appVersion: String
    var featureID: String
    var featureVersion: String
    var protocolMajorVersion: Int
    var protocolMinorVersion: Int
}

/// Saved run inputs and original samples alongside retained assessment sets used for the current scoring view.
struct EvaluationRun: Identifiable, Codable, Sendable {
    var id: UUID
    var suiteID: UUID
    var suiteName: String
    var suiteVersion: String
    var instructions: String
    var criteria: String
    var scoringMode: ScoringMode
    var repetitions: Int
    var judgePromptVersion: String?
    var judgePassingScore: Int?
    var plannedSampleCount: Int?
    var suiteRevision: String? = nil
    var plannedCases: [EvaluationCase]? = nil
    /// Durable ordering assigned when a newly completed run enters history.
    var historySequence: UInt64? = nil
    var startedAt: Date
    var completedAt: Date
    var cancelled: Bool
    var terminationReason: String?
    var environment: EvaluationEnvironment
    var attachments: [EvaluationAttachmentTrace]
    var results: [EvaluationSampleResult]
    var execution: EvaluationExecutionTrace? = nil
    var projectID: UUID? = nil
    var suiteDefinition: EvaluationSuiteDefinition? = nil
    var repository: EvaluationRepositorySnapshot? = nil
    var assessments: [EvaluationAssessment]? = nil
    var selectedAssessmentID: UUID? = nil
    var subjectEvidence: EvaluationSubjectEvidenceSnapshot? = nil
    var promptImprovementID: UUID? = nil
    var developerExecution: EvaluationDeveloperExecution? = nil

    /// Projects the selected score set onto original subject evidence; invalid or missing assessment entries become unscored rather than borrowing original scores.
    var effectiveResults: [EvaluationSampleResult] {
        let selected = selectedAssessment
        guard selected != nil || selectedAssessmentID != nil else { return results }
        let invalidReason: String?
        if let selected, selected.runID != id {
            invalidReason = "The selected assessment belongs to another run."
        } else if let selected, assessments?.count(where: { $0.id == selected.id }) != 1 {
            invalidReason = "The selected assessment ID is ambiguous."
        } else if let selected, Set(selected.samples.map(\.sampleID)).count != selected.samples.count {
            invalidReason = "The selected assessment contains duplicate sample scores."
        } else {
            invalidReason = nil
        }
        let assessment = invalidReason == nil ? selected : nil
        let samples = (assessment?.samples ?? []).reduce(into: [UUID: EvaluationSampleAssessment]()) {
            if $0[$1.sampleID] == nil { $0[$1.sampleID] = $1 }
        }
        return results.map { original in
            var result = original
            // A selected assessment is a separate score set, never a patch over
            // old scores. Retain original subject evidence, not old judge evidence.
            result.judgeIdentity = assessment?.judge
            result.judgeReasoningText = nil
            result.judgeCost = nil
            guard let assessed = samples[original.id] else {
                result.status = .unscored
                result.score = nil
                let message = invalidReason.map { "\($0) Original results are preserved separately." } ?? (assessment == nil
                    ? "The selected assessment is unavailable. Original results are preserved separately."
                    : "This sample was not assessed by the selected assessment. Original results are preserved separately.")
                result.rationale = message
                result.judgeTrace = nil
                result.judgeErrorCategory = invalidReason != nil ? "assessmentInvalid"
                    : assessment == nil ? "assessmentUnavailable" : "assessmentNotAttempted"
                result.judgeErrorMessage = message
                result.judgeUsage = nil
                result.judgeDurationMilliseconds = nil
                return result
            }
            // Initial-run telemetry belongs to that same score set. A later
            // reassessment has no per-sample cost/reasoning fields to substitute.
            if assessment?.origin == .initialRun {
                result.judgeReasoningText = original.judgeReasoningText
                result.judgeCost = original.judgeCost
            }
            result.status = assessed.status
            result.score = assessed.score
            result.rationale = assessed.rationale
            result.judgeTrace = assessed.trace
            result.judgeErrorCategory = assessed.errorCategory
            result.judgeErrorMessage = assessed.errorMessage
            result.judgeUsage = assessed.usage
            result.judgeDurationMilliseconds = assessed.durationMilliseconds
            return result
        }
    }

    var passedCount: Int {
        effectiveResults.count(where: { $0.status == .passed })
    }
    var failedCount: Int {
        effectiveResults.count(where: { $0.status == .failed })
    }
    var errorCount: Int {
        effectiveResults.count(where: {
            $0.status == .error || $0.errorCategory != nil || $0.errorMessage != nil
                || $0.judgeErrorCategory != nil || $0.judgeErrorMessage != nil
        })
    }
    var scoredCount: Int { passedCount + failedCount }
    var plannedResultCount: Int { plannedSampleCount ?? results.count }
    var stoppedEarly: Bool {
        !cancelled && terminationReason != nil && results.count < plannedResultCount
    }

    var terminationSummary: String? {
        switch terminationReason {
        case "rateLimited": "Rate limited"
        case "quotaLimitReached": "Cloud quota reached"
        case "networkFailure": "Network failure"
        case "serviceUnavailable": "Service unavailable"
        case "modelUnavailable": "Model unavailable"
        case "modelAssetsUnavailable": "Model assets unavailable"
        case "interrupted": "Interrupted by app exit"
        case .some(let reason): reason
        case nil: nil
        }
    }

    var passRate: Double? {
        scoredCount == 0 ? nil : Double(passedCount) / Double(scoredCount)
    }

    var averageScore: Double? {
        let scores = effectiveResults.compactMap(\.score)
        return scores.isEmpty ? nil
            : scores.reduce(0.0) { $0 + Double($1) } / Double(scores.count)
    }

    var averageDurationMilliseconds: Double {
        results.isEmpty ? 0 : results.map(\.durationMilliseconds).reduce(0, +) / Double(results.count)
    }

    var totalDuration: Duration { .seconds(completedAt.timeIntervalSince(startedAt)) }

    var totalTokens: Int {
        effectiveResults.reduce(0) { total, result in
            total.saturatedAdding(result.usage.totalTokens)
                .saturatedAdding(result.judgeUsage?.totalTokens ?? 0)
        }
    }

    /// Uses an explicit assessment ID when present, otherwise the last retained assessment; an unresolved explicit ID remains unavailable.
    var selectedAssessment: EvaluationAssessment? {
        guard let selectedAssessmentID else { return assessments?.last }
        return assessments?.first { $0.id == selectedAssessmentID }
    }
}

enum EvaluationRunPhase: String, Codable, Sendable {
    case running
    case cancellationRequested
    case completed
    case cancelled
    case interrupted
    case stopped
}

struct EvaluationActiveRun: Codable, Equatable, Sendable {
    var id: UUID
    var suiteRevision: String
    var startedAt: Date
    var completedSamples: Int
    var totalSamples: Int
    var cancellationRequested: Bool
    var projectID: UUID? = nil
    var suiteID: UUID? = nil
}

struct EvaluationRunOperation: Codable, Sendable {
    var id: UUID
    var suiteRevision: String?
    var phase: EvaluationRunPhase
    var completedSamples: Int
    var totalSamples: Int
    var startedAt: Date
    var completedAt: Date?
    var projectID: UUID? = nil
    var suiteID: UUID? = nil
}

enum SidebarSelection: Hashable {
    case overview
    case evaluations
    case batchRuns
    case traces
    case playground
    case discovery
    case appIntentTesting
    case suite
    case run(UUID)
}

struct ModelStatus: Sendable {
    var isAvailable: Bool
    var label: String
    var detail: String
}
