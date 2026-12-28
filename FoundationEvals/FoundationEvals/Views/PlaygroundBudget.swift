import FoundationModels
import SwiftUI

/// A debounced, local text count. Session framing and generated content still consume context.
struct PlaygroundBudget: View {
    let instructions: String
    let prompt: String
    let limit: Int
    @State private var count: Measurement?

    private struct Input: Equatable {
        let instructions: String
        let prompt: String
    }

    private struct Measurement {
        let input: Input
        let tokens: Int
        let capacity: Int
    }

    /// Filling the context exactly is allowed. Reserve the entire requested reply before generation.
    static func exceedsContext(tokens: Int, replyLimit: Int, capacity: Int) -> Bool {
        tokens > capacity - replyLimit
    }

    var body: some View {
        let input = Input(instructions: instructions, prompt: prompt)
        VStack(alignment: .leading, spacing: 4) {
            if let count, count.input == input {
                let over = Self.exceedsContext(tokens: count.tokens, replyLimit: limit, capacity: count.capacity)
                Label("\(count.tokens) text + \(limit) max reply · \(count.capacity) context tokens",
                      systemImage: over ? "exclamationmark.triangle" : "gauge.with.dots.needle.50percent")
                    .foregroundStyle(over ? Color.orange : .secondary)
                    .help("Local token counts for instructions and prompt. Session overhead can reduce the space available.")
                if over {
                    Text("Shorten the prompt or reduce the response limit.").foregroundStyle(.orange)
                }
            }
        }
        .font(.caption.monospacedDigit())
        .task(id: input) {
            count = nil
            guard !prompt.isEmpty, prompt.utf8.count + instructions.utf8.count <= 64 * 1024 else { return }
            do {
                try await Task.sleep(for: .milliseconds(350))
                let model = SystemLanguageModel.default
                guard model.isAvailable, model.contextSize > 0 else { return }
                let tokens = try await model.tokenCount(for: Prompt(prompt))
                    + model.tokenCount(for: Instructions(instructions))
                try Task.checkCancellation()
                count = Measurement(input: input, tokens: tokens, capacity: model.contextSize)
            } catch { return }
        }
    }
}
