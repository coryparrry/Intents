import SwiftUI

/// The source text is only read on demand and lives in this sheet until the developer accepts it.
struct DiscoveredPromptSheet: View {
    let finding: SwiftFinding
    let inventory: ProjectInventory
    let playground: PlaygroundSession
    let open: (PlaygroundDraft) -> Void
    @State private var literal: SwiftPromptLiteral?
    @State private var values: [String: String] = [:]
    @State private var manual = ""
    @State private var keepOther = false
    @State private var loading = true
    @State private var issue: String?
    @State private var confirming = false
    @Environment(\.dismiss) private var dismiss

    private var isPrompt: Bool { finding.kind == .prompt }
    private var other: String { isPrompt ? playground.draft.instructions : playground.draft.prompt }
    private var resolved: String { literal?.render(values) ?? manual }
    private var incomplete: Bool {
        resolved.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            (literal?.fields.contains { (values[$0] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? false)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(isPrompt ? "Try this prompt" : "Try these instructions").font(.title2.bold())
            Text("\(finding.file):\(finding.line)").font(.callout.monospaced())
                .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            if loading {
                ProgressView("Reading the selected literal…")
            } else if let issue {
                Label(issue, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            } else {
                editor
            }
            Divider()
            HStack {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                PromptToolAction(.playground(Self.draft(isPrompt: isPrompt, text: resolved, keeping: keepOther, from: playground.draft)))
                    .disabled(incomplete || loading || playground.isRunning)
                Button("Open in Playground") {
                    if playground.draft != PlaygroundDraft() || !playground.responses.isEmpty {
                        confirming = true
                    } else { accept() }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(loading || issue != nil || incomplete || playground.isRunning || playground.importing)
                .confirmationDialog("Replace your single prompt?", isPresented: $confirming, titleVisibility: .visible) {
                    Button("Replace conversation", role: .destructive) { accept() }
                } message: {
                    Text("This replaces the current prompts, settings, attachments and replies. Your comparison and saved suites stay intact.")
                }
            }
        }.padding(22).frame(width: 540)
        .task {
            let result = await Task.detached(priority: .userInitiated) {
                try ProjectScanner.preview(finding, in: inventory)
            }.result
            guard !Task.isCancelled else { return }
            loading = false
            switch result {
            case .success(let value): literal = value
            case .failure(let error): issue = error.localizedDescription
            }
        }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let literal {
                if !literal.fields.isEmpty {
                    Text("Supply example values. Swift expressions never run.").foregroundStyle(.secondary)
                    ScrollView {
                        Grid(alignment: .leading, verticalSpacing: 8) {
                            ForEach(literal.fields, id: \.self) { key in
                                GridRow {
                                    Text(verbatim: key).font(.body.monospaced()).lineLimit(1).truncationMode(.middle)
                                        .frame(maxWidth: 160, alignment: .leading).help(key)
                                    TextField("Sample value", text: Binding(
                                        get: { values[key] ?? "" }, set: { values[key] = $0 }
                                    )).accessibilityLabel(key)
                                }
                            }
                        }
                    }.frame(height: CGFloat(min(literal.fields.count, 4)) * 34)
                }
                ScrollView {
                    Text(verbatim: resolved).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                }.frame(height: 142).workspaceInset()
            } else {
                Text("This location has no supported literal. Paste a sample of the text your app supplies at runtime.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                TextField("Sample text", text: $manual, axis: .vertical).lineLimit(4...8).textFieldStyle(.roundedBorder)
            }
            if !other.isEmpty {
                Toggle(isPrompt ? "Keep the current instructions" : "Keep the current prompt", isOn: $keepOther)
                if keepOther {
                    Text(verbatim: other).lineLimit(2).foregroundStyle(.secondary).textSelection(.enabled)
                }
            }
            Label("Starts an on-device draft. Nothing runs until you press Run.", systemImage: "lock")
                .font(.callout).foregroundStyle(.secondary)
        }
    }

    /// Hand off only the reviewed text and any explicitly retained counterpart.
    private func accept() {
        guard !incomplete else { return }
        let fresh = Self.draft(isPrompt: isPrompt, text: resolved, keeping: keepOther, from: playground.draft)
        dismiss()
        open(fresh)
    }

    /// Hand off just the two reviewed strings, without retaining settings, prior turns or providers.
    static func draft(isPrompt: Bool, text: String, keeping: Bool, from current: PlaygroundDraft) -> PlaygroundDraft {
        let other = keeping ? (isPrompt ? current.instructions : current.prompt) : ""
        var draft = PlaygroundDraft()
        draft.prompt = isPrompt ? text : other
        draft.instructions = isPrompt ? other : text
        return draft
    }
}
