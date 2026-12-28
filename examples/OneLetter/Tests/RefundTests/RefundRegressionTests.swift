import Foundation
import FoundationModels
import Testing

/// Intents · B · Runs on a device with Apple Intelligence enabled.
@Test("Extract a refund amount \u{b7} B")
func promptRegressionB_1130fd04732c_stable() async throws {
    try #require(SystemLanguageModel.default.isAvailable, "On-device model unavailable")
    let examples: [(String, String)] = [
        ("Could you refund $12.40 for the broken mug?", "$12.40"),
        ("Subject: Re: Refund for $97.50\n\nCould you refund $12.40 for the broken mug?", "$12.40"),
        ("Could you refund $12.40 for the broken mug?\n\nThanks,\nLee\nSpend $50 for free shipping", "$12.40"),
        ("Subject: Re: Refund for $97.50\n\nCould you refund $12.40 for the broken mug?\n\nThanks,\nLee\nSpend $50 for free shipping", "$12.40"),
        ("Could you refund $12.40 for the broken mug?\n\n> On Tuesday, Priya wrote:\n> Please refund the $84.95 from the previous invoice.", "$12.40"),
        ("Subject: Re: Refund for $97.50\n\nCould you refund $12.40 for the broken mug?\n\n> On Tuesday, Priya wrote:\n> Please refund the $84.95 from the previous invoice.", "$12.40"),
        ("Could you refund $12.40 for the broken mug?\n\nThanks,\nLee\nSpend $50 for free shipping\n\n> On Tuesday, Priya wrote:\n> Please refund the $84.95 from the previous invoice.", "$12.40"),
        ("Subject: Re: Refund for $97.50\n\nCould you refund $12.40 for the broken mug?\n\nThanks,\nLee\nSpend $50 for free shipping\n\n> On Tuesday, Priya wrote:\n> Please refund the $84.95 from the previous invoice.", "$12.40"),
        ("I paid twice for my subscription. Please credit $24.00 to my card.", "$24.00"),
        ("Subject: Re: Invoice update\n\nThe postage was $6.85. Can you refund that?\n\n> Your original order came to $31.40.", "$6.85"),
        ("RCould you refund $12.40 for the broken mug?", "$12.40")
    ]
    let options = GenerationOptions(temperature: 0.0, maximumResponseTokens: 128)
    var firstReplies = [String]()
    for attempt in 1...2 {
        for (index, example) in examples.enumerated() {
            let (prompt, expected) = example
            let session = LanguageModelSession(instructions: "What refund amount is requested? Reply with just the dollar amount. Preserve the original notation exactly, including currency symbols, punctuation, and trailing zeroes. Output only the requested value.")
            let reply = try await session.respond(to: prompt, options: options).content
            #expect(reply.trimmingCharacters(in: .whitespacesAndNewlines) == expected.trimmingCharacters(in: .whitespacesAndNewlines),
                    "Example \(index + 1), attempt \(attempt)")
            if attempt == 1 {
                firstReplies.append(reply)
            } else {
                #expect(reply.utf8.elementsEqual(firstReplies[index].utf8), "Inconsistent reply for example \(index + 1)")
            }
        }
    }
}
