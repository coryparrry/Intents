import Foundation
import Observation

/// Each option describes exactly where the request runs.
enum PlaygroundModel: String, CaseIterable, Identifiable, Sendable {
    case general = "On device"
    case tagging = "Content tagging"
    case cloud = "Private Cloud Compute"
    var id: Self { self }
}

/// A transient request has no workspace identity or connection to the selected suite.
struct PlaygroundDraft: Equatable, Sendable {
    var instructions = ""
    var prompt = ""
    var turns: [EvaluationSetupTurn] = []
    var primary = PlaygroundModel.general {
        didSet { if primary == secondary { secondary = localAlternative } }
    }
    var secondary = PlaygroundModel.tagging {
        didSet { if compare && primary == secondary { secondary = localAlternative } }
    }
    var compare = false {
        didSet { if compare && primary == secondary { secondary = localAlternative } }
    }

    private var localAlternative: PlaygroundModel { primary == .general ? .tagging : .general }

    var settingsSummary: String {
        var items = [String]()
        if temperatureEnabled { items.append("Temperature \(temperature.formatted())") }
        if limit != 512 { items.append("\(limit) tokens") }
        if !features.streamResponse { items.append("Streaming off") }
        if !features.outputFields.isEmpty || !features.outputSchemaDefinitions.isEmpty {
            items.append("Structured output")
        }
        if !features.tools.isEmpty { items.append("Local tool") }
        return items.joined(separator: " · ")
    }
    var temperature = 0.7
    var temperatureEnabled = false
    var limit = 512
    var features = EvaluationFeatureConfiguration(streamResponse: true)
    var image: PreparedAttachment?
    var models: [PlaygroundModel] { compare ? [primary, secondary] : [primary] }

    /// Freezes a replayable case for either the temporary runner or an explicitly saved suite.
    func suite(for model: PlaygroundModel, expected: String = "") -> EvaluationSuite {
        var suite = EvaluationSuite()
        suite.name = "Playground · \(model.rawValue)"
        suite.instructions = instructions
        suite.scoringMode = expected.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .review : .exactMatch
        suite.modelConfiguration.provider = model == .cloud ? .privateCloudCompute : .onDevice
        if model == .tagging {
            var settings = EvaluationModelCustomization()
            settings.useCase = .contentTagging
            suite.modelConfiguration.customization = settings
        }
        suite.modelConfiguration.temperatureEnabled = temperatureEnabled
        suite.modelConfiguration.temperature = temperature
        suite.modelConfiguration.maximumResponseTokens = limit
        suite.features = features
        suite.attachments = image.map { [$0.attachment] } ?? []
        suite.cases = [EvaluationCase(name: "Playground prompt", prompt: prompt, expected: expected,
                                     conversation: .init(setupTurns: turns))]
        return suite
    }
}

/// A response stays paired with its immutable inputs, even when the editor changes.
struct PlaygroundResponse: Identifiable {
    let id = UUID()
    let model: PlaygroundModel
    var text = ""
    var error: String?
    var sample: EvaluationSampleResult?
    var capacity = 0
}

@MainActor @Observable
final class PlaygroundSession {
    enum Mode { case single, versions, debugger }
    var mode = Mode.single
    var check = PromptCheck()
    var bench = BenchSession()
    var debugger = DebuggerSession()
    var draft = PlaygroundDraft()
    private(set) var responses: [PlaygroundResponse] = []
    private(set) var snapshot: PlaygroundDraft?
    private var task: Task<Void, Never>?
    private var importID: UUID?
    var importing: Bool { importID != nil }

    /// Accepts an image only for the conversation that requested it.
    func loadImage(_ url: URL, store: EvaluationStore) {
        let id = UUID()
        importID = id
        Task {
            let result = await Task.detached { try EvaluationStore.playgroundImage(url) }.result
            guard id == importID else { return }
            importID = nil
            switch result {
            case .success(let image): draft.image = image
            case .failure(let error): store.notice = error.localizedDescription
            }
        }
    }

    var isRunning: Bool { task != nil }

    /// Carry only plain text and generation settings into a new, local investigation.
    func investigate(_ recipe: BenchRecipe, side: BenchRecipe.Side) {
        guard !bench.busy, !debugger.busy, !isRunning, !importing else { return }
        debugger.propose(.draft(DebuggerDraft(recipe, side: side)))
        mode = .debugger
    }

    /// Move the run snapshot into the normal project and regression workflow through its replacement gate.
    func compareInvestigation(_ recipe: BenchRecipe) {
        guard !bench.busy, !debugger.busy, !isRunning, !importing else { return }
        bench.propose(recipe)
        mode = .versions
    }

    /// Discard all scratchpads at the project boundary.
    func clear() {
        check.stop()
        check = PromptCheck()
        bench.stop()
        bench = BenchSession()
        debugger.stop()
        debugger = DebuggerSession()
        mode = .single
        clearConversation()
    }

    /// Resetting a single conversation leaves the comparison workspace intact.
    func clearConversation() {
        stop()
        draft = PlaygroundDraft()
        responses = []
        snapshot = nil
    }

    /// Retains partial output, marked as stopped rather than a completed generation.
    func stop() {
        importID = nil
        task?.cancel()
        task = nil
        for index in responses.indices where responses[index].sample == nil && responses[index].error == nil {
            responses[index].error = "Stopped"
        }
    }

    /// Runs sequentially to avoid competing for the on-device model. No results enter run history.
    func run(store: EvaluationStore) {
        guard !isRunning, !importing, Set(draft.models).count == draft.models.count else { return }
        let input = draft
        let requests = input.models.map { PlaygroundResponse(model: $0) }
        snapshot = input
        responses = requests
        task = Task {
            for (index, request) in requests.enumerated() {
                guard !Task.isCancelled else { return }
                let suite = input.suite(for: request.model)
                if let issue = store.validationIssue(for: suite) {
                    responses[index].error = issue
                    continue
                }
                do {
                    let run = try await Self.generate(suite: suite, image: input.image) { partial in
                        await self.receive(partial, id: request.id)
                    }
                    guard !Task.isCancelled else { return }
                    let sample = run.results.first
                    responses[index].sample = sample
                    responses[index].capacity = run.environment.modelContextSize
                    responses[index].text = sample?.response ?? ""
                    responses[index].error = sample?.errorMessage ?? run.terminationReason
                    if sample == nil, responses[index].error == nil { responses[index].error = "No response returned." }
                } catch {
                    guard !Task.isCancelled else { return }
                    responses[index].error = error.localizedDescription
                }
            }
            if !Task.isCancelled { task = nil }
        }
    }

    /// Rejects snapshots from stopped or replaced requests.
    private func receive(_ partial: EvaluationLiveResponse, id: UUID) {
        guard isRunning, let index = responses.firstIndex(where: { $0.id == id }) else { return }
        responses[index].text = partial.content
    }

    /// Uses private short-lived image bytes so modifying the source file cannot change a replay.
    private nonisolated static func generate(
        suite: EvaluationSuite, image: PreparedAttachment?,
        stream: @escaping @Sendable (EvaluationLiveResponse) async -> Void
    ) async throws -> EvaluationRun {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        var images: [ImageEvaluationInput] = []
        defer { if !images.isEmpty { try? FileManager.default.removeItem(at: directory) } }
        if let image {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                     attributes: [.posixPermissions: 0o700])
            do {
                let file = try image.writeImage(in: directory)
                images = [ImageEvaluationInput(label: "file-1", url: file)]
            } catch {
                try? FileManager.default.removeItem(at: directory)
                throw error
            }
        }
        try Task.checkCancellation()
        return await EvaluationRunner().run(id: UUID(), suiteRevision: try EvaluationStore.revision(for: suite),
            startedAt: .now, suite: suite, images: images, liveResponse: stream, progress: { _, _, _ in })
    }
}
