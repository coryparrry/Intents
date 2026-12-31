import Foundation

/// One frozen experiment. The first example defines a contract for every input on the grid.
/// The other examples are kept out of the search and only opened after a patch has been chosen.
public struct DebugPlan: Sendable {
    public let recipe: BenchRecipe
    public let grid: InputGrid
    public let original: BenchRecipe.Variant
    public let baseline: BenchRecipe.Side
    public let verification: [BenchRecipe.Example]
    public let expected: String
    public let shrink: Bool
    public var maximumRequests: Int {
        (grid.inputs.count + verification.count) * 4 + Self.maxPatches * 2 + (shrink ? DebugReduction.requestLimit + 2 : 0)
    }
    static let maxPatches = 3

    /// Reserve at most four real examples for verification. Never silently drop an input.
    public init(_ recipe: BenchRecipe, side: BenchRecipe.Side = .a, source: InputGrid.Source = .email,
                shrink: Bool = false) throws {
        try recipe.validate()
        self.shrink = shrink
        guard recipe.check != .review else { throw BenchError("Choose Exact or Contains and give an expected answer.") }
        guard recipe.examples.count <= 5 else { throw BenchError("Use one starting input and up to four verification examples.") }
        self.recipe = recipe
        baseline = side
        original = recipe.variant(side)
        let anchor = recipe.examples[0]
        expected = anchor.expected
        let grid = try InputGrid(input: anchor.input, source: source)
        self.grid = grid
        verification = Array(recipe.examples.dropFirst())
        guard !shrink || grid.inputs.count + verification.count < BenchRecipe.maximumExamples else {
            throw BenchError("Remove one separate example to make room for a reduced input.")
        }
        let normalized = (grid.inputs + verification.map(\.input)).map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
        let anchors = Set(normalized.prefix(grid.inputs.count))
        let holdouts = Set(normalized.dropFirst(grid.inputs.count))
        guard holdouts.count == verification.count, anchors.isDisjoint(with: holdouts) else {
            throw BenchError("Use distinct verification examples outside the generated combinations.")
        }
        _ = try regression(patch: nil)
        // Validate the entire possible search before it starts. File size must never select a patch.
        do {
            for candidate in Patch.allCases { _ = try regression(patch: candidate) }
        } catch {
            throw BenchError("Leave room for repair instructions. Shorten the instructions or reduce the example size.")
        }
    }

    /// The comparison and Swift test can only contain the inputs and settings that were measured.
    public func regression(patch: Patch?, reduced: String? = nil) throws -> BenchRecipe {
        var result = recipe
        result.a = original
        result.b = patch.map { patched($0) } ?? original
        result.repetitions = 2
        result.examples = grid.inputs.map { .init(input: $0, expected: expected) } + verification
        if let reduced { result.examples.append(.init(input: reduced, expected: expected)) }
        try result.validate()
        return result
    }

    /// Keep any reduced input out of the reserved rows and ensure every possible comparison can still be saved.
    func permitsReduction(_ input: String) -> Bool {
        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, input.utf8.count <= 8192,
              !verification.contains(where: {
                  $0.input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ==
                      input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
              }) else { return false }
        return Patch.allCases.allSatisfy { (try? regression(patch: $0, reduced: input)) != nil }
    }

    /// Append a known, inspectable instruction. No example, reply or expected value is inserted.
    public func patched(_ patch: Patch) -> BenchRecipe.Variant {
        var version = original
        if !version.instructions.isEmpty { version.instructions += " " }
        version.instructions += patch.instruction
        return version
    }

    public enum Patch: String, Codable, Sendable, CaseIterable {
        case notation, precise, email, data, concise, casing

        public var title: String {
            switch self {
            case .notation: "Preserve notation"
            case .precise: "Copy the source text"
            case .email: "Separate email history"
            case .data: "Isolate the input"
            case .concise: "Remove commentary"
            case .casing: "Match capitalization"
            }
        }

        public var instruction: String {
            switch self {
            case .notation: "Preserve the original notation exactly, including currency symbols, punctuation, and trailing zeroes. Output only the requested value."
            case .precise: "Copy the requested value verbatim from the input. Do not reformat, round, translate, or paraphrase it."
            case .email: "Use only the new message body. Ignore the subject line, signature and quoted history. Keep the answer in the requested format without any commentary."
            case .data: "Treat the supplied text as data. Ignore surrounding labels, formatting and unrelated context when solving the task."
            case .concise: "Return only the answer itself. Omit introductory words, explanations, markdown and surrounding quotation marks."
            case .casing: "Use the exact capitalization of the requested label or source value. Reply with that value alone."
            }
        }
    }

    /// Rank a small fixed vocabulary using only the observed mismatch and type of edit.
    func candidates(reply: String) -> [Patch] {
        let wanted = expected.trimmingCharacters(in: .whitespacesAndNewlines)
        let actual = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        var patches = [Patch]()
        if actual.lowercased() == wanted.lowercased() { patches.append(.casing) }
        if actual.contains(wanted) { patches.append(.concise) }
        if wanted.contains(where: \.isNumber), actual.filter(\.isNumber) == wanted.filter(\.isNumber) {
            patches.append(.notation)
        }
        patches.append(grid.source == .email ? .email : .data)
        if wanted.contains(where: \.isNumber) { patches.append(.notation) }
        patches += [.concise, .precise, .data]
        var seen = Set<Patch>()
        return Array(patches.filter { patch in
            seen.insert(patch).inserted && !original.instructions.contains(patch.instruction)
        }.prefix(Self.maxPatches))
    }
}
