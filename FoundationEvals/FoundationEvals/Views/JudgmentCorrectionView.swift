import SwiftUI

/// Review one saved reply and annotate its judgment without changing the original result.
struct JudgmentCorrectionView: View {
    @Environment(\.dismiss) private var dismiss
    let store: EvaluationStore
    @State private var edit: JudgmentEdit
    @State private var errorMessage: String?

    /// Capture the reviewed sample exactly once, even if the active assessment changes while editing.
    init(store: EvaluationStore, target: JudgmentTarget) {
        self.store = store
        _edit = State(initialValue: JudgmentEdit(target: target))
    }

    var body: some View {
        let target = edit.target
        let retained = target.retainedExamples(in: store.suiteLocalState)
        let issue = target.collectionIssue(for: edit.status, retained: retained)
        VStack(alignment: .leading, spacing: 12) {
            Text("Correct judgment").font(.title2.bold())
            Text(target.title).font(.headline).lineLimit(2)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    LabeledText(label: "Response", text: target.reply.response.isEmpty ? "Empty response" : target.reply.response)
                    if !target.reply.expected.isEmpty {
                        LabeledText(label: "Expected or reference answer", text: target.reply.expected)
                    }
                    PromptToolAction(.single(target.reply.prompt))
                    LabeledText(label: "Prompt", text: target.reply.prompt)
                }
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
            }
            .frame(height: 142).workspaceInset()
            Text("The original judgment (\(target.judgment.status.rawValue)), run totals and release checks stay unchanged.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Picker("Correct status", selection: $edit.status) {
                    Text("Passed").tag(EvaluationResultStatus.passed)
                    Text("Failed").tag(EvaluationResultStatus.failed)
                    Text("Unscored").tag(EvaluationResultStatus.unscored)
                }
                Picker("Score", selection: $edit.score) {
                    Text("None").tag(Int?.none)
                    ForEach(target.scores(for: edit.status), id: \.self) { Text($0.formatted()).tag(Optional($0)) }
                }
                .disabled(edit.status == .unscored)
            }
            TextField("Reviewer (optional)", text: $edit.reviewer)
            Text("Why is this judgment incorrect?").font(.headline)
            TextEditor(text: $edit.reason)
                .frame(minHeight: 74, maxHeight: 92)
                .padding(6)
                .overlay { RoundedRectangle(cornerRadius: 7).stroke(.separator) }
                .accessibilityLabel("Correction reason")
            Toggle("Keep as a known-good judge check", isOn: $edit.keepExample)
                .disabled(issue != nil)
                .help(issue ?? "Replay this saved response when checking a judge connection.")
                .onChange(of: issue) { if issue != nil { edit.keepExample = false } }
            if let reminder = retained.reminder {
                Text(reminder).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let errorMessage {
                ScrollView {
                    Text(errorMessage).font(.callout).foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                }.frame(height: 48)
            }
            HStack {
                Button("Cancel", role: .cancel) { dismiss() }
                Spacer()
                Button("Save correction") {
                    do {
                        try edit.save(in: store)
                        dismiss()
                    } catch { errorMessage = error.localizedDescription }
                }
                .buttonStyle(.borderedProminent)
                .disabled(edit.reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(22).frame(width: 520)
    }
}

/// Explain the selected machine judgment and display the reviewer's separate, persisted annotation.
struct ReplyJudgmentView: View {
    let store: EvaluationStore
    let target: JudgmentTarget
    @State private var editing: JudgmentTarget?

    var body: some View {
        let latest = target.latest(in: store.suiteLocalState)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Judgment").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Button("Correct judgment…") { editing = target }
                    .buttonStyle(.borderless)
            }
            if let text = target.judgment.rationale { Text(verbatim: text).textSelection(.enabled) }
            if let latest {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Your correction · \(latest.correctedStatus.rawValue)\(latest.correctedScore.map { " · \($0)/4" } ?? "")")
                        .font(.subheadline.weight(.semibold))
                    Text(verbatim: latest.reason).textSelection(.enabled)
                    Text("The original judgment still counts toward the run total.")
                        .font(.caption).foregroundStyle(.secondary)
                    if let reminder = target.retainedExamples(in: store.suiteLocalState).reminder {
                        Text(reminder).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(10).workspaceInset()
            }
        }
        .sheet(item: $editing) { target in JudgmentCorrectionView(store: store, target: target) }
    }
}
