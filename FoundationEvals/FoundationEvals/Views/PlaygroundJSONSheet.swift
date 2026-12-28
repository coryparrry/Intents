import SwiftUI

/// Only the accepted shape crosses into Playground. The pasted payload is never sent to a model or saved.
struct PlaygroundJSONSheet: View {
    let replacing: Bool
    let accept: ([EvaluationSchemaField]) -> Void
    @State private var text = ""
    @State private var confirm = false
    @State private var copied = false
    @State private var copyIssue: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let result = Result { try PlaygroundJSON.fields(from: text) }
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Start from JSON").font(.title2.bold())
                Spacer()
                Button("Use sample receipt") { text = PlaygroundJSON.example }
                    .disabled(!text.isEmpty)
            }
            Text("Paste an example response. Only field names and types go into the schema.")
                .foregroundStyle(.secondary)
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Example object").font(.headline)
                    TextEditor(text: $text).font(.body.monospaced()).scrollContentBackground(.hidden)
                        .autocorrectionDisabled().accessibilityLabel("JSON sample")
                        .padding(10).workspaceInset()
                }.frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Response fields").font(.headline)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            switch result {
                            case .success(let fields):
                                ForEach(fields) { field in
                                    schemaRow(field)
                                }
                            case .failure(let error):
                                Text(text.isEmpty ? "Try a sample or paste JSON to preview fields here." : error.localizedDescription)
                                    .foregroundStyle(.secondary)
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(12)
                    }.workspaceInset()
                }.frame(maxWidth: .infinity)
            }
            Text("A missing or null property becomes optional when another item supplies its type. Review the fields before running.")
                .fixedSize(horizontal: false, vertical: true).font(.callout).foregroundStyle(.secondary)
            if let copyIssue { Text(copyIssue).foregroundStyle(.orange) }
            HStack {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if case .success(let fields) = result {
                    Button(copied ? "Copied" : "Copy @Generable", systemImage: copied ? "checkmark" : "swift") {
                        do {
                            let source = try PlaygroundJSON.swiftType(for: fields)
                            NSPasteboard.general.clearContents()
                            copied = NSPasteboard.general.setString(source, forType: .string)
                        } catch { copyIssue = error.localizedDescription }
                    }
                    Button(replacing ? "Replace fields…" : "Use fields") {
                        if replacing { confirm = true } else { accept(fields); dismiss() }
                    }.keyboardShortcut(.defaultAction)
                        .confirmationDialog("Replace the current response schema?", isPresented: $confirm,
                                            titleVisibility: .visible) {
                            Button("Replace schema", role: .destructive) { accept(fields); dismiss() }
                        } message: {
                            Text("This replaces all response fields and reusable definitions in this conversation.")
                        }
                } else {
                    Button("Use fields") {}.disabled(true)
                }
            }
        }.padding(22).frame(width: 680, height: 470)
        .onChange(of: text) { copied = false; copyIssue = nil }
    }

    /// Show compact nested type information, including the item type for arrays.
    private func schemaRow(_ field: EvaluationSchemaField) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(verbatim: field.name).font(.body.monospaced()).textSelection(.enabled)
                Spacer()
                Text(field.type.title).foregroundStyle(.secondary)
                if field.isOptional { Text("?").help("Optional") }
            }
            if !field.children.isEmpty {
                ForEach(field.children) { child in
                    AnyView(schemaRow(child)).padding(.leading, 14)
                }
            }
        }
    }
}
