import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Owns one scan per window. Older scans cannot replace a newly selected project's inventory.
@MainActor @Observable
final class ProjectDiscovery {
    nonisolated static let symbol = "doc.text.magnifyingglass"
    private(set) var inventory: ProjectInventory?
    private(set) var selection: URL?
    private(set) var issue: String?
    private var work: Task<ProjectInventory, Error>?
    private var generation = UUID()
    var scanning: Bool { work != nil }

    /// Cancels an in-flight traversal and forgets all local paths and findings.
    func clear() {
        generation = UUID()
        work?.cancel()
        work = nil
        inventory = nil
        selection = nil
        issue = nil
    }

    /// Starts a read-only scan without blocking the UI.
    func inspect(_ url: URL) {
        clear()
        selection = url
        let token = generation
        let job = Task.detached(priority: .userInitiated) { try ProjectScanner.scan(url) }
        work = job
        Task {
            let outcome = await job.result
            guard token == generation else { return }
            work = nil
            switch outcome {
            case .success(let report): inventory = report
            case .failure(let error): issue = error.localizedDescription
            }
        }
    }
}

struct ProjectDiscoveryView: View {
    @Bindable var model: ProjectDiscovery
    @Bindable var store: EvaluationStore
    var playground: PlaygroundSession?
    @State private var preview: SwiftFinding?
    @State private var search = ""
    @State private var kind: SwiftFinding.Kind?
    @State private var targeted = false
    @State private var visible = 60

    @State private var showScope = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                WorkspacePageHeader("Project discovery", subtitle: "Find Foundation Models and App Intents in Swift code.") {
                    if model.inventory != nil {
                        Button("Change project…", systemImage: "folder", action: choose).guideControl(.discover)
                    }
                }
                if let report = model.inventory {
                    reportPanel(report)
                } else {
                    dropArea
                }
                HStack(spacing: 6) {
                    Label("Scanned on this Mac. No code runs or goes to a model.", systemImage: "lock")
                        .foregroundStyle(.secondary)
                    Button("Scan details") { showScope = true }
                        .buttonStyle(.link)
                        .popover(isPresented: $showScope) {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("What gets scanned").font(.headline)
                                Text("A project includes local Swift files in its groups. A folder includes its Swift source tree. Matches are candidates and may belong to a different target.")
                                Text("The scan skips external references, links, hidden folders and common dependency and build folders. Select a smaller folder if the results are incomplete.")
                            }.padding(18).frame(width: 340)
                        }
                }.font(.callout)
            }
            .workspacePage()
        }
        .overlay { if targeted { RoundedRectangle(cornerRadius: 14).stroke(Color.accentColor, lineWidth: 3) } }
        .dropDestination(for: URL.self) { items, _ in
            guard items.count == 1, let url = items.first, url.isFileURL else { return false }
            inspect(url)
            return true
        } isTargeted: { targeted = $0 }
        .onChange(of: search) { visible = 60 }
        .onChange(of: kind) { visible = 60 }
        .onDisappear { if model.scanning { model.clear() } }
        .navigationTitle("Project discovery")
        .sheet(item: $preview) { finding in
            if let playground, let report = model.inventory {
                DiscoveredPromptSheet(finding: finding, inventory: report, playground: playground) { value in
                    guard model.inventory?.root == report.root, model.inventory?.findings.contains(finding) == true else { return }
                    playground.clearConversation()
                    playground.draft = value
                    playground.mode = .single
                    store.selection = .playground
                }
            }
        }
    }

    private var dropArea: some View {
        VStack(spacing: 12) {
            if model.scanning {
                ProgressView()
                Text("Inspecting Swift files…").font(.headline)
                Button("Cancel") { model.clear() }
            } else {
                Image(systemName: ProjectDiscovery.symbol)
                    .font(.system(size: 40, weight: .regular)).symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.tint).accessibilityHidden(true)
                Text("Drop an Xcode project or folder here").font(.title2.weight(.semibold))
                Text("Locate prompts, instructions, model sessions, structured output, tools, App Intents and evaluations.")
                    .foregroundStyle(.secondary).frame(maxWidth: 360)
                if let issue = model.issue {
                    Label(issue, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).textSelection(.enabled)
                }
                Button("Choose project or folder", action: choose)
                    .guideControl(.discover)
                    .buttonStyle(.borderedProminent).controlSize(.large).padding(.top, 6)
            }
        }
        .multilineTextAlignment(.center)
        .padding(32).frame(maxWidth: .infinity, minHeight: 280)
        .overlay {
            RoundedRectangle(cornerRadius: WorkspaceStyle.panelRadius - 3)
                .strokeBorder(targeted ? Color.accentColor : Color.secondary.opacity(0.32),
                              style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                .allowsHitTesting(false)
        }
        .padding(10).workspaceSurface()
    }

    /// Keep navigation and rescan actions above the list, including when filters hide every row.
    private func reportPanel(_ report: ProjectInventory) -> some View {
        let counts = Dictionary(grouping: report.findings, by: \.kind)
        let matches = report.filtered(kind: kind, search: search)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "folder.fill").font(.title).foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 3) {
                    Text(report.name).font(.title2.weight(.semibold)).lineLimit(1).truncationMode(.middle)
                    Text(report.summary).font(.callout).foregroundStyle(.secondary)
                }.help(report.name)
                Spacer(minLength: 0)
                Button("Scan again", systemImage: "arrow.clockwise") {
                    if let url = model.selection { model.inspect(url) }
                }
                Button("Clear") { model.clear() }
            }
            if report.limited {
                Label("Partial results. Choose a smaller folder to see more.", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
            if report.findings.isEmpty {
                ContentUnavailableView("No matches found", systemImage: "doc.text.magnifyingglass",
                                       description: Text("Try the folder containing your Swift files."))
            } else {
                HStack(spacing: 12) {
                    Button("Open Playground", systemImage: "text.bubble") { store.selection = .playground }
                    if counts[.intent] != nil {
                        Button("Open App Intents", systemImage: "app.badge.checkmark") { store.selection = .appIntentTesting }
                            .help("Choose a built Mac app in App Intents")
                    }
                    Text("Preview a prompt to bring it into Playground.").font(.callout).foregroundStyle(.secondary)
                }.buttonStyle(.borderless)
                Divider()
                HStack(spacing: 12) {
                    Picker("Show", selection: $kind) {
                        Text("All matches (\(report.findings.count))").tag(SwiftFinding.Kind?.none)
                        ForEach(SwiftFinding.Kind.allCases) { type in
                            Text("\(type.rawValue) (\(counts[type]?.count ?? 0))").tag(Optional(type))
                                .disabled(counts[type] == nil && kind != type)
                        }
                    }.labelsHidden().fixedSize().accessibilityLabel("Show")
                    WorkspaceSearchField(prompt: "Filter by file or symbol", text: $search)
                }
                if matches.isEmpty {
                    HStack {
                        Text("No matches for this filter.").foregroundStyle(.secondary)
                        Button("Reset filters") { kind = nil; search = "" }
                    }.padding(.vertical, 12)
                }
                LazyVStack(spacing: 0) {
                    ForEach(matches.prefix(visible)) { match in
                        Divider()
                        findingRow(match, report: report)
                    }
                }
                if visible < matches.count { Button("Show more") { visible += 60 } }
            }
        }.padding(18).workspaceSurface()
    }

    /// Display the symbol and location together, with a separate type column for fast scanning.
    private func findingRow(_ match: SwiftFinding, report: ProjectInventory) -> some View {
        HStack(spacing: 12) {
            Image(systemName: match.kind.symbol).font(.title3).frame(width: 24)
                .foregroundStyle(.secondary).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(match.symbol).font(.body.monospaced().weight(.medium)).lineLimit(1)
                Text("\(match.file):\(match.line)").font(.callout).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle).help("\(match.file):\(match.line)")
            }
            .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            Text(match.kind.rawValue).font(.callout).foregroundStyle(.secondary)
                .frame(width: 125, alignment: .leading)
            if playground != nil, match.kind == .prompt || match.kind == .instructions {
                Button("Preview") { preview = match }
                    .accessibilityLabel("Preview \(match.symbol) on line \(match.line)")
            }
            Button("Show in Finder", systemImage: "folder") { reveal(match, in: report) }
                .buttonStyle(.borderless).labelStyle(.iconOnly).help("Show \(match.file) in Finder")
        }.padding(.vertical, 10)
    }

    /// Rechecks file containment after a rescan or filesystem change.
    private func reveal(_ item: SwiftFinding, in report: ProjectInventory) {
        let file = report.root.appending(path: item.file)
        guard ProjectScanner.permitted(file, under: report.root) else {
            store.notice = "File moved or unavailable. Scan the project again."
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([file])
    }

    /// Allows projects as packages and explicit folder scans, with no recent-document registration.
    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [UTType(filenameExtension: "xcodeproj") ?? .package, .folder]
        panel.message = "Choose a local Xcode project or the folder containing your Swift source."
        if panel.runModal() == .OK, let url = panel.url { inspect(url) }
    }

    /// Reset filters when changing the source tree.
    private func inspect(_ url: URL) {
        kind = nil
        search = ""
        visible = 60
        model.inspect(url)
    }
}

private extension SwiftFinding.Kind {
    var symbol: String {
        switch self {
        case .session: "cpu"
        case .prompt: "text.bubble"
        case .instructions: "list.bullet"
        case .schema: "curlybraces"
        case .tool: "wrench.and.screwdriver"
        case .intent: "app.badge.checkmark"
        case .evaluation: "checklist"
        }
    }
}

extension ProjectInventory {
    var summary: String {
        let sources = files == 1 ? "1 Swift file" : "\(files) Swift files"
        let results = findings.count == 1 ? "1 match" : "\(findings.count) matches"
        return "\(sources) · \(results)" + (skipped == 0 ? "" : " · \(skipped) skipped")
    }

    /// Apply both controls to the same scan, retaining the original source order.
    func filtered(kind: SwiftFinding.Kind?, search: String) -> [SwiftFinding] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return findings.filter { item in
            (kind == nil || item.kind == kind) &&
            (query.isEmpty || item.file.localizedCaseInsensitiveContains(query) || item.symbol.localizedCaseInsensitiveContains(query))
        }
    }
}
