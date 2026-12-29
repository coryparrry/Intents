import SwiftUI

/// Offer a new local check alongside the recorded mismatch, without adding a second run command.
struct RecheckPromptButton: View {
    let source: SavedPromptCheck
    let store: EvaluationStore
    let check: PromptCheck
    @Binding var selected: UUID?
    @State private var pending: SavedPromptCheck?

    var body: some View {
        let replacing = check.hasWork
        HStack(alignment: .firstTextBaseline) {
            Text(source.difference).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 12)
            Button("Recheck prompt…") { pending = source }
                .fixedSize().disabled(check.running)
        }
        .confirmationDialog(replacing ? "Replace your temporary check?" : "Open this prompt on Overview?",
                            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                            titleVisibility: .visible, presenting: pending) { item in
            Button(replacing ? "Replace check" : "Open check", role: replacing ? .destructive : nil) {
                do { try item.open(in: store, selected: selected, check: check, replacing: replacing) }
                catch { store.notice = error.localizedDescription }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            let warning = replacing ? "This clears the temporary fields and replies on Overview. " : ""
            Text("\(warning)Copy the saved prompt, instructions and expected answer. When you run it, the check uses three fresh sessions on this Mac with default sampling and a 256-token limit. The saved run stays unchanged.")
        }
    }
}
