import SwiftUI
import Foundation
import Testing
@testable import FoundationEvals

@MainActor
struct PlaygroundTests {
    /// Warn only when the combined text and requested reply exceed the model's capacity.
    @Test(arguments: [1, 512, 4096])
    func tokenBudget(reply: Int) {
        let space = 4096 - reply
        #expect(!PlaygroundBudget.exceedsContext(tokens: space, replyLimit: reply, capacity: 4096))
        #expect(PlaygroundBudget.exceedsContext(tokens: space + 1, replyLimit: reply, capacity: 4096))
        if space > 0 {
            #expect(!PlaygroundBudget.exceedsContext(tokens: space - 1, replyLimit: reply, capacity: 4096))
        }
    }

    /// Turning comparison on must offer two distinct destinations, without silently adding a cloud request.
    @Test(arguments: PlaygroundModel.allCases)
    func comparisonStartsReady(model: PlaygroundModel) {
        var draft = PlaygroundDraft()
        draft.primary = model
        draft.compare = true
        #expect(Set(draft.models).count == 2)
        #expect(draft.primary == model)
        #expect(draft.secondary != .cloud)
    }

    /// Changing either selector keeps an intentional model pair available without introducing cloud access.
    @Test(arguments: PlaygroundModel.allCases, PlaygroundModel.allCases)
    func compareAfterEdits(first: PlaygroundModel, next: PlaygroundModel) {
        var draft = PlaygroundDraft()
        draft.compare = true
        draft.primary = first
        draft.secondary = next
        #expect(Set(draft.models).count == 2)
        draft.primary = next
        #expect(draft.primary == next)
        #expect(Set(draft.models).count == 2)
        #expect(draft.secondary != .cloud)
        draft.compare = false
        #expect(draft.models == [next])
    }

    /// Collapsing settings must leave a readable indication of each active override.
    @Test func settingsSummary() {
        var draft = PlaygroundDraft()
        #expect(draft.settingsSummary.isEmpty)
        draft.limit = 256
        draft.temperatureEnabled = true
        draft.features.streamResponse = false
        draft.features.outputFields = [.init(name: "name", description: "Name")]
        draft.features.tools = [.init(name: "lookup", description: "Data", fixtureResponse: "Example")]
        for hint in ["256", "Temperature", "Streaming off", "Structured output", "Local tool"] {
            #expect(draft.settingsSummary.contains(hint))
        }
    }

    /// A reusable definition must be visible in the summary even before a root field refers to it.
    @Test func schemaSummary() {
        var draft = PlaygroundDraft()
        draft.features.outputSchemaDefinitions = [.init(name: "City", description: "City name")]
        #expect(draft.settingsSummary.contains("Structured output"))
    }

    /// Validating the final candidate includes the custom suite name before any workspace mutation.
    @Test(arguments: [0, 1, 128])
    func rejectsOversizedName(extra: Int) throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = EvaluationStore(supportDirectory: root)
        let previous = store.selectedSuiteID
        let count = store.suiteRecords.count
        var draft = PlaygroundDraft()
        draft.prompt = "Which city?"
        let request = PlaygroundSaveRequest(project: store.selectedProjectID, input: draft)
        let name = String(repeating: "a", count: EvaluationStore.maximumCombinedSuiteCharacters + extra)
        #expect(throws: (any Error).self) { try request.save(in: store, model: .general, expected: "", name: name) }
        #expect(store.selectedSuiteID == previous)
        #expect(store.suiteRecords.count == count)
        #expect(EvaluationStore(supportDirectory: root).selectedSuiteID == previous)
    }

    /// Saved tests should be identifiable even after archival and a clean startup.
    @Test(arguments: ["", "   ", "  Delivery fix  "])
    func namedTest(name: String) throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = EvaluationStore(supportDirectory: root)
        var draft = PlaygroundDraft()
        draft.prompt = "Which city?"
        let request = PlaygroundSaveRequest(project: store.selectedProjectID, input: draft)
        try request.save(in: store, model: .general, expected: "Paris", name: name)
        let id = store.selectedSuiteID
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(store.suite.name == (trimmed.isEmpty ? "Playground · On device" : trimmed))
        let saved = store.suite
        try store.archiveSuite(id: id)
        let reopened = EvaluationStore(supportDirectory: root)
        try reopened.restoreSuite(id: id, projectID: request.project)
        try reopened.switchSuite(id: id)
        #expect(reopened.suite == saved)
    }

    /// Modal state must always bind to the incoming snapshot, even for comparison or after a project switch.
    @Test(arguments: PlaygroundModel.allCases)
    func saveDestination(model: PlaygroundModel) throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = EvaluationStore(supportDirectory: root)
        var draft = PlaygroundDraft()
        draft.prompt = "Original"
        draft.primary = model
        let request = PlaygroundSaveRequest(project: store.selectedProjectID, input: draft)
        draft.prompt = "Later"
        try store.createProject(name: "Other")
        let other = store.suite
        #expect(throws: (any Error).self) { try request.save(in: store, model: model, expected: "") }
        #expect(store.suite == other)
        try store.switchProject(id: request.project)
        try request.save(in: store, model: model, expected: "Verified")
        #expect(store.selection == .suite)
        #expect(store.suite.cases.first?.prompt == "Original")
        #expect(store.suite.cases.first?.expected == "Verified")
        #expect(store.caseToReveal == store.suite.cases.first?.id)
    }

    /// Every supported model preserves the prompt, replay turns and settings without assuming any answer is right.
    @Test(arguments: PlaygroundModel.allCases)
    func conversion(model: PlaygroundModel) throws {
        var draft = PlaygroundDraft()
        draft.prompt = "Final prompt"
        draft.instructions = "Return a city"
        draft.temperatureEnabled = true
        draft.temperature = 0.35
        draft.turns = [.init(prompt: "Send to Lyon")]
        draft.features.outputFields = [.init(name: "city", description: "Destination")]
        draft.features.tools = [.init(name: "order", description: "Lookup order", fixtureResponse: "Paris")]
        let suite = draft.suite(for: model)
        #expect(suite.scoringMode == .review)
        #expect(suite.cases[0].expected.isEmpty)
        #expect(suite.cases[0].conversation.setupTurns == draft.turns)
        #expect(suite.cases[0].prompt == draft.prompt)
        #expect(suite.instructions == draft.instructions)
        #expect(suite.features == draft.features)
        #expect(suite.modelConfiguration.temperature == draft.temperature)
        #expect(suite.modelConfiguration.provider == (model == .cloud ? .privateCloudCompute : .onDevice))
        #expect(suite.modelConfiguration.customizationSettings.useCase == (model == .tagging ? .contentTagging : .general))
        #expect(draft.suite(for: model, expected: "Paris").scoringMode == .exactMatch)
    }

    /// The persistent case receives the exact selected image bytes and the old suite survives intact.
    @Test func savesSnapshot() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = EvaluationStore(supportDirectory: root)
        let previous = store.suite
        var draft = PlaygroundDraft()
        draft.prompt = "Describe this"
        let file = root.appending(path: "example.png")
        let bytes = try #require(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="))
        try bytes.write(to: file)
        let image = try EvaluationStore.playgroundImage(file)
        draft.image = image
        try FileManager.default.removeItem(at: file)
        let suite = draft.suite(for: .general)
        #expect(throws: (any Error).self) { try store.createSuite(name: suite.name, playground: suite) }
        #expect(store.suite == previous)
        try store.createSuite(name: suite.name, playground: suite, image: image)
        let reopened = EvaluationStore(supportDirectory: root)
        #expect(reopened.suite.cases == suite.cases)
        #expect(reopened.runs.isEmpty)
        #expect(try reopened.attachmentData(id: image.attachment.id).data == bytes)
        try reopened.switchSuite(id: previous.id)
        #expect(reopened.suite == previous)
    }

    /// Arbitrary prompt syntax must remain data in the Swift snippet.
    @Test(arguments: ["\"quoted\"", "\\(variable)", "\nline\n", "🐦", "\\", "\t", ""])
    func swiftLiterals(text: String) throws {
        var draft = PlaygroundDraft()
        draft.prompt = text
        draft.instructions = text
        draft.turns = [.init(prompt: text)]
        let code = try draft.swiftSource(for: .general)
        #expect(code.contains("instructions: " + String(reflecting: text)))
        #expect(code.components(separatedBy: "respond(to: " + String(reflecting: text)).count == 3)
    }

    /// An invalid request has a useful outcome for both columns and cannot write any runs.
    @Test func invalidComparison() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = EvaluationStore(supportDirectory: root)
        let session = PlaygroundSession()
        session.draft.compare = true
        session.run(store: store)
        while session.isRunning { await Task.yield() }
        #expect(session.responses.count == 2)
        #expect(session.responses.allSatisfy { $0.error != nil })
        #expect(store.runs.isEmpty)
        session.clear()
        #expect(session.responses.isEmpty && session.snapshot == nil)
    }

    /// A stopped or cleared conversation rejects late success and failure callbacks.
    @Test(arguments: [true, false])
    func imageImportDoesNotCrossConversations(valid: Bool) async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = EvaluationStore(supportDirectory: root)
        let file = root.appending(path: "test.png")
        if valid {
            try Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")?.write(to: file)
        }
        let session = PlaygroundSession()
        session.loadImage(file, store: store)
        #expect(session.importing)
        session.clear()
        try await Task.sleep(for: .milliseconds(100))
        #expect(!session.importing && session.draft.image == nil && store.notice == nil)
    }

    /// Exercises a synthetic local request when Apple Intelligence is ready. CI has no model download.
    @Test func onDeviceSmokeWhenAvailable() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = EvaluationStore(supportDirectory: root)
        let session = PlaygroundSession()
        session.draft.prompt = "Reply with the single word hello."
        let configuration = session.draft.suite(for: .general)
        let status = store.modelStatus(for: configuration)
        try #require(status.isAvailable, "Playground smoke unavailable: \(status.label)")
        session.run(store: store)
        defer { session.stop() }
        for _ in 0..<600 where session.isRunning { try await Task.sleep(for: .milliseconds(100)) }
        #expect(!session.isRunning)
        let response = try #require(session.responses.first)
        #expect(response.error == nil)
        #expect(!response.text.isEmpty)
        #expect(response.capacity > 0)
        #expect(store.runs.isEmpty)
        print("Playground smoke completed with a local model")
    }
}
