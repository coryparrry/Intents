import SwiftUI
import AppKit

enum ProductionPane: String, WorkspacePane {
    case datasets, jobs, review, reports, workers
    var id: Self { self }
    var title: String { self == .review ? "Results" : rawValue.capitalized }
    var subtitle: String {
        switch self {
        case .datasets: "Import examples or copy the current suite, then choose New batch on a dataset."
        case .jobs: "Manage a batch to run it, or open Results to inspect saved responses."
        case .review: "Read each response, outcome and saved trace."
        case .reports: "Check the release policy and compare results across groups of examples."
        case .workers: "Check which devices can run a batch and when scheduled work is due."
        }
    }
    var symbol: String {
        switch self { case .datasets: "tray.full"; case .jobs: "play.rectangle"; case .review: "person.crop.circle.badge.checkmark"; case .reports: "chart.bar"; case .workers: "desktopcomputer" }
    }
}

/// Controls for a saved job other than the one in the running banner.
struct ProductionJobControls {
    let phase: String?
    var finished: Bool { phase == "completed" || phase == "cancelled" }
    var canPause: Bool { phase == "pending" || phase == "running" }
    var canCancel: Bool { !finished }
    var canStart: Bool { phase == "pending" || phase == "paused" }
}

struct ProductionWorkspaceView: View {
    @Bindable var model: ProductionWorkspaceStore
    let store: EvaluationStore
    private var pane: ProductionPane {
        get { model.pane }
        nonmutating set { model.pane = newValue }
    }
    @State private var importURL: URL?
    @State private var creatingJob = false
    @State private var jobDatasetRevision: String?
    @State private var detailsDataset: ProductionDataset?
    @State private var showsImportHelp = false
    @State private var search = ""
    @State private var approvedDisclosure = false
    @State private var cancelling = false
    @State private var cancellingJobID: UUID?
    @State private var scheduleHours = 24.0
    @State private var scheduleRuns = 1
    @State private var showsWorkerHelp = false
    @State private var showsScheduleEditor = false
    /// Presents batch panes with scoped trace-export telemetry and restarts refresh/polling when the selected pane changes.
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if pane != .review {
                        WorkspacePageHeader("Batch runs", subtitle: pane.subtitle)
                    }
                    switch pane {
                    case .datasets: datasetPane
                    case .jobs: jobsPane(proxy: proxy)
                    case .review: ProductionReviewPane(model: model)
                        .environment(\.workflowTelemetry, store.telemetry)
                    case .reports: ProductionReportPane(model: model)
                    case .workers: workersPane
                    }
                }.workspacePage()
                    .id("batch-top")
            }
            .onChange(of: model.selectedJobID) { _, _ in
                if pane == .jobs { proxy.scrollTo("batch-top", anchor: .top) }
            }
        }
        .id(pane)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Batch workspace", selection: $model.pane) {
                    ForEach(ProductionPane.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                .accessibilityIdentifier("Batch workspace")
            }
            ToolbarItem(placement: .primaryAction) {
                if let id = model.runningJobID, let job = model.jobs.first(where: { $0.id == id }) {
                    ProductionActiveBatchBanner(job: job, progress: model.runningProgress,
                        showResults: { model.showResults(for: id) },
                        pause: { model.setControl(jobID: id, paused: true) },
                        cancel: { cancellingJobID = id; cancelling = true },
                        repeatBatch: { model.duplicateJob(jobID: id) },
                        export: { model.export(jobID: id) })
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Refresh", systemImage: "arrow.clockwise") { Task { await model.refresh() } }
                    .labelStyle(.iconOnly).disabled(model.isLoading)
            }
        }
        .navigationTitle("Batch runs")
        .task(id: pane) {
            await model.refresh()
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
                if pane == .jobs, model.progress != nil, !model.isLoading {
                    await model.refresh()
                } else if model.runningJobID != nil {
                    if model.selectedJobID == model.runningJobID && (pane == .review || pane == .reports) {
                        await model.refresh()
                    } else {
                        await model.refreshRunningProgress()
                    }
                }
            }
        }
        .sheet(isPresented: Binding(get: { importURL != nil }, set: { if !$0 { importURL = nil } })) {
            if let url = importURL { ProductionImportSheet(model: model, file: url) }
        }
        .sheet(isPresented: $creatingJob) {
            ProductionJobSheet(model: model, store: store, initialDatasetRevision: jobDatasetRevision)
        }
        .sheet(item: $detailsDataset) { dataset in
            ProductionDatasetDetailsSheet(dataset: dataset, model: model)
        }
        .alert("Batch runs", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button("OK") { model.error = nil }
        } message: { Text(model.error ?? "") }
        .alert("Cancel this batch?", isPresented: $cancelling, presenting: cancellingJobID) { id in
            Button("Keep running", role: .cancel) {}
            Button("Cancel batch", role: .destructive) { model.setControl(jobID: id, cancelled: true) }
        } message: { id in
            Text("Cancel \(model.jobs.first(where: { $0.id == id })?.name ?? "this batch")? Saved results remain available. Create a new batch to run it again.")
        }
        .onChange(of: model.selectedJobID) { _,_ in approvedDisclosure = false }
    }
    private var datasetPane: some View {
        VStack(alignment: .leading, spacing: 16) {
            let suite = store.draftSuite
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("From this workspace").font(.subheadline).foregroundStyle(.secondary)
                    Text(suite.name).font(.headline).lineLimit(2)
                    Text(suite.hasDocumentCases ? "Run or export document suites in Cases."
                         : suite.cases.isEmpty ? "Add prompts in Cases to create a dataset."
                         : "\(suite.cases.count) \(suite.cases.count == 1 ? "case" : "cases") · Later suite edits won’t change this copy.")
                        .font(.callout).foregroundStyle(.secondary)
                    PromptToolAction(.editor(store))
                    Button("Freeze current suite", systemImage: "snowflake") { model.snapshotDataset(store: store) }
                        .guideControl(.freeze)
                        .buttonStyle(.bordered).disabled(suite.hasDocumentCases || suite.cases.isEmpty).padding(.top, 5)
                }.frame(maxWidth: .infinity, alignment: .leading)
                Divider()
                VStack(alignment: .leading, spacing: 5) {
                    Text("From a file").font(.subheadline).foregroundStyle(.secondary)
                    Text("JSONL examples").font(.headline)
                    Text("Preview prompts before importing. Files can include recorded outputs.")
                        .font(.callout).foregroundStyle(.secondary)
                    Button("Import examples…", systemImage: "square.and.arrow.down") {
                        let panel = NSOpenPanel()
                        panel.canChooseDirectories = false
                        panel.allowsMultipleSelection = false
                        panel.title = "Import JSONL examples"
                        if panel.runModal() == .OK { importURL = panel.url }
                    }.buttonStyle(.bordered).padding(.top, 5)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.padding(18).workspaceSurface()
            DisclosureGroup(isExpanded: $showsImportHelp) {
                Text("Imports accept JSONL with id, sourceID, prompt, expected, partition and metadata. Original outputs and feedback can be included. A source stays in one partition to prevent held-out leakage.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } label: {
                Text("About JSONL imports").contentShape(Rectangle()).onTapGesture { showsImportHelp.toggle() }
            }
            .font(.callout)
            VStack(alignment: .leading, spacing: 0) {
                WorkspacePanelHeader("Versioned datasets", count: model.datasets.count)
                WorkspaceSearchField(prompt: "Find a dataset", text: $search, identifier: "Search production datasets").padding(.horizontal,18).padding(.bottom,12)
                Divider()
                if model.datasets.isEmpty { WorkspaceEmptyState(symbol: "tray", title: "No datasets yet", detail: "Import representative examples or freeze the current suite to begin.") }
                let matches = model.datasets.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
                if matches.isEmpty && !model.datasets.isEmpty {
                    WorkspaceEmptyState(symbol: "magnifyingglass", title: "No matching datasets", detail: "Try another name.",
                                        actionTitle: "Clear search", action: { search = "" })
                }
                ForEach(matches) { dataset in
                    let optionsLabel = "More options for \(dataset.name), \(dataset.version), revision \(dataset.revision.prefix(12))"
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(dataset.name).font(.headline).lineLimit(2)
                            Text("\(dataset.version) · \(dataset.count) \(dataset.count == 1 ? "example" : "examples")")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 12)
                        Button("New batch") {
                            jobDatasetRevision = dataset.revision
                            creatingJob = true
                        }.buttonStyle(.bordered)
                        Menu {
                            Button("Review captured outputs") { model.createCaptured(dataset); pane = .jobs }.buttonStyle(.bordered)
                            Button("Dataset details…") { detailsDataset = dataset }
                        } label: {
                            Label(optionsLabel, systemImage: "ellipsis.circle")
                                .labelStyle(.iconOnly)
                        }
                        .menuStyle(.borderlessButton)
                        .accessibilityLabel(optionsLabel)
                        .accessibilityIdentifier("Dataset options \(dataset.revision)")
                        .help(optionsLabel)
                    }.padding(18)
                    Divider()
                }
            }.workspaceSurface()
        }
    }
    /// Keeps the selected job’s controls reachable even when it was already selected.
    private func jobsPane(proxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            if model.datasets.isEmpty {
                Button("Show Datasets", systemImage: "tray.full") { pane = .datasets }.buttonStyle(.borderedProminent)
            } else {
                Button("New batch", systemImage: "plus") {
                    jobDatasetRevision = nil
                    creatingJob = true
                }.buttonStyle(.borderedProminent)
            }
            if let job = model.selectedJob, job.id != model.runningJobID {
                VStack(alignment: .leading, spacing: 14) {
                    let context = try? ProductionCodec.decode(NativeProductionContext.self, job.configuration.executionContext)
                    let externalJudge = context?.suite.judgeConfiguration.usesExternalConnection == true
                    HStack {
                        Text(job.name).font(.title3.weight(.semibold))
                        Spacer()
                        Button("View results") { pane = .review }
                        Button("View report") { pane = .reports }
                    }
                    if let data = model.datasets.first(where: { $0.revision == job.datasetRevision }) {
                        DatasetPromptTools(model: model, dataset: data, jobID: job.id,
                                           context: .init(executionContext: job.configuration.executionContext))
                            .id(job.id)
                        Text("\(data.name) · \(data.version) · \(job.plannedCount) planned responses").foregroundStyle(.secondary)
                    }
                    let phase = model.progress?.phase ?? model.report?.phase
                    if let phase, let completed = model.progress?.completed ?? model.report?.completed {
                        ProgressView(value: Double(completed), total: Double(job.plannedCount))
                        Text("\(completed) of \(job.plannedCount) saved · \(phase)")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    let controls = ProductionJobControls(phase: phase)
                    if phase == nil && !model.isLoading {
                        Text("Progress unavailable. Refresh to check this batch before changing it.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    if let context {
                        Text("Settings frozen from \(context.suite.name). Later edits only affect new batches.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    if externalJudge && !controls.finished {
                        Toggle("I approve sending this dataset's prompts, outputs and reference answers to the configured external judge", isOn: $approvedDisclosure)
                    }
                    if job.configuration.replaySafety == .sideEffects && !controls.finished {
                        WorkspaceNotice(.warning, title: "This batch can call tools or a custom service",
                                        message: "Check what actually ran before retrying an interrupted action.")
                    }
                    WorkspaceFlowLayout(spacing: 10, lineSpacing: 8) {
                        if controls.canCancel {
                            Button(controls.phase == "paused" ? "Resume on this Mac" : "Run on this Mac", systemImage: "play.fill") {
                                model.resume(job: job, store: store, externalDisclosureApproved: approvedDisclosure)
                            }.buttonStyle(.borderedProminent)
                                .disabled(model.runningJobID != nil || !controls.canStart || (externalJudge && !approvedDisclosure))
                            Button("Pause", systemImage: "pause") { model.setControl(jobID: job.id, paused: true) }
                                .buttonStyle(.bordered).disabled(!controls.canPause)
                            Button("Cancel…", role: .destructive) {
                                cancellingJobID = job.id
                                cancelling = true
                            }.buttonStyle(.bordered)
                        }
                        Button("Repeat batch") { model.duplicateJob() }.buttonStyle(.bordered)
                        Button("Export evidence…") { model.export() }.buttonStyle(.bordered)
                    }
                }.padding(18).workspaceSurface()
            }
            VStack(alignment: .leading, spacing: 0) {
                WorkspacePanelHeader("Saved batches", count: model.jobs.count)
                if model.jobs.isEmpty { WorkspaceEmptyState(symbol: "play.rectangle", title: "No batches yet", detail: "Create a batch from a frozen dataset. Completed results survive pauses and worker restarts.") }
                ForEach(model.jobs) { job in
                    HStack(spacing: 10) {
                        Button { model.showResults(for: job.id) } label: {
                            HStack(spacing: 12) {
                                WorkspaceIcon(symbol: job.id == model.selectedJobID ? "checkmark.circle.fill" : "play.rectangle", size: 22)
                                VStack(alignment: .leading, spacing: 3) { Text(job.name).font(.callout.weight(.semibold)); Text("\(job.plannedCount) responses · \(job.configuration.targets.count) targets · \(job.configuration.repetitions) trials").font(.caption).foregroundStyle(.secondary) }
                                Spacer(); Text(job.createdAt, style: .date).font(.caption).foregroundStyle(.secondary)
                                Label("Results", systemImage: "chevron.right").foregroundStyle(Color.accentColor)
                            }.padding(16).contentShape(.rect)
                        }.buttonStyle(WorkspaceRowButtonStyle())
                        Button("Manage") {
                            if model.selectedJobID != job.id { model.select(job.id) }
                            else { proxy.scrollTo("batch-top", anchor: .top) }
                        }
                        .accessibilityIdentifier("Manage batch \(job.name)")
                        .padding(.trailing, 16)
                    }
                    Divider().padding(.leading, 56)
                }
            }.workspaceSurface()

        }
    }
    private var workersPane: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Worker details are self-reported, not hardware attestation.").font(.callout).foregroundStyle(.secondary)
            DisclosureGroup(isExpanded: $showsWorkerHelp) {
                Text("Workers report their OS, hardware, locale and model. Target filters keep mismatched workers from claiming examples. Use trusted workers.")
                    .foregroundStyle(.secondary)
                Text("For CI and additional devices, use intents-evals worker with an explicit target and trusted executable. The production eval guide documents the request/response protocol, polling and exit codes.")
                    .foregroundStyle(.secondary)
            } label: {
                Text("About workers").contentShape(Rectangle()).onTapGesture { showsWorkerHelp.toggle() }
            }
            VStack(alignment: .leading, spacing: 0) {
                WorkspacePanelHeader("Registered workers", count: model.workers.count)
                if model.workers.isEmpty { WorkspaceEmptyState(symbol: "desktopcomputer", title: "No workers yet", detail: "Run a batch on this Mac or start an unattended CLI worker on an eligible Apple device.") }
                ForEach(model.workers) { worker in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(worker.name).font(.headline)
                        Text("\(worker.platform) · \(worker.operatingSystem) · \(worker.hardware)").font(.callout)
                        Text("\(worker.locale) · \(worker.model) · Last seen \(worker.lastSeen.formatted())").font(.caption).foregroundStyle(.secondary)
                    }.padding(18); Divider()
                }
            }.workspaceSurface()
            VStack(alignment: .leading, spacing: 14) {
                Text("Scheduled runs").font(.headline)
                Text("A polling worker or an explicit tick creates due jobs; a matching worker executes them. Keeping this app open does not start schedules. Schedules retain the template batch.").font(.callout).foregroundStyle(.secondary)
                ForEach(model.schedules) { schedule in
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(model.jobs.first { $0.id == schedule.templateJobID }?.name ?? "Template \(schedule.templateJobID.uuidString)").font(.callout.weight(.medium))
                            Text(ProductionSchedulePresentation.details(schedule)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(schedule.paused ? "Resume schedule" : "Pause schedule") {
                            model.setSchedulePaused(schedule, paused: !schedule.paused)
                        }.buttonStyle(.bordered)
                    }
                }
                DisclosureGroup(isExpanded: $showsScheduleEditor) {
                    if let id = model.selectedJobID {
                        if let job = model.selectedJob {
                            Text("Template · \(job.name)").font(.headline)
                        }
                        HStack { Text("Every"); TextField("Hours", value: $scheduleHours, format: .number).frame(width: 70); Text("hours for"); Stepper("\(scheduleRuns) \(scheduleRuns == 1 ? "run" : "runs")", value: $scheduleRuns, in: 1...1_000) }
                        Button("Schedule selected batch") {
                            let hours = scheduleHours, count = scheduleRuns
                            model.perform { try $0.saveSchedule(.init(templateJobID: id, intervalSeconds: hours*3600, nextRun: Date().addingTimeInterval(hours*3600), remainingRuns: count)) }
                        }.buttonStyle(.bordered)
                    } else {
                        Text("Select a batch in Jobs to schedule it.").foregroundStyle(.secondary)
                        Button("Show Jobs") { pane = .jobs }
                    }
                } label: {
                    Text("Schedule a batch").contentShape(Rectangle()).onTapGesture { showsScheduleEditor.toggle() }
                }
            }.padding(18).workspaceSurface()
        }
    }
}

/// Distinguishes schedule timing and state without implying that the foreground app executes it.
enum ProductionSchedulePresentation {
    /// Keeps the due date visible for paused schedules while marking exhausted schedules as complete.
    static func details(_ schedule: ProductionSchedule) -> String {
        let state = schedule.remainingRuns == 0 ? "Complete" : schedule.paused ? "Paused" : "Active"
        let next = schedule.remainingRuns == 0 ? "No further runs" : "Next due \(schedule.nextRun.formatted(date: .abbreviated, time: .shortened))"
        return "\(state) · \(next) · Every \(Int(schedule.intervalSeconds / 60)) min · \(schedule.remainingRuns) remaining"
    }
}
