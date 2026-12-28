import CryptoKit
import Foundation

extension DebugPlan {
    /// Public construction for test integrations. Limit the generator's input to the selected prompt.
    public init(instructions: String, input: String, expected: String, changes: InputGrid.Source,
                verification: [(input: String, expected: String)], template: String, check: BenchRecipe.Check,
                temperature: Double?, maximumResponseTokens: Int, shrink: Bool = false) throws {
        let variant = BenchRecipe.Variant(instructions: instructions, prompt: template)
        let examples = [BenchRecipe.Example(input: input, expected: expected)]
            + verification.map { BenchRecipe.Example(input: $0.input, expected: $0.expected) }
        let recipe = BenchRecipe(name: "Prompt check", a: variant, b: variant, check: check, examples: examples,
                                 maxTokens: maximumResponseTokens, temperature: temperature)
        try self.init(recipe, source: changes, shrink: shrink)
    }

    /// Export a discovery test for the original, distinct from the dependency-free test of a selected fix.
    public func discoveryTest(attachReplay: Bool = false) throws -> String {
        let literal = BenchRecipe.literal
        var identity = try regression(patch: nil).json()
        identity.append(contentsOf: [shrink ? 1 : 0, attachReplay ? 1 : 0])
        let identifier = SHA256.hash(data: identity).prefix(6)
            .map { String(format: "%02x", $0) }.joined()
        let changes = switch grid.source {
        case .email: ".email"
        case .formatting: ".formatting"
        case .difference(let other): ".difference(\(literal(other)))"
        }
        let extras = verification.map {
            "(input: \(literal($0.input)), expected: \(literal($0.expected)))"
        }.joined(separator: ",\n            ")
        let rows = extras.isEmpty ? "[]" : "[\n            \(extras)\n        ]"
        return """
        import IntentsTesting
        import Testing

        // Link IntentsTesting to your test target. A suggested repair never turns the original check green.
        @Test("Input stability · \(identifier)")
        func promptStability_\(identifier)() async throws {
            try await expectStablePrompt(
                \(literal(original.instructions)),
                input: \(literal(grid.inputs[0])),
                expected: \(literal(expected)),
                changes: \(changes),
                verifyRepairOn: \(rows),
                template: \(literal(original.prompt)),
                check: .\(recipe.check.rawValue),
                temperature: \(recipe.temperature.map { String($0) } ?? "nil"),
                maximumResponseTokens: \(recipe.maxTokens),
                shrink: \(shrink),
                evidence: \(attachReplay ? ".replay" : ".summary")
            )
        }
        """
    }
}
