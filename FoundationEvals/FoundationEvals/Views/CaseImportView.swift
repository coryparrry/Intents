import SwiftUI
import UniformTypeIdentifiers

struct CaseImportView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var store: EvaluationStore
    @State private var isChoosingFile = false
    @State private var filename = ""
    @State private var fileSelection = CaseImportFileSelection()
    @State private var format = EvaluationCaseImportFormat.csv
    @State private var columns: [String] = []
    @State private var nameColumn: String?
    @State private var promptColumn = ""
    @State private var expectedColumn: String?
    @State private var errorMessage: String?
    @State private var acceptsPartialImport = false

    /// Explain the same expected-answer requirement that applies when saving the suite.
    static func instructions(for mode: ScoringMode) -> String {
        let requirement = mode.needsExpected
            ? "Each row needs a prompt and an expected answer for \(mode.title) scoring."
            : "Only the prompt is required."
        return "Choose a CSV with column headings or a JSONL file with one object per line. " + requirement
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Import cases").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                    Text("Map UTF-8 CSV or JSONL columns before changing the suite.")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Choose File…") {
                    isChoosingFile = true
                }
            }
            .padding(24)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if fileSelection.data != nil {
                        LabeledContent("File", value: filename)
                        Picker("Format", selection: $format) {
                            Text("CSV").tag(EvaluationCaseImportFormat.csv)
                            Text("JSON Lines").tag(EvaluationCaseImportFormat.jsonLines)
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: format) { _, _ in prepareColumns() }

                        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                            GridRow { Text("Name"); optionalColumnPicker(selection: $nameColumn) }
                            GridRow { Text("Prompt"); requiredColumnPicker(selection: $promptColumn) }
                            GridRow { Text("Expected"); optionalColumnPicker(selection: $expectedColumn) }
                        }
                        .onChange(of: nameColumn) { _, _ in updatePreview() }
                        .onChange(of: promptColumn) { _, _ in updatePreview() }
                        .onChange(of: expectedColumn) { _, _ in updatePreview() }

                        if let preview = fileSelection.preview {
                            Text("\(preview.totalValidRowCount) valid source rows · \(importCount) fit · \(omittedCount) omitted")
                                .font(.callout).accessibilityIdentifier("Import coverage")
                            if omittedCount > 0 {
                                WorkspaceNotice(.warning, message: "Only the first \(importCount) valid rows fit in this suite. \(omittedCount) rows will not be imported. Reimporting this file repeats its first rows; use a file containing only the remaining rows to continue.")
                                Toggle("Import only the first \(importCount) rows", isOn: $acceptsPartialImport)
                                    .disabled(importCount == 0)
                                Button("Use a new blank suite for this file", action: createImportSuite)
                                    .buttonStyle(.bordered)
                                Text("The file and mappings stay open. A new blank suite has room for up to 100 cases at its default repetition count.")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            if preview.rows.isEmpty {
                                WorkspaceEmptyState(symbol: "tablecells", title: "No importable rows", detail: "Check the column mapping and the issues below.")
                            } else {
                                PromptToolAction(.prompts(preview.rows.map { row in
                                    ToolPrompt(row.name, row.prompt, instructions: store.draftSuite.instructions,
                                        expected: store.draftSuite.scoringMode == .exactMatch ? row.expected : "",
                                        model: store.draftSuite.modelConfiguration)
                                }))
                                Table(preview.rows) {
                                    TableColumn("Line") { Text($0.sourceLine.formatted()) }.width(45)
                                    TableColumn("Name", value: \.name)
                                    TableColumn("Prompt", value: \.prompt)
                                    TableColumn("Expected", value: \.expected)
                                }
                                .frame(height: 190)
                            }
                            ForEach(preview.issues) { issue in
                                WorkspaceNotice(.warning, message: issue.line.map { "Line \($0): \(issue.message)" } ?? issue.message)
                            }
                        }
                    } else {
                        WorkspaceEmptyState(symbol: "tablecells", title: "Choose a case file",
                                            detail: Self.instructions(for: store.draftSuite.scoringMode))
                            .workspaceSurface()
                    }

                    if let errorMessage {
                        WorkspaceNotice(.failure, message: errorMessage)
                    }

                }
                .padding(24)
            }
            .background(WorkspaceStyle.canvas)
            .accessibilityIdentifier("Case import preview")
            Divider()
            HStack {
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Text("Add to \(store.draftSuite.name)").lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Import \(importCount) \(importCount == 1 ? "Case" : "Cases")") { importCases() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(fileSelection.preview?.canImport != true || importCount == 0 || (omittedCount > 0 && !acceptsPartialImport))
            }
            .padding(.horizontal, 24).padding(.vertical, 16)
        }
        .frame(width: 760, height: 620)
        .onChange(of: store.remainingCaseImportCapacity) { _, _ in acceptsPartialImport = false }
        .fileImporter(
            isPresented: $isChoosingFile,
            allowedContentTypes: [.commaSeparatedText, .json, .plainText],
            allowsMultipleSelection: false
        ) { result in
            do {
                guard let url = try CaseImportFileSelection.replacement(from: result) else { return }
                clearSelection()
                let granted = url.startAccessingSecurityScopedResource()
                defer { if granted { url.stopAccessingSecurityScopedResource() } }
                try fileSelection.load(at: url, maximumBytes: EvaluationStore.maximumTextFileBytes)
                filename = url.lastPathComponent
                format = url.pathExtension.lowercased() == "csv" ? .csv : .jsonLines
                prepareColumns()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    /// Discards the selected file, column mappings, and any import error so another file can be chosen.
    private func clearSelection() {
        fileSelection.clear()
        filename = ""
        columns = []
        nameColumn = nil
        promptColumn = ""
        expectedColumn = nil
        errorMessage = nil
        acceptsPartialImport = false
    }

    /// Builds a column picker that writes either a selected column or an unmapped value to the supplied binding.
    private func optionalColumnPicker(selection: Binding<String?>) -> some View {
        Picker("Column", selection: selection) {
            Text("Not mapped").tag(String?.none)
            ForEach(columns, id: \.self) { Text($0).tag(Optional($0)) }
        }
        .labelsHidden()
        .frame(width: 240)
    }

    /// Builds a column picker that writes a required source column to the supplied binding.
    private func requiredColumnPicker(selection: Binding<String>) -> some View {
        Picker("Column", selection: selection) {
            ForEach(columns, id: \.self) { Text($0).tag($0) }
        }
        .labelsHidden()
        .frame(width: 240)
    }

    /// Reads source columns, chooses conventional prompt/name/expected mappings, and refreshes the preview.
    /// Parsing failures discard the preview and surface an error in the sheet.
    private func prepareColumns() {
        guard let data = fileSelection.data else { return }
        do {
            columns = try EvaluationCaseImporter.columns(in: data, format: format)
            promptColumn = columns.first(where: { $0.localizedCaseInsensitiveCompare("prompt") == .orderedSame })
                ?? columns.first ?? ""
            nameColumn = columns.first(where: { $0.localizedCaseInsensitiveCompare("name") == .orderedSame })
            expectedColumn = columns.first(where: { $0.localizedCaseInsensitiveCompare("expected") == .orderedSame })
            updatePreview()
        } catch {
            fileSelection.preview = nil
            errorMessage = error.localizedDescription
        }
    }

    /// Rebuilds the preview from the current file, format, and mappings, clearing the previous error on success.
    /// Invalid mappings or data discard the preview and expose the parsing error.
    private func updatePreview() {
        acceptsPartialImport = false
        guard let data = fileSelection.data, !promptColumn.isEmpty else { return }
        do {
            fileSelection.preview = try EvaluationCaseImporter.preview(
                data: data,
                format: format,
                mapping: .init(nameColumn: nameColumn, promptColumn: promptColumn, expectedColumn: expectedColumn)
            )
            errorMessage = nil
        } catch {
            fileSelection.preview = nil
            errorMessage = error.localizedDescription
        }
    }

    private var importCount: Int {
        min(fileSelection.preview?.totalValidRowCount ?? 0, store.remainingCaseImportCapacity)
    }

    private var omittedCount: Int {
        max(0, (fileSelection.preview?.totalValidRowCount ?? 0) - importCount)
    }

    /// Creates an empty destination while retaining the importer's navigation branch, file and mapping.
    /// Failed creation keeps the current preview and exposes the error for retry.
    private func createImportSuite() {
        let previousSelection = store.selection
        defer { store.selection = previousSelection }
        do {
            let name = URL(filePath: filename).deletingPathExtension().lastPathComponent
            _ = try store.createSuite(name: name.isEmpty ? "Imported cases" : name)
            acceptsPartialImport = false
            errorMessage = nil
        } catch { errorMessage = error.localizedDescription }
    }

    /// Parses cases within the remaining workspace capacity and appends them to the store.
    /// The import sheet closes only after success; failures remain visible for correction.
    private func importCases() {
        guard let data = fileSelection.data else { return }
        guard omittedCount == 0 || acceptsPartialImport else { return }
        do {
            let remaining = store.remainingCaseImportCapacity
            guard remaining > 0 else { throw EvaluationCaseImportError.tooManyRows(maximum: 0) }
            let imported = try EvaluationCaseImporter.cases(
                data: data,
                format: format,
                mapping: .init(nameColumn: nameColumn, promptColumn: promptColumn, expectedColumn: expectedColumn),
                maximumCases: remaining
            )
            try store.appendImportedCases(imported)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct CaseImportFileSelection {
    var data: Data?
    var preview: EvaluationCaseImportPreview?

    /// Cancellation leaves the original bytes, mappings and partial-import consent together.
    static func replacement(from result: Result<[URL], Error>) throws -> URL? {
        do { return try result.get().first }
        catch CocoaError.userCancelled { return nil }
        catch is CancellationError { return nil }
    }

    /// Releases the selected file bytes and the preview derived from them.
    mutating func clear() {
        data = nil
        preview = nil
    }

    /// Clears the previous selection before reading a size-limited import file, leaving no stale preview if reading fails.
    mutating func load(at url: URL, maximumBytes: Int) throws {
        clear()
        data = try EvaluationAttachmentStorage.readCaseImportFile(at: url, maximumBytes: maximumBytes)
    }
}
