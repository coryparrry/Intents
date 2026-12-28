import SwiftUI

/// Two prompt versions share one set of inputs. Editing a row changes both versions together.
struct BenchEditor: View {
    @Binding var recipe: BenchRecipe
    @Binding var showingSettings: Bool
    @State private var preview: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                TextField("Name this comparison", text: $recipe.name)
                    .textFieldStyle(.plain).font(.title2.bold()).accessibilityLabel("Recipe name")
                Label("On device", systemImage: "laptopcomputer").foregroundStyle(.secondary).fixedSize()
                Toggle("Settings", systemImage: "slider.horizontal.3", isOn: $showingSettings)
                    .toggleStyle(.button).labelStyle(.iconOnly).help("Generation settings")
            }
            Text("A and B use the same examples below. Change the instructions in one version, then compare their replies.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if showingSettings {
                options
            } else if recipe.temperature != nil || recipe.maxTokens != 256 {
                Text("Temperature \(recipe.temperature.map { $0.formatted() } ?? "default") · \(recipe.maxTokens) tokens")
                    .font(.callout).foregroundStyle(.secondary)
            }
            HStack(alignment: .top, spacing: 12) {
                variant(.a, value: $recipe.a)
                variant(.b, value: $recipe.b)
            }
            HStack {
                Text("Use {{input}} once in each prompt.").foregroundStyle(.secondary)
                Button("Preview", systemImage: "eye") { preview = preview == nil ? 0 : nil }
                    .buttonStyle(.borderless).disabled((try? recipe.validate()) == nil).tutorialTarget(.preview)
                Spacer()
                Button("Swap A and B", systemImage: "arrow.left.arrow.right") {
                    (recipe.a, recipe.b) = (recipe.b, recipe.a)
                }.buttonStyle(.borderless)
            }.font(.callout)
            if let index = preview, recipe.examples.indices.contains(index), (try? recipe.validate()) != nil {
                previewRow(index)
            }
        }
        .padding(16).workspaceSurface()

        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Text("Examples").font(.headline)
                Picker("Check", selection: $recipe.check) {
                    Text("Exact").tag(BenchRecipe.Check.exact)
                    Text("Contains").tag(BenchRecipe.Check.contains)
                    Text("Review").tag(BenchRecipe.Check.review)
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
                Spacer()
                Stepper("Repeat \(recipe.repetitions)×", value: $recipe.repetitions, in: 1...5)
                    .fixedSize().monospacedDigit()
            }
            ForEach(recipe.examples.indices, id: \.self) { index in
                exampleRow(index)
            }
            HStack {
                Button("Add example", systemImage: "plus") { recipe.examples.append(.init()) }
                    .disabled(recipe.examples.count >= BenchRecipe.maximumExamples)
                Spacer()
                Text(checkHint).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
            }
        }
        .padding(16).workspaceSurface()
        Label("Unsaved on this Mac. Save a recipe to reopen it or share the inputs.", systemImage: "lock")
            .font(.callout).foregroundStyle(.secondary)
    }

    private var checkHint: String {
        switch recipe.check {
        case .exact: "Match the whole reply, trimming outer whitespace."
        case .contains: "Find the answer, ignoring case and accents."
        case .review: "Compare replies without a pass or fail."
        }
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Toggle("Temperature", isOn: Binding(
                    get: { recipe.temperature != nil }, set: { recipe.temperature = $0 ? 0.7 : nil }
                ))
                Slider(value: Binding(get: { recipe.temperature ?? 0.7 }, set: { recipe.temperature = $0 }),
                       in: 0...1, step: 0.05).disabled(recipe.temperature == nil).accessibilityLabel("Temperature")
                Text(recipe.temperature.map { $0.formatted() } ?? "Default").frame(width: 58).monospacedDigit()
            }
            Stepper("Response limit · \(recipe.maxTokens) tokens", value: $recipe.maxTokens, in: 128...4096, step: 128)
        }.padding(12).workspaceInset()
    }

    /// Both columns expose the same controls regardless of generation order.
    private func variant(_ side: BenchRecipe.Side, value: Binding<BenchRecipe.Variant>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            BenchSideLabel(side: side)
            TextField("Instructions (optional)", text: value.instructions, axis: .vertical)
                .lineLimit(3...7).accessibilityLabel("Instructions \(side.rawValue)")
            Divider()
            TextField("Prompt with {{input}}", text: value.prompt, axis: .vertical)
                .font(.body.monospaced()).lineLimit(1...6).accessibilityLabel("Prompt \(side.rawValue)")
        }.textFieldStyle(.plain).padding(12).frame(maxWidth: .infinity, alignment: .leading).workspaceInset()
    }

    /// Reveal exactly which text each template will produce before running it.
    private func previewRow(_ index: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Preview input", selection: Binding(get: { index }, set: { preview = $0 })) {
                ForEach(recipe.examples.indices, id: \.self) { row in Text("Example \(row + 1)").tag(row) }
            }.fixedSize()
            HStack(alignment: .top, spacing: 12) {
                ForEach(BenchRecipe.Side.allCases, id: \.self) { side in
                    VStack(alignment: .leading, spacing: 6) {
                        let variant = recipe.variant(side)
                        let prompt = variant.render(recipe.examples[index].input)
                        Text(verbatim: prompt).textSelection(.enabled)
                        PlaygroundBudget(instructions: variant.instructions, prompt: prompt, limit: recipe.maxTokens)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }.padding(12).workspaceInset()
    }

    /// Use bounds-checked bindings so removed text fields cannot index past a shortened array.
    private func exampleRow(_ index: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(index + 1)").font(.callout.monospacedDigit()).foregroundStyle(.secondary).frame(width: 18)
            TextField("Input", text: field(index, \.input), axis: .vertical)
                .lineLimit(1...5).accessibilityLabel("Input \(index + 1)")
            let label = recipe.check == .review ? "Reference (optional)" : "Expected answer"
            TextField(label, text: field(index, \.expected), axis: .vertical)
                .lineLimit(1...5).frame(minWidth: 130, idealWidth: 170, maxWidth: 220)
                .accessibilityLabel("\(label) \(index + 1)")
            Button("Remove example \(index + 1)", systemImage: "minus.circle") {
                recipe.examples.remove(at: index)
                preview = nil
            }.buttonStyle(.borderless).labelStyle(.iconOnly).disabled(recipe.examples.count == 1)
        }.textFieldStyle(.roundedBorder)
    }

    /// Read and write only a row that is still present after an import or deletion.
    private func field(_ index: Int, _ key: WritableKeyPath<BenchRecipe.Example, String>) -> Binding<String> {
        Binding(get: { recipe.examples.indices.contains(index) ? recipe.examples[index][keyPath: key] : "" },
                set: { if recipe.examples.indices.contains(index) { recipe.examples[index][keyPath: key] = $0 } })
    }
}

struct BenchSideLabel: View {
    let side: BenchRecipe.Side

    var body: some View {
        HStack(spacing: 7) {
            Text(side.rawValue).font(.subheadline.bold()).frame(width: 23, height: 23)
                .background((side == .a ? Color.blue : .teal).opacity(0.16), in: .rect(cornerRadius: 6))
            Text(side == .a ? "Original" : "Candidate").font(.headline)
        }
    }
}
