import CryptoKit
import Foundation

extension BenchRecipe {
    /// Generates dependency-free Swift Testing source. Review-only replies have no verified assertion.
    public func swiftTest(_ side: Side, requireIdenticalReplies: Bool = false) throws -> String {
        try validate()
        guard check != .review else { throw BenchError("Choose Exact or Contains and add verified answers before exporting a test.") }
        let variant = variant(side)
        let identifier = SHA256.hash(data: try json()).prefix(6).map { String(format: "%02x", $0) }.joined()
        let rows = examples.map {
            "        (\(Self.literal(variant.render($0.input))), \(Self.literal($0.expected)))"
        }.joined(separator: ",\n")
        let assertion = check == .exact
            ? "reply.trimmingCharacters(in: .whitespacesAndNewlines) == expected.trimmingCharacters(in: .whitespacesAndNewlines)"
            : "reply.range(of: expected, options: [.caseInsensitive, .diacriticInsensitive]) != nil"
        let variable = requireIdenticalReplies ? "\n    var firstReplies = [String]()" : ""
        let repeatCheck = requireIdenticalReplies ? """

                    if attempt == 1 {
                        firstReplies.append(reply)
                    } else {
                        #expect(reply.utf8.elementsEqual(firstReplies[index].utf8), "Inconsistent reply for example \\(index + 1)")
                    }
        """ : ""
        return """
        import Foundation
        import FoundationModels
        import Testing

        /// Intents · \(side.rawValue) · Runs on a device with Apple Intelligence enabled.
        @Test(\(Self.literal(name + " · " + side.rawValue)))
        func promptRegression\(side.rawValue)_\(identifier)\(requireIdenticalReplies ? "_stable" : "")() async throws {
            try #require(SystemLanguageModel.default.isAvailable, "On-device model unavailable")
            let examples: [(String, String)] = [
        \(rows)
            ]
            let options = GenerationOptions(temperature: \(temperature.map { String($0) } ?? "nil"), maximumResponseTokens: \(maxTokens))\(variable)
            for attempt in 1...\(repetitions) {
                for (index, example) in examples.enumerated() {
                    let (prompt, expected) = example
                    let session = LanguageModelSession(instructions: \(Self.literal(variant.instructions)))
                    let reply = try await session.respond(to: prompt, options: options).content
                    #expect(\(assertion),
                            "Example \\(index + 1), attempt \\(attempt)")\(repeatCheck)
                }
            }
        }
        """
    }

    /// Escape controls and Swift interpolation independently of debug-string formatting.
    static func literal(_ text: String) -> String {
        var result = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": result += "\\\""
            case "\\": result += "\\\\"
            case "\n": result += "\\n"
            case "\t": result += "\\t"
            case "\r": result += "\\r"
            default:
                if scalar.value < 32 || scalar.value > 126 {
                    result += "\\u{\(String(scalar.value, radix: 16))}"
                } else {
                    result.unicodeScalars.append(scalar)
                }
            }
        }
        return result + "\""
    }
}
