import Foundation
import FoundationModels
import Testing

/// Intents · A · Runs on a device with Apple Intelligence enabled.
@Test("Refund amount \u{b7} A")
func promptRegressionA_4f0ab6d14f2a() async throws {
    try #require(SystemLanguageModel.default.isAvailable, "On-device model unavailable")
    let examples: [(String, String)] = [
        ("RCould you refund $12.40 for the broken mug?", "$12.40")
    ]
    let options = GenerationOptions(temperature: nil, maximumResponseTokens: 256)
    for attempt in 1...3 {
        for (index, example) in examples.enumerated() {
            let (prompt, expected) = example
            let session = LanguageModelSession(instructions: "What refund amount is requested? Reply with just the dollar amount. Preserve the original notation exactly, including currency symbols, punctuation, and trailing zeroes. Output only the requested value.")
            let reply = try await session.respond(to: prompt, options: options).content
            #expect(reply.trimmingCharacters(in: .whitespacesAndNewlines) == expected.trimmingCharacters(in: .whitespacesAndNewlines),
                    "Example \(index + 1), attempt \(attempt)")
        }
    }
}