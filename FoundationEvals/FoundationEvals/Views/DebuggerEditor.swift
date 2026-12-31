import SwiftUI

/// The original, the edits to investigate and the separate verification inputs have different jobs.
struct DebuggerEditor: View {
    @Binding var draft: DebuggerDraft
    let validation: DebuggerPreview?
    @State private var preview = 0
    @State private var options = false

    var body: some View {
        status.font(.callout).fixedSize(horizontal: false, vertical: true)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                WorkspaceStepNumber(number: 1, isCurrent: true)
                Text("Set the expected answer").font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                Toggle("Template and settings", systemImage: "slider.horizontal.3", isOn: $options)
                    .toggleStyle(.button).labelStyle(.iconOnly).help("Template and generation settings")
            }
            if draft.recipe.name == BenchRecipe.appFixtureName {
                Label("These inputs came from app code. This experiment uses a new on-device text session. Run the original Swift test to check the app itself.", systemImage: "info.circle")
                    .font(.callout).foregroundStyle(.secondary)
            }
            field("Instructions (optional)", hint: "Return only the requested refund amount.", text: $draft.recipe.a.instructions)
            if options || draft.recipe.a.prompt != "{{input}}" {
                field("Prompt template", hint: "Include {{input}} once", text: $draft.recipe.a.prompt)
            }
            if options {
                HStack {
                    Toggle("Temperature", isOn: Binding(get: { draft.recipe.temperature != nil },
                                                        set: { draft.recipe.temperature = $0 ? 0 : nil }))
                    Slider(value: Binding(get: { draft.recipe.temperature ?? 0 },
                                          set: { draft.recipe.temperature = $0 }), in: 0...1, step: 0.05)
                        .disabled(draft.recipe.temperature == nil).accessibilityLabel("Temperature")
                    Text(draft.recipe.temperature.map { $0.formatted() } ?? "Default").monospacedDigit()
                }
                Stepper("Response limit · \(draft.recipe.maxTokens) tokens",
                        value: $draft.recipe.maxTokens, in: 128...4096, step: 128)
            }
            Divider()
            field("Original input", hint: "Could you refund $12.40 for the broken mug?", text: $draft.recipe.examples[0].input)
            Text("Expected answer").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            HStack(alignment: .center, spacing: 12) {
                Picker("Check", selection: $draft.recipe.check) {
                    Text("Exact").tag(BenchRecipe.Check.exact)
                    Text("Contains").tag(BenchRecipe.Check.contains)
                }.labelsHidden().pickerStyle(.segmented).fixedSize()
                TextField("For example, $12.40", text: $draft.recipe.examples[0].expected, axis: .vertical)
                    .accessibilityLabel("Expected answer")
                    .textFieldStyle(.plain).lineLimit(1...5).padding(10).workspaceInset()
            }
            Text(draft.recipe.check == .exact
                 ? "Exact checks the whole reply, including symbols and punctuation. Surrounding whitespace is ignored."
                 : "Contains allows extra words and ignores differences in case and accents.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(16).workspaceSurface()

        VStack(alignment: .leading, spacing: 12) {
            HStack {
                WorkspaceStepNumber(number: 2, isCurrent: true)
                Text("Vary the input").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Picker("Input edits", selection: $draft.changes) {
                    ForEach(DebuggerDraft.Changes.allCases, id: \.self) { value in Text(value.rawValue).tag(value) }
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            if draft.changes == .formatting {
                Text("Try a label, quotation marks and line breaks, alone and together.")
                    .font(.callout).foregroundStyle(.secondary)
            } else if draft.changes == .email {
                Text("Try an old subject, a signature and a quoted reply, alone and together.")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                field("Second input", hint: "Paste a version that should have the same answer", text: $draft.other)
                Text("Changes are grouped into up to four edits. Long or unrelated inputs may form a single edit.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            if let grid = validation?.grid {
                let mask = min(preview, grid.inputs.count - 1)
                HStack {
                    Text("Preview").font(.subheadline.weight(.medium))
                    Picker("Preview", selection: Binding(get: { mask }, set: { preview = $0 })) {
                        ForEach(grid.inputs.indices, id: \.self) { i in
                            Text("\(i + 1) · \(grid.label(i))").tag(i)
                        }
                    }.labelsHidden().frame(maxWidth: 330)
                    Spacer()
                    Text("\(grid.inputs.count) inputs").foregroundStyle(.secondary)
                }
                InputDiffText(grid: grid, mask: mask)
                Text("Check that the same answer makes sense for every combination. Highlighted text is added. Struck text is removed.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16).workspaceSurface()
        .onChange(of: draft.changes, initial: true) { _, _ in preview = 15 }

        VStack(alignment: .leading, spacing: 12) {
            HStack {
                WorkspaceStepNumber(number: 3, isCurrent: true)
                Text("Separate checks (optional)").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Add example", systemImage: "plus") { draft.recipe.examples.append(.init()) }
                    .disabled(draft.recipe.examples.count >= 5)
            }
            Text("Add up to four new inputs to test the fix after Intents chooses it. Without one, a repair stays unverified.")
                .font(.callout).foregroundStyle(.secondary)
            ForEach(draft.recipe.examples.indices.dropFirst(), id: \.self) { i in
                HStack(alignment: .top, spacing: 10) {
                    TextField("Another input", text: row(i, \.input), axis: .vertical)
                        .accessibilityLabel("Verification input \(i)").lineLimit(1...5)
                        .padding(10).workspaceInset()
                    TextField("Expected answer", text: row(i, \.expected), axis: .vertical)
                        .accessibilityLabel("Verification answer \(i)").lineLimit(1...5)
                        .padding(10).workspaceInset().frame(maxWidth: 200)
                    Button("Use as original", systemImage: "arrow.up.arrow.down") { draft.promote(i) }
                        .labelStyle(.iconOnly).help("Swap with the original input")
                    Button("Remove example", systemImage: "minus.circle") {
                        if draft.recipe.examples.indices.contains(i) { draft.recipe.examples.remove(at: i) }
                    }.labelStyle(.iconOnly).help("Remove verification input \(i)")
                }.textFieldStyle(.plain)
            }
            Divider()
            Toggle("Shrink a failing edit", isOn: $draft.shrink)
            if draft.shrink {
                Text("Try reverting pieces of the edit. Keep a smaller version only if the same wrong answer appears twice. Up to 42 extra requests.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if validation?.maximumRequests != nil {
                Text("Ready? Choose Find a failure above to run the checks on this Mac.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }.padding(16).workspaceSurface()
    }

    @ViewBuilder private var status: some View {
        if let maximum = validation?.maximumRequests {
            Label("On device · Two tries per check · Up to \(maximum) requests", systemImage: "laptopcomputer")
                .foregroundStyle(.secondary)
        } else if let message = validation?.problem {
            Label(message, systemImage: "info.circle").foregroundStyle(.secondary)
        } else {
            Text("Checking the inputs…").foregroundStyle(.secondary)
        }
    }

    /// Allow multiple lines without forcing every field to be a large text area.
    private func field(_ title: String, hint: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            TextField(hint, text: text, axis: .vertical).textFieldStyle(.plain).lineLimit(2...7)
                .accessibilityLabel(title).padding(10).workspaceInset()
        }
    }

    /// A disappearing editor must not reach beyond a newly shortened array.
    private func row(_ index: Int, _ path: WritableKeyPath<BenchRecipe.Example, String>) -> Binding<String> {
        Binding {
            draft.recipe.examples.indices.contains(index) ? draft.recipe.examples[index][keyPath: path] : ""
        } set: { value in
            if draft.recipe.examples.indices.contains(index) { draft.recipe.examples[index][keyPath: path] = value }
        }
    }
}

/// Render literal user data without interpreting Markdown or links.
struct InputDiffText: View {
    let spans: [InputGrid.Span]
    let mask: Int
    let input: String

    /// Select the exact precomputed spans for an observed combination.
    init(grid: InputGrid, mask: Int) {
        spans = grid.spans
        self.mask = mask
        input = grid.inputs[mask]
    }

    /// A reduction can narrow a word-sized change to a single inserted character.
    init(reduction: DebugReduction, input: String) {
        spans = reduction.spans
        mask = 1
        self.input = input
    }

    private var diff: AttributedString {
        var result = AttributedString()
        for span in spans {
            if span.bit & mask == 0 {
                result += AttributedString(span.before)
            } else {
                var old = AttributedString(span.before)
                old.strikethroughStyle = .single
                old.foregroundColor = .secondary
                var new = AttributedString(span.after)
                new.backgroundColor = .accentColor.opacity(0.15)
                result += old + new
            }
        }
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Changes").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Copy exact input", systemImage: "doc.on.doc") {
                    copyInput(to: .general)
                }.buttonStyle(.borderless)
            }
            Text(diff).font(.body.monospaced()).textSelection(.disabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true).padding(12).workspaceInset()
                // Keep the spoken input separate from the attributed diff and its deletions.
                .accessibilityRepresentation {
                    Text(verbatim: input).textSelection(.disabled)
                }
        }
    }

    /// Copy the request text without deleted spans or display formatting.
    func copyInput(to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        pasteboard.setString(input, forType: .string)
    }
}
