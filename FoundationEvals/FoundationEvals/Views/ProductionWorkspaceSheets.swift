import SwiftUI

/// Shows the dataset provenance and partition details without crowding the dataset list.
struct ProductionDatasetDetailsSheet: View {
    let dataset: ProductionDataset
    var model: ProductionWorkspaceStore?
    @Environment(\.dismiss) private var dismiss
    /// Presents partition counts in a predictable order for both sighted and VoiceOver users.
    private var partitionSummary: String {
        dataset.partitionCounts.map { "\($0.value) \($0.key)" }.sorted().joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(dataset.name).font(.title2.weight(.semibold))
            if let model { DatasetPromptTools(model: model, dataset: dataset) }
            Form {
                LabeledContent("Version", value: dataset.version)
                    .accessibilityElement(children: .combine).accessibilityLabel("Version").accessibilityValue(dataset.version)
                LabeledContent("Sampling", value: dataset.sampling.rawValue.capitalized)
                    .accessibilityElement(children: .combine).accessibilityLabel("Sampling").accessibilityValue(dataset.sampling.rawValue.capitalized)
                LabeledContent("Partitions", value: partitionSummary)
                    .accessibilityElement(children: .combine).accessibilityLabel("Partitions").accessibilityValue(partitionSummary)
                LabeledContent("Revision") {
                    Text(dataset.revision).font(.caption.monospaced()).textSelection(.enabled)
                }
                .accessibilityElement(children: .combine).accessibilityLabel("Revision").accessibilityValue(dataset.revision)
            }.formStyle(.grouped)
            HStack { Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.defaultAction) }
        }
        .padding(24).frame(width: 560, height: 370)
    }
}

struct ProductionImportSheet: View {
    let model: ProductionWorkspaceStore
    let file: URL
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var version = "v1"
    @State private var sampling: ProductionSampling = .curated
    @State private var production = false
    @State private var confirmed = false
    @State private var preview: [ProductionExample] = []
    @State private var previewError: String?
    @State private var isImporting = false
    @State private var importError: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Import examples").font(.title2.weight(.semibold))
            Text(file.lastPathComponent).font(.callout).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 6) {
                Text("Preview · first \(preview.count) examples").font(.subheadline.weight(.medium))
                if let previewError { Text(previewError).font(.callout).foregroundStyle(.red) }
                if !preview.isEmpty {
                    ProductionPromptAction(examples: preview, context: .preview)
                }
                ForEach(preview) { example in
                    Text("\(example.id) · \(example.partition.rawValue) · \(example.prompt.prefix(120))").font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                Text("All remaining rows are validated when importing.").font(.caption).foregroundStyle(.secondary)
            }.padding(14).workspaceSurface()
            Form {
                TextField("Dataset name", text: $name)
                    .accessibilityLabel("Dataset name")
                    .accessibilityIdentifier("Dataset import name")
                TextField("Version", text: $version)
                    .accessibilityLabel("Version")
                    .accessibilityIdentifier("Dataset import version")
                Picker("Sampling", selection: $sampling) { ForEach(ProductionSampling.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) } }
                    .accessibilityLabel("Sampling")
                Toggle("Contains production data", isOn: $production)
                    .accessibilityLabel("Contains production data")
                    .accessibilityIdentifier("Dataset production data")
                if production {
                    Text("Remove personal information, credentials and sensitive content before import. Nothing is captured or uploaded automatically.").font(.callout).foregroundStyle(.secondary)
                    Toggle("I have reviewed and redacted this file", isOn: $confirmed)
                        .accessibilityLabel("I have reviewed and redacted this file")
                        .accessibilityIdentifier("Dataset redaction confirmation")
                }
            }.formStyle(.grouped).disabled(isImporting)
            if let importError {
                Text(importError).font(.callout).foregroundStyle(.red)
                    .accessibilityIdentifier("Dataset import error")
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.disabled(isImporting)
                Button(isImporting ? "Importing…" : "Import", action: submitImport)
                    .buttonStyle(.borderedProminent)
                    .disabled(isImporting || preview.isEmpty || previewError != nil
                        || name.trimmingCharacters(in: .whitespaces).isEmpty || version.isEmpty || production && !confirmed)
            }
        }.padding(24).frame(width: 540)
        .interactiveDismissDisabled(isImporting)
        .task {
            name = file.deletingPathExtension().lastPathComponent
            do { preview = try await Task.detached { try ProductionStorage.previewExamples(from: file) }.value }
            catch { previewError = error.localizedDescription }
        }
    }

    /// Retains the selected file and its metadata until full validation and storage succeed.
    private func submitImport() {
        guard !isImporting else { return }
        isImporting = true
        importError = nil
        let task = model.importDataset(file: file, name: name, version: version, sampling: sampling,
                                       productionData: production, confirmed: confirmed, failed: { error in
            isImporting = false
            confirmed = false
            importError = error.localizedDescription
        }, completed: { dismiss() })
        if task == nil {
            isImporting = false
            importError = "Batch storage is unavailable."
        }
    }
}

struct ProductionJobSheet: View {
    let model: ProductionWorkspaceStore
    let store: EvaluationStore
    var initialDatasetRevision: String? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var dataset = ""
    @State private var repetitions = 1
    @State private var passRate = 100.0
    @State private var timeout = 120.0
    @State private var budget = 24.0
    @State private var baseline: UUID?
    @State private var locale = ""
    @State private var os = ""
    @State private var secondLocale = ""
    @State private var cohortKey = ""
    @State private var cohortValue = ""
    @State private var cohortPassRate = 100.0
    @State private var showsAdvanced = false
    @State private var isCreating = false
    @State private var error: String?
    /// Mirrors the stored batch limits so invalid hidden values cannot dismiss the sheet.
    private var validTimeout: Bool { timeout.isFinite && (0.1...3_600).contains(timeout) }
    /// Validates the hours field against the stored one-second to thirty-day limit.
    private var validBudget: Bool { budget.isFinite && (1...2_592_000).contains(budget * 3_600) }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("New batch").font(.title2.weight(.semibold))
            Text("Model, instructions, tools and scoring from \(store.draftSuite.name)").font(.headline).lineLimit(2)
            Text("Choose the examples below. Creating a batch saves these settings. Start it separately in Jobs.")
                .font(.callout).foregroundStyle(.secondary)
            Form {
                Section("Batch") {
                    TextField("Name", text: $name)
                        .accessibilityLabel("Name")
                        .accessibilityIdentifier("Batch name")
                    Picker("Dataset", selection: $dataset) { ForEach(model.datasets) { Text("\($0.name) · \($0.version) · \($0.count)").tag($0.revision) } }
                        .accessibilityLabel("Dataset")
                        .accessibilityIdentifier("Batch dataset")
                    if let choice = model.datasets.first(where: { $0.revision == dataset }) {
                        DatasetPromptTools(model: model, dataset: choice, context: .native(store.draftSuite))
                    }
                    Stepper("\(repetitions) \(repetitions == 1 ? "trial" : "trials") per example and target", value: $repetitions, in: 1...20)
                    TextField("Minimum pass rate (%)", value: $passRate, format: .number)
                        .accessibilityLabel("Minimum pass rate (%)")
                        .accessibilityIdentifier("Batch minimum pass rate")
                }
                Section {
                    Button { showsAdvanced.toggle() } label: {
                        Label("Advanced options", systemImage: showsAdvanced ? "chevron.down" : "chevron.right")
                            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("Batch advanced options")
                    .accessibilityValue(showsAdvanced ? "Expanded" : "Collapsed")
                }
                if showsAdvanced {
                    Section("Limits and baseline") {
                        TextField("Request timeout (seconds)", value: $timeout, format: .number)
                            .accessibilityLabel("Request timeout (seconds)")
                            .accessibilityIdentifier("Batch request timeout")
                        TextField("Job time budget (hours)", value: $budget, format: .number)
                            .accessibilityLabel("Job time budget (hours)")
                            .accessibilityIdentifier("Batch time budget")
                        Picker("Baseline", selection: $baseline) {
                            Text("None").tag(Optional<UUID>.none)
                            ForEach(model.jobs.filter { $0.datasetRevision == dataset && $0.configuration.repetitions == repetitions }) { Text($0.name).tag(Optional($0.id)) }
                        }
                        .accessibilityLabel("Baseline")
                    }
                    Section("Apple device matrix") {
                        Text("Leave filters empty to accept any eligible worker. OS and locale filters must exactly match a registered worker. Additional devices need their own trusted worker.").font(.caption).foregroundStyle(.secondary)
                        TextField("OS filter (optional)", text: $os)
                            .accessibilityLabel("OS filter (optional)")
                            .accessibilityIdentifier("Batch OS filter")
                        TextField("Locale filter (optional)", text: $locale)
                            .accessibilityLabel("Locale filter (optional)")
                        TextField("Second locale (optional)", text: $secondLocale)
                            .accessibilityLabel("Second locale (optional)")
                    }
                    Section("Required cohort") {
                        TextField("Metadata key (optional)", text: $cohortKey)
                            .accessibilityLabel("Metadata key (optional)")
                        TextField("Metadata value", text: $cohortValue)
                            .accessibilityLabel("Metadata value")
                        TextField("Cohort minimum pass rate (%)", value: $cohortPassRate, format: .number)
                            .accessibilityLabel("Cohort minimum pass rate (%)")
                            .accessibilityIdentifier("Batch cohort minimum pass rate")
                    }
                }
            }.formStyle(.grouped).textFieldStyle(.roundedBorder).disabled(isCreating)
            if !(0...100).contains(cohortPassRate) {
                Text("The cohort minimum pass rate must be between 0 and 100. Open Advanced options to change it.")
                    .font(.callout).foregroundStyle(.red)
            }
            if !validTimeout {
                Text("Request timeout must be between 0.1 and 3,600 seconds. Open Advanced options to change it.")
                    .font(.callout).foregroundStyle(.red)
            }
            if !validBudget {
                Text("Job time budget must be between 1 second and 720 hours. Open Advanced options to change it.")
                    .font(.callout).foregroundStyle(.red)
            }
            if let error {
                Text(error).font(.callout).foregroundStyle(.red)
                    .accessibilityIdentifier("Batch creation error")
            }
            HStack {
                if let data = model.datasets.first(where: { $0.revision == dataset }) {
                    Text("\(data.count * repetitions * (secondLocale.isEmpty ? 1 : 2)) planned responses").monospacedDigit()
                }
                Spacer()
                Button("Cancel") { dismiss() }.disabled(isCreating)
                Button(isCreating ? "Creating batch…" : "Create batch", action: createBatch)
                    .buttonStyle(.borderedProminent)
                    .disabled(isCreating || name.isEmpty || dataset.isEmpty || !(0...100).contains(passRate)
                        || !(0...100).contains(cohortPassRate) || !validTimeout || !validBudget)
            }
        }.padding(24).frame(width: 600, height: showsAdvanced ? 680 : 520)
        .interactiveDismissDisabled(isCreating)
        .onAppear {
            dataset = model.datasets.first(where: { $0.revision == initialDatasetRevision })?.revision
                ?? model.datasets.first?.revision ?? ""
            name = store.draftSuite.name + " · batch"
        }
    }

    /// Keeps the form and entered values available until storage accepts the batch or returns a validation error.
    private func createBatch() {
        guard !isCreating else { return }
        isCreating = true
        error = nil
        var targets = [ProductionTarget(operatingSystem: os.isEmpty ? nil : os, locale: locale.isEmpty ? nil : locale)]
        if !secondLocale.isEmpty {
            targets.append(.init(operatingSystem: os.isEmpty ? nil : os, locale: secondLocale))
        }
        do {
            try model.createJob(store: store, dataset: dataset, name: name, repetitions: repetitions,
                                passRate: passRate, timeout: timeout, budgetHours: budget, baseline: baseline,
                                targets: targets, requiredCohortKey: cohortKey, requiredCohortValue: cohortValue,
                                cohortPassRate: cohortPassRate) { result in
                isCreating = false
                switch result {
                case .success: dismiss()
                case .failure(let failure): error = failure.localizedDescription
                }
            }
        } catch {
            isCreating = false
            self.error = error.localizedDescription
        }
    }
}

/// Imports and result details share the same text-only boundary and native failure explanation.
struct ProductionPromptAction: View {
    let examples: [ProductionExample]
    let context: ProductionPromptContext

    var body: some View {
        let rows = examples.compactMap { context.prompt(for: $0) }
        if rows.count == examples.count {
            PromptToolAction(.prompts(rows))
            if let notice = context.notice, examples.contains(where: { $0.input != nil }) {
                Text(notice).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        } else {
            Text(context.failure).font(.callout).foregroundStyle(.secondary)
        }
    }
}

/// Read just one explicitly chosen example, off the main actor, without touching the job or its results.
struct DatasetPromptTools: View {
    let model: ProductionWorkspaceStore
    let dataset: ProductionDataset
    var jobID: UUID?
    var context: ProductionPromptContext = .preview
    @State private var position = 1
    @State private var loading: Task<Void, Never>?
    @State private var error: String?
    @State private var flow: PromptToolWorkflow?

    var body: some View {
        if dataset.count > 0 {
            HStack {
                Button("Prompt tools", systemImage: "wrench.and.screwdriver") { fetch() }
                    .disabled(loading != nil || position < 1 || position > dataset.count)
                Text("Example")
                TextField("Number", value: $position, format: .number)
                    .frame(width: 64).disabled(loading != nil)
                Text("of \(dataset.count)").foregroundStyle(.secondary)
                if loading != nil { ProgressView().controlSize(.small) }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .onChange(of: dataset.revision) { reset() }
            .onDisappear { reset() }
            .sheet(item: $flow) { PromptToolSheet(flow: $0, inputNotice: context.notice) }
        }
    }

    /// Prevent a late disk read from opening the previous dataset's prompt.
    private func reset() {
        loading?.cancel()
        loading = nil
        flow?.stop()
        flow = nil
        position = 1
        error = nil
    }

    /// Use the same verified dataset reader as the production results inspector.
    private func fetch() {
        guard let storage = model.storage else { error = "Storage unavailable."; return }
        let revision = dataset.revision
        let index = position - 1
        error = nil
        loading = Task {
            defer { if !Task.isCancelled { loading = nil } }
            do {
                let row = try await Task.detached(priority: .utility) {
                    try ProductionDatasetReader(storage: storage, revision: revision).example(at: index)
                }.value
                guard !Task.isCancelled, jobID == nil || jobID == model.selectedJobID else { return }
                guard let prompt = context.prompt(for: row) else {
                    error = context.failure
                    return
                }
                flow = PromptToolWorkflow(.prompts([prompt]))
            } catch {
                guard !Task.isCancelled, jobID == nil || jobID == model.selectedJobID else { return }
                self.error = "Could not read this example."
            }
        }
    }
}
