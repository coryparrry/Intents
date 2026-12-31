import Foundation
import FoundationModels
import Testing

/// Intents · A · Runs on a device with Apple Intelligence enabled.
@Test("Final delivery city \u{b7} A")
func promptRegressionA_179dd1bd732f() async throws {
    try #require(SystemLanguageModel.default.isAvailable, "On-device model unavailable")
    let examples: [(String, String)] = [
        ("Send my bag to Lyon. Correction, send it to Paris. Return only the final city.", "Paris")
    ]
    let options = GenerationOptions(temperature: nil, maximumResponseTokens: 256)
    for attempt in 1...3 {
        for (index, example) in examples.enumerated() {
            let (prompt, expected) = example
            let session = LanguageModelSession(instructions: "")
            let reply = try await session.respond(to: prompt, options: options).content
            #expect(reply.trimmingCharacters(in: .whitespacesAndNewlines) == expected.trimmingCharacters(in: .whitespacesAndNewlines),
                    "Example \(index + 1), attempt \(attempt)")
        }
    }
}