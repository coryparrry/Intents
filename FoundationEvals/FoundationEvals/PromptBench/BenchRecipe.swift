import Foundation

/// A portable, text-only experiment. A recipe contains no model destinations, file references or actions.
public struct BenchRecipe: Codable, Equatable, Sendable {
    public enum Side: String, Codable, CaseIterable, Sendable {
        case a = "A"
        case b = "B"
    }

    public enum Check: String, Codable, CaseIterable, Sendable {
        case exact, contains, review

        /// Uses the same whitespace and accent rules as the suite editor.
        func score(_ reply: String, expected: String) -> BenchTrial.Outcome {
            switch self {
            case .exact:
                reply.trimmingCharacters(in: .whitespacesAndNewlines) == expected.trimmingCharacters(in: .whitespacesAndNewlines)
                    ? .passed : .failed
            case .contains:
                reply.range(of: expected, options: [.caseInsensitive, .diacriticInsensitive]) != nil ? .passed : .failed
            case .review:
                .review
            }
        }
    }

    public struct Variant: Codable, Equatable, Sendable {
        public var instructions = ""
        public var prompt = "{{input}}"

        /// Distinct input bytes can produce distinct tokens, even for two visually identical strings.
        public static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.instructions.utf8.elementsEqual(rhs.instructions.utf8) && lhs.prompt.utf8.elementsEqual(rhs.prompt.utf8)
        }

        /// Substitutes once. Markers in the supplied data remain literal.
        public func render(_ input: String) -> String {
            prompt.replacingOccurrences(of: "{{input}}", with: input, options: .literal)
        }
    }

    public struct Example: Codable, Equatable, Sendable {
        public var input = ""
        public var expected = ""

        /// Invalidate a saved comparison when the raw request or fixture changes.
        public static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.input.utf8.elementsEqual(rhs.input.utf8) && lhs.expected.utf8.elementsEqual(rhs.expected.utf8)
        }
    }

    public static let maximumBytes = 256 * 1024
    public static let maximumExamples = 20
    static let appFixtureName = "Input fixtures · requires original app code"
    public var version = 1
    public var name = ""
    public var a = Variant()
    public var b = Variant()
    public var check = Check.exact
    public var examples = [Example()]
    public var repetitions = 1
    public var maxTokens = 256
    public var temperature: Double?

    public var requestCount: Int { examples.count * repetitions * 2 }

    /// Returns the version that will be executed, saved or exported.
    public func variant(_ side: Side) -> Variant { side == .a ? a : b }

    /// A two-row reproduction can be reopened as endpoints instead of using the miss for verification.
    public var pairedInput: String? {
        guard examples.count == 2, check != .review, !examples[0].expected.isBlank,
              examples[0].expected.utf8.elementsEqual(examples[1].expected.utf8),
              !examples[0].input.utf8.elementsEqual(examples[1].input.utf8) else { return nil }
        return examples[1].input
    }

    /// Bound both source and expanded prompts before scheduling any inference.
    public func validate() throws {
        guard version == 1 else { throw BenchError("Use a version 1 recipe.") }
        guard !name.isBlank, name.count <= 100 else { throw BenchError("Give the recipe a name of 1–100 characters.") }
        guard (1...Self.maximumExamples).contains(examples.count) else { throw BenchError("Include 1–20 examples.") }
        guard (1...5).contains(repetitions) else { throw BenchError("Use 1–5 repetitions.") }
        guard (128...4096).contains(maxTokens) else { throw BenchError("Choose a response limit of 128–4096 tokens.") }
        if let temperature, !(0...1).contains(temperature) { throw BenchError("Choose a temperature from 0 to 1.") }
        for side in Side.allCases {
            let value = variant(side)
            guard value.prompt.utf8.count <= 8192, value.instructions.utf8.count <= 8192 else {
                throw BenchError("Keep each prompt and instruction under 8 KiB in version \(side.rawValue).")
            }
            guard value.prompt.components(separatedBy: "{{input}}").count == 2 else {
                throw BenchError("Include {{input}} exactly once in prompt \(side.rawValue).")
            }
        }
        for (index, row) in examples.enumerated() {
            guard !row.input.isBlank else { throw BenchError("Enter an input for example \(index + 1).") }
            guard check == .review || !row.expected.isBlank else {
                throw BenchError("Enter an expected answer for example \(index + 1) or choose Review.")
            }
            guard row.input.utf8.count <= 8192, row.expected.utf8.count <= 8192 else {
                throw BenchError("Keep the input and answer under 8 KiB each in example \(index + 1).")
            }
        }
        guard try json().count <= Self.maximumBytes else { throw BenchError("Keep the recipe under 256 KiB.") }
    }

    /// Produces stable, readable JSON for source control.
    public func json() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    /// Only reads a bounded local regular file, including when its size changes during import.
    public static func read(_ url: URL) throws -> BenchRecipe {
        guard url.isFileURL, try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw BenchError("Choose a local JSON file.")
        }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let data = try file.read(upToCount: maximumBytes + 1) ?? Data()
        return try decode(data)
    }

    /// Reports the field to repair without echoing private inputs in errors.
    public static func decode(_ data: Data) throws -> BenchRecipe {
        guard data.count <= maximumBytes else { throw BenchError("Keep the recipe under 256 KiB.") }
        let recipe: BenchRecipe
        do {
            recipe = try JSONDecoder().decode(Self.self, from: data)
        } catch DecodingError.keyNotFound(let key, _) {
            throw BenchError("Missing recipe field “\(key.stringValue)”. Start with a built-in example.")
        } catch {
            throw BenchError("Invalid recipe JSON. Check field types and use exact, contains or review.")
        }
        try recipe.validate()
        return recipe
    }
}

private extension String {
    var isBlank: Bool { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

public struct BenchError: LocalizedError, Sendable {
    public let errorDescription: String?

    /// Carries a user-facing problem through both the app and terminal.
    public init(_ message: String) { errorDescription = message }
}

/// Both consumers load the same editable examples.
public enum BenchStarter: String, CaseIterable, Sendable {
    case routing, corrections, privacy, extraction, rewriting, refunds

    /// Loads and validates the actual recipe shipped in the current bundle.
    public func load() throws -> BenchRecipe {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        guard let url = bundle.url(forResource: "bench-\(rawValue)", withExtension: "json") else {
            throw BenchError("The \(rawValue) recipe is missing. Import a recipe file instead.")
        }
        return try BenchRecipe.read(url)
    }
}
