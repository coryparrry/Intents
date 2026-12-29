import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The recorded investigation and live results share one inspector. Only a deliberate Run calls the model.
struct InputDebuggerView: View {
    @Bindable var session: DebuggerSession
    let runningSuite: Bool
    let compare: (BenchRecipe) -> Void
    @State private var confirming = false
    @State private var picking = false
    @State private var exporting = false
    @State private var file: BenchExport?
    @State private var copied = false
    @State private var preview: DebuggerPreview?
    @State private var comparison: MacCheckSession?

    var body: some View {
        let unavailable = BenchRunner.unavailableReason
        let validation = preview?.draft == session.draft ? preview : nil
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Menu("Start", systemImage: "plus") {
                    Button("My prompt", systemImage: "text.cursor") { session.propose(.draft(.empty)) }
                    Button("Two inputs", systemImage: "arrow.left.arrow.right") {
                        var value = DebuggerDraft.empty
                        value.changes = .pair
                        session.propose(.draft(value))
                    }
                    Button("Open reproduction JSON…", systemImage: "folder") { picking = true }
                    Divider()
                    Button("Recorded refund example", systemImage: "play.rectangle") { session.propose(.example) }
                }.fixedSize().disabled(session.busy).tutorialTarget(.startDebug)
                if session.report != nil {
                    Button(session.editing ? "Show results" : "Edit inputs",
                           systemImage: session.editing ? "chart.bar" : "pencil") {
                        session.editing.toggle()
                    }.disabled(session.busy)
                }
                if !session.editing, let report = session.report, report.phase == .finished {
                    actions(report)
                } else if session.editing {
                    Menu("Swift test", systemImage: "swift") {
                        discoveryActions { try session.draft.plan() }
                    }
                    .disabled(session.busy || validation?.maximumRequests == nil)
                    .fixedSize()
                }
                Spacer(minLength: 4)
                if session.busy {
                    Button("Stop", systemImage: "stop.fill") { session.stop() }
                        .keyboardShortcut(.cancelAction)
                } else if session.changed && !session.editing {
                    Button("Review edits") { session.editing = true }.buttonStyle(.borderedProminent)
                } else {
                    Button(session.recorded && !session.editing ? "Run on this Mac" : "Find a failure",
                           systemImage: "play.fill") { session.run() }
                        .buttonStyle(.borderedProminent).controlSize(.large)
                        .keyboardShortcut(.return, modifiers: .command)
                        .disabled(runningSuite || unavailable != nil || validation?.maximumRequests == nil)
                }
            }
            PromptToolAction(.debug(session.toolDraft)).disabled(session.busy || runningSuite)
            if let issue = session.issue {
                HStack {
                    Label(issue, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).textSelection(.enabled)
                    Spacer()
                    Button("Dismiss", systemImage: "xmark") { session.issue = nil }.labelStyle(.iconOnly)
                }
            } else if let unavailable, !session.busy {
                Label(unavailable, systemImage: "info.circle").foregroundStyle(.secondary)
            }
            if session.importing {
                ProgressView("Reading reproduction…")
            } else if session.editing {
                DebuggerEditor(draft: $session.draft, validation: validation)
            } else if let report = session.report {
                if session.changed {
                    Label("These results and exports use the earlier inputs. Your edits haven’t run yet.", systemImage: "clock")
                        .font(.callout).foregroundStyle(.secondary)
                }
                if session.recorded {
                    HStack {
                        Label("Recorded example · \(report.system) · \(report.requests) requests", systemImage: "play.rectangle")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Compare Macs", systemImage: "desktopcomputer") { comparison = session.compareMacs() }
                        Button("Use my own prompt") { session.propose(.draft(.empty)) }.buttonStyle(.link)
                    }.font(.callout)
                }
                DebuggerResults(report: report, running: session.searching, selected: $session.selected)
            }
        }
        .sheet(item: $comparison) { value in
            MacCheckSheet(session: value, runningSuite: runningSuite)
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.json]) { result in
            do { session.loadReproduction(try result.get()) }
            catch where (error as NSError).code == NSUserCancelledError { return }
            catch { session.issue = error.localizedDescription }
        }
        .onChange(of: session.pending, initial: true) { _, value in confirming = value != nil }
        .confirmationDialog("Replace this investigation?", isPresented: $confirming,
                            titleVisibility: .visible, presenting: session.pending) { next in
            Button(next == .search ? "Start new search" : "Replace", role: .destructive) { session.replace(with: next) }
                .disabled(next == .search && runningSuite)
            Button("Cancel", role: .cancel) { session.pending = nil }
        } message: { _ in
            if session.pending == .search {
                Text("A new search clears the previous replies and all Mac comparison results. Save your Mac result first if you need it.")
            } else {
                Text("The current debugger inputs, replies and Mac comparisons will be cleared. Saved suites and other Playground drafts are separate.")
            }
        }
        .onChange(of: confirming) { if !confirming { session.pending = nil } }
        .fileExporter(isPresented: $exporting, document: file, contentType: file?.type ?? .json,
                      defaultFilename: file?.filename) { result in
            if case .failure(let error) = result { session.issue = error.localizedDescription }
            file = nil
        }
        .onChange(of: session.report?.requests) { copied = false }
        .onChange(of: session.editing) { copied = false }
        .task(id: session.draft) {
            let draft = session.draft
            if preview != nil { try? await Task.sleep(for: .milliseconds(130)) }
            guard !Task.isCancelled else { return }
            let value = await Task.detached(priority: .userInitiated) { DebuggerPreview(draft) }.value
            guard !Task.isCancelled, session.draft == draft else { return }
            preview = value
        }
    }

    /// Only a clean, independently checked repair offers a passing regression test.
    private func actions(_ report: DebugReport) -> some View {
        Menu(copied ? "Copied" : "Use results", systemImage: copied ? "checkmark" : "square.and.arrow.up") {
            if report.smallest != nil && !report.usesAppCode {
                Button("Compare Macs…", systemImage: "desktopcomputer") { comparison = session.compareMacs() }
                Divider()
            }
            if let patch = report.patch {
                Button(report.outcome == .verified ? "Copy repaired instructions" : "Copy candidate instructions",
                       systemImage: "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    copied = NSPasteboard.general.setString(report.plan.patched(patch).instructions, forType: .string)
                }
                Button("Open in Compare prompts", systemImage: "rectangle.split.2x1") {
                    do { compare(try report.comparison()) }
                    catch { session.issue = error.localizedDescription }
                }
            }
            if report.outcome == .verified {
                Button("Export standalone test of the repair…", systemImage: "swift") {
                    save("InputRegressionTests.swift", type: .swiftSource) { Data(try report.verifiedSwiftTest().utf8) }
                }
            }
            if report.smallest != nil {
                Button("Save original and smallest miss…", systemImage: "curlybraces") {
                    save("InputRegression.json", type: .json) { try report.reproduction().json() }
                }
            }
            Menu("Test the original in Xcode", systemImage: "swift") {
                discoveryActions { report.plan }
            }
            Divider()
            Button("Save interactive replay…", systemImage: "safari") {
                save("Input-replay.html", type: .html) { Data(try report.replayHTML().utf8) }
            }
            Text("Exports include prompt data. Replays also include replies and errors.")
        }
        .fixedSize()
        .help(copied ? "Instructions copied" : "Review exported inputs and replies before sharing")
        .disabled(session.busy)
    }

    /// The developer chooses whether a failing Swift test may attach raw prompts and replies.
    @ViewBuilder private func discoveryActions(_ plan: @escaping () throws -> DebugPlan) -> some View {
        Button("Export test with summary only…") {
            save("InputStabilityTests.swift", type: .swiftSource) { Data(try plan().discoveryTest().utf8) }
        }
        Button("Export test with full replay…") {
            save("InputStabilityTests.swift", type: .swiftSource) { Data(try plan().discoveryTest(attachReplay: true).utf8) }
        }
        Text("Link IntentsTesting to your test target. Full replays attach your inputs, replies and errors to failed tests.")
    }

    /// Prepare immutable bytes at the time of the click.
    private func save(_ name: String, type: UTType, data: () throws -> Data) {
        do {
            file = BenchExport(data: try data(), type: type, filename: name)
            exporting = true
        } catch { session.issue = error.localizedDescription }
    }
}
