import Foundation

enum PromptTool: String, Codable, CaseIterable, Sendable {
    case photos = "Photos", calendar = "Calendar", contacts = "Contacts", reminders = "Reminders"
    case files = "Files", location = "Location", web = "Web", custom = "Custom"

    var external: Bool { self == .web || self == .custom }

    var info: (name: String, help: String, sample: String) {
        switch self {
        case .photos: ("searchAlbums", "Find photo albums by title keyword. For 'my holiday album' use 'holiday'.", "Summer Holiday\nHoliday in Rome\nFamily Holiday")
        case .calendar: ("calendarAgenda", "List the next 24 hours of events and free gaps. Use an empty query.", "Busy 10:00–11:00 · Design review\nFree 11:00–14:00")
        case .contacts: ("findContacts", "Find names and phone numbers by a person's name.", "John Example · +1 202-555-0142")
        case .reminders: ("findReminders", "Find open reminders. Use 'overdue', an empty query for all, or a title keyword.", "Overdue · Return library books")
        case .files: ("findFiles", "Find files by keyword, newest modification first.", "Invoice June.pdf · modified 2026-06-01\nInvoice May.pdf · modified 2026-05-01")
        case .location: ("currentLocation", "Get approximate latitude and longitude. Use an empty query.", "51.50, -0.12")
        case .web: ("searchNews", "Find recent Google News UK headlines by topic.", "City Gazette · New rail line opens")
        case .custom: ("lookupOrder", "Check an order by order number.", "Order 123 · Shipped")
        }
    }
}

struct PromptToolError: LocalizedError, Sendable {
    let message: String
    var errorDescription: String? { message }

    /// Keep user-facing errors separate from raw provider messages.
    init(_ message: String) { self.message = message }
}

/// Only these values can enter a simulated check document.
struct PromptFixtures: Codable, Equatable, Sendable {
    var enabled: Set<PromptTool> = []
    var replies: [PromptTool: String] = [:]
    var failures: Set<PromptTool> = []
    var customName = PromptTool.custom.info.name
    var customHelp = PromptTool.custom.info.help
    var required: PromptTool?
    var query = ""

    /// Return a user edit even when the intended output is empty.
    func reply(_ tool: PromptTool) -> String { replies[tool] ?? tool.info.sample }

    /// Omit hidden settings from exports and ignore unused fixtures when running live.
    func active(simulated: Bool) -> Self {
        var copy = self
        if required == nil { copy.query = "" }
        if !enabled.contains(.custom) {
            copy.customName = PromptTool.custom.info.name
            copy.customHelp = PromptTool.custom.info.help
        }
        copy.failures = simulated ? failures.intersection(enabled) : []
        copy.replies = simulated ? replies.filter { enabled.contains($0.key) && !failures.contains($0.key) } : [:]
        return copy
    }

    /// Validate imported configuration before offering it to the model.
    var issue: String? {
        guard !enabled.isEmpty else { return "Select at least one tool." }
        if let required, !enabled.contains(required) { return "Select the required tool." }
        guard query.utf8.count <= 256, replies.values.allSatisfy({ $0.utf8.count <= 2048 }) else {
            return "Keep queries within 256 bytes and simulated replies within 2 KiB."
        }
        guard customName.range(of: "^[A-Za-z][A-Za-z0-9_]{0,47}$", options: .regularExpression)?.upperBound == customName.endIndex,
              !PromptTool.allCases.contains(where: { $0 != .custom && $0.info.name == customName }),
              customHelp.utf8.count <= 512, !customHelp.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return "Give Custom a unique identifier (up to 48 characters) and a short description." }
        return nil
    }
}

struct PromptToolSettings: Equatable, Sendable {
    var fixtures = PromptFixtures()
    var live = false
    var directory: URL?
    var endpoint = "http://127.0.0.1:8080/tool"
    var enabled: Set<PromptTool> { fixtures.enabled }
    var bridge: EvaluationCustomToolDefinition {
        .init(name: fixtures.customName, description: fixtures.customHelp, mode: .localHTTP, endpoint: endpoint)
    }

    /// A model cannot combine private reads and outbound requests in a single real session.
    func issue(_ input: PromptCheckInput) -> String? {
        if let issue = fixtures.active(simulated: !live).issue { return issue }
        if input.example.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "Enter a prompt." }
        if !input.withinFieldLimits { return "Keep each prompt field within 8 KiB." }
        guard live else { return nil }
        if enabled.count > 1 && enabled.contains(where: \.external) { return "Run Web or Custom alone with real data." }
        if enabled.contains(.files), directory?.isFileURL != true { return "Choose a folder to search." }
        if enabled.contains(.custom) { return bridge.validationIssue }
        return nil
    }

    private struct Document: Codable {
        let version: Int
        let prompt: String
        let instructions: String
        let expected: String
        let fixtures: PromptFixtures
    }

    /// Export only the simulated test definition, never runtime values or access settings.
    func document(_ input: PromptCheckInput) throws -> Data {
        guard !live, issue(input) == nil else { throw PromptToolError("Only valid simulated checks can be saved.") }
        var saved = fixtures.active(simulated: true)
        for kind in saved.enabled.subtracting(saved.failures) { saved.replies[kind] = fixtures.reply(kind) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(Document(version: 1, prompt: input.example.input, instructions: input.instructions,
                                           expected: input.example.expected, fixtures: saved))
    }

    /// Restore an inert simulation even when the JSON contains unknown access-related keys.
    static func load(_ data: Data) throws -> (PromptCheckInput, Self) {
        guard data.count <= 512 * 1024 else { throw PromptToolError("Choose a check under 512 KiB.") }
        let file = try JSONDecoder().decode(Document.self, from: data)
        let input = PromptCheckInput(instructions: file.instructions, example: .init(input: file.prompt, expected: file.expected))
        let settings = Self(fixtures: file.fixtures.active(simulated: true))
        guard file.version == 1, settings.issue(input) == nil else { throw PromptToolError("Invalid simulated check.") }
        return (input, settings)
    }
}
