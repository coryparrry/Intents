import SwiftUI
import UniformTypeIdentifiers

/// A short independent check of the two inputs from a completed debugger investigation.
struct MacCheckSheet: View {
    @Bindable var session: MacCheckSession
    let runningSuite: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingClear = false
    @State private var picking = false
    @State private var exporting = false
    @State private var file: BenchExport?
    private var check: MacCheck { session.check }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Compare Macs").font(.title2.weight(.semibold))
                Spacer()
                Button("Done") { dismiss() }.disabled(session.busy)
            }
            Text("Does this edit cause the same failure? Check the original input and the smallest miss twice, using \(check.requests) requests on each Mac.")
                .fixedSize(horizontal: false, vertical: true)
            PromptToolAction(.mac(check)).disabled(session.busy || runningSuite)
            controls
            if let issue = session.issue {
                Label(issue, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange).textSelection(.enabled)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    results
                    DisclosureGroup("Review the inputs and instructions") {
                        review
                    }
                    sharing
                }.padding(.trailing, 5)
            }
        }
        .padding(24).frame(minWidth: 650, idealWidth: 720, minHeight: 450, idealHeight: 580)
        .interactiveDismissDisabled(session.busy)
        .onDisappear { session.stop() }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.json]) { result in
            do { session.load(try result.get()) }
            catch where (error as NSError).code == NSUserCancelledError { return }
            catch { session.issue = error.localizedDescription }
        }
        .fileExporter(isPresented: $exporting, document: file, contentType: file?.type ?? .json,
                      defaultFilename: file?.filename) { result in
            if case .failure(let error) = result { session.issue = error.localizedDescription }
            file = nil
        }
    }

    @ViewBuilder private var controls: some View {
        if session.busy {
            HStack {
                if session.isImporting {
                    ProgressView("Reading result…").controlSize(.small)
                } else {
                    ProgressView(value: Double(session.completed), total: Double(check.requests))
                    Text("\(session.completed) / \(check.requests)").monospacedDigit()
                }
                Spacer()
                Button("Stop") { session.stop() }.keyboardShortcut(.cancelAction)
            }
        } else {
            let reason = BenchRunner.unavailableReason
            HStack {
                Button(session.local == nil ? "Check this Mac" : "Check again", systemImage: "play.fill") {
                    session.run()
                }
                .disabled(runningSuite || reason != nil)
                .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                .confirmationDialog("Replace this Mac’s result?", isPresented: $session.confirmingRerun,
                                    titleVisibility: .visible) {
                    Button("Replace and check again", role: .destructive) { session.run(replacingLocal: true) }
                        .disabled(runningSuite || reason != nil)
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("The new check will replace your local result, even if requests fail. Save your result first to keep a copy. Imported results stay in the table.")
                }
                if let local = session.local {
                    Button("Save my result…", systemImage: "square.and.arrow.up") {
                        do {
                            file = BenchExport(data: try local.json(), type: .json, filename: "result.json")
                            exporting = true
                        } catch { session.issue = error.localizedDescription }
                    }
                }
                Spacer()
                Button("Import result…", systemImage: "arrow.down.doc") { picking = true }
            }
            if let reason {
                Label(reason, systemImage: "info.circle").foregroundStyle(.secondary)
            } else if runningSuite {
                Text("Wait for the current suite to finish before checking this Mac.").foregroundStyle(.secondary)
            }
        }
    }

    private var results: some View {
        VStack(alignment: .leading, spacing: 12) {
            Grid(horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow {
                    Text("Source").gridColumnAlignment(.leading)
                    Text("Original").gridCellColumns(2)
                    if check.hasChange { Text("With change").gridCellColumns(2) }
                }.font(.headline)
                GridRow {
                    Text("System")
                    ForEach(check.reference.indices, id: \.self) { index in
                        Text(index.isMultiple(of: 2) ? "Control" : "Edited")
                            .frame(maxWidth: .infinity)
                    }
                }.foregroundStyle(.secondary)
                Divider()
                row("Reference", check.referenceSystem, check.reference)
                if let result = session.local { row("This Mac", result.system, result.verdicts) }
                ForEach(session.imported.indices, id: \.self) { index in
                    let result = session.imported[index]
                    row("Imported \(index + 1)", result.system, result.verdicts)
                }
            }
            Divider()
            Text("A pass on the control and the same miss on the edit reproduce the failure. “Same miss” requires both replies to match the recorded wrong answer exactly.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if !session.imported.isEmpty {
                Button("Clear imported results") { confirmingClear = true }
                    .buttonStyle(.link).disabled(session.busy)
                    .confirmationDialog("Clear all imported results?", isPresented: $confirmingClear,
                                        titleVisibility: .visible) {
                        Button("Clear imported results", role: .destructive) { session.clearImports() }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("This removes the imported rows from the table. Your local result and saved files are unchanged.")
                    }
            }
        }.padding(14).workspaceSurface()
    }

    /// Use text as well as color to distinguish a different miss from a reproduction.
    private func row(_ name: String, _ os: String, _ values: [MacCheck.Verdict]) -> some View {
        GridRow {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).fontWeight(.medium)
                Text(os).foregroundStyle(.secondary).font(.caption)
            }
            ForEach(values.indices, id: \.self) { index in
                let value = values[index]
                let color: Color = value == .passed ? .green : (value == .variable ? .orange : .red)
                Text(value.title).font(.callout.weight(.semibold))
                    .padding(.horizontal, 7).padding(.vertical, 4)
                    .background(color.opacity(0.14), in: .rect(cornerRadius: 6))
                    .accessibilityLabel("\(name), \(os), \(index < 2 ? "original" : "with change"), \(index.isMultiple(of: 2) ? "control" : "edited"), \(value.title)")
            }
        }
    }

    private var review: some View {
        let recipe = check.recipe
        return VStack(alignment: .leading, spacing: 8) {
            snippet("Control", recipe.a.render(recipe.examples[0].input))
            snippet("Edited", recipe.a.render(recipe.examples[1].input))
            snippet(recipe.check == .exact ? "Expected" : "Must contain", recipe.examples[0].expected)
            snippet("Recorded wrong reply", session.recordedReply.isEmpty ? "(empty)" : session.recordedReply)
            snippet("Original", recipe.a.instructions)
            if check.hasChange { snippet("With change", recipe.b.instructions) }
            Text("Temperature \(recipe.temperature.map { String($0) } ?? "default") · Up to \(recipe.maxTokens) response tokens")
                .font(.callout).foregroundStyle(.secondary)
        }.textSelection(.enabled).padding(.top, 8)
    }

    /// Keep exact strings copyable for reviewing the contents of the exported Swift script.
    private func snippet(_ name: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.caption).foregroundStyle(.secondary)
            Text(verbatim: text).font(.system(.callout, design: .monospaced))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var sharing: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Try it on another Mac").font(.headline)
                Spacer()
                Button("Save Check.swift…", systemImage: "swift") {
                    file = BenchExport(data: Data(check.swift.utf8), type: .swiftSource, filename: "Check.swift")
                    exporting = true
                }.disabled(session.busy)
            }
            Text("The script contains prompts and the expected answer. Review it before sharing or running it. Use Swift 6.2 or later on macOS 26 or later with Apple Intelligence enabled.")
            Text("swift Check.swift > result.json").font(.system(.body, design: .monospaced)).textSelection(.enabled)
            Text("Import result.json here. It reports the macOS version, check ID and verdicts. Results stay in this investigation until you start a new search.")
                .font(.callout).foregroundStyle(.secondary)
        }.fixedSize(horizontal: false, vertical: true)
    }
}
