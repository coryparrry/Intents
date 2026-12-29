import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The document actions stay above both the editor and the report, including on compact windows.
struct BenchView: View {
    @Bindable var store: EvaluationStore
    @Bindable var session: BenchSession
    let investigate: (BenchRecipe, BenchRecipe.Side) -> Void
    @State private var picking = false
    @State private var showingReplacement = false
    @State private var export: BenchExport?
    @State private var showingExport = false
    @State private var showingSettings = false
    @State private var confirmingUndo = false

    var body: some View {
        let validation = session.validation
        let unavailable = BenchRunner.unavailableReason
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                recipeMenu
                if session.report != nil, session.editing || !session.changed {
                    Button(session.editing ? "Results" : "Edit prompts",
                           systemImage: session.editing ? "chart.bar" : "pencil") {
                        session.editing.toggle()
                    }.disabled(session.busy)
                }
                exportMenu.disabled(session.busy || (session.editing && validation != nil))
                Spacer(minLength: 0)
                if session.busy {
                    Button("Stop", systemImage: "stop.fill") { session.stop() }
                } else if session.changed && !session.editing {
                    Button("Review edits", systemImage: "pencil") { session.editing = true }
                        .buttonStyle(.borderedProminent).controlSize(.large)
                } else {
                    Button("Run \(session.recipe.requestCount) requests", systemImage: "play.fill") {
                        session.run()
                    }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(validation != nil || unavailable != nil || store.isRunning)
                }
            }

            PromptToolAction(.compare(session.visibleRecipe)).disabled(session.busy || store.isRunning)
            if let issue = session.issue {
                HStack {
                    Label(issue, systemImage: "exclamationmark.triangle").textSelection(.enabled)
                    Spacer()
                    Button("Dismiss", systemImage: "xmark") { session.issue = nil }.labelStyle(.iconOnly)
                }.foregroundStyle(.orange)
            }
            if session.importing {
                ProgressView("Reading recipe…")
            } else if let message = (session.editing ? validation : nil) ?? unavailable {
                Label(message, systemImage: "info.circle").foregroundStyle(.secondary)
            }
            if session.changed {
                HStack {
                    Label("Edits haven’t run yet. Exports use the version shown.", systemImage: "clock")
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    Button("Undo edits") { confirmingUndo = true }
                        .confirmationDialog("Discard changes since this run?", isPresented: $confirmingUndo,
                                            titleVisibility: .visible) {
                            Button("Discard edits", role: .destructive) {
                                if let report = session.report { session.recipe = report.recipe }
                            }
                        }
                }.font(.callout)
            }

            if session.editing {
                BenchEditor(recipe: $session.recipe, showingSettings: $showingSettings)
                    .disabled(session.busy)
            } else if let report = session.report {
                BenchResults(report: report, running: session.running) { number in
                    prepare { try BenchExport(report: report, example: number) }
                }
                .disabled(session.importing)
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.json]) { result in
            do { session.load(try result.get()) }
            catch where (error as NSError).code == NSUserCancelledError { return }
            catch { session.issue = error.localizedDescription }
        }
        .fileExporter(isPresented: $showingExport, document: export, contentType: export?.type ?? .json,
                      defaultFilename: export?.filename) { result in
            if case .failure(let error) = result { session.issue = error.localizedDescription }
        }
        .onChange(of: session.pending, initial: true) { _, value in showingReplacement = value != nil }
        .confirmationDialog("Replace this comparison?", isPresented: $showingReplacement,
                            titleVisibility: .visible, presenting: session.pending) { value in
            Button("Replace comparison", role: .destructive) { session.replace(with: value) }
            Button("Cancel", role: .cancel) { session.pending = nil }
        } message: { _ in
            Text("Replacing this comparison clears its edits and replies. Your single prompt and saved suites stay intact.")
        }
        .onChange(of: showingReplacement) { if !showingReplacement { session.pending = nil } }
    }

    private var recipeMenu: some View {
        Menu("Recipes", systemImage: "books.vertical") {
            Button("New comparison", systemImage: "plus") { session.propose(BenchRecipe()) }
            Button("Open JSON…", systemImage: "folder") { picking = true }
            Divider()
            ForEach(BenchStarter.allCases, id: \.self) { starter in
                Button(starter.title, systemImage: starter.symbol) {
                    do { session.propose(try starter.load()) }
                    catch { session.issue = error.localizedDescription }
                }
            }
        }.fixedSize().disabled(session.busy)
    }

    private var exportMenu: some View {
        let project = store.selectedProjectID
        return Menu("Use in project", systemImage: "square.and.arrow.up") {
            Button("Save recipe as JSON…", systemImage: "curlybraces") {
                prepare { BenchExport(data: try session.visibleRecipe.json(), type: .json, filename: "prompts.json") }
            }
            ForEach(BenchRecipe.Side.allCases, id: \.self) { side in
                Section("Version \(side.rawValue)") {
                    Button("Debug inputs for \(side.rawValue)", systemImage: "ant") {
                        investigate(session.visibleRecipe, side)
                    }
                    Button("Create suite from \(side.rawValue)", systemImage: "checklist") {
                        do { try session.save(side, project: project, in: store) }
                        catch { session.issue = error.localizedDescription }
                    }.disabled(store.isRunning)
                    Button("Export Swift test for \(side.rawValue)…", systemImage: "swift") {
                        prepare {
                            let code = try session.visibleRecipe.swiftTest(side)
                            return BenchExport(data: Data(code.utf8), type: .swiftSource, filename: "Prompt\(side.rawValue)Tests.swift")
                        }
                    }.disabled(session.visibleRecipe.check == .review)
                }
            }
            if session.visibleRecipe.check == .review { Text("Swift tests require Exact or Contains.") }
        }
        .fixedSize()
        .help("Use the visible version. JSON and Swift include your inputs and answers.")
    }

    /// Freeze the file contents at click time so the export always matches the chosen version.
    private func prepare(_ document: () throws -> BenchExport) {
        do {
            export = try document()
            showingExport = true
        } catch { session.issue = error.localizedDescription }
    }
}

struct BenchExport: FileDocument {
    static let readableContentTypes: [UTType] = [.json, .swiftSource, .html]
    let data: Data
    let type: UTType
    let filename: String

    /// The exporter owns only the bytes requested by the user.
    init(data: Data, type: UTType, filename: String) {
        self.data = data
        self.type = type
        self.filename = filename
    }

    /// Export the chosen example from the displayed report, even when the draft has changed.
    init(report: BenchReport, example: Int) throws {
        let recipe = try report.reproduction(example: example)
        self.init(data: try recipe.json(), type: .json, filename: "example-\(example).json")
    }

    /// Imports use the bounded recipe reader instead.
    init(configuration: ReadConfiguration) throws { throw CocoaError(.fileReadUnsupportedScheme) }

    /// Supply a single regular file to the native save panel.
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

private extension BenchStarter {
    var title: String {
        switch self {
        case .routing: "Triage support tickets"
        case .corrections: "Follow the last correction"
        case .privacy: "Remove personal details"
        case .extraction: "Extract order numbers"
        case .rewriting: "Rewrite release notes"
        case .refunds: "Extract a refund amount"
        }
    }

    var symbol: String {
        switch self {
        case .routing: "tray.full"
        case .corrections: "arrow.uturn.left"
        case .privacy: "person.badge.shield.checkmark"
        case .extraction: "number"
        case .rewriting: "text.quote"
        case .refunds: "receipt"
        }
    }
}
