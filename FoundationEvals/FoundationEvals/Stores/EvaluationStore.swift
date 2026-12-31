import CryptoKit
import Foundation
import FoundationModels
#if canImport(FoundationEvalsDeveloper)
import FoundationEvalsDeveloper
#endif
import ImageIO
import Observation
import PDFKit
import Security
import UniformTypeIdentifiers

@MainActor
@Observable
final class EvaluationStore {
    nonisolated static let maximumCases = 100
    nonisolated static let maximumPlannedSamples = EvaluationDevelopmentLimits.maximumPlannedSamples
    nonisolated static let maximumAttachments = 20
    nonisolated static let maximumImages = 4
    nonisolated static let maximumFieldCharacters = 32_000
    nonisolated static let maximumCombinedSuiteCharacters = 256_000
    nonisolated static let maximumRubricRequirementCharacters = 4_000
    nonisolated static let maximumExtractedTextCharacters = 16_000
    nonisolated static let maximumTextFileBytes = 5_000_000
    nonisolated static let maximumImageBytes = 10_000_000

    private(set) var suite: EvaluationSuite
    // Swift String equality can hide an edit to the exact bytes supplied to the model.
    // Observe mutations cheaply and compare persisted content only after the debounce.
    private(set) var editorGeneration: UInt64 = 0
    var draftSuite: EvaluationSuite {
        didSet { editorGeneration &+= 1 }
    }
    var runs: [EvaluationRun] {
        didSet { cachedReviewProjection = nil; cachedDiverseReviewSamples = nil }
    }
    private(set) var workspace: EvaluationWorkspaceCatalog
    private(set) var selectedProjectID: UUID
    private(set) var selectedSuiteID: UUID {
        didSet { cachedReviewProjection = nil; cachedDiverseReviewSamples = nil }
    }
    private(set) var suiteLocalState: EvaluationSuiteLocalState {
        didSet { cachedReviewProjection = nil; cachedDiverseReviewSamples = nil }
    }
    private(set) var judgeConnections: [EvaluationJudgeConnection]
    @ObservationIgnored private var pendingConnectionChecks: [UUID: UUID] = [:]
    private(set) var latestJudgeCheck: EvaluationJudgeCheckReport?
    private(set) var isReassessing = false
    var selection = SidebarSelection.overview
    var caseToReveal: UUID?
    var isRunning = false
    private(set) var activePromptImprovementID: UUID?
    var completedSamples = 0
    var totalSamples = 0
    private(set) var liveResponse: EvaluationLiveResponse?
    private var loadedCoreAI: CoreAIModelLoadResult?
    private var loadedCoreAIConfiguration: EvaluationCoreAIConfiguration?
    private var coreAILoadStatus: CoreAIModelControlStatus = .unconfigured
    private var cloudContextSize: Int?
    private(set) var isRefreshingCloud = false
    private var cloudMetadataError: String?
    private(set) var draftSaveFailed = false
    var notice: String?
    private(set) var migrationNotice: String?
    var isImportingFiles = false
    var isProcessingFiles = false
    private(set) var activeRun: EvaluationActiveRun?

    @ObservationIgnored let telemetry: TelemetryController?
    @ObservationIgnored private var evaluationTelemetry: TelemetrySpan?
    @ObservationIgnored private var cachedReviewProjection: EvaluationReviewProjection?
    @ObservationIgnored private var cachedDiverseReviewSamples: [EvaluationReviewSample]?
    private let runner = EvaluationRunner()
    private let experimentRunner = EvaluationExperimentRunner()
    private let featureAdapterRunner = EvaluationFeatureAdapterRunner()
    private let reassessmentService: EvaluationReassessmentService
    private let supportDirectory: URL
    private let suiteLocalStateWriter: (Data, URL) throws -> Void
    private let workspaceCatalogWriter: (EvaluationWorkspaceCatalog, URL) throws -> Void
    private let runWriter: (Data, URL) throws -> Void
    private let checkpointWriter: (Data, URL) throws -> Void
    @ObservationIgnored private var reportedCheckpointFailureRunID: UUID?
    @ObservationIgnored private var checkpointTelemetryContext: (runID: UUID, span: TelemetrySpan)?
    private let pendingCompletedRunsWriter: (Data, URL) throws -> Void
    var overviewStorageDirectory: URL { supportDirectory }

    /// Reuses presentation-only source digests and label indexes until history, suite identity, or local review state changes.
    /// Reads observed inputs even on cache hits so SwiftUI continues tracking their mutations; mutation boundaries validate independently.
    var reviewProjection: EvaluationReviewProjection {
        let sources = runs
        let suiteID = selectedSuiteID
        let review = suiteLocalState.review
        if let cachedReviewProjection { return cachedReviewProjection }
        let projection = EvaluationReviewWorkflow.projection(runs: sources, suiteID: suiteID, state: review)
        cachedReviewProjection = projection
        return projection
    }

    /// Reuses the deterministic discovery ordering with the same observed inputs and invalidation boundaries as its source projection.
    var diverseReviewSamples: [EvaluationReviewSample] {
        let projection = reviewProjection
        if let cachedDiverseReviewSamples { return cachedDiverseReviewSamples }
        let samples = EvaluationReviewWorkflow.diverseQueue(projection.samples)
        cachedDiverseReviewSamples = samples
        return samples
    }
    @ObservationIgnored lazy var reviewDrafts = EvaluationReviewDraftStore(directory: supportDirectory.appending(path: "ReviewDrafts"))
    @ObservationIgnored private var pendingPromptEdits: [UUID: String] = [:]
    // A revision-bound draft can be the last durable editor state even when it differs from the canonical suite.
    @ObservationIgnored private var persistedEditorDraft: EvaluationSuite?
    @ObservationIgnored private var draftSaveTask: Task<Void, Never>?
    @ObservationIgnored private var draftSaveGeneration: UInt64 = 0
    @ObservationIgnored private let onDeviceContextSizes = ModelContextSizeCache()
    private(set) var isDraftSavePending = false
    private var runTask: Task<Void, Never>?
    private var directFeatureTask: Task<EvaluationRun, Error>?
    private var reassessmentTask: Task<Void, Never>?
    private var isClosing = false
    private var activeRunSuite: EvaluationSuite?
    private var activeRunEvidence: EvaluationSubjectEvidenceSnapshot?
    private var activeRunResults: [EvaluationSampleResult] = []
    private var unsavedRun: EvaluationRun?
    private var pendingCompletedRuns: PendingCompletedRuns?
    private var pendingCompletedRunsIsDurable = false
    private(set) var pendingCompletedRunsLoadError: String?
    private var latestRunHistorySequence: UInt64 = 0
    private var workspacePersistenceBlocker: String?
    private var suiteLocalStatePersistenceBlocker: String?
    /// Admission for snapshot feature runs. Their storage and UI selection are
    /// independent of the selected suite, so workspace navigation may continue.
    private var snapshotExecutionOwnerID: UUID?
    private var snapshotUnsavedRuns: [UUID: EvaluationRun] = [:]

    private var suiteDirectory: URL {
        EvaluationWorkspacePersistence.suiteDirectory(
            supportDirectory: supportDirectory,
            projectID: selectedProjectID,
            suiteID: selectedSuiteID
        )
    }
    private var attachmentsDirectory: URL { suiteDirectory.appending(path: "Attachments", directoryHint: .isDirectory) }
    private var runsDirectory: URL { suiteDirectory.appending(path: "Runs", directoryHint: .isDirectory) }
    private var activeRunURL: URL { suiteDirectory.appending(path: "active-run.json") }
    private var draftSuiteURL: URL { suiteDirectory.appending(path: "suite-draft.json") }
    private var suiteStateURL: URL { suiteDirectory.appending(path: "state.json") }
    private var judgeConnectionsURL: URL { supportDirectory.appending(path: "judge-connections.json") }
    private var pendingCompletedRunsURL: URL { suiteDirectory.appending(path: "pending-completed-runs.json") }

    /// Restores the workspace, selected suite, local decisions, drafts, and run recovery records.
    /// Unreadable files produce notices and may block writes when their original bytes cannot be preserved.
    /// Typed subsidiary load outcomes determine diagnostics; recovery notice wording never determines success.
    /// The optional support directory and writer closures select storage and allow persistence failures to be exercised.
    init(
        supportDirectory customSupportDirectory: URL? = nil,
        telemetry: TelemetryController? = nil,
        reassessmentService: EvaluationReassessmentService = .init(),
        suiteLocalStateWriter: @escaping (Data, URL) throws -> Void = {
            try $0.write(to: $1, options: .atomic)
        },
        workspaceCatalogWriter: @escaping (EvaluationWorkspaceCatalog, URL) throws -> Void = {
            try EvaluationWorkspacePersistence.save($0, in: $1)
        },
        runWriter: @escaping (Data, URL) throws -> Void = {
            try $0.write(to: $1, options: .atomic)
        },
        checkpointWriter: @escaping (Data, URL) throws -> Void = {
            try $0.write(to: $1, options: .atomic)
        },
        pendingCompletedRunsWriter: @escaping (Data, URL) throws -> Void = {
            try $0.write(to: $1, options: .atomic)
        }
    ) {
        let base = customSupportDirectory
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appending(path: "FoundationEvals", directoryHint: .isDirectory)
        supportDirectory = base
        self.telemetry = telemetry
        self.reassessmentService = reassessmentService
        self.suiteLocalStateWriter = suiteLocalStateWriter
        self.workspaceCatalogWriter = workspaceCatalogWriter
        self.runWriter = runWriter
        self.checkpointWriter = checkpointWriter
        self.pendingCompletedRunsWriter = pendingCompletedRunsWriter

        let startupDiagnostic = telemetry?.begin(.workspaceLoad)
        var startupNotice: String?
        var startupDiagnosticFailure: TelemetryFailure?
        defer { telemetry?.end(startupDiagnostic, failure: startupDiagnosticFailure) }
        do {
            try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        } catch {
            startupDiagnosticFailure = .storage
            startupNotice = "Could not create local storage: \(error.localizedDescription)"
        }

        let legacySuite = EvaluationWorkspaceStatePersistence.loadSuite(from: base)
        let bootstrap: EvaluationWorkspaceBootstrap
        var catalogRecoveryAttempted = false
        var catalogRecoveryCanPublish = false
        do {
            bootstrap = try EvaluationWorkspacePersistence.bootstrap(in: base, legacySuite: legacySuite.suite)
        } catch {
            startupDiagnosticFailure = .storage
            catalogRecoveryAttempted = true
            let catalogURL = base.appending(path: EvaluationWorkspacePersistence.catalogFilename)
            catalogRecoveryCanPublish = !FileManager.default.fileExists(atPath: catalogURL.path)
            if let originalCatalog = try? Data(contentsOf: catalogURL) {
                do {
                    try EvaluationWorkspacePersistence.preserveUnreadableFile(
                        originalCatalog,
                        in: base,
                        prefix: "workspace-v1-unreadable"
                    )
                    catalogRecoveryCanPublish = true
                } catch {
                    catalogRecoveryCanPublish = false
                }
            }
            let seed = legacySuite.suite ?? EvaluationSuite()
            let now = Date()
            let record = EvaluationSuiteRecord(
                id: seed.id, name: seed.name, createdAt: now, updatedAt: now,
                archivedAt: nil, repositoryDefinitionPath: nil, lastRepositoryRevision: nil
            )
            let project = EvaluationProject(
                id: UUID(), name: "Recovery workspace", createdAt: now, updatedAt: now,
                archivedAt: nil, repository: nil, selectedSuiteID: seed.id, suites: [record]
            )
            bootstrap = EvaluationWorkspaceBootstrap(
                catalog: EvaluationWorkspaceCatalog(selectedProjectID: project.id, projects: [project]),
                notice: "The workspace catalog could not be loaded: \(error.localizedDescription)"
            )
        }
        let selectedProject = bootstrap.catalog.projects.first { $0.id == bootstrap.catalog.selectedProjectID }
            ?? bootstrap.catalog.projects.first { !$0.isArchived }
            ?? bootstrap.catalog.projects[0]
        let initialProjectID = selectedProject.id
        let initialSuiteID = selectedProject.suites.first { $0.id == selectedProject.selectedSuiteID }?.id
            ?? selectedProject.suites.first { !$0.isArchived }?.id
            ?? selectedProject.suites[0].id
        let activeDirectory = EvaluationWorkspacePersistence.suiteDirectory(
            supportDirectory: base,
            projectID: initialProjectID,
            suiteID: initialSuiteID
        )
        do {
            try EvaluationWorkspacePersistence.createSuiteDirectories(at: activeDirectory)
        } catch {
            startupDiagnosticFailure = .storage
            startupNotice = [startupNotice, "Could not create suite storage: \(error.localizedDescription)"]
                .compactMap { $0 }.joined(separator: "\n")
        }
        if catalogRecoveryAttempted, catalogRecoveryCanPublish {
            do {
                try EvaluationWorkspacePersistence.save(bootstrap.catalog, in: base)
            } catch {
                catalogRecoveryCanPublish = false
                startupDiagnosticFailure = .storage
                startupNotice = [startupNotice, "The recovery workspace could not be saved: \(error.localizedDescription)"]
                    .compactMap { $0 }.joined(separator: "\n")
            }
        }

        let loadedSuite = EvaluationWorkspaceStatePersistence.loadSuite(from: activeDirectory, expectedSuiteID: initialSuiteID)
        var initialSuite = loadedSuite.suite ?? EvaluationSuite()
        if loadedSuite.suite == nil {
            initialSuite.id = initialSuiteID
        }
        let migratedRubric = initialSuite.criteria == EvaluationSuite.legacyDefaultCriteria
        if migratedRubric {
            initialSuite.criteria = EvaluationSuite.defaultRubric
            if initialSuite.cases.count == 1,
               initialSuite.cases[0].prompt == "Explain why the sky appears blue in two sentences.",
               initialSuite.cases[0].expected.isEmpty {
                initialSuite.cases[0].expected = EvaluationSuite().cases[0].expected
            }
        }
        let loadedDraft = Self.loadDraft(from: activeDirectory, canonicalSuite: initialSuite)
        var restoredHistorySequence = Self.maximumRunHistorySequence(
            catalog: bootstrap.catalog, supportDirectory: base
        )
        let snapshotRecovery = Self.recoverSnapshotRuns(
            catalog: bootstrap.catalog, supportDirectory: base, historySequence: &restoredHistorySequence
        )
        var loadedRuns = Self.loadRuns(
            from: activeDirectory.appending(path: "Runs", directoryHint: .isDirectory),
            projectID: initialProjectID,
            suiteID: initialSuiteID
        )
        let recovery = Self.recoverInterruptedRun(
            from: activeDirectory.appending(path: "active-run.json"),
            runsDirectory: activeDirectory.appending(path: "Runs", directoryHint: .isDirectory),
            existingRuns: loadedRuns.runs,
            minimumHistorySequence: restoredHistorySequence
        )
        if let recoveredRun = recovery.run {
            loadedRuns.runs.append(recoveredRun)
            loadedRuns.runs.sort { ($0.historySequence ?? 0, $0.startedAt) > ($1.historySequence ?? 0, $1.startedAt) }
        }
        let loadedJudgeConnections = EvaluationWorkspaceStatePersistence.loadJudgeConnections(
            from: base.appending(path: "judge-connections.json")
        )
        let loadedLocalState = EvaluationWorkspaceStatePersistence.loadSuiteLocalState(
            from: activeDirectory.appending(path: "state.json")
        )
        if [bootstrap.failure, legacySuite.failure, loadedSuite.failure, loadedDraft.failure, loadedRuns.failure,
            recovery.failure, snapshotRecovery.failure, loadedJudgeConnections.failure,
            loadedLocalState.failure].contains(where: { $0 != nil }) {
            startupDiagnosticFailure = .storage
        }
        let initialNotice = [startupNotice, legacySuite.notice, loadedSuite.notice, loadedSuite.persistenceBlocker,
                             loadedDraft.notice, loadedRuns.notice, recovery.notice,
                             snapshotRecovery.notice,
                             loadedJudgeConnections.notice, loadedLocalState.notice]
            .compactMap { $0 }
            .joined(separator: "\n")
        workspace = bootstrap.catalog
        selectedProjectID = initialProjectID
        selectedSuiteID = initialSuiteID
        suiteLocalState = loadedLocalState.state
        suiteLocalStatePersistenceBlocker = loadedLocalState.persistenceBlocker
        judgeConnections = loadedJudgeConnections.connections
        suite = initialSuite
        draftSuite = loadedDraft.suite ?? initialSuite
        persistedEditorDraft = loadedDraft.suite
        runs = loadedRuns.runs
        latestRunHistorySequence = max(restoredHistorySequence, recovery.run?.historySequence ?? 0,
                                       recovery.pending?.completedRun?.historySequence ?? 0)
        activeRun = recovery.pending?.summary
        activeRunSuite = recovery.pending?.suite
        activeRunEvidence = recovery.pending?.subjectEvidence
        activeRunResults = recovery.pending?.results ?? []
        unsavedRun = recovery.pending?.completedRun
        if loadPendingCompletedRuns() != nil { startupDiagnosticFailure = .storage }
        if let pendingCompletedRuns {
            let pendingIDs = Set(pendingCompletedRuns.runs.map(\.id))
            runs.removeAll { pendingIDs.contains($0.id) }
        }
        completedSamples = recovery.pending?.summary.completedSamples ?? 0
        totalSamples = recovery.pending?.summary.totalSamples ?? 0
        workspacePersistenceBlocker = catalogRecoveryAttempted && !catalogRecoveryCanPublish
            ? "The unreadable workspace catalog could not be preserved. Resolve the storage conflict and reopen the app before saving workspace changes."
            : loadedSuite.persistenceBlocker
        migrationNotice = bootstrap.notice
        notice = initialNotice.isEmpty ? nil : initialNotice
        do {
            if try loadSelectedSuite() != nil { startupDiagnosticFailure = .storage }
            let combinedNotice = [initialNotice.isEmpty ? nil : initialNotice, notice]
                .compactMap { $0 }
                .joined(separator: "\n")
            notice = combinedNotice.isEmpty ? nil : combinedNotice
        } catch {
            startupDiagnosticFailure = .storage
            notice = [initialNotice.isEmpty ? nil : initialNotice, error.localizedDescription]
                .compactMap { $0 }
                .joined(separator: "\n")
        }
        if migratedRubric || (loadedSuite.suite == nil && loadedSuite.notice == nil) {
            if !catalogRecoveryAttempted || catalogRecoveryCanPublish {
                if !saveSuite() {
                    startupDiagnosticFailure = startupDiagnosticFailure
                        ?? (validationIssue(for: draftSuite, includeModelReadiness: false) == nil ? .storage : .validation)
                }
            }
        }
    }

    var projects: [EvaluationProject] { workspace.projects }

    var selectedProject: EvaluationProject {
        workspace.projects.first { $0.id == selectedProjectID }
            ?? workspace.projects.first { !$0.isArchived }
            ?? workspace.projects[0]
    }

    var suiteRecords: [EvaluationSuiteRecord] { selectedProject.suites }

    var selectedSuiteRecord: EvaluationSuiteRecord {
        selectedProject.suites.first { $0.id == selectedSuiteID }
            ?? selectedProject.suites.first { !$0.isArchived }
            ?? selectedProject.suites[0]
    }

    var activeBaselineApproval: EvaluationBaselineApproval? {
        suiteLocalState.baselineApprovals.last { $0.isCurrent }
    }

    /// Creates and selects a project containing an empty suite or the chosen starter, returning the new project ID.
    /// Requires an idle workspace and a recoverable current draft; catalog failure attempts to remove the staged project.
    @discardableResult
    func createProject(name: String, starter: EvaluationStarterPack? = nil) throws -> UUID {
        try requireIdle()
        try preserveCurrentDraftBeforeWorkspaceChange()
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw EvaluationStoreError.invalidSuite("Project name cannot be empty.") }
        var newSuite = starter?.makeSuite() ?? EvaluationSuite()
        if starter == nil { newSuite.cases = [] }
        newSuite.id = UUID()
        let now = Date()
        let projectID = UUID()
        let record = EvaluationSuiteRecord(
            id: newSuite.id, name: newSuite.name, createdAt: now, updatedAt: now,
            archivedAt: nil, repositoryDefinitionPath: nil, lastRepositoryRevision: nil
        )
        let project = EvaluationProject(
            id: projectID, name: trimmed, createdAt: now, updatedAt: now,
            archivedAt: nil, repository: nil, selectedSuiteID: newSuite.id, suites: [record]
        )
        let directory = EvaluationWorkspacePersistence.suiteDirectory(
            supportDirectory: supportDirectory, projectID: projectID, suiteID: newSuite.id
        )
        try EvaluationWorkspacePersistence.createSuiteDirectories(at: directory)
        try CanonicalJSON.data(for: newSuite).write(to: directory.appending(path: "suite.json"), options: .atomic)
        let previousWorkspace = workspace
        workspace.projects.append(project)
        do {
            try persistWorkspace()
        } catch {
            workspace = previousWorkspace
            // This project was never published. Its newly staged suite is not
            // reachable from the restored catalog and can be removed safely.
            try? FileManager.default.removeItem(at: directory.deletingLastPathComponent().deletingLastPathComponent())
            throw error
        }
        try switchWorkspace(projectID: projectID, suiteID: newSuite.id)
        return projectID
    }

    /// Copies a project's active suites, matching drafts, and attachment files under new IDs.
    /// Returns the unselected copy's ID; staging cleanup is attempted if any source read or catalog save fails.
    @discardableResult
    func duplicateProject(id: UUID) throws -> UUID {
        try requireIdle()
        guard let source = workspace.projects.first(where: { $0.id == id }) else {
            throw EvaluationWorkspaceError.missingProject
        }
        let newProjectID = UUID()
        let now = Date()
        var copiedRecords: [EvaluationSuiteRecord] = []
        let stagedProjectDirectory = supportDirectory
            .appending(path: "Projects", directoryHint: .isDirectory)
            .appending(path: newProjectID.uuidString, directoryHint: .isDirectory)
        do {
            let activeRecords = source.suites.filter { !$0.isArchived }
            guard !activeRecords.isEmpty else { throw EvaluationWorkspaceError.missingSuite }
            for sourceRecord in activeRecords {
                let sourceDirectory = EvaluationWorkspacePersistence.suiteDirectory(
                    supportDirectory: supportDirectory, projectID: source.id, suiteID: sourceRecord.id
                )
                let snapshot = try duplicationSnapshot(
                    from: sourceDirectory, projectID: source.id, suiteID: sourceRecord.id
                )
                var copiedSuite = snapshot.canonical
                copiedSuite.id = UUID()
                copiedSuite.name += " copy"
                let target = EvaluationWorkspacePersistence.suiteDirectory(
                    supportDirectory: supportDirectory, projectID: newProjectID, suiteID: copiedSuite.id
                )
                try Self.writeDuplicatedSuite(
                    copiedSuite, draft: snapshot.draft, from: sourceDirectory, to: target
                )
                copiedRecords.append(.init(
                    id: copiedSuite.id, name: copiedSuite.name, createdAt: now, updatedAt: now,
                    archivedAt: nil, repositoryDefinitionPath: nil, lastRepositoryRevision: nil
                ))
            }
            guard let first = copiedRecords.first else { throw EvaluationWorkspaceError.missingSuite }
            let project = EvaluationProject(
                id: newProjectID, name: source.name + " copy", createdAt: now, updatedAt: now,
                archivedAt: nil, repository: nil, selectedSuiteID: first.id, suites: copiedRecords
            )
            let previousWorkspace = workspace
            workspace.projects.append(project)
            do {
                try persistWorkspace()
            } catch {
                workspace = previousWorkspace
                throw error
            }
            return newProjectID
        } catch {
            try? FileManager.default.removeItem(at: stagedProjectDirectory)
            throw error
        }
    }

    /// Persists a trimmed, nonempty project name while idle, restoring the catalog in memory on failure.
    func renameProject(id: UUID, name: String) throws {
        try requireIdle()
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw EvaluationStoreError.invalidSuite("Project name cannot be empty.") }
        guard let index = workspace.projects.firstIndex(where: { $0.id == id }) else {
            throw EvaluationWorkspaceError.missingProject
        }
        let previousWorkspace = workspace
        workspace.projects[index].name = trimmed
        workspace.projects[index].updatedAt = Date()
        do {
            try persistWorkspace()
        } catch {
            workspace = previousWorkspace
            throw error
        }
    }

    /// Archives a project while idle, switching away first when it is selected.
    /// Throws if the project is missing or archiving it would leave no active project.
    func archiveProject(id: UUID) throws {
        try requireIdle()
        guard workspace.projects.contains(where: { $0.id == id }) else {
            throw EvaluationWorkspaceError.missingProject
        }
        guard workspace.projects.count(where: { !$0.isArchived && $0.id != id }) > 0 else {
            throw EvaluationStoreError.resourceConflict("Keep at least one active project.")
        }
        if selectedProjectID == id,
           let replacement = workspace.projects.first(where: { !$0.isArchived && $0.id != id }) {
            try switchWorkspace(
                projectID: replacement.id,
                suiteID: replacement.selectedSuiteID
            ) { workspace in
                guard let index = workspace.projects.firstIndex(where: { $0.id == id }) else { return }
                workspace.projects[index].archivedAt = Date()
                workspace.projects[index].updatedAt = Date()
            }
        } else {
            try updateProject(id) { project in
                project.archivedAt = Date()
                project.updatedAt = Date()
            }
        }
    }

    /// Restores a project's catalog visibility without changing selection, suite archive flags, or saved evidence.
    /// Missing projects, busy/read-only workspaces and catalog write failures leave the archive intact.
    func restoreProject(id: UUID) throws {
        try requireIdle()
        guard let project = workspace.projects.first(where: { $0.id == id }) else {
            throw EvaluationWorkspaceError.missingProject
        }
        guard project.isArchived else { return }
        guard project.suites.contains(where: { !$0.isArchived }) else {
            throw EvaluationStoreError.resourceConflict("Restore a suite in this project before restoring the project.")
        }
        try updateProject(id) { project in
            project.archivedAt = nil
            project.updatedAt = Date()
        }
    }

    /// Reuses the bounded import and image decoder without writing to the active suite.
    nonisolated static func playgroundImage(_ url: URL) throws -> PreparedAttachment {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let type = UTType(filenameExtension: url.pathExtension), type.conforms(to: .image),
              let mime = type.preferredMIMEType else { throw ImportError.unsupportedType }
        let data = try EvaluationAttachmentStorage.readImportFile(at: url, isImage: true, maximumBytes: maximumImageBytes)
        return try prepareAttachment(id: UUID(), name: url.lastPathComponent, mediaType: mime, data: data)
    }

    /// Creates and selects a fresh suite in the current project and returns its ID.
    /// Without a starter or document draft the suite is empty. Failed staging or catalog publication removes the new directory.
    @discardableResult
    func createSuite(name: String, starter: EvaluationStarterPack? = nil, documentDraft: EvaluationDocumentDraft? = nil,
                     playground: EvaluationSuite? = nil, image: PreparedAttachment? = nil) throws -> UUID {
        try requireIdle()
        try preserveCurrentDraftBeforeWorkspaceChange()
        if let documentDraft, documentDraft.projectID != selectedProjectID {
            throw EvaluationStoreError.invalidSuite("Open the document draft's original project before creating its suite.")
        }
        var newSuite = try documentDraft?.makeSuite() ?? starter?.makeSuite() ?? playground ?? EvaluationSuite()
        if let playground {
            guard documentDraft == nil, starter == nil, playground.attachments == (image.map { [$0.attachment] } ?? []) else {
                throw EvaluationStoreError.invalidSuite("The Playground snapshot no longer matches its inputs.")
            }
        } else if image != nil {
            throw ImportError.unreadableImage
        } else if documentDraft == nil, starter == nil { newSuite.cases = [] }
        if documentDraft == nil { newSuite.id = UUID() }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { newSuite.name = trimmed }
        if documentDraft != nil || playground != nil, let issue = validationIssue(for: newSuite, includeModelReadiness: false) {
            throw EvaluationStoreError.invalidSuite(issue)
        }
        let now = Date()
        let record = EvaluationSuiteRecord(
            id: newSuite.id, name: newSuite.name, createdAt: now, updatedAt: now,
            archivedAt: nil, repositoryDefinitionPath: nil, lastRepositoryRevision: nil
        )
        let directory = EvaluationWorkspacePersistence.suiteDirectory(
            supportDirectory: supportDirectory, projectID: selectedProjectID, suiteID: newSuite.id
        )
        let directoryExisted = FileManager.default.fileExists(atPath: directory.path)
        if documentDraft != nil, directoryExisted {
            let published = workspace.projects.contains { $0.id == selectedProjectID && $0.suites.contains { $0.id == newSuite.id } }
            let suiteFile = directory.appending(path: "suite.json")
            if FileManager.default.fileExists(atPath: suiteFile.path) {
                let saved = try CanonicalJSON.decode(EvaluationSuite.self, from: Data(contentsOf: suiteFile))
                guard saved == newSuite else { throw EvaluationStoreError.resourceConflict("The draft's destination already contains a different suite. Open that suite before retrying.") }
                if published {
                    try switchWorkspace(projectID: selectedProjectID, suiteID: newSuite.id)
                    return newSuite.id
                }
            } else {
                let entries = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey])
                guard !published, try entries.allSatisfy({ entry in
                    guard ["Attachments", "Runs"].contains(entry.lastPathComponent) else { return false }
                    let attributes = try entry.resourceValues(forKeys: [.isDirectoryKey])
                    guard attributes.isDirectory == true else { return false }
                    return try FileManager.default.contentsOfDirectory(atPath: entry.path).isEmpty
                }) else { throw EvaluationStoreError.resourceConflict("The destination contains incomplete existing evidence. It was preserved; inspect it before retrying.") }
            }
        }
        do {
            try EvaluationWorkspacePersistence.createSuiteDirectories(at: directory)
            if let image { _ = try image.writeImage(in: directory.appending(path: "Attachments", directoryHint: .isDirectory)) }
            try CanonicalJSON.data(for: newSuite).write(to: directory.appending(path: "suite.json"), options: .atomic)
            try updateProject(selectedProjectID) { project in
                project.suites.append(record)
                project.selectedSuiteID = newSuite.id
                project.updatedAt = now
            }
        } catch {
            if !directoryExisted { try? FileManager.default.removeItem(at: directory) }
            throw error
        }
        try switchWorkspace(projectID: selectedProjectID, suiteID: newSuite.id)
        return newSuite.id
    }

    /// Registers a coordinator-owned feature suite without changing the
    /// developer's visible project, suite, draft, or navigation selection.
    /// Reusing an ID with changed requirements requires an explicit new suite
    /// revision and is never an implicit mutation during execution.
    @discardableResult
    func ensureFeatureSuite(
        projectID: UUID,
        suite featureSuite: EvaluationSuite,
        executionOwnerID: UUID? = nil
    ) throws -> String {
        try requireIdle(ownerID: executionOwnerID)
        guard let projectIndex = workspace.projects.firstIndex(where: {
            $0.id == projectID && !$0.isArchived
        }) else { throw EvaluationWorkspaceError.missingProject }
        if let issue = validationIssue(for: featureSuite, includeModelReadiness: false, includeSubjectModelConfiguration: false) {
            throw EvaluationStoreError.invalidSuite(issue)
        }
        let revision = try Self.revision(for: featureSuite)
        let directory = EvaluationWorkspacePersistence.suiteDirectory(
            supportDirectory: supportDirectory, projectID: projectID, suiteID: featureSuite.id
        )
        if let record = workspace.projects[projectIndex].suites.first(where: { $0.id == featureSuite.id }) {
            guard !record.isArchived,
                  let saved = try? CanonicalJSON.decode(
                    EvaluationSuite.self,
                    from: Data(contentsOf: directory.appending(path: "suite.json"))
                  ), saved.id == featureSuite.id,
                  try Self.revision(for: saved) == revision else {
                throw EvaluationStoreError.resourceConflict(
                    "The app feature suite ID already has different saved requirements. Create a new revision for the next run."
                )
            }
            return revision
        }
        guard !FileManager.default.fileExists(atPath: directory.path) else {
            throw EvaluationStoreError.resourceConflict(
                "An unregistered suite directory already uses this app feature suite ID."
            )
        }
        let now = Date()
        var updatedWorkspace = workspace
        updatedWorkspace.projects[projectIndex].suites.append(EvaluationSuiteRecord(
            id: featureSuite.id, name: featureSuite.name,
            createdAt: now, updatedAt: now, archivedAt: nil,
            repositoryDefinitionPath: nil, lastRepositoryRevision: nil
        ))
        updatedWorkspace.projects[projectIndex].updatedAt = now
        do {
            try EvaluationWorkspacePersistence.createSuiteDirectories(at: directory)
            try CanonicalJSON.data(for: featureSuite).write(
                to: directory.appending(path: "suite.json"), options: .atomic
            )
            try workspaceCatalogWriter(updatedWorkspace, supportDirectory)
            workspace = updatedWorkspace
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw EvaluationStoreError.persistence(
                "The app feature suite could not be registered: \(error.localizedDescription)"
            )
        }
        return revision
    }

    /// Copies a suite's canonical definition, compatible draft, and attachment files under a new suite ID.
    /// Registers the copy without selecting it and attempts to remove staged files if duplication fails.
    @discardableResult
    func duplicateSuite(id: UUID) throws -> UUID {
        try requireIdle()
        guard let sourceRecord = selectedProject.suites.first(where: { $0.id == id }) else {
            throw EvaluationWorkspaceError.missingSuite
        }
        let sourceDirectory = EvaluationWorkspacePersistence.suiteDirectory(
            supportDirectory: supportDirectory, projectID: selectedProjectID, suiteID: id
        )
        let snapshot = try duplicationSnapshot(
            from: sourceDirectory, projectID: selectedProjectID, suiteID: sourceRecord.id
        )
        var copied = snapshot.canonical
        copied.id = UUID()
        copied.name += " copy"
        let target = EvaluationWorkspacePersistence.suiteDirectory(
            supportDirectory: supportDirectory, projectID: selectedProjectID, suiteID: copied.id
        )
        do {
            try Self.writeDuplicatedSuite(
                copied, draft: snapshot.draft, from: sourceDirectory, to: target
            )
            let now = Date()
            try updateProject(selectedProjectID) { project in
                project.suites.append(.init(
                    id: copied.id, name: copied.name, createdAt: now, updatedAt: now,
                    archivedAt: nil, repositoryDefinitionPath: nil, lastRepositoryRevision: nil
                ))
                project.updatedAt = now
            }
        } catch {
            try? FileManager.default.removeItem(at: target)
            throw error
        }
        return copied.id
    }

    /// Renames the selected suite, allowing metadata edits to blank definitions without making them runnable.
    /// Throws for another suite ID, a busy workspace or an unsuccessful save; blank-suite failures restore all prior files and drafts.
    func renameSuite(id: UUID, name: String) throws {
        try requireIdle()
        guard id == selectedSuiteID else { throw EvaluationStoreError.resourceConflict("Switch to the suite before renaming it.") }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw EvaluationStoreError.invalidSuite("Suite name cannot be empty.") }
        if suite.cases.isEmpty, draftSuite.cases.isEmpty {
            try renameBlankSuite(to: trimmed)
            return
        }
        draftSuite.name = trimmed
        guard saveSuite() else { throw EvaluationStoreError.invalidSuite(notice ?? "The suite could not be saved.") }
    }

    /// Changes only an empty canonical definition's name and rebases its unfinished draft without adopting other edits.
    /// The existing rollback snapshot protects canonical content, linked metadata, catalog and draft on any write failure.
    private func renameBlankSuite(to name: String) throws {
        let snapshot = try candidateAdoptionSnapshot()
        draftSaveTask?.cancel()
        draftSaveTask = nil
        isDraftSavePending = false
        var renamed = suite
        renamed.name = name
        var renamedDraft = draftSuite
        renamedDraft.name = name
        do {
            try persistRepositoryDefinitionIfLinked(renamed)
            try CanonicalJSON.data(for: renamed).write(to: suiteDirectory.appending(path: "suite.json"), options: .atomic)
            try updateSelectedSuiteRecord { record in
                record.name = name
                record.updatedAt = Date()
            }
            let draft = SuiteDraftRecord(canonicalRevision: try Self.revision(for: renamed), suite: renamedDraft)
            try CanonicalJSON.data(for: draft).write(to: draftSuiteURL, options: .atomic)
            suite = renamed
            draftSuite = renamedDraft
            persistedEditorDraft = renamedDraft
            draftSaveFailed = false
            latestJudgeCheck = nil
        } catch {
            try restoreCandidateAdoption(snapshot, failureMessage: "The blank suite could not be renamed.")
            throw error
        }
    }

    /// Archives a suite while idle, selecting an active replacement when necessary.
    /// Throws if the suite is missing or it is the project's last active suite.
    func archiveSuite(id: UUID) throws {
        try requireIdle()
        let project = selectedProject
        guard project.suites.contains(where: { $0.id == id }) else {
            throw EvaluationWorkspaceError.missingSuite
        }
        guard project.suites.count(where: { !$0.isArchived && $0.id != id }) > 0 else {
            throw EvaluationStoreError.resourceConflict("Keep at least one active suite in the project.")
        }
        if id == selectedSuiteID,
           let replacement = project.suites.first(where: { !$0.isArchived && $0.id != id }) {
            try switchWorkspace(
                projectID: selectedProjectID,
                suiteID: replacement.id
            ) { workspace in
                guard let projectIndex = workspace.projects.firstIndex(where: { $0.id == project.id }),
                      let suiteIndex = workspace.projects[projectIndex].suites.firstIndex(where: {
                          $0.id == id
                      }) else { return }
                workspace.projects[projectIndex].suites[suiteIndex].archivedAt = Date()
                workspace.projects[projectIndex].updatedAt = Date()
            }
        } else {
            try updateProject(project.id) { project in
                guard let index = project.suites.firstIndex(where: { $0.id == id }) else { return }
                project.suites[index].archivedAt = Date()
                project.updatedAt = Date()
            }
        }
    }

    /// Restores one suite by stable project and suite IDs without selecting it or rewriting its files.
    /// Also permits child recovery in archived projects; the project remains archived until restored separately.
    func restoreSuite(id: UUID, projectID: UUID) throws {
        try requireIdle()
        guard let project = workspace.projects.first(where: { $0.id == projectID }) else {
            throw EvaluationWorkspaceError.missingProject
        }
        guard let record = project.suites.first(where: { $0.id == id }) else {
            throw EvaluationWorkspaceError.missingSuite
        }
        guard record.isArchived else { return }
        try updateProject(projectID) { project in
            guard let index = project.suites.firstIndex(where: { $0.id == id }) else { return }
            project.suites[index].archivedAt = nil
            project.suites[index].updatedAt = Date()
            project.updatedAt = Date()
        }
    }

    /// Selects an active project and suite, preserving the outgoing draft and local decisions.
    /// Throws when execution or file work prevents switching, or either workspace cannot be loaded or saved.
    func switchWorkspace(projectID: UUID, suiteID: UUID) throws {
        try switchWorkspace(projectID: projectID, suiteID: suiteID) { _ in }
    }

    /// Loads a new selection and persists its catalog change together with the supplied mutation.
    /// Restores the prior in-memory selection and execution state if loading or publication fails.
    private func switchWorkspace(
        projectID: UUID,
        suiteID: UUID,
        catalogMutation: (inout EvaluationWorkspaceCatalog) -> Void
    ) throws {
        try requireWorkspaceWritable()
        try retryUnsavedRun()
        if isRunning || activeRun != nil { throw EvaluationStoreError.runBusy }
        try requireNoReassessmentMutation()
        if isProcessingFiles || isImportingFiles { throw EvaluationStoreError.fileOperationBusy }
        // Retry recovery before saving. A suite with unpreserved state may be
        // left safely as long as its empty fallback never replaces that file.
        if suiteLocalStatePersistenceBlocker != nil {
            try? retrySuiteLocalStateRecoveryIfNeeded()
        }
        guard let project = workspace.projects.first(where: { $0.id == projectID }),
              !project.isArchived else { throw EvaluationWorkspaceError.missingProject }
        guard project.suites.contains(where: { $0.id == suiteID && !$0.isArchived }) else {
            throw EvaluationWorkspaceError.missingSuite
        }
        if projectID == selectedProjectID, suiteID == selectedSuiteID { return }
        try preserveCurrentDraftBeforeWorkspaceChange()
        if suiteLocalStatePersistenceBlocker == nil {
            try persistSuiteLocalState()
        }
        let previousWorkspace = workspace
        let previousProjectID = selectedProjectID
        let previousSuiteID = selectedSuiteID
        let previousSuite = suite
        let previousDraft = draftSuite
        let previousRuns = runs
        let previousLocalState = suiteLocalState
        let previousJudgeCheck = latestJudgeCheck
        let previousLocalStatePersistenceBlocker = suiteLocalStatePersistenceBlocker
        let previousNotice = notice
        let previousSelection = selection
        let previousActiveRun = activeRun
        let previousActiveRunSuite = activeRunSuite
        let previousActiveRunEvidence = activeRunEvidence
        let previousActiveRunResults = activeRunResults
        let previousUnsavedRun = unsavedRun
        let previousPendingCompletedRuns = pendingCompletedRuns
        let previousPendingCompletedRunsIsDurable = pendingCompletedRunsIsDurable
        let previousPendingCompletedRunsLoadError = pendingCompletedRunsLoadError
        let previousCompletedSamples = completedSamples
        let previousTotalSamples = totalSamples
        let previousIsRunning = isRunning
        let previousLiveResponse = liveResponse
        let previousDraftSaveFailed = draftSaveFailed
        let previousPersistedDraft = persistedEditorDraft
        do {
            selectedProjectID = projectID
            selectedSuiteID = suiteID
            try EvaluationWorkspacePersistence.createSuiteDirectories(at: suiteDirectory)
            try loadSelectedSuite()
            guard let projectIndex = workspace.projects.firstIndex(where: { $0.id == projectID }) else {
                throw EvaluationWorkspaceError.missingProject
            }
            workspace.projects[projectIndex].selectedSuiteID = suiteID
            workspace.selectedProjectID = projectID
            catalogMutation(&workspace)
            try persistWorkspace()
            selection = .overview
        } catch {
            workspace = previousWorkspace
            selectedProjectID = previousProjectID
            selectedSuiteID = previousSuiteID
            suite = previousSuite
            draftSuite = previousDraft
            persistedEditorDraft = previousPersistedDraft
            runs = previousRuns
            suiteLocalState = previousLocalState
            latestJudgeCheck = previousJudgeCheck
            suiteLocalStatePersistenceBlocker = previousLocalStatePersistenceBlocker
            notice = previousNotice
            selection = previousSelection
            activeRun = previousActiveRun
            activeRunSuite = previousActiveRunSuite
            activeRunEvidence = previousActiveRunEvidence
            activeRunResults = previousActiveRunResults
            unsavedRun = previousUnsavedRun
            pendingCompletedRuns = previousPendingCompletedRuns
            pendingCompletedRunsIsDurable = previousPendingCompletedRunsIsDurable
            pendingCompletedRunsLoadError = previousPendingCompletedRunsLoadError
            completedSamples = previousCompletedSamples
            totalSamples = previousTotalSamples
            isRunning = previousIsRunning
            liveResponse = previousLiveResponse
            draftSaveFailed = previousDraftSaveFailed
            try? persistWorkspace()
            throw error
        }
    }

    /// Preserve changed content before leaving without republishing an unchanged repository definition.
    private func preserveCurrentDraftBeforeWorkspaceChange() throws {
        guard saveEditorIfNeeded() else {
            throw EvaluationStoreError.persistence("The current suite draft could not be saved before switching workspaces.")
        }
    }

    /// Switches to the project's remembered suite, throwing if the project is missing or switching fails.
    func switchProject(id: UUID) throws {
        guard let project = workspace.projects.first(where: { $0.id == id }) else {
            throw EvaluationWorkspaceError.missingProject
        }
        try switchWorkspace(projectID: id, suiteID: project.selectedSuiteID)
    }

    /// Switches to an active suite in the current project using the draft-preserving workspace transition.
    func switchSuite(id: UUID) throws {
        try switchWorkspace(projectID: selectedProjectID, suiteID: id)
    }

    /// Resolves a stable evaluation target instead of assuming whichever suite
    /// happens to be visible when the request arrives. The native UI follows the
    /// selected target so progress and terminal evidence remain inspectable.
    func activateEvaluationTarget(projectID: UUID, suiteID: UUID) throws {
        if projectID == selectedProjectID, suiteID == selectedSuiteID {
            guard workspace.projects.contains(where: { project in
                project.id == projectID && !project.isArchived
                    && project.suites.contains(where: { $0.id == suiteID && !$0.isArchived })
            }) else {
                throw EvaluationWorkspaceError.missingSuite
            }
            return
        }
        try switchWorkspace(projectID: projectID, suiteID: suiteID)
    }

    /// Applies a project mutation and saves the catalog, restoring its prior in-memory value on failure.
    private func updateProject(_ id: UUID, mutation: (inout EvaluationProject) -> Void) throws {
        guard let index = workspace.projects.firstIndex(where: { $0.id == id }) else {
            throw EvaluationWorkspaceError.missingProject
        }
        let previousWorkspace = workspace
        mutation(&workspace.projects[index])
        do {
            try persistWorkspace()
        } catch {
            workspace = previousWorkspace
            throw error
        }
    }

    /// Writes the workspace catalog through the configured writer, wrapping write failures as persistence errors.
    /// Refuses to write while startup recovery has left a workspace persistence blocker.
    private func persistWorkspace() throws {
        try requireWorkspaceWritable()
        do {
            try workspaceCatalogWriter(workspace, supportDirectory)
        } catch {
            throw EvaluationStoreError.persistence(error.localizedDescription)
        }
    }

    /// Restores the selected suite's decisions, compatible draft, history, and recovery state.
    /// Applies uncontested repository changes, preserves conflicting drafts, and throws if required suite loading fails.
    /// Returns typed subsidiary load failures even when usable fallback state was restored.
    @discardableResult
    private func loadSelectedSuite() throws -> EvaluationWorkspaceLoadFailure? {
        // Repository parsing and refresh may fail. Keep the selected suite's
        // durable decisions in memory before any of those operations can throw.
        let loadedLocalState = EvaluationWorkspaceStatePersistence.loadSuiteLocalState(from: suiteStateURL)
        suiteLocalState = loadedLocalState.state
        suiteLocalStatePersistenceBlocker = loadedLocalState.persistenceBlocker
        let loaded = EvaluationWorkspaceStatePersistence.loadSuite(from: suiteDirectory, expectedSuiteID: selectedSuiteID)
        guard var canonical = loaded.suite, canonical.id == selectedSuiteID else {
            throw EvaluationWorkspaceError.missingSuite
        }
        let localDraft = Self.loadDraft(from: suiteDirectory, canonicalSuite: canonical)
        let hasChangedLocalDraft = localDraft.suite.map { $0 != canonical } == true
        let repositoryConflict = hasChangedLocalDraft ? try repositoryDefinitionChangedOutsideApp() : false
        if !repositoryConflict {
            canonical = try applyingRepositoryChanges(to: canonical)
        }
        let draft = repositoryConflict
            ? localDraft
            : Self.loadDraft(from: suiteDirectory, canonicalSuite: canonical)
        var loadedRuns = Self.loadRuns(
            from: runsDirectory,
            projectID: selectedProjectID,
            suiteID: selectedSuiteID
        )
        let recovery = Self.recoverInterruptedRun(
            from: activeRunURL,
            runsDirectory: runsDirectory,
            existingRuns: loadedRuns.runs,
            minimumHistorySequence: latestRunHistorySequence
        )
        if let recoveredRun = recovery.run {
            loadedRuns.runs.append(recoveredRun)
            loadedRuns.runs.sort { ($0.historySequence ?? 0, $0.startedAt) > ($1.historySequence ?? 0, $1.startedAt) }
        }
        suite = canonical
        latestJudgeCheck = nil
        draftSuite = draft.suite ?? canonical
        persistedEditorDraft = draft.suite
        runs = loadedRuns.runs
        latestRunHistorySequence = max(latestRunHistorySequence, recovery.run?.historySequence ?? 0,
                                       recovery.pending?.completedRun?.historySequence ?? 0)
        activeRun = recovery.pending?.summary
        activeRunSuite = recovery.pending?.suite
        activeRunEvidence = recovery.pending?.subjectEvidence
        activeRunResults = recovery.pending?.results ?? []
        unsavedRun = recovery.pending?.completedRun
        completedSamples = recovery.pending?.summary.completedSamples ?? 0
        let pendingFailure = loadPendingCompletedRuns()
        if let pendingCompletedRuns {
            let pendingIDs = Set(pendingCompletedRuns.runs.map(\.id))
            runs.removeAll { pendingIDs.contains($0.id) }
        }
        totalSamples = recovery.pending?.summary.totalSamples ?? 0
        try migrateLegacyReviewSourcesIfNeeded()
        let repositoryNotice = repositoryConflict
            ? "The repository suite changed while this suite has an autosaved local draft. Both versions were preserved; review them before saving."
            : nil
        let messages = [
            loaded.notice,
            draft.notice,
            loadedRuns.notice,
            recovery.notice,
            loadedLocalState.notice,
            repositoryNotice
        ]
            .compactMap { $0 }
            .joined(separator: "\n")
        notice = messages.isEmpty ? nil : messages
        return [loadedLocalState.failure, loaded.failure, localDraft.failure, draft.failure,
                loadedRuns.failure, recovery.failure, pendingFailure].compactMap { $0 }.first
    }

    // MARK: Judge connections, reassessment, and human approval

    /// Validates and persists judge metadata, then saves any supplied API key in Keychain.
    /// Requires an effective key when configured and attempts to restore metadata and credentials if key storage fails.
    func saveJudgeConnection(_ connection: EvaluationJudgeConnection, apiKey: String?) throws {
        if let issue = connection.validationIssue { throw EvaluationStoreError.invalidSuite(issue) }
        var storedConnection = connection
        // Check evidence belongs to this store. A settings draft can itself be stale.
        let existing = judgeConnections.first { $0.id == connection.id }
        let retainCheck = apiKey == nil && existing?.disclosureDigest == connection.disclosureDigest
        storedConnection.lastCheckedAt = retainCheck ? existing?.lastCheckedAt : nil
        storedConnection.lastCheckMessage = retainCheck ? existing?.lastCheckMessage : nil
        let previousSecret: Data?
        if apiKey != nil || connection.requiresAPIKey {
            previousSecret = try EvaluationJudgeCredentialStore.snapshot(connectionID: connection.id)
        } else {
            previousSecret = nil
        }
        if connection.requiresAPIKey {
            let effectiveSecret = try apiKey ?? EvaluationJudgeCredentialStore.load(connection: connection)
            guard effectiveSecret?.isEmpty == false else {
                throw EvaluationStoreError.invalidSuite("Enter an API key for this judge connection.")
            }
        }
        let previousConnections = judgeConnections
        var updatedConnections = judgeConnections
        if let index = updatedConnections.firstIndex(where: { $0.id == connection.id }) {
            updatedConnections[index] = storedConnection
        } else {
            updatedConnections.append(storedConnection)
        }
        try persistJudgeConnections(updatedConnections)
        do {
            if let apiKey {
                try EvaluationJudgeCredentialStore.save(apiKey, connection: storedConnection)
            }
        } catch {
            try? persistJudgeConnections(previousConnections)
            try? EvaluationJudgeCredentialStore.restore(previousSecret, connectionID: connection.id)
            throw error
        }
        judgeConnections = updatedConnections
        pendingConnectionChecks[connection.id] = nil
        if latestJudgeCheck?.connectionID == connection.id,
           apiKey != nil || existing != storedConnection {
            latestJudgeCheck = nil
        }
    }

    /// Deletes unused judge metadata and its Keychain secret.
    /// Throws when a saved suite references the connection; credential failure triggers restoration attempts.
    func deleteJudgeConnection(id: UUID) throws {
        for project in workspace.projects {
            for record in project.suites {
                let directory = EvaluationWorkspacePersistence.suiteDirectory(
                    supportDirectory: supportDirectory, projectID: project.id, suiteID: record.id
                )
                guard let suite = EvaluationWorkspaceStatePersistence.loadSuite(
                    from: directory, expectedSuiteID: record.id
                ).suite else {
                    throw EvaluationStoreError.resourceConflict(
                        "Cannot check judge use in “\(record.name)”. Restore the saved suite before deleting this connection."
                    )
                }
                if suite.judgeConfiguration.connectionID == id {
                    throw EvaluationStoreError.resourceConflict("Choose another judge for every suite before deleting this connection.")
                }
            }
        }
        let previousConnections = judgeConnections
        let previousSecret = try EvaluationJudgeCredentialStore.snapshot(connectionID: id)
        let updatedConnections = judgeConnections.filter { $0.id != id }
        try persistJudgeConnections(updatedConnections)
        do {
            try EvaluationJudgeCredentialStore.restore(nil, connectionID: id)
        } catch {
            try? persistJudgeConnections(previousConnections)
            try? EvaluationJudgeCredentialStore.restore(previousSecret, connectionID: id)
            throw error
        }
        judgeConnections = updatedConnections
        pendingConnectionChecks[id] = nil
        if latestJudgeCheck?.connectionID == id { latestJudgeCheck = nil }
    }

    /// A save (including a key change), deletion or newer check invalidates this request.
    func checkJudgeConnection(
        id: UUID, client: EvaluationCompatibleJudgeClient = .init()
    ) async throws -> EvaluationJudgeConnectionCheck {
        guard let connection = judgeConnections.first(where: { $0.id == id }) else {
            throw EvaluationStoreError.resourceNotFound("Judge connection")
        }
        let resolved = EvaluationResolvedJudgeConnection(
            connection: connection, apiKey: try EvaluationJudgeCredentialStore.load(connection: connection)
        )
        let request = UUID()
        pendingConnectionChecks[id] = request
        defer {
            if pendingConnectionChecks[id] == request { pendingConnectionChecks[id] = nil }
        }
        let result = try await client.checkConnection(resolved)
        guard pendingConnectionChecks[id] == request,
              let index = judgeConnections.firstIndex(where: { $0.id == id }) else {
            throw EvaluationStoreError.resourceConflict("The judge connection changed or a newer check started. Check again.")
        }
        var updatedConnections = judgeConnections
        updatedConnections[index].lastCheckedAt = result.checkedAt
        updatedConnections[index].lastCheckMessage = result.message
        try persistJudgeConnections(updatedConnections)
        judgeConnections = updatedConnections
        return result
    }

    var externalJudgeDisclosure: String? {
        guard draftSuite.judgeConfiguration.usesExternalConnection,
              let id = draftSuite.judgeConfiguration.connectionID,
              let connection = judgeConnections.first(where: { $0.id == id }) else { return nil }
        let images = draftSuite.attachments.count { $0.kind == .image }
        let sentImages = draftSuite.judgeConfiguration.includeReferenceAttachments ? images : 0
        return "Intents will send each case's instructions, effective input, observed model-facing conversation (including retained prompts, responses, reasoning and tool content), candidate response, verified reference, bounded tool evidence"
            + (sentImages > 0 ? ", and \(sentImages) reference image\(sentImages == 1 ? "" : "s")" : "")
            + " to \(connection.name) at \(connection.baseURL)."
            + (images > 0 && sentImages == 0 ? " Reference images remain local." : "")
            + (draftSuite.hasDocumentCases ? " Document cases include retained source passages, case-specific scoring criteria, and user-reviewed reference answers." : "")
            + " No unrelated runs, application tool access, or telemetry are sent."
    }

    /// Records approval for the draft's exact external connection, attachment policy, and evidence-policy version.
    /// Attempts to save the suite; does nothing if the selected external connection is unavailable.
    func approveExternalJudgeDisclosure() {
        guard draftSuite.judgeConfiguration.usesExternalConnection,
              let connectionID = draftSuite.judgeConfiguration.connectionID,
              let connection = judgeConnections.first(where: { $0.id == connectionID }) else { return }
        draftSuite.judgeConfiguration.externalEvidenceApprovedAt = Date()
        draftSuite.judgeConfiguration.approvedConnectionID = connectionID
        draftSuite.judgeConfiguration.approvedIncludeReferenceAttachments =
            draftSuite.judgeConfiguration.includeReferenceAttachments
        draftSuite.judgeConfiguration.approvedConnectionDigest = connection.disclosureDigest
        draftSuite.judgeConfiguration.approvedEvidencePolicyVersion = EvaluationJudgeConfiguration.currentEvidencePolicyVersion
        _ = saveSuite()
    }

    /// Approves only the canonical disclosure inspected by an agent, rejecting pending draft edits before any mutation.
    /// The exact revision, destination digest, and attachment policy are committed together; save failures leave approval unchanged.
    func approveExternalJudgeDisclosure(expectedRevision: String, disclosureDigest: String) throws {
        guard Self.sameEditorContent(draftSuite, suite), pendingPromptEdits.isEmpty else {
            throw EvaluationStoreError.resourceConflict("Save or discard pending suite edits, then inspect the current disclosure before approval.")
        }
        guard expectedRevision == (try currentSuiteRevision()) else {
            throw EvaluationStoreError.staleRevision(current: try currentSuiteRevision())
        }
        try requireIdle()
        guard suite.judgeConfiguration.usesExternalConnection,
              let connectionID = suite.judgeConfiguration.connectionID,
              let connection = judgeConnections.first(where: { $0.id == connectionID }),
              connection.disclosureDigest == disclosureDigest else {
            throw EvaluationStoreError.resourceConflict("External judge disclosure changed. Inspect it again before approval.")
        }
        var approved = suite
        approved.judgeConfiguration.externalEvidenceApprovedAt = Date()
        approved.judgeConfiguration.approvedConnectionID = connectionID
        approved.judgeConfiguration.approvedIncludeReferenceAttachments = approved.judgeConfiguration.includeReferenceAttachments
        approved.judgeConfiguration.approvedConnectionDigest = disclosureDigest
        approved.judgeConfiguration.approvedEvidencePolicyVersion = EvaluationJudgeConfiguration.currentEvidencePolicyVersion
        try commitSuite(approved)
        draftSuite = approved
    }

    /// Rejudges a saved run from historical evidence and appends and selects the persisted assessment.
    /// Requires current external disclosure approval; completion runs on the main actor with an error message or nil.
    /// Admission failures complete immediately; cancellation leaves the saved assessment unchanged.
    func reassessRun(id: UUID, connectionID: UUID, completion: (@MainActor (String?) -> Void)? = nil) {
        guard !isClosing, !isRunning, !isReassessing, let runIndex = runs.firstIndex(where: { $0.id == id }) else {
            completion?("The saved run is unavailable or another operation is active.")
            return
        }
        do {
            try requireWorkspaceWritable()
        } catch {
            notice = error.localizedDescription
            completion?(error.localizedDescription)
            return
        }
        let run = runs[runIndex]
        isReassessing = true
        reassessmentTask = Task { [weak self] in
            guard let self else { return }
            var completionError: String?
            defer { completion?(completionError); isReassessing = false; reassessmentTask = nil }
            do {
                try Task.checkCancellation()
                let resolved = try resolvedJudge(connectionID: connectionID)
                let scoringSuite = suite
                var judgingSuite = scoringSuite
                judgingSuite.judgeConfiguration.mode = .connection
                judgingSuite.judgeConfiguration.connectionID = connectionID
                if !judgingSuite.judgeConfiguration.hasCurrentExternalEvidenceApproval(for: resolved.connection) {
                    throw EvaluationCompatibleJudgeError.disclosureNotApproved
                }
                let context = try reassessmentContext(for: run, scoringSuite: judgingSuite)
                let assessment = try await reassessmentService.reassess(
                    run: run,
                    suite: context.suite,
                    images: context.images,
                    resolved: resolved,
                    scoringContract: context.scoringContract,
                    subjectEvidenceDigest: context.evidence.digest
                )
                try Task.checkCancellation()
                try requireWorkspaceWritable()
                guard let currentIndex = runs.firstIndex(where: { $0.id == id }) else {
                    completionError = "The saved run was removed before reassessment could be saved."
                    return
                }
                var candidate = runs[currentIndex]
                candidate.assessments = (candidate.assessments ?? []) + [assessment]
                candidate.selectedAssessmentID = assessment.id
                try persistRun(candidate)
                runs[currentIndex] = candidate
                selection = .run(id)
            } catch is CancellationError {
            } catch {
                notice = "Could not reassess the saved responses: \(error.localizedDescription)"
                completionError = notice
            }
        }
    }

    /// Persists the chosen assessment for a saved run, restoring its prior selection if the write fails.
    /// Throws when the run or assessment is missing or workspace writes are blocked.
    func selectAssessment(runID: UUID, assessmentID: UUID) throws {
        try requireWorkspaceWritable()
        guard let index = runs.firstIndex(where: { $0.id == runID }),
              runs[index].assessments?.contains(where: { $0.id == assessmentID }) == true else {
            throw EvaluationStoreError.resourceNotFound("Assessment")
        }
        let previousSelectedAssessmentID = runs[index].selectedAssessmentID
        runs[index].selectedAssessmentID = assessmentID
        do {
            try persistRun(runs[index])
        } catch {
            runs[index].selectedAssessmentID = previousSelectedAssessmentID
            throw error
        }
    }

    // Review mutations share the suite-local atomic persistence and rollback path.
    /// Applies a throwing review mutation to a copy and commits the resulting suite-local state.
    func updateReviewState(_ mutation: (inout EvaluationReviewState) throws -> Void) throws {
        var candidate = suiteLocalState
        try mutation(&candidate.review)
        try commitReviewLocalState(candidate)
    }

    /// Persists replacement suite-local decisions, restoring the prior in-memory state on failure.
    func commitReviewLocalState(_ candidate: EvaluationSuiteLocalState) throws {
        let previous = suiteLocalState
        suiteLocalState = candidate
        do { try persistSuiteLocalState() }
        catch { suiteLocalState = previous; throw error }
        latestJudgeCheck = nil
    }

    /// Creates and saves a regression case from a current reviewed sample and verified expected text.
    /// Returns an existing case for the same review; throws for busy work, unavailable evidence, or an invalid candidate.
    func promoteReviewToCase(reviewID: UUID, expected: String) throws -> UUID {
        try requireWorkspaceWritable()
        guard !isRunning, !isReassessing, !isProcessingFiles else {
            throw EvaluationReviewError.invalid("Wait for the current operation to finish before adding a regression.")
        }
        guard let annotation = suiteLocalState.review.annotations.first(where: { $0.id == reviewID }),
              let sample = reviewSamples.first(where: { $0.run.id == annotation.runID && $0.sample.id == annotation.sampleID }) else {
            throw EvaluationReviewError.invalid("The reviewed source is no longer available.")
        }
        if let existing = draftSuite.cases.first(where: { $0.reviewSource?.reviewID == reviewID }) { return existing.id }
        try validateReviewImageEvidence(sample.run)
        applyPendingPromptEdits()
        let regression = try EvaluationReviewWorkflow.regression(annotation: annotation, sample: sample,
                                                                 suite: draftSuite, expected: expected)
        var candidate = draftSuite
        candidate.cases.append(regression)
        try commitSuite(candidate)
        draftSuite = candidate
        draftSaveTask?.cancel()
        draftSaveTask = nil
        isDraftSavePending = false
        return regression.id
    }

    /// Persist a human correction against the selected evidence without rewriting the automated assessment.
    /// A sheet also supplies the original target so switching projects, runs or sample content cannot redirect its edits.
    func markJudgmentIncorrect(
        runID: UUID,
        assessmentID: UUID,
        sampleID: UUID,
        correctedStatus: EvaluationResultStatus,
        correctedScore: Int?,
        reason: String,
        reviewer: String? = nil,
        collectAsJudgeCheck: Bool,
        reviewed: JudgmentTarget? = nil
    ) throws {
        let trimmed = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw EvaluationStoreError.invalidSuite("Explain why the judgment is incorrect.") }
        guard runs.count(where: { $0.id == runID }) == 1,
              let run = runs.first(where: { $0.id == runID }), run.suiteID == selectedSuiteID,
              let assessment = run.selectedAssessment, assessment.id == assessmentID,
              let target = JudgmentTarget.choices(in: run, projectID: selectedProjectID).first(where: { $0.id == sampleID }) else {
            throw EvaluationStoreError.resourceNotFound("Judgment")
        }
        if let reviewed, selection != .run(runID) || !reviewed.matches(target) {
            throw EvaluationStoreError.invalidSuite("This result changed. Reopen the saved reply before correcting it.")
        }
        guard correctedStatus != .error,
              correctedScore.map({ target.scores(for: correctedStatus).contains($0) }) ?? true else {
            throw EvaluationStoreError.invalidSuite("Choose a score that matches the correction or leave it blank.")
        }
        let sample = target.judgment
        if collectAsJudgeCheck {
            if let issue = target.collectionIssue(for: correctedStatus, retained: target.retainedExamples(in: suiteLocalState)) {
                throw EvaluationStoreError.invalidSuite(issue)
            }
            try EvaluationReviewWorkflow.validateJudgeAssessment(assessment, run: run)
            try validateReviewImageEvidence(run)
        }
        let correction = EvaluationHumanCorrection(
            id: UUID(), runID: runID, assessmentID: assessmentID, sampleID: sampleID,
            originalStatus: sample.status, originalScore: sample.score,
            correctedStatus: correctedStatus, correctedScore: correctedScore,
            reason: trimmed, reviewer: reviewer, createdAt: Date()
        )
        var candidateState = suiteLocalState
        candidateState.humanCorrections.append(correction)
        if collectAsJudgeCheck {
            let partition = EvaluationReviewJudgePartitions.existing(caseID: target.reply.caseID, state: candidateState, runs: runs)
            candidateState.reviewedJudgeExamples.append(.init(
                partition: partition, id: UUID(), sourceRunID: runID, sourceAssessmentID: assessmentID,
                sampleID: sampleID, expectedStatus: correctedStatus, reason: trimmed, createdAt: Date(),
                scoringContract: assessment.scoringContract,
                subjectEvidenceDigest: assessment.subjectEvidenceDigest
            ))
        }
        try commitReviewLocalState(candidateState)
    }

    /// Runs reviewed judge examples against a connection and publishes the latest report on the main actor.
    /// Invalid historical sources become source errors in the check input; completion receives an operation error or nil.
    func runJudgeChecks(connectionID: UUID, completion: (@MainActor (String?) -> Void)? = nil) {
        guard !isClosing, !isReassessing else {
            completion?("Another reassessment or judge check is active.")
            return
        }
        isReassessing = true
        latestJudgeCheck = nil
        reassessmentTask = Task { [weak self] in
            guard let self else { return }
            var completionError: String?
            defer { completion?(completionError); isReassessing = false; reassessmentTask = nil }
            do {
                try Task.checkCancellation()
                let resolved = try resolvedJudge(connectionID: connectionID)
                let checkedProjectID = selectedProjectID, checkedSuiteID = selectedSuiteID
                let checkedRevision = try currentSuiteRevision()
                let checkedExamples = suiteLocalState.reviewedJudgeExamples
                let checkedExamplesData = try CanonicalJSON.data(for: checkedExamples)
                let sources = checkedExamples.map { example -> EvaluationJudgeCheckSource in
                    do {
                        guard let run = self.runs.first(where: { $0.id == example.sourceRunID }),
                              let assessment = run.assessments?.first(where: { $0.id == example.sourceAssessmentID }) else {
                            throw EvaluationStoreError.resourceNotFound("Reviewed judge example")
                        }
                        try EvaluationReviewWorkflow.validateJudgeSource(example, run: run)
                        let context = try self.reassessmentContext(for: run, scoringSuite: self.suite)
                        guard example.subjectEvidenceDigest == nil
                                || example.subjectEvidenceDigest == context.evidence.digest,
                              example.scoringContract == nil
                                || example.scoringContract == assessment.scoringContract else {
                            throw EvaluationStoreError.resourceConflict(
                                "The reviewed example's saved evidence or scoring contract changed."
                            )
                        }
                        var replaySuite = context.suite
                        replaySuite.criteria = assessment.rubric
                        replaySuite.scoringMode = assessment.scoringContract?.scoringMode ?? run.scoringMode
                        return .init(
                            example: example, run: run, assessment: assessment,
                            suite: replaySuite, images: context.images, errorMessage: nil
                        )
                    } catch {
                        return .init(
                            example: example, run: nil, assessment: nil, suite: nil,
                            images: [], errorMessage: error.localizedDescription
                        )
                    }
                }
                let report = try await reassessmentService.checkJudge(
                    sources: sources,
                    resolved: resolved
                )
                try Task.checkCancellation()
                guard selectedProjectID == checkedProjectID, selectedSuiteID == checkedSuiteID,
                      try currentSuiteRevision() == checkedRevision,
                      try CanonicalJSON.data(for: suiteLocalState.reviewedJudgeExamples) == checkedExamplesData,
                      judgeConnections.first(where: { $0.id == connectionID }) == resolved.connection else {
                    throw EvaluationStoreError.resourceConflict("The suite, examples, or judge changed during checks. Run the checks again.")
                }
                latestJudgeCheck = report
            } catch is CancellationError {
            } catch {
                notice = "Could not run judge checks: \(error.localizedDescription)"
                completionError = notice
            }
        }
    }

    /// Approves a complete saved run and revokes earlier current approvals in suite-local state.
    /// Any supplied assessment must be complete and bound to the run scoring contract; AI rubrics always require one.
    /// Restores prior approvals if persistence fails.
    func approveBaseline(runID: UUID, assessmentID: UUID?, note: String? = nil) throws {
        guard let run = runs.first(where: { $0.id == runID }),
              !run.cancelled, !run.stoppedEarly, run.results.count == run.plannedResultCount,
              run.subjectEvidence?.hasValidDigest != false else {
            throw EvaluationStoreError.resourceConflict("Only a complete saved run can become a baseline.")
        }
        let scoringContract: EvaluationScoringContract
        if run.scoringMode == .modelJudge || assessmentID != nil {
            guard let assessmentID,
                  let assessment = run.assessments?.first(where: { $0.id == assessmentID }),
                  assessment.runID == run.id,
                  run.assessments?.count(where: { $0.id == assessmentID }) == 1,
                  assessment.samples.count == run.results.count,
                  Set(assessment.samples.map(\.sampleID)) == Set(run.results.map(\.id)),
                  assessment.samples.allSatisfy({ ($0.status == .passed || $0.status == .failed)
                    && $0.errorCategory == nil && $0.errorMessage == nil }),
                  (assessment.observedJudgeIdentities ?? [assessment.judge]).count == 1,
                  run.subjectEvidence == nil
                    || assessment.subjectEvidenceDigest == run.subjectEvidence?.digest else {
                throw EvaluationStoreError.resourceConflict("Choose a complete, fully scored assessment before approving the baseline.")
            }
            let derivedContract = try EvaluationScoringContract(
                scoringMode: run.scoringMode,
                rubricCriteria: run.scoringMode == .modelJudge ? assessment.rubric
                    .split(whereSeparator: \Character.isNewline)
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty } : [],
                judgePromptVersion: run.scoringMode == .modelJudge ? assessment.promptVersion : nil,
                judgePassingScore: run.scoringMode == .modelJudge ? assessment.passingScore : nil,
                cases: run.plannedCases ?? run.suiteDefinition?.cases ?? []
            )
            if let captured = assessment.scoringContract {
                guard captured == derivedContract else {
                    throw EvaluationStoreError.resourceConflict(
                        "The assessment's saved scoring contract does not match its rubric or judge policy."
                    )
                }
                scoringContract = captured
            } else {
                scoringContract = derivedContract
            }
            if run.scoringMode != .modelJudge, scoringContract != (try EvaluationScoringContract(run: run)) {
                throw EvaluationStoreError.resourceConflict("The selected assessment used a different scoring contract from the saved run.")
            }
        } else {
            scoringContract = try EvaluationScoringContract(run: run)
        }
        let now = Date()
        var candidateState = suiteLocalState
        for index in candidateState.baselineApprovals.indices where candidateState.baselineApprovals[index].isCurrent {
            candidateState.baselineApprovals[index].revokedAt = now
        }
        candidateState.baselineApprovals.append(.init(
            id: UUID(), runID: runID, assessmentID: assessmentID,
            suiteRevision: run.suiteRevision ?? "legacy", approvedAt: now,
            note: note, revokedAt: nil, scoringContract: scoringContract
        ))
        let previousState = suiteLocalState
        suiteLocalState = candidateState
        do {
            try persistSuiteLocalState()
        } catch {
            suiteLocalState = previousState
            throw error
        }
    }

    /// Freezes distinct trimmed candidate instructions, suite digests, and balanced execution order in a saved experiment.
    /// Returns its ID; requires an idle, valid suite and restores local state if the save fails.
    func createInstructionExperiment(name: String, candidateInstructions: String) throws -> UUID {
        try requireIdle()
        let trimmed = candidateInstructions.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != suite.instructions else {
            throw EvaluationStoreError.invalidSuite("Enter candidate instructions that differ from the current instructions.")
        }
        let sourceRevision = try currentSuiteRevision()
        var candidateSuite = suite
        candidateSuite.instructions = trimmed
        if let issue = validationIssue(for: suite, includeModelReadiness: false)
            ?? validationIssue(for: candidateSuite, includeModelReadiness: false) {
            throw EvaluationStoreError.invalidSuite(issue)
        }
        let current = EvaluationExperimentVariant(
            id: UUID(), name: "Current", instructions: suite.instructions,
            suiteRevision: sourceRevision
        )
        let candidate = EvaluationExperimentVariant(
            id: UUID(), name: "Candidate", instructions: trimmed,
            suiteRevision: try Self.revision(for: candidateSuite)
        )
        let executionOrder = EvaluationExperimentAnalyzer.balancedOrder(
            currentID: current.id, candidateID: candidate.id,
            caseCount: suite.cases.count, repetitions: suite.repetitions
        )
        guard !executionOrder.isEmpty else {
            throw EvaluationStoreError.invalidSuite("Choose a nonempty suite with a supported sample count before creating an experiment.")
        }
        let experiment = EvaluationExperiment(
            id: UUID(), name: name, createdAt: Date(), suiteRevision: sourceRevision,
            casesDigest: Self.sha256(try CanonicalJSON.data(for: suite.cases, prettyPrinted: false)),
            scoringDigest: Self.sha256(try CanonicalJSON.data(for: [suite.scoringMode.rawValue, suite.criteria], prettyPrinted: false)),
            judgeDigest: Self.sha256(try CanonicalJSON.data(for: suite.judgeConfiguration, prettyPrinted: false)),
            current: current, candidate: candidate,
            executionOrder: executionOrder,
            runIDs: [], decision: nil
        )
        let previousState = suiteLocalState
        suiteLocalState.experiments.append(experiment)
        do {
            try persistSuiteLocalState()
        } catch {
            suiteLocalState = previousState
            throw error
        }
        return experiment.id
    }

    /// Saves an experiment decision, applying candidate instructions only after validating the frozen experiment.
    /// Candidate adoption snapshots affected files and restores them if saving the decision fails.
    func decideExperiment(id: UUID, decision: EvaluationExperimentDecision) throws {
        try requireWorkspaceWritable()
        guard let index = suiteLocalState.experiments.firstIndex(where: { $0.id == id }) else {
            throw EvaluationStoreError.resourceNotFound("Experiment")
        }
        var previousDraft = draftSuite
        var adoptionSnapshot: CandidateAdoptionSnapshot?
        if decision == .adoptCandidate {
            try validateFrozenExperiment(suiteLocalState.experiments[index])
            applyPendingPromptEdits()
            previousDraft = draftSuite
            let snapshot = try candidateAdoptionSnapshot()
            adoptionSnapshot = snapshot
            draftSuite.instructions = suiteLocalState.experiments[index].candidate.instructions
            guard saveSuite() else {
                let failure = notice ?? "The candidate could not be saved."
                try restoreDraftAfterFailedSave(
                    previousDraft,
                    fileSnapshot: snapshot.draftFile,
                    failureMessage: failure
                )
                if snapshot.hadPendingDraftSave {
                    scheduleSuiteSave()
                }
                throw EvaluationStoreError.invalidSuite(failure)
            }
        }
        let previousState = suiteLocalState
        suiteLocalState.experiments[index].decision = decision
        do {
            try persistSuiteLocalState()
        } catch {
            let decisionError = error
            suiteLocalState = previousState
            if let adoptionSnapshot {
                try restoreCandidateAdoption(
                    adoptionSnapshot,
                    failureMessage: "The experiment decision could not be saved: \(decisionError.localizedDescription)"
                )
            }
            throw decisionError
        }
    }

    /// Verifies candidate instructions, suite and variant revisions, digests, and balanced order against the current suite.
    /// Throws instead of executing or adopting an experiment whose frozen contract has changed.
    private func validateFrozenExperiment(_ experiment: EvaluationExperiment) throws {
        let trimmed = experiment.candidate.instructions.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed == experiment.candidate.instructions,
              trimmed != suite.instructions else {
            throw EvaluationStoreError.resourceConflict(
                "The frozen candidate instructions must be nonempty, trimmed, and different from current instructions."
            )
        }
        var candidateSuite = suite
        candidateSuite.instructions = experiment.candidate.instructions
        if let issue = validationIssue(for: suite, includeModelReadiness: false)
            ?? validationIssue(for: candidateSuite, includeModelReadiness: false) {
            throw EvaluationStoreError.invalidSuite(issue)
        }
        let revision = try currentSuiteRevision()
        guard experiment.suiteRevision == revision,
              experiment.current.instructions == suite.instructions,
              experiment.casesDigest == Self.sha256(try CanonicalJSON.data(for: suite.cases, prettyPrinted: false)),
              experiment.scoringDigest == Self.sha256(try CanonicalJSON.data(for: [suite.scoringMode.rawValue, suite.criteria], prettyPrinted: false)),
              experiment.judgeDigest == Self.sha256(try CanonicalJSON.data(for: suite.judgeConfiguration, prettyPrinted: false)),
              experiment.current.id != experiment.candidate.id,
              experiment.executionOrder == EvaluationExperimentAnalyzer.balancedOrder(
                currentID: experiment.current.id, candidateID: experiment.candidate.id,
                caseCount: suite.cases.count, repetitions: suite.repetitions
              ) else {
            throw EvaluationStoreError.resourceConflict(
                "The suite changed after the experiment was frozen, or its frozen order/digests are invalid. Create a new experiment."
            )
        }
        guard experiment.current.suiteRevision == revision,
              experiment.candidate.suiteRevision == (try Self.revision(for: candidateSuite)) else {
            throw EvaluationStoreError.resourceConflict(
                "The frozen experiment variant revisions do not match their instructions. Create a new experiment."
            )
        }
    }

    /// Starts a bounded instruction-improvement session with the supplied held-out case IDs.
    /// Saves the source and initial report before launching; checkpoints preserve completed evidence and terminal failures.
    func startPromptImprovement(heldOutCaseIDs: Set<UUID>) throws {
        try requireIdle()
        guard saveSuite() else {
            throw EvaluationStoreError.invalidSuite(notice ?? "Save a valid suite before improving instructions.")
        }
        if let issue = EvaluationPromptImprovementRules.validationIssue(suite: suite, heldOutCaseIDs: heldOutCaseIDs) {
            throw EvaluationStoreError.invalidSuite(issue)
        }
        if let issue = EvaluationPromptImprovementGenerator.availabilityIssue {
            throw EvaluationStoreError.invalidSuite(issue)
        }
        let frozen = suite
        let externalJudge = try resolvedJudge(for: frozen)
        let images = try imageInputs(for: frozen)
        let imageDigests = try Dictionary(uniqueKeysWithValues: images.map {
            ($0.label, Self.sha256(try Data(contentsOf: $0.url)))
        })
        let report = EvaluationPromptImprovement(source: frozen, heldOutCaseIDs: heldOutCaseIDs)
        let previousState = suiteLocalState
        suiteLocalState.promptImprovements.append(report)
        do { try persistSuiteLocalState() }
        catch { suiteLocalState = previousState; throw error }
        activePromptImprovementID = report.id
        isRunning = true
        completedSamples = 0
        totalSamples = report.maximumSamples
        let improvementRunner = EvaluationPromptImprovementRunner(
            generate: { try await EvaluationPromptImprovementGenerator.generate(development: $0, baseline: $1) },
            evaluate: { [weak self] variant in
                guard let self else { throw CancellationError() }
                return try await self.evaluatePromptImprovementVariant(variant, imageDigests: imageDigests, externalJudge: externalJudge)
            }
        )
        runTask = Task { [weak self] in
            guard let self else { return }
            defer { isRunning = false; activePromptImprovementID = nil; runTask = nil }
            do {
                _ = try await improvementRunner.run(report) { [weak self] checkpoint in
                    guard let self else { throw CancellationError() }
                    try await self.savePromptImprovementCheckpoint(checkpoint)
                }
            } catch {
                if let index = suiteLocalState.promptImprovements.firstIndex(where: { $0.id == report.id }) {
                    var interrupted = suiteLocalState.promptImprovements[index]
                    interrupted.status = error is CancellationError ? .cancelled : .failed
                    interrupted.message = error is CancellationError
                        ? "Instruction improvement was cancelled. Saved partial evidence cannot recommend a change."
                        : "Instruction improvement stopped: \(error.localizedDescription)"
                    do { try savePromptImprovementCheckpoint(interrupted) }
                    catch {
                        suiteLocalState.promptImprovements[index] = interrupted
                        notice = "Comparison evidence could not be saved: \(error.localizedDescription). Keep the app open and restore storage access."
                        return
                    }
                }
            }
        }
    }

    /// Evaluates one frozen improvement variant and returns a history-sequenced run with subject evidence.
    /// Requires reference-image digests to match the session snapshot and removes incomplete evidence if no run is produced.
    func evaluatePromptImprovementVariant(
        _ variant: EvaluationSuite, imageDigests: [String: String], externalJudge: EvaluationResolvedJudgeConnection?
    ) async throws -> EvaluationRun {
        try Task.checkCancellation()
        if let issue = validationIssue(for: variant) { throw EvaluationStoreError.invalidSuite(issue) }
        let runID = UUID()
        let ownerProjectID = selectedProjectID
        let ownerSuiteID = selectedSuiteID
        var producedRun = false
        defer {
            if !producedRun {
                cleanupIncompleteRuns(ids: [runID], projectID: ownerProjectID, suiteID: ownerSuiteID)
            }
        }
        let evidence = try snapshotSubjectEvidence(
            runID: runID, suite: variant, projectID: ownerProjectID, suiteID: ownerSuiteID
        )
        let capturedDigests = Dictionary(uniqueKeysWithValues: evidence.attachments.filter { $0.kind == .image }.enumerated().map {
            ("file-\($0.offset + 1)", $0.element.sha256)
        })
        guard capturedDigests == imageDigests else {
            throw EvaluationStoreError.resourceConflict("A reference image changed during this comparison. No instruction change can be recommended.")
        }
        let capturedImages = try imageInputs(for: evidence, projectID: ownerProjectID, suiteID: ownerSuiteID, runID: runID)
        let offset = completedSamples
        let total = totalSamples
        var run = await runner.run(
            id: runID, suiteRevision: try Self.revision(for: variant), startedAt: Date(),
            suite: variant, images: capturedImages, externalJudge: externalJudge
        ) { [weak self] _, completed, _ in
            await self?.updateProgress(completed: offset + completed, total: total)
        }
        run.suiteDefinition = EvaluationSuiteDefinition(suite: variant)
        run.projectID = ownerProjectID
        run.subjectEvidence = evidence
        if let index = run.assessments?.indices.first { run.assessments?[index].subjectEvidenceDigest = evidence.digest }
        producedRun = true
        return runPreparedForHistory(run)
    }

    /// Saves newly completed comparison runs before persisting the improvement report.
    /// Preserves UI selection and restores the prior report on a local-state write failure; terminal success checks cancellation.
    func savePromptImprovementCheckpoint(_ report: EvaluationPromptImprovement) throws {
        if report.status == .completed || report.status == .noImprovement { try Task.checkCancellation() }
        guard let index = suiteLocalState.promptImprovements.firstIndex(where: { $0.id == report.id }) else {
            throw EvaluationStoreError.resourceNotFound("Instruction improvement")
        }
        let newRuns = report.runs.filter { candidate in !runs.contains { $0.id == candidate.id } }
        if !newRuns.isEmpty {
            let previousSelection = selection
            defer { selection = previousSelection }
            try saveCompletedRuns(newRuns)
        }
        let previous = suiteLocalState.promptImprovements[index]
        suiteLocalState.promptImprovements[index] = report
        do { try persistSuiteLocalState() }
        catch { suiteLocalState.promptImprovements[index] = previous; throw error }
    }

    /// Applies an eligible, unapplied recommendation only while both canonical suite and draft match its source.
    /// Saves instructions and application time, restoring the captured files and state if either save fails.
    func applyPromptImprovement(id: UUID) throws {
        try requireIdle()
        applyPendingPromptEdits()
        guard let index = suiteLocalState.promptImprovements.firstIndex(where: { $0.id == id }) else {
            throw EvaluationStoreError.resourceNotFound("Instruction improvement")
        }
        let report = suiteLocalState.promptImprovements[index]
        guard report.canApply, report.appliedAt == nil, let candidate = report.selectedCandidate else {
            throw EvaluationStoreError.resourceConflict("This comparison does not support applying an instruction change.")
        }
        guard suite == report.source, draftSuite == report.source else {
            throw EvaluationStoreError.resourceConflict("The suite changed after this comparison. Keep your edits and create a new comparison.")
        }
        let snapshot = try candidateAdoptionSnapshot()
        let previousState = suiteLocalState
        draftSuite.instructions = candidate.instructions
        do {
            guard saveSuite() else { throw EvaluationStoreError.persistence(notice ?? "The instructions could not be saved.") }
            suiteLocalState.promptImprovements[index].appliedAt = Date()
            try persistSuiteLocalState()
        } catch {
            suiteLocalState = previousState
            try restoreCandidateAdoption(snapshot, failureMessage: error.localizedDescription)
            throw error
        }
    }

    /// Runs both frozen instruction variants and saves their evidence as a retryable batch.
    /// Reports errors through notice and main-actor completion; cancellation before batch admission attempts incomplete-evidence cleanup.
    func runExperiment(id: UUID, completion: (@MainActor (String?) -> Void)? = nil) {
        do {
            try requireIdle()
            guard let experiment = suiteLocalState.experiments.first(where: { $0.id == id }) else {
                throw EvaluationStoreError.resourceNotFound("Experiment")
            }
            try validateFrozenExperiment(experiment)
            let externalJudge = try resolvedJudge(for: suite)
            let suiteSnapshot = suite
            let images = try imageInputs(for: suiteSnapshot)
            let ownerProjectID = selectedProjectID
            let ownerSuiteID = selectedSuiteID
            let repositoryRoot = selectedProject.repository?.rootPath
            isRunning = true
            completedSamples = 0
            totalSamples = experiment.executionOrder.count
            runTask = Task { [weak self] in
                guard let self else { return }
                var createdRunIDs: [UUID] = []
                var completionError: String?
                do {
                    let repositorySnapshot: EvaluationRepositorySnapshot? = if let repositoryRoot {
                        await EvaluationRepositoryInspector.snapshot(rootPath: repositoryRoot)
                    } else {
                        nil
                    }
                    var outcome = try await experimentRunner.run(
                        suite: suiteSnapshot,
                        experiment: experiment,
                        images: images,
                        externalJudge: externalJudge
                    ) { [weak self] _, completed, total in
                        await self?.updateProgress(completed: completed, total: total)
                    }
                    try Task.checkCancellation()
                    outcome.current.projectID = ownerProjectID
                    outcome.current.repository = repositorySnapshot
                    outcome.candidate.projectID = ownerProjectID
                    outcome.candidate.repository = repositorySnapshot
                    createdRunIDs = [outcome.current.id, outcome.candidate.id]
                    var currentSuite = suiteSnapshot
                    currentSuite.instructions = experiment.current.instructions
                    let currentEvidence = try snapshotSubjectEvidence(
                        runID: outcome.current.id,
                        suite: currentSuite,
                        projectID: ownerProjectID,
                        suiteID: ownerSuiteID
                    )
                    var candidateSuite = suiteSnapshot
                    candidateSuite.instructions = experiment.candidate.instructions
                    let candidateEvidence = try snapshotSubjectEvidence(
                        runID: outcome.candidate.id,
                        suite: candidateSuite,
                        projectID: ownerProjectID,
                        suiteID: ownerSuiteID
                    )
                    outcome.current.subjectEvidence = currentEvidence
                    outcome.candidate.subjectEvidence = candidateEvidence
                    if let index = outcome.current.assessments?.indices.first {
                        outcome.current.assessments?[index].subjectEvidenceDigest = currentEvidence.digest
                    }
                    if let index = outcome.candidate.assessments?.indices.first {
                        outcome.candidate.assessments?[index].subjectEvidenceDigest = candidateEvidence.digest
                    }
                    outcome.candidate = runPreparedForHistory(outcome.candidate)
                    outcome.current = runPreparedForHistory(outcome.current)
                    try saveCompletedRuns([outcome.current, outcome.candidate], experimentID: id)
                    createdRunIDs = []
                } catch is CancellationError {
                    if pendingCompletedRuns == nil {
                        cleanupIncompleteRuns(
                            ids: createdRunIDs, projectID: ownerProjectID, suiteID: ownerSuiteID
                        )
                        notice = "The experiment was cancelled before either variant became evidence."
                    } else {
                        notice = pendingRunSaveMessage
                    }
                    completionError = notice
                } catch {
                    if pendingCompletedRuns == nil {
                        cleanupIncompleteRuns(
                            ids: createdRunIDs, projectID: ownerProjectID, suiteID: ownerSuiteID
                        )
                        notice = "The experiment could not complete: \(error.localizedDescription)"
                    } else {
                        notice = "The experiment finished, but its evidence could not be saved: \(error.localizedDescription). Restore storage access and retry saving."
                    }
                    completionError = notice
                }
                completion?(completionError)
                isRunning = false
                runTask = nil
            }
        } catch {
            notice = error.localizedDescription
            completion?(notice)
        }
    }

    /// Returns the newest suite check, leaving partial instruction-improvement trials in run history.
    var latestSuiteCheck: EvaluationRun? {
        runs.first { $0.promptImprovementID == nil }
    }

    /// Evaluates the selected suite's release policy using the requested run or latest ordinary run and current baseline.
    func releaseCheckReport(runID: UUID?) -> EvaluationReleaseCheckReport {
        let run: EvaluationRun?
        if let runID {
            run = runs.first { $0.id == runID }
        } else {
            run = latestSuiteCheck
        }
        let approval = activeBaselineApproval
        let baseline = approval.flatMap { approval in runs.first { $0.id == approval.runID } }
        return EvaluationReleaseCheckEvaluator.report(
            projectID: selectedProjectID, suite: suite, currentSuiteRevision: suiteRevision, run: run,
            baseline: baseline, approvedBaseline: approval
        )
    }

    /// Builds release checks from persisted evidence for every required active suite in an active project.
    /// Unreadable definitions, local decisions, history, or pending saves yield incomplete reports; repository changes are read without saving.
    func projectReleaseCheckReport(projectID: UUID) throws -> EvaluationProjectReleaseCheckReport {
        guard let project = workspace.projects.first(where: { $0.id == projectID && !$0.isArchived }) else {
            throw EvaluationWorkspaceError.missingProject
        }
        var suiteReports: [EvaluationProjectReleaseSuiteReport] = []
        for record in project.suites where !record.isArchived {
            let directory = EvaluationWorkspacePersistence.suiteDirectory(
                supportDirectory: supportDirectory,
                projectID: project.id,
                suiteID: record.id
            )
            guard let resolved = try? Self.resolveSuiteForProjectReleaseReport(
                project: project,
                record: record,
                directory: directory
            ) else {
                let unavailable = EvaluationReleaseCheckReport(
                    projectID: project.id,
                    suiteID: record.id,
                    runID: nil,
                    assessmentID: nil,
                    outcome: .incompleteOrIncompatibleEvidence,
                    summary: "The suite definition is unavailable or unreadable.",
                    failures: ["Restore the saved suite definition before evaluating project readiness."],
                    generatedAt: Date()
                )
                suiteReports.append(.init(
                    suiteID: record.id,
                    suiteName: record.name,
                    required: true,
                    report: unavailable
                ))
                continue
            }
            let storedSuite = resolved.suite
            let revision = resolved.revision
            guard storedSuite.releasePolicy.required else { continue }
            if FileManager.default.fileExists(
                atPath: directory.appending(path: "pending-completed-runs.json").path
            ) {
                let unavailable = EvaluationReleaseCheckReport(
                    projectID: project.id,
                    suiteID: record.id,
                    runID: nil,
                    assessmentID: nil,
                    outcome: .incompleteOrIncompatibleEvidence,
                    summary: "The required suite has completed evidence awaiting a successful save.",
                    failures: ["Retry saving the completed run before evaluating project readiness."],
                    generatedAt: Date()
                )
                suiteReports.append(.init(
                    suiteID: record.id,
                    suiteName: storedSuite.name,
                    required: true,
                    report: unavailable
                ))
                continue
            }
            let loadedRuns = Self.loadRuns(
                from: directory.appending(path: "Runs", directoryHint: .isDirectory),
                projectID: project.id,
                suiteID: record.id
            )
            if loadedRuns.hasUnreadableFiles {
                let unavailable = EvaluationReleaseCheckReport(
                    projectID: project.id,
                    suiteID: record.id,
                    runID: nil,
                    assessmentID: nil,
                    outcome: .incompleteOrIncompatibleEvidence,
                    summary: "The required suite has unreadable run evidence.",
                    failures: ["Restore or remove the unreadable run record before evaluating project readiness."],
                    generatedAt: Date()
                )
                suiteReports.append(.init(
                    suiteID: record.id,
                    suiteName: storedSuite.name,
                    required: true,
                    report: unavailable
                ))
                continue
            }
            let storedRuns = loadedRuns.runs
            let loadedLocalState = EvaluationWorkspaceStatePersistence.loadSuiteLocalState(
                from: directory.appending(path: "state.json"),
                preserveUnreadable: false
            )
            if loadedLocalState.notice != nil {
                let unavailable = EvaluationReleaseCheckReport(
                    projectID: project.id,
                    suiteID: record.id,
                    runID: nil,
                    assessmentID: nil,
                    outcome: .incompleteOrIncompatibleEvidence,
                    summary: "The required suite has unreadable local approval state.",
                    failures: ["Restore the unreadable suite state before evaluating project readiness."],
                    generatedAt: Date()
                )
                suiteReports.append(.init(
                    suiteID: record.id,
                    suiteName: storedSuite.name,
                    required: true,
                    report: unavailable
                ))
                continue
            }
            let approval = loadedLocalState.state.baselineApprovals.last(where: \.isCurrent)
            let baseline = approval.flatMap { approved in storedRuns.first { $0.id == approved.runID } }
            let report = EvaluationReleaseCheckEvaluator.report(
                projectID: project.id,
                suite: storedSuite,
                currentSuiteRevision: revision,
                run: storedRuns.first { $0.promptImprovementID == nil },
                baseline: baseline,
                approvedBaseline: approval
            )
            suiteReports.append(.init(
                suiteID: record.id,
                suiteName: storedSuite.name,
                required: true,
                report: report
            ))
        }
        return EvaluationReleaseCheckEvaluator.projectReport(
            projectID: project.id,
            suites: suiteReports
        )
    }

    /// Resolves repository-authored changes without persisting them. Project
    /// release reporting is a read-only MCP operation and must still observe
    /// nonselected linked suites or fail closed when either side has diverged.
    private nonisolated static func resolveSuiteForProjectReleaseReport(
        project: EvaluationProject,
        record: EvaluationSuiteRecord,
        directory: URL
    ) throws -> (suite: EvaluationSuite, revision: String) {
        let localURL = directory.appending(path: "suite.json")
        let localSuite = try CanonicalJSON.decode(EvaluationSuite.self, from: Data(contentsOf: localURL))
        guard localSuite.id == record.id else { throw EvaluationWorkspaceError.missingSuite }

        var resolvedSuite = localSuite
        if record.repositoryDefinitionPath != nil {
            guard let repositoryURL = EvaluationWorkspacePersistence.repositoryDefinitionURL(
                project: project,
                suite: record
            ), FileManager.default.fileExists(atPath: repositoryURL.path) else {
                throw EvaluationWorkspaceError.invalidRepositoryPath
            }
            let definition = try CanonicalJSON.decode(
                EvaluationSuiteDefinition.self,
                from: Data(contentsOf: repositoryURL)
            )
            guard definition.formatVersion == EvaluationSuiteDefinition.currentFormatVersion,
                  definition.id == localSuite.id else {
                throw EvaluationStoreError.resourceConflict(
                    "The repository definition has the wrong format or suite ID."
                )
            }
            let repositoryRevision = try EvaluationWorkspacePersistence.definitionRevision(definition)
            if repositoryRevision != record.lastRepositoryRevision {
                let localRevision = try EvaluationWorkspacePersistence.definitionRevision(
                    EvaluationSuiteDefinition(suite: localSuite)
                )
                guard localRevision == record.lastRepositoryRevision else {
                    throw EvaluationWorkspaceError.repositoryConflict
                }
                resolvedSuite = definition.applyingLocalState(from: localSuite)
            }
        }
        return (resolvedSuite, try revision(for: resolvedSuite))
    }

    /// In-process integration point for exercising application feature code.
    /// The resulting run is persisted into the selected suite's normal history,
    /// so reassessment, comparison, baseline approval, and release checks use it.
    func runFeatureAdapter(
        id: UUID = UUID(),
        expectedRevision: String,
        adapter: any EvaluationFeatureAdapter,
        progress: @escaping @Sendable (Int, Int) async -> Void = { _, _ in }
    ) async throws -> EvaluationRun {
        try retryUnsavedRun()
        if let existing = run(with: id) {
            guard existing.projectID == selectedProjectID,
                  existing.suiteID == selectedSuiteID,
                  existing.suiteRevision == expectedRevision else {
                throw EvaluationStoreError.resourceConflict(
                    "Feature run ID already belongs to another project, suite, or revision."
                )
            }
            return existing
        }
        if let pending = try retrySnapshotRunSave(
            id: id, projectID: selectedProjectID, suiteID: selectedSuiteID
        ) {
            guard pending.suiteRevision == expectedRevision else {
                throw EvaluationStoreError.resourceConflict("Feature run ID already belongs to another suite revision.")
            }
            return pending
        }
        try requireIdle()
        try requireRevision(expectedRevision)
        if let issue = validationIssue(
            for: suite, includeModelReadiness: false, includeSubjectModelConfiguration: false
        ) {
            throw EvaluationStoreError.invalidSuite(issue)
        }
        let suiteSnapshot = suite
        let featureJudge = try resolvedFeatureJudge(for: suiteSnapshot)
        let ownerProjectID = selectedProjectID
        let ownerSuiteID = selectedSuiteID
        let evidence = try snapshotSubjectEvidence(
            runID: id,
            suite: suiteSnapshot,
            projectID: ownerProjectID,
            suiteID: ownerSuiteID
        )
        let checkpointURL = snapshotCheckpointURL(id: id, projectID: ownerProjectID, suiteID: ownerSuiteID)
        let checkpointSummary = EvaluationActiveRun(
            id: id, suiteRevision: expectedRevision, startedAt: Date(), completedSamples: 0,
            totalSamples: suiteSnapshot.cases.count * suiteSnapshot.repetitions,
            cancellationRequested: false, projectID: ownerProjectID, suiteID: ownerSuiteID
        )
        try persistSnapshotCheckpoint(
            ActiveRunRecord(summary: checkpointSummary, suite: suiteSnapshot, results: [], subjectEvidence: evidence),
            at: checkpointURL
        )
        isRunning = true
        completedSamples = 0
        totalSamples = suiteSnapshot.cases.count * suiteSnapshot.repetitions
        let repositoryRoot = selectedProject.repository?.rootPath
        // Direct integrations have no separate coordinator to drain their
        // caller task. Retain ownership through the terminal history write.
        let task = Task<EvaluationRun, Error> { @MainActor [self] in
            defer {
                directFeatureTask = nil
                isRunning = false
                completedSamples = 0
                totalSamples = 0
            }
            let repositorySnapshot: EvaluationRepositorySnapshot? = if let repositoryRoot {
                await EvaluationRepositoryInspector.snapshot(rootPath: repositoryRoot)
            } else {
                nil
            }
            var run = await featureAdapterRunner.run(
                id: id,
                projectID: ownerProjectID,
                repository: repositorySnapshot,
                suiteRevision: expectedRevision,
                suite: suiteSnapshot,
                adapter: adapter
            ) { [weak self] result, completed, total in
                await self?.checkpointSnapshotProgress(result: result, completed: completed, checkpointURL: checkpointURL)
                await self?.updateProgress(completed: completed, total: total)
                await progress(completed, total)
            }
            run.subjectEvidence = evidence
            if suiteSnapshot.scoringMode == .modelJudge,
               !run.cancelled,
               run.terminationReason == nil {
                do {
                    let images = try imageInputs(
                        for: evidence,
                        projectID: ownerProjectID,
                        suiteID: ownerSuiteID,
                        runID: id
                    )
                    let assessment = try await reassessmentService.reassess(
                        run: run,
                        suite: suiteSnapshot,
                        images: images,
                        resolved: featureJudge,
                        scoringContract: try? EvaluationScoringContract(suite: suiteSnapshot),
                        subjectEvidenceDigest: evidence.digest,
                        origin: .initialRun
                    )
                    run.assessments = [assessment]
                    run.selectedAssessmentID = assessment.id
                    if assessment.samples.contains(where: { $0.errorCategory == "cancelled" }) {
                        run.cancelled = true
                        run.terminationReason = "cancelled"
                    }
                } catch {
                    // Image/evidence preparation can fail outside the judge's
                    // per-sample handling. Preserve the completed app response.
                    run.terminationReason = "assessmentUnavailable"
                }
            }
            run = runPreparedForHistory(run)
            do {
                do {
                    try persistSnapshotCheckpoint(
                        ActiveRunRecord(summary: checkpointSummary, suite: suiteSnapshot, results: run.results,
                                        completedRun: run, subjectEvidence: evidence), at: checkpointURL
                    )
                } catch {
                    snapshotUnsavedRuns[id] = run
                    throw error
                }
                try saveCompletedRuns([run])
                try? FileManager.default.removeItem(at: checkpointURL)
            } catch {
                if pendingCompletedRuns == nil && !FileManager.default.fileExists(atPath: checkpointURL.path) {
                    try? FileManager.default.removeItem(at: runEvidenceDirectory(
                        projectID: ownerProjectID,
                        suiteID: ownerSuiteID,
                        runID: id
                    ))
                }
                throw error
            }
            return run
        }
        directFeatureTask = task
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    /// Validates the runner feature's legacy input contract, then executes it through the selected suite's feature adapter.
    /// Rejects attachments or conversation inputs the protocol cannot transmit; timeout and progress are passed to execution.
    func runDeveloperFeature(
        id: UUID = UUID(),
        expectedRevision: String,
        runner: DeveloperRunnerSnapshot,
        feature: DeveloperFeatureDescriptor,
        client: DeveloperRunnerClient,
        timeout: Duration = .seconds(120),
        progress: @escaping @Sendable (Int, Int) async -> Void = { _, _ in }
    ) async throws -> EvaluationRun {
        // The legacy feature protocol carries one prompt and instructions. Do
        // not record unsent references or conversation history as tested inputs.
        try EvaluationDeveloperFeatureAdapter.validate(feature)
        if let issue = developerFeatureValidationIssue(for: suite) {
            throw EvaluationStoreError.invalidSuite(issue)
        }
        let adapter = EvaluationDeveloperFeatureAdapter(
            runID: id,
            runner: runner,
            feature: feature,
            client: client,
            timeout: timeout
        )
        return try await runFeatureAdapter(
            id: id,
            expectedRevision: expectedRevision,
            adapter: adapter,
            progress: progress
        )
    }

    /// Runs a frozen feature suite for its owning workspace without selecting
    /// that workspace in the UI. The adapter is supplied by the coordinator so
    /// new subject-input contracts do not have to use the legacy adapter's
    /// expected-answer field. The owner ID identifies this operation locally;
    /// the snapshot remains independent of the visible workspace selection.
    func runFeatureAdapterSnapshot(
        id: UUID,
        projectID: UUID,
        suite snapshot: EvaluationSuite,
        expectedRevision: String,
        executionOwnerID: UUID? = nil,
        adapter: any EvaluationFeatureAdapter,
        progress: @escaping @Sendable (Int, Int) async -> Void = { _, _ in }
    ) async throws -> EvaluationRun {
        let suiteID = snapshot.id
        guard let project = workspace.projects.first(where: { $0.id == projectID && !$0.isArchived }),
              project.suites.contains(where: { $0.id == suiteID && !$0.isArchived }) else {
            throw EvaluationStoreError.resourceNotFound("Snapshot's project or suite")
        }
        guard try Self.revision(for: snapshot) == expectedRevision else {
            throw EvaluationStoreError.staleRevision(current: try Self.revision(for: snapshot))
        }
        if let existing = persistedRunLocation(id: id)?.run {
            guard existing.projectID == projectID, existing.suiteID == suiteID,
                  existing.suiteRevision == expectedRevision else {
                throw EvaluationStoreError.resourceConflict("Feature run ID already belongs to another snapshot.")
            }
            return existing
        }
        if let pending = try retrySnapshotRunSave(id: id, projectID: projectID, suiteID: suiteID) {
            guard pending.suiteRevision == expectedRevision else {
                throw EvaluationStoreError.resourceConflict("Feature run ID already belongs to another snapshot.")
            }
            return pending
        }
        try requireIdle(ownerID: executionOwnerID)
        if let issue = validationIssue(for: snapshot, includeModelReadiness: false, includeSubjectModelConfiguration: false) {
            throw EvaluationStoreError.invalidSuite(issue)
        }
        let judge = try resolvedFeatureJudge(for: snapshot)
        let evidence = try snapshotSubjectEvidence(
            runID: id, suite: snapshot, projectID: projectID, suiteID: suiteID
        )
        let checkpointURL = snapshotCheckpointURL(id: id, projectID: projectID, suiteID: suiteID)
        let active = EvaluationActiveRun(
            id: id, suiteRevision: expectedRevision, startedAt: Date(),
            completedSamples: 0, totalSamples: snapshot.cases.count * snapshot.repetitions,
            cancellationRequested: false, projectID: projectID, suiteID: suiteID
        )
        do {
            try persistSnapshotCheckpoint(
                ActiveRunRecord(summary: active, suite: snapshot, results: [], subjectEvidence: evidence),
                at: checkpointURL
            )
        } catch {
            try? FileManager.default.removeItem(at: runEvidenceDirectory(
                projectID: projectID, suiteID: suiteID, runID: id
            ))
            throw error
        }
        snapshotExecutionOwnerID = executionOwnerID ?? id
        defer { snapshotExecutionOwnerID = nil }
        let repository = project.repository?.rootPath
        let repositorySnapshot: EvaluationRepositorySnapshot? = if let repository {
            await EvaluationRepositoryInspector.snapshot(rootPath: repository)
        } else { nil }
        var run = await featureAdapterRunner.run(
            id: id, projectID: projectID, repository: repositorySnapshot,
            suiteRevision: expectedRevision, suite: snapshot, adapter: adapter
        ) { [weak self] result, completed, total in
            await self?.checkpointSnapshotProgress(
                result: result, completed: completed, checkpointURL: checkpointURL
            )
            await progress(completed, total)
        }
        run.subjectEvidence = evidence
        if snapshot.scoringMode == .modelJudge,
           !run.cancelled, run.terminationReason == nil {
            do {
                let images = try imageInputs(
                    for: evidence, projectID: projectID, suiteID: suiteID, runID: id
                )
                let assessment = try await reassessmentService.reassess(
                    run: run, suite: snapshot, images: images, resolved: judge,
                    scoringContract: try? EvaluationScoringContract(suite: snapshot),
                    subjectEvidenceDigest: evidence.digest, origin: .initialRun
                )
                run.assessments = [assessment]
                run.selectedAssessmentID = assessment.id
                if assessment.samples.contains(where: { $0.errorCategory == "cancelled" }) {
                    run.cancelled = true
                    run.terminationReason = "cancelled"
                }
            } catch {
                // Preserve the app's completed action. Assessment can be retried
                // from the immutable output without sending another invocation.
                run.terminationReason = "assessmentUnavailable"
            }
        }
        run = runPreparedForHistory(run)
        do {
            try persistSnapshotCheckpoint(
                ActiveRunRecord(
                    summary: active, suite: snapshot, results: run.results,
                    completedRun: run, subjectEvidence: evidence
                ), at: checkpointURL
            )
        } catch {
            snapshotUnsavedRuns[id] = run
            throw error
        }
        guard let saved = try retrySnapshotRunSave(id: id, projectID: projectID, suiteID: suiteID) else {
            throw EvaluationStoreError.persistence("The completed snapshot run could not be saved.")
        }
        return saved
    }

    /// Publishes completed and planned sample counts on the main actor for feature and comparison runs.
    /// Callers preserve aggregate offsets and totals when one execution spans multiple variants.
    private func updateProgress(completed: Int, total: Int) {
        completedSamples = completed
        totalSamples = total
    }

    /// The connected app owns its model configuration; this client validates
    /// only the input it can transmit and the scoring performed on this Mac.
    func developerFeatureValidationIssue(for candidate: EvaluationSuite) -> String? {
        if let issue = validationIssue(for: candidate, includeModelReadiness: false,
                                       includeSubjectModelConfiguration: false) { return issue }
        if !candidate.attachments.isEmpty {
            return "App feature runs do not send reference attachments. Remove them or use a feature integration that explicitly carries those inputs."
        }
        if candidate.cases.contains(where: {
            !$0.conversation.setupTurns.isEmpty || $0.conversation.restoredTranscriptJSON != nil
        }) {
            return "App feature runs do not send conversation history. Use a single prompt per case or an integration with explicit conversation inputs."
        }
        if candidate.needsModelJudge && !candidate.judgeConfiguration.usesExternalConnection {
            return "Choose an independent judge connection for AI-rubric app feature runs."
        }
        return nil
    }

    /// Resolves an approved independent judge when feature-run rubric scoring needs one.
    /// Returns nil when no model judge is required and rejects same-model judging for app features.
    private func resolvedFeatureJudge(
        for suite: EvaluationSuite
    ) throws -> EvaluationResolvedJudgeConnection? {
        guard suite.scoringMode == .modelJudge, suite.needsModelJudge else { return nil }
        guard suite.judgeConfiguration.usesExternalConnection else {
            throw EvaluationStoreError.invalidSuite(
                "Choose an independent judge connection for AI-rubric app feature runs."
            )
        }
        return try resolvedJudge(for: suite)
    }

    /// Best-effort removes incomplete run files, copied evidence, and matching in-memory history entries.
    private func cleanupIncompleteRuns(ids: [UUID], projectID: UUID, suiteID: UUID) {
        let directory = EvaluationWorkspacePersistence.suiteDirectory(
            supportDirectory: supportDirectory,
            projectID: projectID,
            suiteID: suiteID
        )
        for id in ids {
            try? FileManager.default.removeItem(
                at: directory.appending(path: "Runs/\(id.uuidString).json")
            )
            try? FileManager.default.removeItem(
                at: runEvidenceDirectory(projectID: projectID, suiteID: suiteID, runID: id)
            )
            runs.removeAll { $0.id == id }
        }
    }

    // MARK: Repository definitions

    /// Links the selected project to a Git root and writes or reuses its matching suite definition.
    /// Rejects conflicting links or definitions; failed catalog publication restores memory and attempts to remove a newly created definition.
    func linkSelectedProject(toRepository rootPath: String) throws {
        try requireIdle()
        let root = URL(filePath: rootPath, directoryHint: .isDirectory).standardizedFileURL
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: root.path, isDirectory: &isDirectory), isDirectory.boolValue,
              FileManager.default.fileExists(atPath: root.appending(path: ".git").path) else {
            throw EvaluationStoreError.resourceConflict("Choose the root of a Git repository.")
        }
        if let linked = selectedProject.repository {
            let linkedRoot = URL(filePath: linked.rootPath, directoryHint: .isDirectory)
                .standardizedFileURL.resolvingSymlinksInPath()
            guard linkedRoot.path == root.resolvingSymlinksInPath().path else {
                throw EvaluationStoreError.resourceConflict(
                    "This project is already linked to another repository. Create a separate project to link a different repository."
                )
            }
        }
        let repository = EvaluationRepositoryLink(rootPath: root.path)
        let filename = "\(Self.repositorySlug(suite.name))-\(suite.id.uuidString.lowercased()).json"
        let relativePath = selectedSuiteRecord.repositoryDefinitionPath ?? (repository.definitionsDirectory + "/" + filename)
        guard EvaluationWorkspacePersistence.safeRelativePath(relativePath) else {
            throw EvaluationWorkspaceError.invalidRepositoryPath
        }
        let definitionURL = root.appending(path: relativePath)
        let definition = EvaluationSuiteDefinition(suite: suite)
        let revision = try EvaluationWorkspacePersistence.definitionRevision(definition)
        var createdDefinition = false
        if FileManager.default.fileExists(atPath: definitionURL.path) {
            let existing = try CanonicalJSON.decode(
                EvaluationSuiteDefinition.self,
                from: Data(contentsOf: definitionURL)
            )
            guard existing == definition else {
                throw EvaluationStoreError.resourceConflict(
                    "A repository definition already exists at \(relativePath). Import or rename it explicitly."
                )
            }
        } else {
            try FileManager.default.createDirectory(
                at: definitionURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try CanonicalJSON.data(for: definition).write(to: definitionURL, options: .atomic)
            createdDefinition = true
        }

        let previousWorkspace = workspace
        do {
            guard let projectIndex = workspace.projects.firstIndex(where: { $0.id == selectedProjectID }),
                  let suiteIndex = workspace.projects[projectIndex].suites.firstIndex(where: {
                      $0.id == selectedSuiteID
                  }) else {
                throw EvaluationWorkspaceError.missingSuite
            }
            let now = Date()
            workspace.projects[projectIndex].repository = repository
            workspace.projects[projectIndex].updatedAt = now
            workspace.projects[projectIndex].suites[suiteIndex].repositoryDefinitionPath = relativePath
            workspace.projects[projectIndex].suites[suiteIndex].lastRepositoryRevision = revision
            workspace.projects[projectIndex].suites[suiteIndex].updatedAt = now
            try persistWorkspace()
        } catch {
            workspace = previousWorkspace
            if createdDefinition {
                try? FileManager.default.removeItem(at: definitionURL)
            }
            throw error
        }
    }

    /// Imports a changed linked definition only when the local definition still matches the last repository revision.
    /// Writes the canonical suite and catalog metadata, restoring the suite file if metadata persistence fails.
    private func applyingRepositoryChanges(to localSuite: EvaluationSuite) throws -> EvaluationSuite {
        guard let url = EvaluationWorkspacePersistence.repositoryDefinitionURL(
            project: selectedProject, suite: selectedSuiteRecord
        ), FileManager.default.fileExists(atPath: url.path) else { return localSuite }
        let definition = try CanonicalJSON.decode(EvaluationSuiteDefinition.self, from: Data(contentsOf: url))
        guard definition.formatVersion == EvaluationSuiteDefinition.currentFormatVersion,
              definition.id == localSuite.id else {
            throw EvaluationStoreError.resourceConflict("The repository definition has the wrong format or suite ID.")
        }
        let repoRevision = try EvaluationWorkspacePersistence.definitionRevision(definition)
        guard repoRevision != selectedSuiteRecord.lastRepositoryRevision else { return localSuite }
        let localRevision = try EvaluationWorkspacePersistence.definitionRevision(EvaluationSuiteDefinition(suite: localSuite))
        guard localRevision == selectedSuiteRecord.lastRepositoryRevision else {
            throw EvaluationWorkspaceError.repositoryConflict
        }
        let updated = definition.applyingLocalState(from: localSuite)
        let suiteURL = suiteDirectory.appending(path: "suite.json")
        let previousSuiteFile = try snapshotFile(at: suiteURL)
        do {
            try CanonicalJSON.data(for: updated).write(to: suiteURL, options: .atomic)
            try updateSelectedSuiteRecord { record in
                record.lastRepositoryRevision = repoRevision
                record.name = updated.name
                record.updatedAt = Date()
            }
        } catch {
            do {
                try restoreFile(previousSuiteFile)
            } catch let rollbackError {
                throw EvaluationStoreError.persistence(
                    "\(error.localizedDescription) Rollback also failed for suite metadata: \(rollbackError.localizedDescription)."
                )
            }
            throw error
        }
        return updated
    }

    /// Returns whether an existing linked definition differs from its recorded repository revision.
    /// Missing links return false; unreadable definitions or revision encoding errors propagate.
    private func repositoryDefinitionChangedOutsideApp() throws -> Bool {
        guard let url = EvaluationWorkspacePersistence.repositoryDefinitionURL(
            project: selectedProject, suite: selectedSuiteRecord
        ), FileManager.default.fileExists(atPath: url.path) else { return false }
        let definition = try CanonicalJSON.decode(EvaluationSuiteDefinition.self, from: Data(contentsOf: url))
        let revision = try EvaluationWorkspacePersistence.definitionRevision(definition)
        return revision != selectedSuiteRecord.lastRepositoryRevision
    }

    /// Mutates the selected suite's catalog record through the project persistence and rollback path.
    private func updateSelectedSuiteRecord(_ mutation: (inout EvaluationSuiteRecord) -> Void) throws {
        try updateProject(selectedProjectID) { project in
            guard let index = project.suites.firstIndex(where: { $0.id == selectedSuiteID }) else { return }
            mutation(&project.suites[index])
        }
    }

    var modelStatus: ModelStatus {
        modelStatus(for: draftSuite)
    }

    /// Returns readiness and explanatory UI text for the candidate's model provider.
    /// Custom HTTP status validates configuration only; cloud and Core AI status use their loaded metadata.
    func modelStatus(for candidate: EvaluationSuite) -> ModelStatus {
        switch candidate.modelConfiguration.provider {
        case .onDevice:
            return switch candidate.modelConfiguration.systemModel.availability {
            case .available:
                ModelStatus(isAvailable: true, label: "On-device model ready", detail: "Prompts and reference-tool lookups stay on this Mac.")
            case .unavailable(.deviceNotEligible):
                ModelStatus(isAvailable: false, label: "Device not eligible", detail: "This Mac does not support Apple Intelligence.")
            case .unavailable(.appleIntelligenceNotEnabled):
                ModelStatus(isAvailable: false, label: "Apple Intelligence off", detail: "Enable Apple Intelligence in System Settings.")
            case .unavailable(.modelNotReady):
                ModelStatus(isAvailable: false, label: "Model not ready", detail: "The model may still be downloading.")
            case .unavailable:
                ModelStatus(isAvailable: false, label: "Model unavailable", detail: "The model is unavailable for an unknown reason.")
            }
        case .privateCloudCompute:
            guard Self.hasAuthorizedPrivateCloudComputeSignature else {
                return ModelStatus(
                    isAvailable: false,
                    label: "Approved cloud signature required",
                    detail: "Sign a Release build with a non-ad-hoc Apple Development or Distribution identity approved for the managed Private Cloud Compute entitlement."
                )
            }
            let model = PrivateCloudComputeLanguageModel()
            if model.quotaUsage.isLimitReached {
                return ModelStatus(
                    isAvailable: false,
                    label: "Cloud quota reached",
                    detail: model.quotaUsage.resetDate.map { "Quota resets \($0.formatted(date: .abbreviated, time: .shortened))." }
                        ?? "Private Cloud Compute quota is currently exhausted."
                )
            }
            switch model.availability {
            case .available:
                guard cloudContextSize != nil else {
                    return ModelStatus(
                        isAvailable: false,
                        label: isRefreshingCloud ? "Checking cloud model" : "Cloud metadata needed",
                        detail: cloudMetadataError ?? "Refresh cloud status to load the model's context capacity before running."
                    )
                }
                return ModelStatus(
                    isAvailable: true,
                    label: "Cloud model ready",
                    detail: "Requests use Apple's Private Cloud Compute over the network and consume quota."
                )
            case .unavailable(.deviceNotEligible):
                return ModelStatus(isAvailable: false, label: "Device not eligible", detail: "This Mac is not eligible for Private Cloud Compute model requests.")
            case .unavailable(.systemNotReady):
                return ModelStatus(isAvailable: false, label: "Cloud model not ready", detail: "Check the network connection and Private Cloud Compute entitlement.")
            case .unavailable:
                return ModelStatus(isAvailable: false, label: "Cloud model unavailable", detail: "Private Cloud Compute is unavailable for an unknown reason.")
            }
        case .customHTTP:
            let configuration = candidate.modelConfiguration.customProviderSettings
            if let issue = configuration.validationIssue {
                return ModelStatus(isAvailable: false, label: "Custom provider needs setup", detail: issue)
            }
            return ModelStatus(isAvailable: true, label: "Custom provider configured", detail: "The local endpoint will be contacted when a run starts. Availability and declared capabilities have not been verified by this status.")
        case .coreAI:
            if let loaded = coreAIModel(for: candidate) {
                return ModelStatus(isAvailable: true, label: "Core AI model loaded", detail: "\(loaded.modelName) · \(loaded.contextSize.formatted()) token context. Runs locally on this Mac.")
            }
            if candidate.modelConfiguration.coreAISettings == loadedCoreAIConfiguration {
                if case .failed(let message) = coreAILoadStatus {
                    return ModelStatus(isAvailable: false, label: "Core AI model could not load", detail: message)
                }
                if coreAILoadStatus == .loading {
                    return ModelStatus(isAvailable: false, label: "Core AI model loading", detail: "Loading and validating the selected model. Run becomes available after loading succeeds.")
                }
            }
            return ModelStatus(isAvailable: false, label: "Core AI model needs loading", detail: "Choose and load a Core AI language model resource folder before running.")
        }
    }

    var selectedModelCapabilities: LanguageModelCapabilities {
        selectedModelCapabilities(for: draftSuite)
    }

    /// Returns provider capabilities for the candidate, using declared HTTP capabilities or a matching loaded Core AI model.
    func selectedModelCapabilities(for candidate: EvaluationSuite) -> LanguageModelCapabilities {
        switch candidate.modelConfiguration.provider {
        case .onDevice: candidate.modelConfiguration.systemModel.capabilities
        case .privateCloudCompute: PrivateCloudComputeLanguageModel().capabilities
        case .customHTTP: candidate.modelConfiguration.customProviderSettings.capabilities
        case .coreAI: coreAIModel(for: candidate)?.capabilities ?? LanguageModelCapabilities([])
        }
    }

    var coreAIControlStatus: CoreAIModelControlStatus {
        guard draftSuite.modelConfiguration.coreAISettings == loadedCoreAIConfiguration else {
            return draftSuite.modelConfiguration.coreAISettings.hasResources ? .readyToLoad : .unconfigured
        }
        return coreAILoadStatus
    }

    /// Loads the selected Core AI resources when no run is active and publishes loading, success, or failure state.
    /// Ignores a completion superseded by another loaded configuration and records model-load telemetry.
    func loadCoreAIModel() async {
        guard !isRunning, draftSuite.modelConfiguration.provider == .coreAI else { return }
        let diagnostic = telemetry?.begin(.modelLoad)
        let configuration = draftSuite.modelConfiguration.coreAISettings
        loadedCoreAI = nil
        loadedCoreAIConfiguration = configuration
        coreAILoadStatus = .loading
        do {
            let result = try await CoreAIModelLoader.shared.load(configuration: configuration)
            guard loadedCoreAIConfiguration == configuration else { telemetry?.end(diagnostic, failure: .cancelled); return }
            loadedCoreAI = result
            coreAILoadStatus = .loaded(CoreAIModelDescriptor(result: result))
            telemetry?.end(diagnostic)
        } catch {
            guard loadedCoreAIConfiguration == configuration else { telemetry?.end(diagnostic, failure: .cancelled); return }
            telemetry?.end(diagnostic, failure: .classify(error))
            coreAILoadStatus = .failed(error.localizedDescription)
        }
    }

    /// Returns the loaded Core AI model only when its configuration matches the candidate.
    private func coreAIModel(for candidate: EvaluationSuite) -> CoreAIModelLoadResult? {
        candidate.modelConfiguration.coreAISettings == loadedCoreAIConfiguration ? loadedCoreAI : nil
    }

    var canRefreshCloudMetadata: Bool {
        !isRunning && !isRefreshingCloud && Self.hasAuthorizedPrivateCloudComputeSignature
    }

    /// Refreshes cloud context capacity with an authorized signature while no run or refresh is executing.
    /// Invalid capacity or lookup failure clears cached capacity and publishes a metadata error.
    func refreshCloudMetadata() async {
        guard canRefreshCloudMetadata else { return }
        let diagnostic = telemetry?.begin(.cloudMetadata)
        isRefreshingCloud = true
        cloudMetadataError = nil
        defer { isRefreshingCloud = false }
        do {
            let size = try await PrivateCloudComputeLanguageModel().contextSize
            guard size > 0 else {
                telemetry?.end(diagnostic, failure: .modelUnavailable)
                cloudContextSize = nil
                cloudMetadataError = "The cloud model reported an invalid context capacity."
                return
            }
            cloudContextSize = size
            telemetry?.end(diagnostic)
        } catch {
            telemetry?.end(diagnostic, failure: .classify(error))
            cloudContextSize = nil
            cloudMetadataError = "Could not load cloud metadata: \(error.localizedDescription)"
        }
    }

    /// Returns cached or configured context capacity for the candidate provider, using zero when required metadata is absent.
    private func contextSize(for candidate: EvaluationSuite) -> Int {
        switch candidate.modelConfiguration.provider {
        case .onDevice: onDeviceContextSizes.value(for: candidate.modelConfiguration)
        case .customHTTP: candidate.modelConfiguration.customProviderSettings.contextSize
        case .coreAI: coreAIModel(for: candidate)?.contextSize ?? 0
        case .privateCloudCompute: cloudContextSize ?? 0
        }
    }

    var plannedSampleCount: Int {
        draftSuite.cases.count.nonnegativeSaturatedMultiplying(draftSuite.repetitions)
    }

    var plannedRequestCount: Int {
        let requestsPerRepetition = draftSuite.cases.reduce(0) {
            $0.saturatedAdding($1.conversation.setupTurns.count).saturatedAdding(1)
        }
        let subjectRequests = draftSuite.repetitions.nonnegativeSaturatedMultiplying(
            requestsPerRepetition
        )
        let judgeRequests = draftSuite.needsModelJudge
            ? plannedSampleCount.nonnegativeSaturatedMultiplying(2)
            : 0
        return subjectRequests.saturatedAdding(judgeRequests)
    }

    var plannedToolCallLimit: Int {
        draftSuite.hasConfiguredTools
            ? plannedSampleCount.nonnegativeSaturatedMultiplying(
                draftSuite.modelConfiguration.maximumToolCalls
            )
            : 0
    }

    var remainingCaseImportCapacity: Int {
        let remainingCases = Self.maximumCases - draftSuite.cases.count
        let maximumCasesBySamples = Self.maximumPlannedSamples / max(draftSuite.repetitions, 1)
        return max(0, min(remainingCases, maximumCasesBySamples - draftSuite.cases.count))
    }

    /// Appends imported cases within capacity and records completion only after the candidate is durably saved.
    /// Restores the prior draft and draft file if saving fails, without reporting successful adoption.
    func appendImportedCases(_ imported: [EvaluationCase]) throws {
        let span = imported.isEmpty ? nil : telemetry?.begin(.suiteImport)
        var completionFailure: TelemetryFailure?
        do {
            try requireIdle()
            guard !imported.isEmpty else { return }
            let remaining = remainingCaseImportCapacity
            guard imported.count <= remaining else {
                throw EvaluationCaseImportError.tooManyRows(maximum: remaining)
            }
            applyPendingPromptEdits()
            let previousDraft = draftSuite
            let previousDraftFile = try snapshotFile(at: draftSuiteURL)
            draftSuite.cases.append(contentsOf: imported)
            guard saveSuite() else {
                completionFailure = validationIssue(for: draftSuite, includeModelReadiness: false) == nil ? .storage : .validation
                let failure = notice ?? "The imported cases could not be saved."
                try restoreDraftAfterFailedSave(
                    previousDraft,
                    fileSnapshot: previousDraftFile,
                    failureMessage: failure
                )
                throw EvaluationStoreError.invalidSuite(failure)
            }
            telemetry?.end(span)
        } catch {
            telemetry?.end(span, failure: completionFailure ?? (error is EvaluationCaseImportError ? .validation : .classify(error)))
            throw error
        }
    }

    var hasUnsavedCompletedRun: Bool {
        unsavedRun != nil || pendingCompletedRuns != nil || pendingCompletedRunsLoadError != nil
            || (activeRun != nil && !isRunning)
    }

    var pendingRunSaveMessage: String? {
        if let pendingCompletedRunsLoadError { return pendingCompletedRunsLoadError }
        guard hasUnsavedCompletedRun else { return nil }
        if pendingCompletedRuns != nil && !pendingCompletedRunsIsDurable {
            return "The completed evidence has no saved retry record. Keep the app open, restore storage access, then retry saving."
        }
        return "A finished run still needs to be saved to history. Restore storage access, then retry."
    }

    /// Recovery removes settled markers. Never replace a marker it could not settle.
    private var unresolvedCheckpointMessage: String? {
        guard activeRun == nil, FileManager.default.fileExists(atPath: activeRunURL.path) else { return nil }
        return "A previous run still needs recovery. Recover or move active-run.json from this suite’s folder and reopen the app before starting a run."
    }

    var runBlocker: String? {
        pendingRunSaveMessage ?? unresolvedCheckpointMessage ?? validationIssue(for: draftSuite)
    }

    var suiteRevision: String {
        (try? currentSuiteRevision()) ?? ""
    }

    /// Returns the canonical suite's content revision; pending draft edits are not applied here.
    func currentSuiteRevision() throws -> String {
        try Self.revision(for: suite)
    }

    /// Adds an empty draft case within case and sample limits, then attempts to save it.
    /// Blocked mutations or exhausted capacity publish a notice.
    func addCase(revealInEditor: Bool = false) {
        guard allowWorkspaceMutation() else { return }
        guard draftSuite.cases.count < Self.maximumCases,
              draftSuite.cases.count < Self.maximumPlannedSamples / max(draftSuite.repetitions, 1) else {
            notice = "This suite has reached its planned-sample limit."
            return
        }
        draftSuite.cases.append(
            EvaluationCase(
                name: "Case \(draftSuite.cases.count + 1)",
                prompt: "",
                expected: ""
            )
        )
        _ = saveSuite()
        if revealInEditor {
            caseToReveal = draftSuite.cases.last?.id
            selection = .suite
        }
    }

    /// Duplicates a draft case with a fresh ID after applying pending prompt edits, then attempts a save.
    /// Does nothing for an unknown ID and publishes a notice when sample capacity is exhausted.
    func duplicateCase(id: UUID) {
        guard allowWorkspaceMutation() else { return }
        applyPendingPromptEdits()
        guard draftSuite.cases.count < Self.maximumCases,
              draftSuite.cases.count < Self.maximumPlannedSamples / max(draftSuite.repetitions, 1) else {
            notice = "This suite has reached its planned-sample limit."
            return
        }
        guard let index = draftSuite.cases.firstIndex(where: { $0.id == id }) else { return }
        var copy = draftSuite.cases[index]
        copy.id = UUID()
        copy.name = copy.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Copied case"
            : "\(copy.name) copy"
        draftSuite.cases.insert(copy, at: index + 1)
        _ = saveSuite()
    }

    /// Removes a draft case and attempts a save, retaining at least one case and respecting mutation blockers.
    func removeCase(id: UUID) {
        guard allowWorkspaceMutation() else { return }
        guard draftSuite.cases.count > 1 else {
            notice = "An evaluation suite needs at least one case."
            return
        }
        draftSuite.cases.removeAll { $0.id == id }
        draftSuite.releasePolicy.criticalCaseIDs.removeAll { $0 == id }
        _ = saveSuite()
    }

    /// Replaces canonical suite content while retaining its ID and attachments, returning the resulting revision.
    /// Flushes pending autosave first; an identical candidate succeeds without idle, revision, or deletion checks.
    /// Changed content requires the expected canonical revision, idle storage, and confirmation for removed cases.
    func replaceSuite(
        _ replacement: EvaluationSuite,
        expectedRevision: String,
        confirmDeletes: Bool
    ) throws -> String {
        guard !suite.hasDocumentCases, !draftSuite.hasDocumentCases, !replacement.hasDocumentCases else {
            throw EvaluationStoreError.invalidSuite("Document suites require source review in the native Cases editor. Whole-suite replacement through this interface is not supported.")
        }
        try flushPendingSuiteSave()
        var candidate = replacement
        candidate.id = suite.id
        candidate.attachments = suite.attachments
        let candidateRevision = try Self.revision(for: candidate)
        let currentRevision = try currentSuiteRevision()
        if candidateRevision == currentRevision { return candidateRevision }

        try requireIdle()
        try requireRevision(expectedRevision)
        let removedCases = Set(suite.cases.map(\.id)).subtracting(replacement.cases.map(\.id))
        guard removedCases.isEmpty || confirmDeletes else {
            throw EvaluationStoreError.deletionConfirmationRequired
        }
        if let issue = validationIssue(for: candidate, includeModelReadiness: false) {
            throw EvaluationStoreError.invalidSuite(issue)
        }
        try commitSuite(candidate)
        draftSuite = candidate
        return try currentSuiteRevision()
    }

    /// Attempts durable run deletion and reports any failure through notice.
    func deleteRun(id: UUID) {
        do {
            _ = try deleteRunDurably(id: id)
        } catch {
            notice = "Could not delete the saved run: \(error.localizedDescription)"
        }
    }

    /// Deletes a run across workspace history and copied evidence, returning false when no saved or staged run exists.
    /// Rejects active or recoverable pending runs; staged tombstones keep partially deleted evidence hidden for retry.
    /// Comparison evidence is updated before copied files are removed, with restoration attempted if that update fails.
    @discardableResult
    func deleteRunDurably(id: UUID) throws -> Bool {
        try requireWorkspaceWritable()
        if activeRun?.id == id { throw EvaluationStoreError.runBusy }
        if let activePromptImprovementID,
           suiteLocalState.promptImprovements.contains(where: {
               $0.id == activePromptImprovementID && $0.runs.contains(where: { $0.id == id })
           }) {
            throw EvaluationStoreError.runBusy
        }
        if pendingCompletedRuns?.runs.contains(where: { $0.id == id }) == true {
            throw EvaluationStoreError.resourceConflict("Save the pending completed runs before deleting this run.")
        }
        guard let location = persistedRunLocation(id: id)
            ?? persistedRunLocation(id: id, directoryName: "RunDeletions") else {
            return false
        }
        // Deletion can target another suite without selecting it. Its durable
        // retry batch must not recreate a run after deletion reports success.
        let pendingURL = location.runURL.deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "pending-completed-runs.json")
        if FileManager.default.fileExists(atPath: pendingURL.path) {
            let pending: PendingCompletedRuns
            do {
                pending = try CanonicalJSON.decode(PendingCompletedRuns.self, from: Data(contentsOf: pendingURL))
            } catch {
                throw EvaluationStoreError.persistence("Completed-run recovery data could not be checked before deletion: \(error.localizedDescription)")
            }
            if pending.runs.contains(where: { $0.id == id }) {
                throw EvaluationStoreError.resourceConflict("Save the pending completed runs before deleting this run.")
            }
        }
        let runSuiteDirectory = location.runURL.deletingLastPathComponent().deletingLastPathComponent()
        let snapshotURL = runSuiteDirectory.appending(path: "SnapshotRuns/\(id.uuidString).json")
        for recoveryURL in [runSuiteDirectory.appending(path: "active-run.json"), snapshotURL]
            where FileManager.default.fileExists(atPath: recoveryURL.path) {
            let checkpoint: ActiveRunRecord
            do {
                checkpoint = try CanonicalJSON.decode(ActiveRunRecord.self, from: Data(contentsOf: recoveryURL))
            } catch {
                throw EvaluationStoreError.persistence("Run recovery data could not be checked before deletion: \(error.localizedDescription)")
            }
            if checkpoint.summary.id == id || checkpoint.completedRun?.id == id || recoveryURL == snapshotURL {
                throw EvaluationStoreError.resourceConflict("Restore storage access and reopen the app to settle this run's recovery record before deleting it.")
            }
        }
        let deletionDirectory = location.runURL.deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "RunDeletions", directoryHint: .isDirectory)
        let deletionURL = deletionDirectory.appending(path: "\(id.uuidString).json")
        let isPending = location.runURL == deletionURL
        var isStaged = isPending
        do {
            if !isPending {
                try FileManager.default.createDirectory(at: deletionDirectory, withIntermediateDirectories: true)
                try FileManager.default.moveItem(at: location.runURL, to: deletionURL)
                isStaged = true
            }
            do {
                try removePromptImprovementEvidence(id: id, projectID: location.projectID, suiteID: location.suiteID)
            } catch {
                // No copied evidence has been removed yet. Restore a newly staged
                // run if its comparison cannot be updated, keeping the failed action a no-op.
                if !isPending {
                    try FileManager.default.moveItem(at: deletionURL, to: location.runURL)
                    isStaged = false
                }
                throw error
            }
            let evidenceURL = runEvidenceDirectory(
                projectID: location.projectID,
                suiteID: location.suiteID,
                runID: id
            )
            if FileManager.default.fileExists(atPath: evidenceURL.path) {
                try FileManager.default.removeItem(at: evidenceURL)
            }
            try FileManager.default.removeItem(at: deletionURL)
        } catch {
            // Once deletion starts, keep the run tombstoned. Cleanup can then
            // be retried by ID without re-exposing a run whose evidence may
            // already have been partly or completely removed.
            if isStaged && FileManager.default.fileExists(atPath: deletionURL.path) {
                if location.projectID == selectedProjectID, location.suiteID == selectedSuiteID {
                    runs.removeAll { $0.id == id }
                }
                if selection == .run(id) { selection = .suite }
            }
            throw EvaluationStoreError.persistence(error.localizedDescription)
        }

        if location.projectID == selectedProjectID, location.suiteID == selectedSuiteID {
            runs.removeAll { $0.id == id }
        }
        if selection == .run(id) { selection = .suite }
        return true
    }

    /// Removes a run from saved instruction-improvement reports in its owning suite.
    /// Updates selected local state with rollback, or writes another suite's state without changing UI selection.
    private func removePromptImprovementEvidence(id: UUID, projectID: UUID, suiteID: UUID) throws {
        let isSelected = projectID == selectedProjectID && suiteID == selectedSuiteID
        let url = EvaluationWorkspacePersistence.suiteDirectory(
            supportDirectory: supportDirectory, projectID: projectID, suiteID: suiteID
        ).appending(path: "state.json")
        var state: EvaluationSuiteLocalState
        if isSelected {
            state = suiteLocalState
        } else {
            do { state = try CanonicalJSON.decode(EvaluationSuiteLocalState.self, from: Data(contentsOf: url)) }
            catch CocoaError.fileReadNoSuchFile { return }
        }
        guard state.promptImprovements.contains(where: { $0.runs.contains(where: { $0.id == id }) }) else { return }
        for index in state.promptImprovements.indices {
            state.promptImprovements[index].removeRun(id: id)
        }
        if isSelected {
            let previous = suiteLocalState
            suiteLocalState = state
            do { try persistSuiteLocalState() }
            catch { suiteLocalState = previous; throw error }
        } else {
            try suiteLocalStateWriter(CanonicalJSON.data(for: state), url)
        }
    }

    var canResetWorkspace: Bool {
        !isRunning && !isReassessing && activeRun == nil && !isProcessingFiles && !isImportingFiles
    }

    /// A blank suite is intentionally incomplete; execution still validates it before running.
    /// Saves blank content under the existing suite ID, restoring captured suite/catalog/repository files if commit fails.
    /// After commit clears buffered edits and attempts old-draft and private-attachment cleanup, reporting cleanup failures.
    func resetSuite() throws {
        try requireIdle()
        guard !isImportingFiles else { throw EvaluationStoreError.fileOperationBusy }
        var blank = EvaluationSuite()
        blank.id = selectedSuiteID
        blank.name = "Untitled Suite"
        blank.instructions = ""
        blank.criteria = ""
        blank.scoringMode = .review
        blank.cases = [EvaluationCase(name: "Case 1", prompt: "", expected: "")]

        let previousSuite = suite
        let previousDraft = draftSuite
        let previousWorkspace = workspace
        let previousSelection = selection
        let previousNotice = notice
        let previousDraftSaveFailed = draftSaveFailed
        let suiteURL = suiteDirectory.appending(path: "suite.json")
        let catalogURL = supportDirectory.appending(path: EvaluationWorkspacePersistence.catalogFilename)
        let repositoryURL = EvaluationWorkspacePersistence.repositoryDefinitionURL(
            project: selectedProject,
            suite: selectedSuiteRecord
        )

        // Read every file that may be changed before creating directories or writing
        // the reset candidate. A failed snapshot is a no-op for the transaction.
        let previousSuiteFile = try snapshotFile(at: suiteURL)
        let previousCatalogFile = try snapshotFile(at: catalogURL)
        let previousRepositoryFile = try repositoryURL.map { try snapshotFile(at: $0) }

        let blankDefinition = EvaluationSuiteDefinition(suite: blank)
        let blankDefinitionData = try CanonicalJSON.data(for: blankDefinition)
        let blankDefinitionRevision = try EvaluationWorkspacePersistence.definitionRevision(blankDefinition)
        var repositoryData: Data?
        if repositoryURL != nil {
            if let previousRepositoryFile, previousRepositoryFile.existed {
                guard let previousData = previousRepositoryFile.data else {
                    throw EvaluationStoreError.persistence("The linked repository definition could not be read.")
                }
                let existing = try CanonicalJSON.decode(EvaluationSuiteDefinition.self, from: previousData)
                let existingRevision = try EvaluationWorkspacePersistence.definitionRevision(existing)
                if existingRevision != selectedSuiteRecord.lastRepositoryRevision,
                   existingRevision != blankDefinitionRevision {
                    throw EvaluationWorkspaceError.repositoryConflict
                }
                if existingRevision != blankDefinitionRevision {
                    repositoryData = blankDefinitionData
                }
            } else {
                repositoryData = blankDefinitionData
            }
        }

        let commitDate = Date()
        var committedWorkspace = workspace
        guard let projectIndex = committedWorkspace.projects.firstIndex(where: { $0.id == selectedProjectID }),
              let suiteIndex = committedWorkspace.projects[projectIndex].suites.firstIndex(where: { $0.id == selectedSuiteID }) else {
            throw EvaluationWorkspaceError.missingSuite
        }
        committedWorkspace.projects[projectIndex].suites[suiteIndex].name = blank.name
        committedWorkspace.projects[projectIndex].suites[suiteIndex].updatedAt = commitDate
        if repositoryURL != nil {
            committedWorkspace.projects[projectIndex].suites[suiteIndex].lastRepositoryRevision = blankDefinitionRevision
        }

        let blankSuiteData = try CanonicalJSON.data(for: blank)
        let committedCatalogData = try CanonicalJSON.data(for: committedWorkspace)
        do {
            try FileManager.default.createDirectory(at: suiteDirectory, withIntermediateDirectories: true)
            if let repositoryURL, let repositoryData {
                try FileManager.default.createDirectory(
                    at: repositoryURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try repositoryData.write(to: repositoryURL, options: .atomic)
            }
            try blankSuiteData.write(to: suiteURL, options: .atomic)
            try committedCatalogData.write(to: catalogURL, options: .atomic)

            // Publish in-memory state only after all persistent pieces commit.
            workspace = committedWorkspace
            suite = blank
            latestJudgeCheck = nil
            draftSuite = blank
            persistedEditorDraft = nil
        } catch {
            var rollbackErrors: [String] = []
            do { try restoreFile(previousCatalogFile) }
            catch { rollbackErrors.append("workspace catalog: \(error.localizedDescription)") }
            do { try restoreFile(previousSuiteFile) }
            catch { rollbackErrors.append("suite metadata: \(error.localizedDescription)") }
            if let previousRepositoryFile {
                do { try restoreFile(previousRepositoryFile) }
                catch { rollbackErrors.append("repository definition: \(error.localizedDescription)") }
            }

            suite = previousSuite
            draftSuite = previousDraft
            workspace = previousWorkspace
            selection = previousSelection
            notice = previousNotice
            draftSaveFailed = previousDraftSaveFailed
            if !rollbackErrors.isEmpty {
                throw EvaluationStoreError.persistence(
                    "\(error.localizedDescription) Rollback also failed for \(rollbackErrors.joined(separator: "; "))."
                )
            }
            if let storeError = error as? EvaluationStoreError { throw storeError }
            if let workspaceError = error as? EvaluationWorkspaceError { throw workspaceError }
            throw EvaluationStoreError.persistence(error.localizedDescription)
        }

        pendingPromptEdits.removeAll()
        draftSaveTask?.cancel()
        draftSaveTask = nil
        isDraftSavePending = false
        draftSaveFailed = false
        selection = .suite
        // Old drafts must not reappear after relaunch, even when the new suite is incomplete.
        if FileManager.default.fileExists(atPath: draftSuiteURL.path) {
            do {
                try FileManager.default.removeItem(at: draftSuiteURL)
            } catch {
                notice = "The suite was reset, but its older draft could not be removed: \(error.localizedDescription)"
            }
        }
        do {
            let validatedDirectory = try EvaluationAttachmentStorage.validatedStorageDirectory(attachmentsDirectory)
            for url in try FileManager.default.contentsOfDirectory(
                at: validatedDirectory,
                includingPropertiesForKeys: nil
            ) {
                try FileManager.default.removeItem(at: url)
            }
        } catch {
            let cleanupNotice = "The suite was reset, but some private attachment files could not be removed: \(error.localizedDescription)"
            notice = [notice, cleanupNotice].compactMap { $0 }.joined(separator: "\n")
        }
    }

    /// Clears selected-suite JSON history, recovery marker, improvement reports, and copied run evidence while idle.
    /// Stages history in deletion tombstones so cleanup failure cannot expose partial evidence, then reloads remaining history.
    func clearRunHistory() throws {
        try requireIdle()
        guard !isImportingFiles else { throw EvaluationStoreError.fileOperationBusy }
        // Include unreadable run files, which are not represented in the in-memory history.
        let files = try FileManager.default.contentsOfDirectory(
            at: runsDirectory, includingPropertiesForKeys: nil
        ).filter { $0.pathExtension == "json" }
        defer {
            runs = Self.loadRuns(
                from: runsDirectory,
                projectID: selectedProjectID,
                suiteID: selectedSuiteID
            ).runs
            if case .run(let id) = selection, !runs.contains(where: { $0.id == id }) {
                selection = .suite
            }
        }
        // Remove a completed run's recovery marker before its history file to prevent resurrection.
        if FileManager.default.fileExists(atPath: activeRunURL.path) {
            try FileManager.default.removeItem(at: activeRunURL)
        }
        // Keep runs hidden while their copied evidence is being removed. A failed
        // clear can retry these same tombstones without exposing partial evidence.
        let deletions = suiteDirectory.appending(path: "RunDeletions", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: deletions, withIntermediateDirectories: true)
        for file in files {
            try FileManager.default.moveItem(at: file, to: deletions.appending(path: file.lastPathComponent))
        }
        if !suiteLocalState.promptImprovements.isEmpty {
            let previous = suiteLocalState
            suiteLocalState.promptImprovements = []
            do { try persistSuiteLocalState() }
            catch { suiteLocalState = previous; throw error }
        }
        let evidence = suiteDirectory.appending(path: "RunEvidence", directoryHint: .isDirectory)
        if FileManager.default.fileExists(atPath: evidence.path) {
            try FileManager.default.removeItem(at: evidence)
        }
        try FileManager.default.removeItem(at: deletions)
        completedSamples = 0
        totalSamples = 0
        liveResponse = nil
    }

    /// Imports selected references and records adoption only after revision-bound attachment persistence succeeds.
    /// Reads bounded security-scoped files off the main actor, enforces 20-file/four-image capacity, and binds commit to the captured revision.
    /// Failures become notices; the task completes after processing state is cleared.
    @discardableResult
    func importFiles(_ urls: [URL]) -> Task<Void, Never>? {
        let span = urls.isEmpty ? nil : telemetry?.begin(.referenceImport)
        guard !isRunning, !isReassessing, !isProcessingFiles else {
            telemetry?.end(span, failure: .validation)
            notice = "Wait for the current operation to finish before changing files."
            return nil
        }
        _ = saveSuite()
        isProcessingFiles = true
        let expectedRevision = suiteRevision

        return Task {
            defer { isProcessingFiles = false }
            do {
                guard urls.count <= Self.maximumAttachments - suite.attachments.count else {
                    throw ImportError.tooManyFiles
                }
                let imageCount = urls.count {
                    UTType(filenameExtension: $0.pathExtension)?.conforms(to: .image) == true
                }
                guard imageCount <= Self.maximumImages - suite.attachments.count(where: { $0.kind == .image }) else {
                    throw ImportError.tooManyImages
                }
                let inputs = try await Task.detached(priority: .userInitiated) {
                    try urls.map { url -> AttachmentInput in
                        guard url.isFileURL else { throw ImportError.notRegularLocalFile }
                        let accessed = url.startAccessingSecurityScopedResource()
                        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                        let type = UTType(filenameExtension: url.pathExtension)
                        let isImage = type?.conforms(to: .image) == true
                        let data = try EvaluationAttachmentStorage.readImportFile(
                            at: url,
                            isImage: isImage,
                            maximumBytes: isImage ? Self.maximumImageBytes : Self.maximumTextFileBytes
                        )
                        return AttachmentInput(
                            id: UUID(),
                            name: url.lastPathComponent,
                            mediaType: type?.preferredMIMEType ?? "application/octet-stream",
                            data: data
                        )
                    }
                }.value
                try await importAttachments(inputs, expectedRevision: expectedRevision)
                telemetry?.end(span, failure: Task.isCancelled ? .cancelled : nil, recordsFeature: !urls.isEmpty)
            } catch {
                telemetry?.end(span, failure: error is ImportError ? .validation : .classify(error))
                notice = "Could not import files: \(error.localizedDescription)"
            }
        }
    }

    /// Imports reference data and records completed new attachments, excluding idempotent duplicates from adoption.
    /// New IDs require an idle workspace and matching revision before and after preparation off the main actor.
    /// Matching duplicates accept stale revisions or active runs, but still verify image bytes and reject changed selection or content.
    func importAttachment(
        id: UUID,
        name: String,
        mediaType: String,
        data: Data,
        expectedRevision: String
    ) async throws -> EvaluationAttachmentImportResult {
        let span = telemetry?.begin(.referenceImport)
        var failure: TelemetryFailure?
        var importedNewReference = false
        defer { telemetry?.end(span, failure: failure ?? (Task.isCancelled ? .cancelled : nil), recordsFeature: importedNewReference) }
        do {
            // Duplicate fast-path: re-preparing and comparing performs no mutation,
            // so it intentionally skips requireIdle/requireRevision and stays usable
            // with a stale revision or while a run is in progress. This keeps
            // at-least-once callers (notably MCP upload retries) idempotent: a retry
            // of an already-imported attachment reports "duplicate" with the current
            // revision instead of stale_revision (see
            // attachmentToolsAreBoundedAndNaturallyIdempotent). The selection guard
            // and post-prepare re-read still apply: if the suite changes mid-prepare
            // we report a conflict, and if the attachment disappears we report
            // not_found (surfaced to MCP as not_found).
            if suite.attachments.contains(where: { $0.id == id }) {
                let projectID = selectedProjectID
                let suiteID = selectedSuiteID
                let prepared = try await Task.detached(priority: .userInitiated) {
                    try Self.prepareAttachment(id: id, name: name, mediaType: mediaType, data: data)
                }.value
                guard selectedProjectID == projectID, selectedSuiteID == suiteID else {
                    throw EvaluationStoreError.resourceConflict("The selected workspace changed during attachment import.")
                }
                guard let existing = suite.attachments.first(where: { $0.id == id }) else {
                    throw EvaluationStoreError.resourceNotFound("Attachment")
                }
                guard existing == prepared.attachment else {
                    throw EvaluationStoreError.resourceConflict("Attachment ID already exists with different content.")
                }
                if existing.kind == .image {
                    _ = try attachmentData(id: existing.id)
                }
                return EvaluationAttachmentImportResult(
                    attachment: existing,
                    truncated: existing.text?.hasSuffix("\n[File truncated during import.]") == true,
                    duplicate: true,
                    revision: try currentSuiteRevision()
                )
            }
            try requireIdle()
            try requireRevision(expectedRevision)

            let prepared = try await Task.detached(priority: .userInitiated) {
                try Self.prepareAttachment(id: id, name: name, mediaType: mediaType, data: data)
            }.value

            try requireIdle()
            try requireRevision(expectedRevision)
            let result = try commitPreparedAttachments([prepared]).first!
            importedNewReference = !result.duplicate
            return result
        } catch {
            failure = error is ImportError ? .validation : .classify(error)
            throw error
        }
    }

    /// Flushes the draft, then attempts revision-bound attachment removal, reporting errors through notice.
    func removeAttachment(id: UUID) {
        _ = saveSuite()
        do {
            _ = try removeAttachment(id: id, expectedRevision: suiteRevision)
        } catch {
            notice = "Could not remove the imported file: \(error.localizedDescription)"
        }
    }

    /// Removes an attachment while idle at the expected revision, returning false if its ID is absent.
    /// Rejects removal of the last image while image tools are enabled; commits metadata before best-effort private-file cleanup.
    @discardableResult
    func removeAttachment(id: UUID, expectedRevision: String) throws -> Bool {
        try requireIdle()
        guard let attachment = suite.attachments.first(where: { $0.id == id }) else { return false }
        try requireRevision(expectedRevision)
        let storedURL = try attachment.storedFilename.map {
            try EvaluationAttachmentStorage.storedFileURL(
                filename: $0, attachmentID: attachment.id, in: attachmentsDirectory
            )
        }

        var candidate = suite
        candidate.attachments.removeAll { $0.id == id }
        if attachment.kind == .image,
           !suite.modelConfiguration.customizationSettings.visionSettings.isEmpty,
           !candidate.attachments.contains(where: { $0.kind == .image }) {
            throw EvaluationStoreError.invalidSuite(
                "Turn off OCR and barcode tools in Model before removing the last image."
            )
        }
        try commitSuite(candidate)
        draftSuite.attachments.removeAll { $0.id == id }

        if let storedURL {
            do {
                try FileManager.default.removeItem(at: storedURL)
            } catch CocoaError.fileNoSuchFile {
                // Missing content is already unreferenced.
            } catch {
                notice = "The attachment was removed, but its private file could not be cleaned up: \(error.localizedDescription)"
            }
        }
        return true
    }

    /// Returns a pending prompt edit, otherwise the draft prompt, or an empty string for an unknown case.
    func promptText(for caseID: UUID) -> String {
        pendingPromptEdits[caseID] ?? draftSuite.cases.first(where: { $0.id == caseID })?.prompt ?? ""
    }

    /// Buffers a changed prompt for an existing case and schedules autosave when workspace mutation is allowed.
    func editPrompt(_ text: String, for caseID: UUID) {
        guard allowWorkspaceMutation() else { return }
        guard !isRunning, !isProcessingFiles,
              draftSuite.cases.contains(where: { $0.id == caseID }) else { return }
        guard !promptText(for: caseID).utf8.elementsEqual(text.utf8) else { return }
        pendingPromptEdits[caseID] = text
        if draftSuite.cases.first(where: { $0.id == caseID })?.documentEvidence != nil {
            applyPendingPromptEdits() // Source-review status must reflect the visible question immediately.
        }
        scheduleSuiteSave()
    }

    /// Merges buffered prompts into existing draft cases and clears the pending-edit buffer.
    private func applyPendingPromptEdits() {
        guard !pendingPromptEdits.isEmpty else { return }
        var updated = draftSuite
        var changed = false
        for index in updated.cases.indices {
            if let prompt = pendingPromptEdits[updated.cases[index].id],
               !updated.cases[index].prompt.utf8.elementsEqual(prompt.utf8) {
                updated.cases[index].prompt = prompt
                changed = true
            }
        }
        pendingPromptEdits.removeAll()
        if changed { draftSuite = updated }
    }

    /// Replaces the pending autosave with a 350 ms debounce task and advances its generation.
    func scheduleSuiteSave() {
        draftSaveTask?.cancel()
        draftSaveGeneration &+= 1
        if !isDraftSavePending { isDraftSavePending = true }
        draftSaveTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(350)) }
            catch { return }
            self?.saveEditorIfNeeded()
        }
    }

    /// Check the full persisted representation only when normal equality cannot distinguish a byte-only edit.
    /// If encoding fails, require a real save so an undurable draft cannot pass the quit check.
    private static func sameEditorContent(_ lhs: EvaluationSuite, _ rhs: EvaluationSuite) -> Bool {
        guard lhs == rhs else { return false }
        do {
            return try CanonicalJSON.data(for: lhs, prettyPrinted: false) == CanonicalJSON.data(for: rhs, prettyPrinted: false)
        } catch {
            return false
        }
    }

    /// Merge buffered prompts first so a quick Undo also counts as clean. An incomplete draft on disk is durable.
    /// Keep explicit save and run requests separate because they require canonical validation.
    @discardableResult
    func saveEditorIfNeeded() -> Bool {
        applyPendingPromptEdits()
        guard !Self.sameEditorContent(draftSuite, persistedEditorDraft ?? suite) else {
            draftSaveTask?.cancel()
            draftSaveTask = nil
            if isDraftSavePending { isDraftSavePending = false }
            if draftSaveFailed && workspacePersistenceBlocker == nil { draftSaveFailed = false }
            return true
        }
        _ = saveSuite()
        return !draftSaveFailed
    }

    /// Awaits pending autosaves until the captured generation completes without a replacement.
    /// The optional main-actor callback runs after each task capture, before suspension.
    func waitForScheduledSuiteSave(onTaskCaptured: (@MainActor () -> Void)? = nil) async {
        while let task = draftSaveTask {
            let generation = draftSaveGeneration
            onTaskCaptured?()
            await task.value
            guard generation != draftSaveGeneration else { return }
        }
    }

    /// Invalidates on-device context metadata and drops a loaded Core AI model whose resource identity changed or cannot be read.
    func refreshModelMetadata() {
        onDeviceContextSizes.invalidate()
        guard draftSuite.modelConfiguration.provider == .coreAI,
              let loadedCoreAI,
              draftSuite.modelConfiguration.coreAISettings == loadedCoreAIConfiguration else { return }
        do {
            let current = try CoreAIModelLoader.resourceIdentity(
                for: draftSuite.modelConfiguration.coreAISettings
            )
            guard current != loadedCoreAI.resourceIdentity else { return }
            self.loadedCoreAI = nil
            coreAILoadStatus = .failed(
                "The Core AI model resource files changed. Load the model again before running."
            )
        } catch {
            self.loadedCoreAI = nil
            coreAILoadStatus = .failed(error.localizedDescription)
        }
    }

    /// Applies buffered prompts and attempts to commit the draft, returning true only for a valid canonical save.
    /// Invalid or failed commits fall back to revision-bound draft persistence; draftSaveFailed indicates whether that fallback also failed.
    /// Developer-feature saves validate transmitted inputs and scoring without requiring the subject model configuration.
    @discardableResult
    func saveSuite(forDeveloperFeature: Bool = false) -> Bool {
        let diagnostic = telemetry?.begin(.suiteSave)
        var diagnosticFailure: TelemetryFailure?
        defer { telemetry?.end(diagnostic, failure: diagnosticFailure) }
        if let workspacePersistenceBlocker {
            diagnosticFailure = .storage
            notice = workspacePersistenceBlocker
            draftSaveFailed = true
            return false
        }
        applyPendingPromptEdits()
        draftSaveTask?.cancel()
        draftSaveTask = nil
        if isDraftSavePending { isDraftSavePending = false }
        do {
            if forDeveloperFeature, let issue = developerFeatureValidationIssue(for: draftSuite) {
                throw EvaluationStoreError.invalidSuite(issue)
            }
            try commitSuite(draftSuite, includeSubjectModelConfiguration: !forDeveloperFeature)
            return true
        } catch EvaluationStoreError.invalidSuite {
            diagnosticFailure = .validation
            persistCurrentDraft(fallbackNotice: nil)
            return false
        } catch {
            diagnosticFailure = .classify(error)
            persistCurrentDraft(fallbackNotice: "Could not save the suite: \(error.localizedDescription)")
            return false
        }
    }

    /// Atomically saves the current draft against the canonical revision and updates draft-save failure state.
    /// Uses the optional fallback notice on success and a storage notice on failure.
    private func persistCurrentDraft(fallbackNotice: String?) {
        do {
            try EvaluationWorkspacePersistence.createSuiteDirectories(at: suiteDirectory)
            let record = SuiteDraftRecord(
                canonicalRevision: try currentSuiteRevision(),
                suite: draftSuite
            )
            try CanonicalJSON.data(for: record).write(to: draftSuiteURL, options: .atomic)
            persistedEditorDraft = draftSuite
            draftSaveFailed = false
            if let fallbackNotice { notice = fallbackNotice }
        } catch {
            draftSaveFailed = true
            notice = "Could not save the draft: \(error.localizedDescription)"
        }
    }

    /// Saves the draft and starts a fresh run at the canonical revision, reporting admission errors through notice.
    func startRun() {
        guard saveSuite() else { return }
        do {
            _ = try startRun(id: UUID(), expectedRevision: suiteRevision)
        } catch {
            notice = error.localizedDescription
        }
    }

    /// Requests cancellation of direct feature work and the active run, or other owned run work when no active record exists.
    /// Cancellation checkpoint errors are reported through notice.
    func cancelRun() {
        directFeatureTask?.cancel()
        guard let id = activeRun?.id else {
            runTask?.cancel()
            return
        }
        do {
            _ = try cancelRun(id: id)
        } catch {
            notice = error.localizedDescription
        }
    }

    /// Called after paired and coordinated feature owners have joined their work.
    /// Await run saves and judge cleanup before the app exits.
    func closeAndWait() async {
        let task = runTask
        let featureTask = directFeatureTask
        let judgingTask = reassessmentTask
        beginClosing()
        await task?.value
        _ = await featureTask?.result
        await judgingTask?.value
        saveEditorIfNeeded()
    }

    /// Closes new execution admission, flushes review drafts, and requests reassessment and run cancellation.
    func beginClosing() {
        isClosing = true
        reviewDrafts.flushPendingDrafts()
        reassessmentTask?.cancel()
        cancelRun()
    }

    /// Retries retained single-run and batch history saves, clearing notice only when no completed run remains unsaved.
    func retryPendingRunSave() {
        do {
            try retryUnsavedRun()
            if !hasUnsavedCompletedRun { notice = nil }
        } catch {
            notice = error.localizedDescription
        }
    }

    /// Finds a run in retained unsaved evidence, the pending batch, selected history, or persisted workspace history.
    func run(with id: UUID) -> EvaluationRun? {
        if let unsavedRun, unsavedRun.id == id { return unsavedRun }
        if let pending = pendingCompletedRuns?.runs.first(where: { $0.id == id }) { return pending }
        return runs.first { $0.id == id } ?? persistedRunLocation(id: id)?.run
    }

    /// Starts a run for the expected canonical revision, returning the known operation for an existing ID with that revision.
    /// New runs require idle, valid storage and checkpoint immutable inputs before launching; admission errors emit telemetry.
    @discardableResult
    func startRun(id: UUID, expectedRevision: String) throws -> EvaluationRunOperation {
        do { return try beginRun(id: id, expectedRevision: expectedRevision) }
        catch { telemetry?.issue(.evaluation, .classify(error)); throw error }
    }

    /// Retries pending history saves, resolves idempotent run IDs, and admits a validated revision-bound execution.
    /// Copies subject evidence and checkpoints before publishing active state; terminal work retains the owning project and suite.
    private func beginRun(id: UUID, expectedRevision: String) throws -> EvaluationRunOperation {
        try retryUnsavedRun()
        if let existing = runStatus(id: id) {
            guard existing.suiteRevision == expectedRevision else {
                throw EvaluationStoreError.resourceConflict("Run ID already belongs to another suite revision.")
            }
            return existing
        }
        try requireIdle()
        try requireRevision(expectedRevision)
        if let unresolvedCheckpointMessage { throw EvaluationStoreError.persistence(unresolvedCheckpointMessage) }
        refreshModelMetadata()
        guard let issue = validationIssue(for: suite) else {
            let suiteSnapshot = suite
            let externalJudge = try resolvedJudge(for: suiteSnapshot)
            let ownerProjectID = selectedProjectID
            let ownerSuiteID = selectedSuiteID
            let repositoryRoot = selectedProject.repository?.rootPath
            let startedAt = Date()
            let total = suiteSnapshot.cases.count * suiteSnapshot.repetitions
            let active = EvaluationActiveRun(
                id: id,
                suiteRevision: expectedRevision,
                startedAt: startedAt,
                completedSamples: 0,
                totalSamples: total,
                cancellationRequested: false,
                projectID: ownerProjectID,
                suiteID: ownerSuiteID
            )
            let evidence = try snapshotSubjectEvidence(
                runID: id,
                suite: suiteSnapshot,
                projectID: ownerProjectID,
                suiteID: ownerSuiteID
            )
            let images: [ImageEvaluationInput]
            let record = ActiveRunRecord(
                summary: active, suite: suiteSnapshot, results: [], subjectEvidence: evidence
            )

            do {
                images = try imageInputs(
                    for: evidence,
                    projectID: ownerProjectID,
                    suiteID: ownerSuiteID,
                    runID: id
                )
                try commitSuite(suiteSnapshot)
                try persistActiveRun(record)
            } catch {
                try? FileManager.default.removeItem(
                    at: runEvidenceDirectory(projectID: ownerProjectID, suiteID: ownerSuiteID, runID: id)
                )
                throw error
            }
            evaluationTelemetry = telemetry?.begin(.evaluation)
            activeRun = active
            activeRunSuite = suiteSnapshot
            activeRunEvidence = evidence
            activeRunResults = []
            liveResponse = nil
            isRunning = true
            completedSamples = 0
            totalSamples = total

            runTask = Task { [weak self] in
                guard let self else { return }
                let repositorySnapshot: EvaluationRepositorySnapshot? = if let repositoryRoot {
                    await EvaluationRepositoryInspector.snapshot(rootPath: repositoryRoot)
                } else {
                    nil
                }
                var run = await runner.run(
                    id: id,
                    suiteRevision: expectedRevision,
                    startedAt: startedAt,
                    suite: suiteSnapshot,
                    images: images,
                    externalJudge: externalJudge,
                    liveResponse: { [weak self] response in
                        await self?.updateLiveResponse(runID: id, response: response)
                    }
                ) { [weak self] result, completed, total in
                    await self?.updateProgress(runID: id, result: result, completed: completed, total: total)
                }
                if self.activeRun?.id == id,
                   self.activeRun?.cancellationRequested == true {
                    run.cancelled = true
                    run.terminationReason = "cancelled"
                }
                run.projectID = ownerProjectID
                run.suiteDefinition = EvaluationSuiteDefinition(suite: suiteSnapshot)
                run.subjectEvidence = evidence
                if let assessmentIndex = run.assessments?.firstIndex(where: { $0.id == run.selectedAssessmentID }) {
                    run.assessments?[assessmentIndex].subjectEvidenceDigest = evidence.digest
                }
                run.repository = repositorySnapshot
                finish(run)
                liveResponse = nil
            }
            return operation(for: active)
        }
        throw EvaluationStoreError.invalidSuite(issue)
    }

    /// Returns active or retained/saved run progress and its terminal phase, or nil when the ID is unknown.
    func runStatus(id: UUID) -> EvaluationRunOperation? {
        if let activeRun, activeRun.id == id { return operation(for: activeRun) }
        guard let run = run(with: id) else { return nil }
        let phase: EvaluationRunPhase
        if run.cancelled {
            phase = .cancelled
        } else if run.terminationReason == "interrupted" {
            phase = .interrupted
        } else if run.stoppedEarly {
            phase = .stopped
        } else {
            phase = .completed
        }
        return EvaluationRunOperation(
            id: run.id,
            suiteRevision: run.suiteRevision,
            phase: phase,
            completedSamples: run.results.count,
            totalSamples: run.plannedResultCount,
            startedAt: run.startedAt,
            completedAt: run.completedAt,
            projectID: run.projectID,
            suiteID: run.suiteID
        )
    }

    /// Publishes streamed output only for the current active run and a noncancelled callback task.
    private func updateLiveResponse(runID: UUID, response: EvaluationLiveResponse) {
        guard activeRun?.id == runID, !Task.isCancelled else { return }
        liveResponse = response
    }

    /// Requests cancellation of the matching active run and returns its operation, or an already terminal operation.
    /// Stops the task before saving the request so storage failure cannot prevent cancellation.
    /// Throws for unknown runs or completed evidence awaiting a save; repeated requests do not resubmit cancellation.
    @discardableResult
    func cancelRun(id: UUID) throws -> EvaluationRunOperation {
        if hasUnsavedCompletedRun {
            throw EvaluationStoreError.resourceConflict(
                "The run has finished and is waiting to be saved. Retry saving instead of cancelling it."
            )
        }
        if let finished = runStatus(id: id), finished.phase != .running, finished.phase != .cancellationRequested {
            return finished
        }
        guard var active = activeRun, active.id == id else {
            throw EvaluationStoreError.resourceNotFound("Run")
        }
        if !active.cancellationRequested {
            active.cancellationRequested = true
            // Stopping the subject must not depend on storage remaining writable.
            // Retain the in-memory request even if its checkpoint cannot be saved.
            activeRun = active
            runTask?.cancel()
            guard let activeRunSuite else {
                throw EvaluationStoreError.persistence("The active run snapshot is unavailable.")
            }
            try persistActiveRun(ActiveRunRecord(
                summary: active, suite: activeRunSuite, results: activeRunResults,
                subjectEvidence: activeRunEvidence
            ))
        }
        if !isRunning {
            try retryUnsavedRun()
            if let finished = runStatus(id: id), finished.phase != .running, finished.phase != .cancellationRequested {
                return finished
            }
            if unsavedRun != nil {
                throw EvaluationStoreError.persistence("The completed run still needs to be saved.")
            }
        }
        return operation(for: active)
    }

    /// Encodes retained or saved run evidence as canonical JSON, throwing when the run is unknown.
    func canonicalRunData(id: UUID) throws -> Data {
        guard let run = run(with: id) else { throw EvaluationStoreError.resourceNotFound("Run") }
        return try CanonicalJSON.data(for: run)
    }

    /// Returns collected partial results only for the matching active run.
    func partialResults(runID: UUID) -> [EvaluationSampleResult] {
        activeRun?.id == runID ? activeRunResults : []
    }

    /// Returns retained UTF-8 attachment text or bounded private image bytes for a canonical attachment.
    /// Image reads validate a contained regular file, the 10 MB limit, saved byte count, and checksum; missing or changed data throws.
    func attachmentData(id: UUID) throws -> (attachment: EvaluationAttachment, data: Data) {
        guard let attachment = suite.attachments.first(where: { $0.id == id }) else {
            throw EvaluationStoreError.resourceNotFound("Attachment")
        }
        if let text = attachment.text { return (attachment, Data(text.utf8)) }
        guard let storedFilename = attachment.storedFilename else {
            throw EvaluationStoreError.persistence("The attachment has no stored content.")
        }
        do {
            let url = try EvaluationAttachmentStorage.storedFileURL(
                filename: storedFilename, attachmentID: attachment.id, in: attachmentsDirectory
            )
            // Read metadata before opening the file, then cap the stream at the
            // image limit plus one byte. This bounds a replacement-file race as
            // well as an honest oversized file.
            let values = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            guard values.isRegularFile == true else {
                throw EvaluationStoreError.persistence("The stored attachment is not a regular file.")
            }
            guard let reportedByteCount = values.fileSize else {
                throw EvaluationStoreError.persistence("The stored attachment size could not be determined.")
            }
            guard reportedByteCount <= Self.maximumImageBytes else {
                throw EvaluationStoreError.persistence(
                    "The stored attachment exceeds the maximum allowed image size. Remove it and import it again."
                )
            }
            guard reportedByteCount == attachment.byteCount else {
                throw EvaluationStoreError.persistence(
                    "The stored attachment failed its size or checksum validation. Remove it and import it again."
                )
            }
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            let data = try EvaluationAttachmentStorage.readBoundedData(
                reportedByteCount: reportedByteCount,
                maximumBytes: Self.maximumImageBytes,
                tooLargeError: {
                    EvaluationStoreError.persistence(
                        "The stored attachment exceeds the maximum allowed image size. Remove it and import it again."
                    )
                },
                readChunk: { try handle.read(upToCount: $0) }
            )
            guard data.count == attachment.byteCount,
                  Self.sha256(data) == attachment.sha256 else {
                throw EvaluationStoreError.persistence(
                    "The stored attachment failed its size or checksum validation. Remove it and import it again."
                )
            }
            return (attachment, data)
        } catch {
            if let storeError = error as? EvaluationStoreError { throw storeError }
            throw EvaluationStoreError.persistence(error.localizedDescription)
        }
    }

    /// Finalizes only the current run, assigns history order, and publishes saved history and selection.
    /// On write failure retains terminal evidence and attempts a recovery checkpoint for retry before clearing task ownership.
    /// Records completion after the history write, preserving cancellation or execution failure over storage failure.
    private func finish(_ run: EvaluationRun) {
        guard activeRun?.id == run.id else { return }
        let run = runPreparedForHistory(run)
        let executionFailure = TelemetryFailure.evaluationFailure(results: run.results, cancelled: run.cancelled)
        do {
            try persistRun(run)
            telemetry?.end(evaluationTelemetry, failure: executionFailure)
            evaluationTelemetry = nil
            runs.removeAll { $0.id == run.id }
            runs.insert(run, at: 0)
            selection = .run(run.id)
            try? FileManager.default.removeItem(at: activeRunURL)
        } catch {
            telemetry?.end(evaluationTelemetry, failure: executionFailure ?? .classify(error))
            evaluationTelemetry = nil
            unsavedRun = run
            if let activeRun, let activeRunSuite {
                try? persistActiveRun(ActiveRunRecord(
                    summary: activeRun, suite: activeRunSuite, results: run.results,
                    completedRun: run, subjectEvidence: activeRunEvidence
                ))
            }
            notice = "The run finished, but its trace could not be saved: \(error.localizedDescription). Restore storage access and try again to save it."
            activeRunResults = run.results
            if var active = activeRun {
                active.completedSamples = run.results.count
                activeRun = active
            }
            isRunning = false
            runTask = nil
            return
        }
        if unsavedRun != nil { notice = nil }
        unsavedRun = nil
        activeRun = nil
        activeRunSuite = nil
        activeRunEvidence = nil
        activeRunResults = []
        isRunning = false
        runTask = nil
    }

    /// Appends a sample and publishes counters only for the matching active run.
    /// Attempts a recovery checkpoint after each sample and reports checkpoint failure without discarding progress.
    private func updateProgress(
        runID: UUID,
        result: EvaluationSampleResult,
        completed: Int,
        total: Int
    ) {
        guard var active = activeRun, active.id == runID else { return }
        activeRunResults.append(result)
        completedSamples = completed
        totalSamples = total
        active.completedSamples = completed
        active.totalSamples = total
        activeRun = active
        if let activeRunSuite {
            do {
                try persistActiveRun(
                    ActiveRunRecord(
                        summary: active, suite: activeRunSuite, results: activeRunResults,
                        subjectEvidence: activeRunEvidence
                    ), recordOperation: false
                )
            } catch {
                notice = "Run progress could not be checkpointed: \(error.localizedDescription)"
            }
        }
    }

    /// Returns the first suite validation issue, or nil when enabled checks pass.
    /// Always checks case, sample, text, attachment, scoring, and release-policy bounds.
    /// Flags separately enable runtime readiness and subject-model configuration checks for external feature execution.
    func validationIssue(
        for candidate: EvaluationSuite,
        includeModelReadiness: Bool = true,
        includeSubjectModelConfiguration: Bool = true
    ) -> String? {
        if let issue = candidate.documentValidationIssue(requireReview: includeModelReadiness) { return issue }
        let configuration = candidate.modelConfiguration
        let capabilities = selectedModelCapabilities(for: candidate)
        let validateCapabilities = configuration.provider != .coreAI || coreAIModel(for: candidate) != nil
        if includeSubjectModelConfiguration {
            if let issue = configuration.customizationSettings.validationIssue { return issue }
            if configuration.reasoningLevel == .custom,
               configuration.customizationSettings.reasoningName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return "Enter the reasoning value supported by the selected provider."
            }
            if let issue = candidate.features.validationIssue { return issue }
            if candidate.features.profile.enabled, candidate.features.profile.requireToolFirst,
               !candidate.hasConfiguredTools {
                return "A profile that requires a tool call must enable at least one tool."
            }
            if candidate.hasConfiguredTools, validateCapabilities, !capabilities.contains(.toolCalling) {
                return "The selected model does not support tool calling."
            }
            if candidate.features.tools.contains(where: { $0.name == ReferenceLookupTool.toolName }) {
                return "Custom tools must not use the reserved reference lookup name."
            }
            let vision = configuration.customizationSettings.visionSettings
            if !vision.isEmpty {
                if validateCapabilities && !capabilities.contains(.toolCalling) { return "Image tools require a model that supports tool calling." }
                if !candidate.attachments.contains(where: { $0.kind == .image }) {
                    return "Attach an image before enabling OCR or barcode tools."
                }
            }
            if candidate.features.tools.contains(where: { vision.enabledToolNames.contains($0.name) }) {
                return "Custom tool names must differ from the enabled image tool names."
            }
            if candidate.features.tools.contains(where: {
                candidate.features.spotlightSearch.enabledToolNames.contains($0.name)
            }) {
                return "Custom tool names must differ from the enabled Spotlight tool name."
            }
            if !candidate.features.tools.isEmpty, validateCapabilities && !capabilities.contains(.toolCalling) {
                return "The current model does not support custom tool calls."
            }
            if !candidate.features.outputFields.isEmpty, validateCapabilities && !capabilities.contains(.guidedGeneration) {
                return "The current model does not support guided output."
            }
            if configuration.provider == .customHTTP, let issue = configuration.customProviderSettings.validationIssue {
                return issue
            }
            if !candidate.features.profile.enabled,
               configuration.customizationSettings.toolCalling == .required,
               !candidate.hasConfiguredTools {
                return "Required tool calling needs at least one enabled tool."
            }
        }
        if candidate.cases.isEmpty {
            return "Add at least one evaluation case."
        }
        if candidate.cases.count > Self.maximumCases {
            return "Keep the suite to \(Self.maximumCases) cases or fewer."
        }
        if !(1...5).contains(candidate.repetitions) {
            return "Choose between one and five repetitions."
        }
        let (plannedSamples, overflowed) = candidate.cases.count.multipliedReportingOverflow(by: candidate.repetitions)
        if overflowed || plannedSamples > Self.maximumPlannedSamples {
            return "Keep the run to \(Self.maximumPlannedSamples) planned samples or fewer."
        }
        let releasePolicy = candidate.releasePolicy
        if !(0...(Self.maximumPlannedSamples * 2)).contains(releasePolicy.maximumErrorCount) {
            return "Keep the release error limit between 0 and \(Self.maximumPlannedSamples * 2)."
        }
        if let latency = releasePolicy.maximumAverageLatencyMilliseconds,
           !latency.isFinite || latency < 0 {
            return "The release latency limit must be a finite nonnegative number."
        }
        if !releasePolicy.maximumPassRateRegression.isFinite
            || !(0...1).contains(releasePolicy.maximumPassRateRegression) {
            return "The allowed pass-rate regression must be between 0 and 1."
        }
        if Set(releasePolicy.criticalCaseIDs).count != releasePolicy.criticalCaseIDs.count
            || !Set(releasePolicy.criticalCaseIDs).isSubset(of: Set(candidate.cases.map(\.id))) {
            return "Every critical release case must uniquely identify a case in this suite."
        }
        if Set(candidate.cases.map(\.id)).count != candidate.cases.count {
            return "Every case needs a unique ID."
        }
        if candidate.cases.contains(where: { $0.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            return "Every case needs a prompt."
        }
        if let issue = candidate.cases.lazy.compactMap(\.conversation.validationIssue).first {
            return issue
        }
        if let issue = candidate.cases.lazy.compactMap({ evaluationCase in
            EvaluationFieldAssertions.validationIssue(
                assertions: evaluationCase.fieldAssertions ?? [],
                scoringMode: candidate.scoringMode
            )
        }).first {
            return issue
        }
        if candidate.instructions.count > Self.maximumFieldCharacters
            || candidate.cases.contains(where: {
                $0.prompt.count > Self.maximumFieldCharacters
                    || $0.expected.count > Self.maximumFieldCharacters
                    || $0.conversation.setupTurns.contains(where: {
                        $0.prompt.count > Self.maximumFieldCharacters
                    })
            }) {
            return "Instructions, prompts, and expected responses must each contain \(Self.maximumFieldCharacters) characters or fewer."
        }
        let suiteCharacterCount = candidate.name.count
            + candidate.version.count
            + candidate.instructions.count
            + candidate.criteria.count
            + candidate.cases.reduce(0) {
                $0 + $1.name.count + $1.prompt.count + $1.expected.count + $1.conversation.textCharacterCount
                    + ($1.fieldAssertions ?? []).reduce(0) { $0 + $1.pointer.count + $1.expectedValue.count }
            }
        if suiteCharacterCount > Self.maximumCombinedSuiteCharacters {
            return "Keep the suite text to \(Self.maximumCombinedSuiteCharacters) characters or fewer."
        }
        if candidate.scoringMode.needsExpected,
           candidate.cases.contains(where: { $0.expected.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            return "Enter an expected answer in each case for \(candidate.scoringMode.title) scoring."
        }
        if candidate.scoringMode == .modelJudge {
            if candidate.rubricCriteria.isEmpty {
                return "Add at least one requirement for the AI rubric."
            }
            if candidate.rubricCriteria.count > 4 {
                return "Keep the AI rubric to four requirements or fewer so the judge can evaluate each one reliably."
            }
            if candidate.rubricCriteria.contains(where: { $0.count > Self.maximumRubricRequirementCharacters }) {
                return "Keep each rubric requirement to \(Self.maximumRubricRequirementCharacters) characters or fewer."
            }
            if candidate.judgeConfiguration.usesExternalConnection {
                guard let connectionID = candidate.judgeConfiguration.connectionID,
                      let connection = judgeConnections.first(where: { $0.id == connectionID }) else {
                    return "Choose an independent judge connection."
                }
                if let issue = connection.validationIssue { return issue }
                if candidate.hasDocumentCases, connection.capabilities.contextWindowTokens == nil {
                    return "Declare the independent judge's context window in Settings before using it with document cases."
                }
                if !connection.capabilities.structuredOutputs {
                    return "The independent judge must support structured outputs."
                }
                if candidate.attachments.contains(where: { $0.kind == .image }),
                   candidate.judgeConfiguration.includeReferenceAttachments,
                   !connection.capabilities.multimodal {
                    return "The suite sends image evidence, but the selected judge is not configured for multimodal input."
                }
                if includeModelReadiness,
                   !candidate.judgeConfiguration.hasCurrentExternalEvidenceApproval(for: connection) {
                    return "Review and approve the exact external judge evidence disclosure before running."
                }
            } else if includeSubjectModelConfiguration && validateCapabilities && !capabilities.contains(.guidedGeneration) {
                return "The selected subject model does not support the guided output required for same-model judging. Choose an independent judge or another subject model."
            }
        }
        if includeSubjectModelConfiguration {
            if !(128...4_096).contains(configuration.maximumResponseTokens) {
                return "Choose a maximum response length between 128 and 4,096 tokens."
            }
            if let maximumInputTokens = configuration.maximumInputTokens,
               !(512...32_768).contains(maximumInputTokens) {
                return "Choose an input ceiling between 512 and 32,768 tokens."
            }
            if configuration.temperatureEnabled,
               !configuration.temperature.isFinite || !(0...1).contains(configuration.temperature) {
                return "Temperature must be between 0 and 1."
            }
            if configuration.samplingMode == .topK, !(1...1_000).contains(configuration.topK) {
                return "Top K must be between 1 and 1,000."
            }
            if configuration.samplingMode == .probability,
               !configuration.probabilityThreshold.isFinite || !(0.01...1).contains(configuration.probabilityThreshold) {
                return "Probability threshold must be between 0.01 and 1."
            }
            if configuration.reasoningLevel != .automatic,
               validateCapabilities && !capabilities.contains(.reasoning) {
                return "The selected model does not support explicit reasoning levels. Choose Automatic."
            }
            if candidate.features.profile.enabled,
               candidate.features.profile.afterToolReasoningLevel != .automatic,
               validateCapabilities && !capabilities.contains(.reasoning) {
                return "The selected model does not support explicit reasoning levels in the active profile. Choose Automatic."
            }
            if candidate.hasConfiguredTools, !(1...4).contains(configuration.maximumToolCalls) {
                return "The tool call limit must be between one and four calls per sample."
            }
            if configuration.referenceMode == .lookupTool {
                if validateCapabilities && !capabilities.contains(.toolCalling) {
                    return "The selected model does not support tool calling."
                }
                if !candidate.attachments.contains(where: { $0.kind == .text }) {
                    return "Import at least one text reference before enabling reference search."
                }
                if !(1...4).contains(configuration.maximumToolCalls) {
                    return "The reference tool limit must be between one and four calls per response."
                }
            }
            let modelContextSize = contextSize(for: candidate)
            let allocation = configuration.contextAllocation(
                contextSize: modelContextSize,
                includesModelJudge: candidate.usesSubjectModelForJudging,
                sharedToolOutputReserve: candidate.sharedToolOutputReserve,
                maximumSubjectResponseTokens: candidate.responseTokenReserve()
            )
            let contextSizeIsAuthoritative = candidate.modelConfiguration.provider != .onDevice
                || !onDeviceContextSizes.usedFallback(for: configuration)
            if contextSizeIsAuthoritative, modelContextSize > 0, allocation.effectiveInputLimit < 512 {
                return "Reduce the response limit or reference-tool call limit so at least 512 input tokens remain."
            }
        }
        if candidate.attachments.count > Self.maximumAttachments {
            return "A suite can attach up to \(Self.maximumAttachments) files."
        }
        if candidate.attachments.count(where: { $0.kind == .image }) > Self.maximumImages {
            return "A suite can attach up to \(Self.maximumImages) images."
        }
        if Set(candidate.attachments.map(\.id)).count != candidate.attachments.count {
            return "Every attachment needs a unique ID."
        }
        if includeSubjectModelConfiguration,
           candidate.attachments.contains(where: { $0.kind == .image }),
           validateCapabilities && !capabilities.contains(.vision) {
            return "The selected model does not support image input."
        }
        let status = modelStatus(for: candidate)
        return includeModelReadiness && !status.isAvailable ? status.detail : nil
    }

    /// Builds ordered image inputs from the selected suite's private attachment paths.
    /// Throws for missing filenames or unsafe storage paths; content integrity is verified by later evidence capture.
    private func imageInputs(for suite: EvaluationSuite) throws -> [ImageEvaluationInput] {
        try suite.attachments
            .filter { $0.kind == .image }
            .enumerated()
            .map { index, attachment in
                guard let storedFilename = attachment.storedFilename else {
                    throw EvaluationStoreError.persistence("Image evidence has no stored filename.")
                }
                return ImageEvaluationInput(
                    label: "file-\(index + 1)",
                    url: try EvaluationAttachmentStorage.storedFileURL(
                        filename: storedFilename, attachmentID: attachment.id, in: attachmentsDirectory
                    )
                )
            }
    }

    /// Returns the owning suite's per-run directory for copied immutable evidence.
    private func runEvidenceDirectory(
        projectID: UUID,
        suiteID: UUID,
        runID: UUID
    ) -> URL {
        EvaluationWorkspacePersistence.suiteDirectory(
            supportDirectory: supportDirectory,
            projectID: projectID,
            suiteID: suiteID
        )
        .appending(path: "RunEvidence", directoryHint: .isDirectory)
        .appending(path: runID.uuidString, directoryHint: .isDirectory)
    }

    /// Copies verified image bytes and snapshots text, cases, and instructions into new digest-bound run evidence.
    /// Rejects an existing evidence directory and attempts to remove newly staged evidence if capture fails.
    private func snapshotSubjectEvidence(
        runID: UUID,
        suite: EvaluationSuite,
        projectID: UUID,
        suiteID: UUID
    ) throws -> EvaluationSubjectEvidenceSnapshot {
        let destination = runEvidenceDirectory(projectID: projectID, suiteID: suiteID, runID: runID)
        let sourceAttachments = EvaluationWorkspacePersistence.suiteDirectory(
            supportDirectory: supportDirectory,
            projectID: projectID,
            suiteID: suiteID
        ).appending(path: "Attachments", directoryHint: .isDirectory)
        guard !FileManager.default.fileExists(atPath: destination.path) else {
            throw EvaluationStoreError.resourceConflict("Run evidence already exists for this run ID.")
        }
        do {
            try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
            var snapshots: [EvaluationSubjectAttachmentSnapshot] = []
            for attachment in suite.attachments {
                if attachment.kind == .image {
                    guard let storedFilename = attachment.storedFilename else {
                        throw EvaluationStoreError.persistence("Image evidence has no stored filename.")
                    }
                    let source = try EvaluationAttachmentStorage.storedFileURL(
                        filename: storedFilename, attachmentID: attachment.id, in: sourceAttachments
                    )
                    let data = try Data(contentsOf: source, options: .mappedIfSafe)
                    guard data.count == attachment.byteCount, Self.sha256(data) == attachment.sha256 else {
                        throw EvaluationStoreError.persistence("Image evidence does not match its saved digest.")
                    }
                    let evidenceFilename = attachment.id.uuidString
                        + (source.pathExtension.isEmpty ? "" : ".\(source.pathExtension)")
                    try data.write(to: destination.appending(path: evidenceFilename), options: .atomic)
                    snapshots.append(.init(
                        id: attachment.id, name: attachment.name, kind: attachment.kind,
                        byteCount: attachment.byteCount, sha256: attachment.sha256,
                        storedFilename: evidenceFilename, text: nil
                    ))
                } else {
                    snapshots.append(.init(
                        id: attachment.id, name: attachment.name, kind: attachment.kind,
                        byteCount: attachment.byteCount, sha256: attachment.sha256,
                        storedFilename: nil, text: attachment.text
                    ))
                }
            }
            return EvaluationSubjectEvidenceSnapshot(
                instructions: suite.instructions,
                cases: suite.cases,
                attachments: snapshots,
                digest: try EvaluationSubjectEvidenceSnapshot.digest(
                    instructions: suite.instructions,
                    cases: suite.cases,
                    attachments: snapshots
                )
            )
        } catch {
            try? FileManager.default.removeItem(at: destination)
            if let storeError = error as? EvaluationStoreError { throw storeError }
            throw EvaluationStoreError.persistence(error.localizedDescription)
        }
    }

    /// Returns integrity-checked immutable evidence, or reconstructs legacy evidence from saved cases and matching current attachments.
    /// Throws when historical definitions or matching attachment storage cannot be recovered.
    private func subjectEvidence(for run: EvaluationRun) throws -> EvaluationSubjectEvidenceSnapshot {
        if let evidence = run.subjectEvidence {
            guard evidence.hasValidDigest else {
                throw EvaluationStoreError.persistence("The run's immutable subject evidence failed its integrity check.")
            }
            return evidence
        }

        let cases = run.plannedCases ?? run.suiteDefinition?.cases ?? []
        guard !cases.isEmpty else {
            throw EvaluationStoreError.persistence("The run has no immutable case definitions for reassessment.")
        }
        let legacyAttachments = try run.attachments.map { trace -> EvaluationSubjectAttachmentSnapshot in
            guard let current = suite.attachments.first(where: {
                $0.name == trace.name && $0.kind == trace.kind
                    && $0.byteCount == trace.byteCount && $0.sha256 == trace.sha256
            }) else {
                throw EvaluationStoreError.persistence("The run's historical attachment evidence is unavailable.")
            }
            if current.kind == .image {
                guard let storedFilename = current.storedFilename else {
                    throw EvaluationStoreError.persistence("The run's historical image evidence is unavailable.")
                }
                let storedURL = try EvaluationAttachmentStorage.storedFileURL(
                    filename: storedFilename, attachmentID: current.id, in: attachmentsDirectory
                )
                guard FileManager.default.fileExists(atPath: storedURL.path) else {
                    throw EvaluationStoreError.persistence("The run's historical image evidence is unavailable.")
                }
                return .init(
                    id: current.id, name: current.name, kind: current.kind,
                    byteCount: current.byteCount, sha256: current.sha256,
                    storedFilename: current.storedFilename, text: nil
                )
            }
            return .init(
                id: current.id, name: current.name, kind: current.kind,
                byteCount: current.byteCount, sha256: current.sha256,
                storedFilename: nil, text: current.text
            )
        }
        return EvaluationSubjectEvidenceSnapshot(
            instructions: run.instructions,
            cases: cases,
            attachments: legacyAttachments,
            digest: try EvaluationSubjectEvidenceSnapshot.digest(
                instructions: run.instructions,
                cases: cases,
                attachments: legacyAttachments
            )
        )
    }

    /// Builds ordered image inputs after verifying saved byte counts and checksums.
    /// Uses copied per-run evidence unless legacy is true, which reads the selected suite's attachment directory.
    private func imageInputs(
        for evidence: EvaluationSubjectEvidenceSnapshot,
        projectID: UUID,
        suiteID: UUID,
        runID: UUID,
        legacy: Bool = false
    ) throws -> [ImageEvaluationInput] {
        let directory = legacy
            ? attachmentsDirectory
            : runEvidenceDirectory(projectID: projectID, suiteID: suiteID, runID: runID)
        return try evidence.attachments.filter { $0.kind == .image }.enumerated().map { index, attachment in
            guard let storedFilename = attachment.storedFilename else {
                throw EvaluationStoreError.persistence("The run's historical image evidence has no stored content.")
            }
            let url = try EvaluationAttachmentStorage.storedFileURL(
                filename: storedFilename, attachmentID: attachment.id, in: directory
            )
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            guard data.count == attachment.byteCount, Self.sha256(data) == attachment.sha256 else {
                throw EvaluationStoreError.persistence("The run's historical image evidence failed its integrity check.")
            }
            return ImageEvaluationInput(label: "file-\(index + 1)", url: url)
        }
    }

    /// Requires valid historical subject evidence and verifies its copied images before review-derived mutations.
    func validateReviewImageEvidence(_ run: EvaluationRun) throws {
        guard let evidence = run.subjectEvidence, evidence.hasValidDigest else {
            throw EvaluationReviewError.invalid("The historical source evidence is unavailable or changed.")
        }
        _ = try imageInputs(for: evidence, projectID: run.projectID ?? selectedProjectID,
                            suiteID: run.suiteID, runID: run.id)
    }

    /// Combines historical subject inputs with the supplied scoring settings for reassessment.
    /// Returns the replay suite, integrity-checked images, evidence, and derived scoring contract.
    private func reassessmentContext(
        for run: EvaluationRun,
        scoringSuite: EvaluationSuite
    ) throws -> (
        suite: EvaluationSuite,
        images: [ImageEvaluationInput],
        evidence: EvaluationSubjectEvidenceSnapshot,
        scoringContract: EvaluationScoringContract
    ) {
        let evidence = try subjectEvidence(for: run)
        var replaySuite = scoringSuite
        replaySuite.instructions = evidence.instructions
        replaySuite.cases = evidence.cases
        replaySuite.attachments = evidence.attachments.map {
            EvaluationAttachment(
                id: $0.id, name: $0.name, kind: $0.kind, text: $0.text,
                storedFilename: $0.storedFilename, byteCount: $0.byteCount, sha256: $0.sha256
            )
        }
        let scoringContract = try EvaluationScoringContract(suite: replaySuite)
        let projectID = run.projectID ?? selectedProjectID
        let images = try imageInputs(
            for: evidence,
            projectID: projectID,
            suiteID: run.suiteID,
            runID: run.id,
            legacy: run.subjectEvidence == nil
        )
        return (replaySuite, images, evidence, scoringContract)
    }

    /// Prepares a batch off the main actor and commits only if no selected-suite run is executing and the canonical revision still matches.
    private func importAttachments(
        _ inputs: [AttachmentInput],
        expectedRevision: String
    ) async throws {
        guard !isRunning else { throw EvaluationStoreError.runBusy }
        try requireRevision(expectedRevision)
        let prepared = try await Task.detached(priority: .userInitiated) {
            try inputs.map {
                try Self.prepareAttachment(id: $0.id, name: $0.name, mediaType: $0.mediaType, data: $0.data)
            }
        }.value
        guard !isRunning else { throw EvaluationStoreError.runBusy }
        try requireRevision(expectedRevision)
        _ = try commitPreparedAttachments(prepared)
    }

    /// Validates a plain filename, declared media category, and bounded decodable import data without writing files.
    /// Images retain at most 10 MB; text/PDF input is capped at 5 MB and extracted text at 16,000 characters plus a truncation marker.
    private nonisolated static func prepareAttachment(
        id: UUID,
        name: String,
        mediaType: String,
        data: Data
    ) throws -> PreparedAttachment {
        let basename = (name as NSString).lastPathComponent
        guard !basename.isEmpty, basename == name, !name.contains("\\") else {
            throw ImportError.invalidFilename
        }
        guard let declaredType = UTType(mimeType: mediaType) else {
            throw ImportError.unsupportedType
        }
        let filenameType = UTType(filenameExtension: (name as NSString).pathExtension)
        let isImage = declaredType.conforms(to: .image)
        let isPDF = declaredType.conforms(to: .pdf)
        let isText = declaredType.conforms(to: .text)
            || declaredType.conforms(to: .json)
            || declaredType.conforms(to: .commaSeparatedText)
        guard isImage || isPDF || isText else { throw ImportError.unsupportedType }

        if let filenameType {
            let filenameCategoryMatches = (isImage && filenameType.conforms(to: .image))
                || (isPDF && filenameType.conforms(to: .pdf))
                || (isText && (filenameType.conforms(to: .text)
                    || filenameType.conforms(to: .json)
                    || filenameType.conforms(to: .commaSeparatedText)))
            guard filenameCategoryMatches else { throw ImportError.typeMismatch }
        }

        let digest = sha256(data)
        if isImage {
            guard data.count <= maximumImageBytes else { throw ImportError.imageTooLarge }
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  CGImageSourceGetCount(source) > 0,
                  CGImageSourceCreateImageAtIndex(source, 0, nil) != nil else {
                throw ImportError.unreadableImage
            }
            let fileExtension = declaredType.preferredFilenameExtension
                ?? (name as NSString).pathExtension.lowercased()
            let storedFilename = "\(id.uuidString).\(fileExtension)"
            return PreparedAttachment(
                attachment: EvaluationAttachment(
                    id: id,
                    name: name,
                    kind: .image,
                    text: nil,
                    storedFilename: storedFilename,
                    byteCount: data.count,
                    sha256: digest
                ),
                imageData: data,
                truncated: false
            )
        }

        guard data.count <= maximumTextFileBytes else { throw ImportError.fileTooLarge }
        let text: String
        if isPDF {
            guard let document = PDFDocument(data: data),
                  let extracted = document.string,
                  !extracted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw ImportError.unreadablePDF
            }
            text = extracted
        } else {
            guard let decoded = String(data: data, encoding: .utf8) else { throw ImportError.notUTF8 }
            text = decoded
        }
        let truncated = text.count > maximumExtractedTextCharacters
        return PreparedAttachment(
            attachment: EvaluationAttachment(
                id: id,
                name: name,
                kind: .text,
                text: truncated
                    ? String(text.prefix(maximumExtractedTextCharacters)) + "\n[File truncated during import.]"
                    : text,
                storedFilename: nil,
                byteCount: data.count,
                sha256: digest
            ),
            imageData: nil,
            truncated: truncated
        )
    }

    /// Commits prepared attachments within file/image limits and returns duplicate flags with the resulting revision.
    /// Verifies matching duplicate images, stages new image files, and attempts unreferenced-file cleanup if suite persistence fails.
    private func commitPreparedAttachments(
        _ prepared: [PreparedAttachment]
    ) throws -> [EvaluationAttachmentImportResult] {
        guard Set(prepared.map(\.attachment.id)).count == prepared.count else {
            throw EvaluationStoreError.resourceConflict("Attachment IDs must be unique.")
        }
        for item in prepared {
            if let existing = suite.attachments.first(where: { $0.id == item.attachment.id }) {
                guard existing == item.attachment else {
                    throw EvaluationStoreError.resourceConflict("Attachment ID already exists with different content.")
                }
                if existing.kind == .image {
                    // Matching image metadata is not sufficient for a duplicate:
                    // validate the private bytes before accepting batch imports.
                    _ = try attachmentData(id: existing.id)
                }
            }
        }
        let newItems = prepared.filter { item in
            !suite.attachments.contains(where: { $0.id == item.attachment.id })
        }
        guard suite.attachments.count + newItems.count <= Self.maximumAttachments else {
            throw ImportError.tooManyFiles
        }
        let newImageCount = newItems.count(where: { $0.attachment.kind == .image })
        guard suite.attachments.count(where: { $0.kind == .image }) + newImageCount <= Self.maximumImages else {
            throw ImportError.tooManyImages
        }

        var writtenURLs: [URL] = []
        do {
            for item in newItems {
                guard let data = item.imageData,
                      let storedFilename = item.attachment.storedFilename else { continue }
                let url = try EvaluationAttachmentStorage.storedFileURL(
                    filename: storedFilename, attachmentID: item.attachment.id, in: attachmentsDirectory
                )
                try data.write(to: url, options: .atomic)
                writtenURLs.append(url)
            }
            var candidate = suite
            candidate.attachments.append(contentsOf: newItems.map(\.attachment))
            try commitSuite(candidate)
            draftSuite.attachments = candidate.attachments
        } catch {
            let suiteURL = suiteDirectory.appending(path: "suite.json")
            let referencedFilenames = (try? CanonicalJSON.decode(
                EvaluationSuite.self,
                from: Data(contentsOf: suiteURL)
            )).map { Set($0.attachments.compactMap(\.storedFilename)) } ?? []
            for url in writtenURLs where !referencedFilenames.contains(url.lastPathComponent) {
                try? FileManager.default.removeItem(at: url)
            }
            if let storeError = error as? EvaluationStoreError { throw storeError }
            throw EvaluationStoreError.persistence(error.localizedDescription)
        }

        let revision = try currentSuiteRevision()
        return prepared.map { item in
            EvaluationAttachmentImportResult(
                attachment: item.attachment,
                truncated: item.truncated,
                duplicate: !newItems.contains(where: { $0.attachment.id == item.attachment.id }),
                revision: revision
            )
        }
    }

    /// Validates and writes suite content, linked repository definition, and catalog metadata before publishing the canonical suite.
    /// Snapshots affected files for rollback and reports rollback failures; obsolete draft markers are removed or preserved after commit.
    private func commitSuite(_ candidate: EvaluationSuite, includeSubjectModelConfiguration: Bool = true) throws {
        try requireNoReassessmentMutation()
        if let issue = validationIssue(for: candidate, includeModelReadiness: false,
                                       includeSubjectModelConfiguration: includeSubjectModelConfiguration) {
            throw EvaluationStoreError.invalidSuite(issue)
        }
        let canonicalChanged = !Self.sameEditorContent(candidate, suite)
        let previousSuite = suite
        let previousWorkspace = workspace
        let suiteURL = suiteDirectory.appending(path: "suite.json")
        let repositoryURL = EvaluationWorkspacePersistence.repositoryDefinitionURL(
            project: selectedProject,
            suite: selectedSuiteRecord
        )
        // Snapshot existing files with throwing reads before any directory or
        // persistence mutation. An unreadable existing file must abort safely.
        let previousSuiteFile = try snapshotFile(at: suiteURL)
        let previousRepositoryFile = try repositoryURL.map { try snapshotFile(at: $0) }
        let catalogURL = supportDirectory.appending(path: EvaluationWorkspacePersistence.catalogFilename)
        let previousCatalogFile = try snapshotFile(at: catalogURL)
        do {
            try EvaluationWorkspacePersistence.createSuiteDirectories(at: suiteDirectory)
            try persistRepositoryDefinitionIfLinked(candidate)
            let data = try CanonicalJSON.data(for: candidate)
            try data.write(to: suiteURL, options: .atomic)
            try updateSelectedSuiteRecord { record in
                record.name = candidate.name
                record.updatedAt = Date()
            }
            suite = candidate
            if canonicalChanged { latestJudgeCheck = nil }
            draftSaveFailed = false
        } catch {
            suite = previousSuite
            workspace = previousWorkspace
            var rollbackErrors: [String] = []
            do {
                try restoreFile(previousCatalogFile)
            } catch {
                rollbackErrors.append("workspace catalog: \(error.localizedDescription)")
            }
            do {
                try restoreFile(previousSuiteFile)
            } catch {
                rollbackErrors.append("suite metadata: \(error.localizedDescription)")
            }
            if let previousRepositoryFile {
                do { try restoreFile(previousRepositoryFile) }
                catch { rollbackErrors.append("repository definition: \(error.localizedDescription)") }
            }
            draftSaveFailed = true
            if !rollbackErrors.isEmpty {
                throw EvaluationStoreError.persistence(
                    "\(error.localizedDescription) Rollback also failed for \(rollbackErrors.joined(separator: "; "))."
                )
            }
            if let storeError = error as? EvaluationStoreError { throw storeError }
            if let workspaceError = error as? EvaluationWorkspaceError { throw workspaceError }
            throw EvaluationStoreError.persistence(error.localizedDescription)
        }

        let hasDraftFile = FileManager.default.fileExists(atPath: draftSuiteURL.path)
        guard hasDraftFile || persistedEditorDraft != nil else { return }
        let committedDraft = Self.sameEditorContent(candidate, draftSuite)
        if committedDraft || canonicalChanged { persistedEditorDraft = nil }
        guard hasDraftFile else { return }
        if committedDraft {
            do {
                try FileManager.default.removeItem(at: draftSuiteURL)
            } catch {
                notice = "The suite was saved, but its older draft marker could not be removed: \(error.localizedDescription)"
            }
        } else if canonicalChanged {
            let backup = suiteDirectory.appending(path: "suite-draft-stale-\(UUID().uuidString).json")
            do {
                try FileManager.default.moveItem(at: draftSuiteURL, to: backup)
                notice = "The suite changed while a local draft was incomplete. The older draft was ignored and preserved as \(backup.lastPathComponent)."
            } catch {
                notice = "The suite changed while a local draft was incomplete. The older draft will be ignored, but it could not be moved: \(error.localizedDescription)"
            }
        }
    }

    /// Writes a run through the configured selected-suite history writer and records save telemetry.
    /// Wraps encoding or storage failures as persistence errors.
    private func persistRun(_ run: EvaluationRun) throws {
        defer { clearCheckpointTelemetry(for: run.id) }
        let diagnostic = telemetry?.begin(.runSave)
        do {
            try runWriter(CanonicalJSON.data(for: run),
                runsDirectory.appending(path: "\(run.id.uuidString).json"))
            telemetry?.end(diagnostic)
        } catch {
            telemetry?.end(diagnostic, failure: .classify(error))
            throw EvaluationStoreError.persistence(error.localizedDescription)
        }
    }

    /// Returns the owning suite's snapshot checkpoint URL for a run ID.
    private func snapshotCheckpointURL(id: UUID, projectID: UUID, suiteID: UUID) -> URL {
        EvaluationWorkspacePersistence.suiteDirectory(
            supportDirectory: supportDirectory, projectID: projectID, suiteID: suiteID
        )
        .appending(path: "SnapshotRuns", directoryHint: .isDirectory)
        .appending(path: "\(id.uuidString).json")
    }

    /// Writes a snapshot recovery record and reports boundary outcomes or one progress failure per run.
    /// Progress writes omit spans so sample count cannot inflate diagnostic volume.
    private func persistSnapshotCheckpoint(
        _ record: ActiveRunRecord, at url: URL, recordOperation: Bool = true
    ) throws {
        let diagnostic = recordOperation ? beginCheckpointTelemetry(for: record.summary.id) : nil
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try checkpointWriter(CanonicalJSON.data(for: record), url)
            telemetry?.end(diagnostic)
        } catch {
            reportCheckpointFailure(error, runID: record.summary.id, diagnostic: diagnostic)
            throw EvaluationStoreError.persistence("Snapshot checkpoint could not be saved: \(error.localizedDescription)")
        }
    }

    /// Appends progress to an unfinished snapshot checkpoint; unreadable records and failed writes emit bounded issues.
    private func checkpointSnapshotProgress(
        result: EvaluationSampleResult,
        completed: Int,
        checkpointURL: URL
    ) {
        guard var record = Self.loadActiveRun(from: checkpointURL) else {
            if let runID = UUID(uuidString: checkpointURL.deletingPathExtension().lastPathComponent) {
                reportCheckpointFailure(EvaluationStoreError.persistence("Unreadable checkpoint"),
                                        runID: runID, diagnostic: nil)
            }
            return
        }
        guard record.completedRun == nil else { return }
        record.results = (record.results ?? []) + [result]
        record.summary.completedSamples = completed
        do {
            try persistSnapshotCheckpoint(record, at: checkpointURL, recordOperation: false)
        } catch {
            notice = "Run progress could not be checkpointed: \(error.localizedDescription)"
        }
    }

    /// Returns a previously completed run after retrying only its history save.
    /// An unfinished checkpoint is left for interruption recovery on relaunch.
    @discardableResult
    func retrySnapshotRunSave(id: UUID, projectID: UUID, suiteID: UUID) throws -> EvaluationRun? {
        let checkpointURL = snapshotCheckpointURL(id: id, projectID: projectID, suiteID: suiteID)
        guard FileManager.default.fileExists(atPath: checkpointURL.path) else { return nil }
        guard var record = Self.loadActiveRun(from: checkpointURL),
              record.summary.id == id,
              record.summary.projectID == projectID,
              record.summary.suiteID == suiteID else {
            throw EvaluationStoreError.persistence("The snapshot checkpoint is unreadable or belongs to another run.")
        }
        if let unsaved = snapshotUnsavedRuns[id] {
            guard unsaved.projectID == projectID, unsaved.suiteID == suiteID else {
                throw EvaluationStoreError.resourceConflict("The pending run belongs to another snapshot.")
            }
            record.completedRun = unsaved
            record.results = unsaved.results
            try persistSnapshotCheckpoint(record, at: checkpointURL)
        }
        guard let run = record.completedRun else {
            throw EvaluationStoreError.resourceConflict(
                "A previous snapshot execution is unfinished; reopen the app to preserve it as interrupted."
            )
        }
        guard run.id == id, run.projectID == projectID, run.suiteID == suiteID else {
            throw EvaluationStoreError.persistence("The completed snapshot has inconsistent ownership.")
        }
        let runURL = checkpointURL.deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Runs/\(id.uuidString).json")
        defer { clearCheckpointTelemetry(for: id) }
        let diagnostic = telemetry?.begin(.runSave)
        do {
            try runWriter(CanonicalJSON.data(for: run), runURL)
            try FileManager.default.removeItem(at: checkpointURL)
            telemetry?.end(diagnostic)
        } catch {
            telemetry?.end(diagnostic, failure: .classify(error))
            throw EvaluationStoreError.persistence(
                "The app action finished, but its run could not be saved: \(error.localizedDescription). Retry saving without rerunning the app."
            )
        }
        if selectedProjectID == projectID, selectedSuiteID == suiteID {
            runs.removeAll { $0.id == id }
            runs.insert(run, at: 0)
        }
        snapshotUnsavedRuns[id] = nil
        return run
    }

    /// Returns a run with stable history ordering, retaining an existing sequence or assigning a new workspace-wide sequence.
    private func runPreparedForHistory(_ run: EvaluationRun) -> EvaluationRun {
        var run = run
        if let sequence = run.historySequence {
            latestRunHistorySequence = max(latestRunHistorySequence, sequence)
            return run
        }
        let persistedMaximum = runs.compactMap(\.historySequence).max() ?? 0
        latestRunHistorySequence = max(latestRunHistorySequence, persistedMaximum)
        let wallClockMicroseconds = UInt64(max(0, Date().timeIntervalSince1970 * 1_000_000))
        latestRunHistorySequence = max(latestRunHistorySequence + 1, wallClockMicroseconds)
        run.historySequence = latestRunHistorySequence
        return run
    }

    /// Searches every catalog suite for a decodable run with matching ID and ownership in the requested directory.
    /// Unreadable or mismatched records are skipped without changing selection.
    private func persistedRunLocation(id: UUID, directoryName: String = "Runs") -> EvaluationPersistedRunLocation? {
        for project in workspace.projects {
            for record in project.suites {
                let directory = EvaluationWorkspacePersistence.suiteDirectory(
                    supportDirectory: supportDirectory,
                    projectID: project.id,
                    suiteID: record.id
                )
                let runURL = directory
                    .appending(path: directoryName, directoryHint: .isDirectory)
                    .appending(path: "\(id.uuidString).json")
                guard FileManager.default.fileExists(atPath: runURL.path),
                      let data = try? Data(contentsOf: runURL),
                      let run = try? CanonicalJSON.decode(EvaluationRun.self, from: data),
                      run.id == id,
                      run.suiteID == record.id,
                      run.projectID == nil || run.projectID == project.id else { continue }
                return EvaluationPersistedRunLocation(
                    projectID: project.id,
                    suiteID: record.id,
                    runURL: runURL,
                    run: run
                )
            }
        }
        return nil
    }

    /// Writes the active recovery record and reports boundary outcomes or one progress failure per run.
    /// A successful write stays successful when the evaluation itself has been cancelled.
    private func persistActiveRun(_ record: ActiveRunRecord, recordOperation: Bool = true) throws {
        let diagnostic = recordOperation ? beginCheckpointTelemetry(for: record.summary.id) : nil
        do {
            try checkpointWriter(CanonicalJSON.data(for: record), activeRunURL)
            telemetry?.end(diagnostic)
        } catch {
            reportCheckpointFailure(error, runID: record.summary.id, diagnostic: diagnostic)
            throw EvaluationStoreError.persistence(error.localizedDescription)
        }
    }

    /// Starts a boundary span and retains the first checkpoint's consent generation for later progress issues.
    private func beginCheckpointTelemetry(for runID: UUID) -> TelemetrySpan? {
        let span = telemetry?.begin(.runCheckpoint)
        if checkpointTelemetryContext?.runID != runID, let span {
            checkpointTelemetryContext = (runID, span)
            reportedCheckpointFailureRunID = nil
        }
        return span
    }

    /// Releases a settled run's local correlation and deduplication state after its history save attempt.
    private func clearCheckpointTelemetry(for runID: UUID) {
        if checkpointTelemetryContext?.runID == runID { checkpointTelemetryContext = nil }
        if reportedCheckpointFailureRunID == runID { reportedCheckpointFailureRunID = nil }
    }

    /// Ends an explicit checkpoint boundary or emits at most one issue for a run's progress writes.
    /// Only fixed error categories enter telemetry; run IDs remain local deduplication keys.
    private func reportCheckpointFailure(_ error: any Error, runID: UUID, diagnostic: TelemetrySpan?) {
        if let diagnostic {
            telemetry?.end(diagnostic, failure: .classify(error))
        } else if reportedCheckpointFailureRunID != runID {
            let context = checkpointTelemetryContext.flatMap { $0.runID == runID ? $0.span : nil }
            telemetry?.issue(.runCheckpoint, .classify(error), relatedTo: evaluationTelemetry ?? context)
        }
        reportedCheckpointFailureRunID = runID
    }

    /// Retries retained single-run completion followed by pending batch persistence, throwing while completed evidence remains unsaved.
    private func retryUnsavedRun() throws {
        if let unsavedRun {
            finish(unsavedRun)
            if self.unsavedRun != nil {
                throw EvaluationStoreError.persistence("The completed run still needs to be saved.")
            }
        }
        try retryCompletedRuns()
    }

    /// Restores a pending completed-run batch and its durability flag from the selected suite.
    /// Unreadable recovery data is left in place and recorded as a blocker for new completed batches.
    /// Returns a typed storage failure without deriving the outcome from its recovery message.
    @discardableResult
    private func loadPendingCompletedRuns() -> EvaluationWorkspaceLoadFailure? {
        pendingCompletedRuns = nil
        pendingCompletedRunsIsDurable = false
        pendingCompletedRunsLoadError = nil
        guard FileManager.default.fileExists(atPath: pendingCompletedRunsURL.path) else { return nil }
        do {
            pendingCompletedRuns = try CanonicalJSON.decode(
                PendingCompletedRuns.self, from: Data(contentsOf: pendingCompletedRunsURL)
            )
            pendingCompletedRunsIsDurable = true
            return nil
        } catch {
            pendingCompletedRunsLoadError = "Completed-run recovery data is unreadable. Preserve it for inspection before starting another run."
            return .storage
        }
    }

    /// Explicit recovery keeps the original bytes; it never qualifies unreadable evidence.
    @discardableResult
    func preserveUnreadablePendingRuns() throws -> URL {
        try requireWorkspaceWritable()
        guard !isRunning else { throw EvaluationStoreError.runBusy }
        try requireNoReassessmentMutation()
        guard !isProcessingFiles, !isImportingFiles else { throw EvaluationStoreError.fileOperationBusy }
        guard pendingCompletedRunsLoadError != nil else {
            throw EvaluationStoreError.persistence("There is no unreadable pending evidence to preserve.")
        }
        let preserved = suiteDirectory.appending(path: "unreadable-pending-runs-\(UUID().uuidString).json")
        try FileManager.default.moveItem(at: pendingCompletedRunsURL, to: preserved)
        pendingCompletedRunsLoadError = nil
        notice = "Unreadable evidence was preserved at \(preserved.path). It cannot qualify a release; run a new check when ready."
        return preserved
    }

    /// Records a checkpoint boundary and marks a completed-run retry record durable only after its write succeeds.
    private func persistPendingCompletedRuns() throws {
        guard let pendingCompletedRuns else { return }
        let diagnostic = telemetry?.begin(.runCheckpoint)
        do {
            try pendingCompletedRunsWriter(
                CanonicalJSON.data(for: pendingCompletedRuns), pendingCompletedRunsURL
            )
            pendingCompletedRunsIsDurable = true
            telemetry?.end(diagnostic)
        } catch {
            telemetry?.end(diagnostic, failure: .classify(error))
            throw error
        }
    }

    /// Retains completed runs as a retryable batch and saves its recovery record before writing history.
    /// An optional experiment ID binds saved run IDs into suite-local state; another pending or unreadable batch blocks admission.
    /// Failure keeps the batch available for retry and publishes its recovery notice.
    func saveCompletedRuns(_ completed: [EvaluationRun], experimentID: UUID? = nil) throws {
        guard pendingCompletedRuns == nil, pendingCompletedRunsLoadError == nil else {
            throw EvaluationStoreError.persistence("A completed run still needs to be saved.")
        }
        pendingCompletedRuns = PendingCompletedRuns(runs: completed, experimentID: experimentID)
        pendingCompletedRunsIsDurable = false
        do {
            try retryCompletedRuns()
        } catch {
            notice = pendingRunSaveMessage
            throw error
        }
    }

    /// Rewrites a durable pending batch and optional experiment binding, then publishes history and removes its retry record.
    /// Failures retain pending ownership for idempotent retry; unreadable recovery data must be preserved explicitly first.
    private func retryCompletedRuns() throws {
        if let pendingCompletedRunsLoadError {
            throw EvaluationStoreError.persistence(pendingCompletedRunsLoadError)
        }
        guard let pendingCompletedRuns else { return }
        if !pendingCompletedRunsIsDurable {
            do {
                try persistPendingCompletedRuns()
            } catch {
                throw EvaluationStoreError.persistence(
                    "The retry record could not be saved: \(error.localizedDescription). "
                    + "Keep the app open and retry after restoring storage access."
                )
            }
        }
        // A failed run or state write may leave only part of an experiment on
        // disk. Rewriting both records makes every retry safe and idempotent.
        for run in pendingCompletedRuns.runs { try persistRun(run) }
        if let experimentID = pendingCompletedRuns.experimentID {
            guard let index = suiteLocalState.experiments.firstIndex(where: { $0.id == experimentID }) else {
                throw EvaluationStoreError.resourceNotFound("Experiment")
            }
            let previousRunIDs = suiteLocalState.experiments[index].runIDs
            suiteLocalState.experiments[index].runIDs = pendingCompletedRuns.runs.map(\.id)
            do {
                try persistSuiteLocalState()
            } catch {
                suiteLocalState.experiments[index].runIDs = previousRunIDs
                throw error
            }
        }
        for run in pendingCompletedRuns.runs.reversed() {
            runs.removeAll { $0.id == run.id }
            runs.insert(run, at: 0)
        }
        if let last = pendingCompletedRuns.runs.last { selection = .run(last.id) }
        if FileManager.default.fileExists(atPath: pendingCompletedRunsURL.path) {
            try FileManager.default.removeItem(at: pendingCompletedRunsURL)
        }
        self.pendingCompletedRuns = nil
        pendingCompletedRunsIsDurable = false
    }

    /// Rejects suite mutations while reassessment or judge checks own the current suite.
    private func requireNoReassessmentMutation() throws {
        if isReassessing {
            throw EvaluationStoreError.resourceConflict(
                "Wait for the reassessment or judge check to finish before changing this suite."
            )
        }
    }

    /// Execution controls read this synchronously on the main actor.
    /// It mirrors the active-execution portion of `requireIdle`, including the
    /// interval before a snapshot child has finished saving its evidence.
    var hasActiveExecution: Bool {
        isRunning || activeRun != nil || snapshotExecutionOwnerID != nil
    }

    /// Requires open, writable, idle execution and no reassessment or file operation after retrying completed-run saves.
    /// The ownerID parameter is currently unused; active-execution checks still apply.
    private func requireIdle(ownerID: UUID? = nil) throws {
        guard !isClosing else {
            throw EvaluationStoreError.resourceConflict("The workspace is closing.")
        }
        try requireWorkspaceWritable()
        try retryUnsavedRun()
        if hasActiveExecution {
            throw EvaluationStoreError.runBusy
        }
        try requireNoReassessmentMutation()
        if isProcessingFiles || isImportingFiles { throw EvaluationStoreError.fileOperationBusy }
    }

    /// Flushes a scheduled suite save and throws when neither canonical content nor a local draft could be preserved.
    private func flushPendingSuiteSave() throws {
        guard isDraftSavePending else { return }
        guard saveEditorIfNeeded() else {
            throw EvaluationStoreError.persistence("Save the local draft before applying another change.")
        }
    }

    /// Flushes scheduled draft work, then throws staleRevision with the current canonical revision if it differs from expectedRevision.
    private func requireRevision(_ expectedRevision: String) throws {
        try flushPendingSuiteSave()
        let current = try currentSuiteRevision()
        guard expectedRevision == current else {
            throw EvaluationStoreError.staleRevision(current: current)
        }
    }

    /// Projects active progress into an operation, preferring retained terminal evidence over execution and cancellation flags.
    private func operation(for active: EvaluationActiveRun) -> EvaluationRunOperation {
        let phase: EvaluationRunPhase
        if let unsavedRun, unsavedRun.id == active.id, !isRunning {
            if unsavedRun.cancelled {
                phase = .cancelled
            } else if unsavedRun.terminationReason == "interrupted" {
                phase = .interrupted
            } else if unsavedRun.stoppedEarly {
                phase = .stopped
            } else {
                phase = .completed
            }
        } else if active.cancellationRequested {
            phase = .cancellationRequested
        } else if isRunning {
            phase = .running
        } else {
            phase = .stopped
        }
        return EvaluationRunOperation(
            id: active.id,
            suiteRevision: active.suiteRevision,
            phase: phase,
            completedSamples: active.completedSamples,
            totalSamples: active.totalSamples,
            startedAt: active.startedAt,
            completedAt: unsavedRun?.id == active.id ? unsavedRun?.completedAt : nil,
            projectID: active.projectID,
            suiteID: active.suiteID
        )
    }

    /// Hashes canonical suite inputs, scoring, model/features, attachment identities and digests, and release policy into a revision.
    /// Attachment text and private filenames are excluded from the payload; JSON encoding failures propagate.
    nonisolated static func revision(for suite: EvaluationSuite) throws -> String {
        let payload = SuiteRevisionPayload(
            id: suite.id,
            name: suite.name,
            version: suite.version,
            instructions: suite.instructions,
            rubricCriteria: suite.rubricCriteria,
            scoringMode: suite.scoringMode,
            repetitions: suite.repetitions,
            modelConfiguration: suite.modelConfiguration,
            features: suite.features,
            cases: suite.cases,
            attachments: suite.attachments.map {
                RevisionAttachment(
                    id: $0.id,
                    name: $0.name,
                    kind: $0.kind,
                    byteCount: $0.byteCount,
                    sha256: $0.sha256
                )
            },
            judgeConfiguration: suite.judgeConfiguration,
            releasePolicy: suite.releasePolicy
        )
        return sha256(try CanonicalJSON.data(for: payload, prettyPrinted: false))
    }

    /// Returns a lowercase hexadecimal SHA-256 digest of the supplied bytes.
    private nonisolated static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Persists suite-local decisions only after recovery blockers clear and unreadable prior bytes are preserved.
    /// Uses the configured writer and wraps preservation, encoding, and storage failures.
    private func persistSuiteLocalState() throws {
        try requireWorkspaceWritable()
        if let suiteLocalStatePersistenceBlocker {
            throw EvaluationStoreError.persistence(suiteLocalStatePersistenceBlocker)
        }
        do {
            try EvaluationWorkspaceStatePersistence.preserveUnreadableBeforeReplacing(
                at: suiteStateURL, as: EvaluationSuiteLocalState.self, prefix: "state-unreadable"
            )
            try suiteLocalStateWriter(CanonicalJSON.data(for: suiteLocalState), suiteStateURL)
        } catch {
            throw EvaluationStoreError.persistence(error.localizedDescription)
        }
    }

    /// Migrates legacy review sources when a migration is available and commits the resulting local state.
    private func migrateLegacyReviewSourcesIfNeeded() throws {
        if let migrated = try EvaluationReviewWorkflow.migratingLegacySources(in: suiteLocalState, runs: runs) {
            try commitReviewLocalState(migrated)
        }
    }

    /// Retries blocked local-state recovery, then restores decisions and migrates review sources.
    /// Keeps writes blocked and publishes the recovery notice if original bytes still cannot be preserved.
    private func retrySuiteLocalStateRecoveryIfNeeded() throws {
        guard suiteLocalStatePersistenceBlocker != nil else { return }
        let loaded = EvaluationWorkspaceStatePersistence.loadSuiteLocalState(from: suiteStateURL)
        if let blocker = loaded.persistenceBlocker {
            notice = blocker
            throw EvaluationStoreError.persistence(blocker)
        }
        suiteLocalState = loaded.state
        suiteLocalStatePersistenceBlocker = nil
        try migrateLegacyReviewSourcesIfNeeded()
        notice = loaded.notice
    }

    /// Restores the previous draft in memory and its file snapshot after a failed save.
    /// Reports draft rollback failure together with the original failure message.
    private func restoreDraftAfterFailedSave(
        _ previousDraft: EvaluationSuite,
        fileSnapshot: PersistedFileSnapshot,
        failureMessage: String
    ) throws {
        draftSuite = previousDraft
        do {
            try restoreFile(fileSnapshot)
            persistedEditorDraft = fileSnapshot.data.flatMap { try? CanonicalJSON.decode(SuiteDraftRecord.self, from: $0).suite }
        } catch {
            throw EvaluationStoreError.persistence(
                "\(failureMessage) Draft rollback also failed: \(error.localizedDescription)"
            )
        }
    }

    /// Throws the recorded persistence blocker when startup recovery has made workspace writes unsafe.
    private func requireWorkspaceWritable() throws {
        if let workspacePersistenceBlocker {
            throw EvaluationStoreError.persistence(workspacePersistenceBlocker)
        }
    }

    /// Allows basic UI mutation only when workspace writes and reassessment permit it, publishing rejection through notice.
    private func allowWorkspaceMutation() -> Bool {
        do {
            try requireWorkspaceWritable()
            try requireNoReassessmentMutation()
            return true
        } catch {
            notice = error.localizedDescription
            return false
        }
    }

    /// Captures suite, draft, catalog, decisions, linked definition, and in-memory state before candidate adoption.
    /// Throwing file reads prevent beginning adoption with an incomplete rollback snapshot.
    private func candidateAdoptionSnapshot() throws -> CandidateAdoptionSnapshot {
        let suiteFile = try snapshotFile(at: suiteDirectory.appending(path: "suite.json"))
        let draftFile = try snapshotFile(at: draftSuiteURL)
        let catalogFile = try snapshotFile(
            at: supportDirectory.appending(path: EvaluationWorkspacePersistence.catalogFilename)
        )
        let stateFile = try snapshotFile(at: suiteStateURL)
        let repositoryURL = EvaluationWorkspacePersistence.repositoryDefinitionURL(
            project: selectedProject,
            suite: selectedSuiteRecord
        )
        let repositoryFile = try repositoryURL.map { try snapshotFile(at: $0) }
        return CandidateAdoptionSnapshot(
            suite: suite,
            draft: draftSuite,
            persistedEditorDraft: persistedEditorDraft,
            workspace: workspace,
            notice: notice,
            draftSaveFailed: draftSaveFailed,
            hadPendingDraftSave: isDraftSavePending,
            suiteFile: suiteFile,
            draftFile: draftFile,
            catalogFile: catalogFile,
            stateFile: stateFile,
            repositoryFile: repositoryFile
        )
    }

    /// Restores candidate-adoption files and in-memory state, rescheduling a previously pending draft save.
    /// Any rollback failure blocks later workspace writes and reports affected files without publishing restored state.
    private func restoreCandidateAdoption(
        _ snapshot: CandidateAdoptionSnapshot,
        failureMessage: String
    ) throws {
        var rollbackErrors: [String] = []
        do { try restoreFile(snapshot.suiteFile) }
        catch { rollbackErrors.append("suite metadata: \(error.localizedDescription)") }
        if let repositoryFile = snapshot.repositoryFile {
            do { try restoreFile(repositoryFile) }
            catch { rollbackErrors.append("repository definition: \(error.localizedDescription)") }
        }
        do { try restoreFile(snapshot.draftFile) }
        catch { rollbackErrors.append("suite draft: \(error.localizedDescription)") }
        do { try restoreFile(snapshot.stateFile) }
        catch { rollbackErrors.append("experiment state: \(error.localizedDescription)") }
        if rollbackErrors.isEmpty {
            do { try restoreFile(snapshot.catalogFile) }
            catch { rollbackErrors.append("workspace catalog: \(error.localizedDescription)") }
        }
        if !rollbackErrors.isEmpty {
            let blocker = "\(failureMessage) Rollback also failed for \(rollbackErrors.joined(separator: "; "))."
            workspacePersistenceBlocker = blocker
            notice = blocker
            draftSaveFailed = true
            throw EvaluationStoreError.persistence(blocker)
        }
        suite = snapshot.suite
        draftSuite = snapshot.draft
        persistedEditorDraft = snapshot.persistedEditorDraft
        workspace = snapshot.workspace
        notice = snapshot.notice
        draftSaveFailed = snapshot.draftSaveFailed
        if snapshot.hadPendingDraftSave {
            scheduleSuiteSave()
        }
    }

    /// Captures whether a path exists and its current bytes, throwing when existing content cannot be read.
    private func snapshotFile(at url: URL) throws -> PersistedFileSnapshot {
        let existed = FileManager.default.fileExists(atPath: url.path)
        guard existed else { return PersistedFileSnapshot(url: url, existed: false, data: nil) }
        do {
            return PersistedFileSnapshot(url: url, existed: true, data: try Data(contentsOf: url))
        } catch {
            throw EvaluationStoreError.persistence(
                "Could not read the existing file before saving: \(error.localizedDescription)"
            )
        }
    }

    /// Restores captured bytes atomically, or removes a newly created regular file or symlink for a previously absent path.
    /// Throws for incomplete snapshots or unsafe replacement paths.
    private func restoreFile(_ snapshot: PersistedFileSnapshot) throws {
        if snapshot.existed {
            guard let data = snapshot.data else {
                throw EvaluationStoreError.persistence("The saved file snapshot is incomplete.")
            }
            try FileManager.default.createDirectory(
                at: snapshot.url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try data.write(to: snapshot.url, options: .atomic)
            return
        }

        guard FileManager.default.fileExists(atPath: snapshot.url.path) else { return }
        let values = try snapshot.url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard values.isRegularFile == true || values.isSymbolicLink == true else {
            throw EvaluationStoreError.persistence("A newly created path is not a regular file.")
        }
        try FileManager.default.removeItem(at: snapshot.url)
    }

    /// Preserves unreadable prior connection metadata before atomically writing replacements, wrapping persistence failures.
    private func persistJudgeConnections(_ connections: [EvaluationJudgeConnection]) throws {
        do {
            try EvaluationWorkspaceStatePersistence.preserveUnreadableBeforeReplacing(
                at: judgeConnectionsURL, as: [EvaluationJudgeConnection].self,
                prefix: "judge-connections-unreadable"
            )
            try CanonicalJSON.data(for: connections).write(to: judgeConnectionsURL, options: .atomic)
        } catch {
            throw EvaluationStoreError.persistence(error.localizedDescription)
        }
    }

    /// Resolves saved judge metadata and its Keychain key, throwing for missing connections or required credentials.
    private func resolvedJudge(connectionID: UUID) throws -> EvaluationResolvedJudgeConnection {
        guard let connection = judgeConnections.first(where: { $0.id == connectionID }) else {
            throw EvaluationStoreError.resourceNotFound("Judge connection")
        }
        let apiKey = try EvaluationJudgeCredentialStore.load(connection: connection)
        if connection.requiresAPIKey, apiKey?.isEmpty != false {
            throw EvaluationStoreError.resourceConflict("The selected judge connection has no API key in Keychain.")
        }
        return EvaluationResolvedJudgeConnection(connection: connection, apiKey: apiKey)
    }

    /// Returns the suite's approved external judge when rubric judging requires it, otherwise nil.
    /// Throws for missing connections, credentials, or approval that no longer matches the disclosure contract.
    private func resolvedJudge(for suite: EvaluationSuite, needsJudge: Bool? = nil) throws -> EvaluationResolvedJudgeConnection? {
        guard suite.scoringMode == .modelJudge, needsJudge ?? suite.needsModelJudge,
              suite.judgeConfiguration.usesExternalConnection else { return nil }
        guard let connectionID = suite.judgeConfiguration.connectionID else {
            throw EvaluationStoreError.invalidSuite("Choose an independent judge connection.")
        }
        let resolved = try resolvedJudge(connectionID: connectionID)
        guard suite.judgeConfiguration.hasCurrentExternalEvidenceApproval(for: resolved.connection) else {
            throw EvaluationCompatibleJudgeError.disclosureNotApproved
        }
        return resolved
    }

    /// Writes a linked repository definition and updates its recorded revision.
    /// Rejects externally changed content unless it already matches the candidate, preserving repository conflicts for explicit resolution.
    private func persistRepositoryDefinitionIfLinked(_ candidate: EvaluationSuite) throws {
        guard let url = EvaluationWorkspacePersistence.repositoryDefinitionURL(
            project: selectedProject, suite: selectedSuiteRecord
        ) else { return }
        let definition = EvaluationSuiteDefinition(suite: candidate)
        let candidateRevision = try EvaluationWorkspacePersistence.definitionRevision(definition)
        if FileManager.default.fileExists(atPath: url.path) {
            let existing = try CanonicalJSON.decode(EvaluationSuiteDefinition.self, from: Data(contentsOf: url))
            let existingRevision = try EvaluationWorkspacePersistence.definitionRevision(existing)
            if existingRevision != selectedSuiteRecord.lastRepositoryRevision,
               existingRevision != candidateRevision {
                throw EvaluationWorkspaceError.repositoryConflict
            }
            if existingRevision == candidateRevision {
                if selectedSuiteRecord.lastRepositoryRevision != candidateRevision {
                    try updateSelectedSuiteRecord { record in
                        record.lastRepositoryRevision = candidateRevision
                        record.updatedAt = Date()
                    }
                }
                return
            }
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try CanonicalJSON.data(for: definition).write(to: url, options: .atomic)
        try updateSelectedSuiteRecord { record in record.lastRepositoryRevision = candidateRevision }
    }

    /// Reads a strict canonical/draft snapshot for duplication without archiving damaged source files.
    /// For the selected suite, includes buffered prompts; throws when disk revisions or saved drafts no longer match.
    private func duplicationSnapshot(
        from directory: URL, projectID: UUID, suiteID: UUID
    ) throws -> (canonical: EvaluationSuite, draft: EvaluationSuite?) {
        // Read strictly: duplication must not archive or overwrite a damaged source.
        let canonical: EvaluationSuite
        do {
            canonical = try CanonicalJSON.decode(
                EvaluationSuite.self, from: Data(contentsOf: directory.appending(path: "suite.json"))
            )
        } catch {
            throw EvaluationWorkspaceError.missingSuite
        }
        guard canonical.id == suiteID else { throw EvaluationWorkspaceError.missingSuite }
        let revision = try Self.revision(for: canonical)
        if projectID == selectedProjectID, suiteID == selectedSuiteID {
            guard draftSuite.id == suiteID, try currentSuiteRevision() == revision else {
                throw EvaluationStoreError.resourceConflict("The source suite changed before it could be duplicated.")
            }
            var draft = draftSuite
            for index in draft.cases.indices {
                if let prompt = pendingPromptEdits[draft.cases[index].id] {
                    draft.cases[index].prompt = prompt
                }
            }
            return (canonical, Self.sameEditorContent(draft, canonical) ? nil : draft)
        }
        let draftURL = directory.appending(path: "suite-draft.json")
        guard FileManager.default.fileExists(atPath: draftURL.path) else { return (canonical, nil) }
        let record: SuiteDraftRecord
        do {
            record = try CanonicalJSON.decode(SuiteDraftRecord.self, from: Data(contentsOf: draftURL))
        } catch {
            throw EvaluationStoreError.persistence("The source suite draft could not be read: \(error.localizedDescription)")
        }
        guard record.suite.id == suiteID, record.canonicalRevision == revision else {
            throw EvaluationStoreError.resourceConflict("The saved draft does not match the source suite.")
        }
        return (canonical, record.suite)
    }

    /// Writes a copied canonical suite, rebases any copied draft to its new identity, and copies attachment files.
    /// The caller owns removal of partially staged destination data if a step fails.
    private static func writeDuplicatedSuite(
        _ canonical: EvaluationSuite, draft: EvaluationSuite?, from source: URL, to target: URL
    ) throws {
        try EvaluationWorkspacePersistence.createSuiteDirectories(at: target)
        try CanonicalJSON.data(for: canonical).write(to: target.appending(path: "suite.json"), options: .atomic)
        var attachmentSuite = canonical
        if var draft {
            draft.id = canonical.id
            draft.name += " copy"
            let record = SuiteDraftRecord(canonicalRevision: try revision(for: canonical), suite: draft)
            try CanonicalJSON.data(for: record).write(to: target.appending(path: "suite-draft.json"), options: .atomic)
            attachmentSuite.attachments.append(contentsOf: draft.attachments)
        }
        try copyAttachmentFiles(
            from: source.appending(path: "Attachments", directoryHint: .isDirectory),
            to: target.appending(path: "Attachments", directoryHint: .isDirectory),
            suite: attachmentSuite
        )
    }

    /// Copies source attachment-directory children that are absent at the destination and verifies all referenced filenames exist.
    /// Throws when referenced source storage is missing or copy operations fail.
    private static func copyAttachmentFiles(
        from source: URL,
        to target: URL,
        suite: EvaluationSuite
    ) throws {
        let referencedFilenames = suite.attachments.compactMap(\.storedFilename)
        let sourceExists = FileManager.default.fileExists(atPath: source.path)
        if !sourceExists {
            if !referencedFilenames.isEmpty {
                throw EvaluationStoreError.persistence(
                    "Referenced attachments are missing from the source suite."
                )
            }
            return
        }
        let children: [URL]
        do {
            children = try FileManager.default.contentsOfDirectory(
                at: source, includingPropertiesForKeys: nil
            )
        } catch {
            throw EvaluationStoreError.persistence(
                "Could not copy referenced attachments: \(error.localizedDescription)"
            )
        }
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        for child in children {
            let destination = target.appending(path: child.lastPathComponent)
            if !FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.copyItem(at: child, to: destination)
            }
        }
        for filename in referencedFilenames {
            let destination = target.appending(path: filename)
            guard FileManager.default.fileExists(atPath: destination.path) else {
                throw EvaluationStoreError.persistence(
                    "Duplication is missing referenced attachment \(filename)."
                )
            }
        }
    }

    /// Returns a lowercase hyphen-separated repository filename slug, falling back to suite when no letters or numbers remain.
    private static func repositorySlug(_ value: String) -> String {
        let lowered = value.lowercased()
        let mapped = lowered.map { character in
            character.isLetter || character.isNumber ? character : "-"
        }
        let slug = String(mapped).split(separator: "-").filter { !$0.isEmpty }.joined(separator: "-")
        return slug.isEmpty ? "suite" : slug
    }

    /// Loads only a draft bound to the canonical suite's ID and revision.
    /// Moves stale or unreadable drafts to named backups and returns typed failures separately from benign recovery notices.
    private static func loadDraft(
        from directory: URL,
        canonicalSuite: EvaluationSuite
    ) -> (suite: EvaluationSuite?, notice: String?, failure: EvaluationWorkspaceLoadFailure?) {
        let url = directory.appending(path: "suite-draft.json")
        guard FileManager.default.fileExists(atPath: url.path) else { return (nil, nil, nil) }
        do {
            let record = try CanonicalJSON.decode(SuiteDraftRecord.self, from: Data(contentsOf: url))
            guard record.suite.id == canonicalSuite.id,
                  record.canonicalRevision == (try revision(for: canonicalSuite)) else {
                let backup = directory.appending(path: "suite-draft-stale-\(UUID().uuidString).json")
                do {
                    try FileManager.default.moveItem(at: url, to: backup)
                    return (nil, "An older draft did not match the current suite. It was ignored and preserved as \(backup.lastPathComponent).", nil)
                } catch {
                    return (nil, "An older draft did not match the current suite and was ignored. It could not be moved: \(error.localizedDescription)", .storage)
                }
            }
            return (record.suite, nil, nil)
        } catch {
            let backup = directory.appending(path: "suite-draft-unreadable-\(UUID().uuidString).json")
            do {
                try FileManager.default.moveItem(at: url, to: backup)
                return (nil, "The saved draft could not be read. It was preserved as \(backup.lastPathComponent).", .storage)
            } catch {
                return (nil, "The saved draft could not be read and was left unchanged for recovery: \(error.localizedDescription)", .storage)
            }
        }
    }

    /// Loads JSON history belonging to the requested suite/project and orders it by sequence, dates, and filename.
    /// Leaves unreadable or mismatched files untouched, returning typed failures and an unreadable-file flag for release checks.
    private static func loadRuns(
        from directory: URL,
        projectID: UUID,
        suiteID: UUID
    ) -> (runs: [EvaluationRun], notice: String?, hasUnreadableFiles: Bool, failure: EvaluationWorkspaceLoadFailure?) {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        ) else {
            let exists = FileManager.default.fileExists(atPath: directory.path)
            return ([], exists ? "Saved run history could not be read." : nil, exists, exists ? .storage : nil)
        }

        var unreadableCount = 0
        var ignoredCount = 0
        let runs = urls
            .filter { $0.pathExtension == "json" }
            .compactMap { url -> (run: EvaluationRun, modifiedAt: Date, filename: String)? in
                guard let data = try? Data(contentsOf: url),
                      let run = try? CanonicalJSON.decode(EvaluationRun.self, from: data) else {
                    unreadableCount += 1
                    return nil
                }
                guard url.deletingPathExtension().lastPathComponent == run.id.uuidString,
                      run.suiteID == suiteID,
                      run.projectID == nil || run.projectID == projectID else {
                    ignoredCount += 1
                    return nil
                }
                let values = try? url.resourceValues(forKeys: [.contentModificationDateKey])
                return (run, values?.contentModificationDate ?? .distantPast, url.lastPathComponent)
            }
            .sorted { lhs, rhs in
                let lhsSequence = lhs.run.historySequence ?? 0
                let rhsSequence = rhs.run.historySequence ?? 0
                if lhsSequence != rhsSequence {
                    return lhsSequence > rhsSequence
                }
                if lhs.run.startedAt != rhs.run.startedAt {
                    return lhs.run.startedAt > rhs.run.startedAt
                }
                if lhs.run.completedAt != rhs.run.completedAt {
                    return lhs.run.completedAt > rhs.run.completedAt
                }
                if lhs.modifiedAt != rhs.modifiedAt {
                    return lhs.modifiedAt > rhs.modifiedAt
                }
                return lhs.filename > rhs.filename
            }
            .map(\.run)
        let unreadableNotice = unreadableCount == 0
            ? nil
            : "\(unreadableCount) saved run\(unreadableCount == 1 ? "" : "s") could not be read and was left unchanged on disk."
        let ignoredNotice = ignoredCount == 0
            ? nil
            : "\(ignoredCount) run file\(ignoredCount == 1 ? "" : "s") did not belong to this suite and was ignored."
        let messages = [unreadableNotice, ignoredNotice].compactMap { $0 }
        let notice = messages.isEmpty ? nil : messages.joined(separator: "\n")
        return (runs, notice, unreadableCount > 0, unreadableCount > 0 || ignoredCount > 0 ? .storage : nil)
    }

    /// Decodes an active-run checkpoint, returning nil for missing, unreadable, or invalid data.
    private static func loadActiveRun(from url: URL) -> ActiveRunRecord? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? CanonicalJSON.decode(ActiveRunRecord.self, from: data)
    }

    // Save order spans every suite, including archived suites and other projects.
    // Restore once at startup rather than depending on the currently selected history.
    /// Scans validated history one run at a time for the global sequence, including archived suites, without sorting or retaining history.
    private static func maximumRunHistorySequence(
        catalog: EvaluationWorkspaceCatalog, supportDirectory: URL
    ) -> UInt64 {
        var maximum: UInt64 = 0
        for project in catalog.projects {
            for suite in project.suites {
                let directory = EvaluationWorkspacePersistence.suiteDirectory(
                    supportDirectory: supportDirectory, projectID: project.id, suiteID: suite.id
                ).appending(path: "Runs", directoryHint: .isDirectory)
                guard let urls = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { continue }
                for url in urls where url.pathExtension == "json" {
                    guard let data = try? Data(contentsOf: url),
                          let run = try? CanonicalJSON.decode(EvaluationRun.self, from: data),
                          url.deletingPathExtension().lastPathComponent == run.id.uuidString,
                          run.suiteID == suite.id,
                          run.projectID == nil || run.projectID == project.id else { continue }
                    maximum = max(maximum, run.historySequence ?? 0)
                }
            }
        }
        return maximum
    }

    /// Recovers snapshot checkpoints across the catalog and advances the shared history sequence.
    /// Returns recovery notices and typed load/save failures without treating recovered interrupted runs as failures.
    private static func recoverSnapshotRuns(
        catalog: EvaluationWorkspaceCatalog,
        supportDirectory: URL,
        historySequence: inout UInt64
    ) -> (notice: String?, failure: EvaluationWorkspaceLoadFailure?) {
        var notices: [String] = []
        var failure: EvaluationWorkspaceLoadFailure?
        for project in catalog.projects {
            for suite in project.suites {
                let directory = EvaluationWorkspacePersistence.suiteDirectory(
                    supportDirectory: supportDirectory, projectID: project.id, suiteID: suite.id
                )
                let checkpoints = directory.appending(path: "SnapshotRuns", directoryHint: .isDirectory)
                guard let urls = try? FileManager.default.contentsOfDirectory(
                    at: checkpoints, includingPropertiesForKeys: [.isRegularFileKey]
                ) else {
                    if FileManager.default.fileExists(atPath: checkpoints.path) { failure = .storage }
                    continue
                }
                let checkpointURLs = urls.filter { $0.pathExtension == "json" }
                guard !checkpointURLs.isEmpty else { continue }
                let runsDirectory = directory.appending(path: "Runs", directoryHint: .isDirectory)
                let existing = loadRuns(
                    from: runsDirectory, projectID: project.id, suiteID: suite.id
                ).runs
                for url in checkpointURLs {
                    guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
                        continue
                    }
                    let recovery = recoverInterruptedRun(
                        from: url, runsDirectory: runsDirectory, existingRuns: existing,
                        minimumHistorySequence: historySequence
                    )
                    failure = failure ?? recovery.failure
                    historySequence = max(historySequence, recovery.run?.historySequence ?? 0,
                                          recovery.pending?.completedRun?.historySequence ?? 0)
                    if recovery.pending != nil || recovery.notice != nil {
                        notices.append(recovery.notice ?? "A snapshot run still needs its history save retried.")
                    }
                }
            }
        }
        return (notices.isEmpty ? nil : notices.joined(separator: "\n"), failure)
    }

    /// Converts an unfinished checkpoint into interrupted history or retries its captured completed run.
    /// Leaves unreadable checkpoints untouched; failed history writes return a pending record retaining terminal evidence.
    /// Removes settled markers and returns typed failures separately from successful preservation notices.
    private static func recoverInterruptedRun(
        from activeRunURL: URL,
        runsDirectory: URL,
        existingRuns: [EvaluationRun],
        minimumHistorySequence: UInt64
    ) -> (run: EvaluationRun?, pending: ActiveRunRecord?, notice: String?, failure: EvaluationWorkspaceLoadFailure?) {
        guard FileManager.default.fileExists(atPath: activeRunURL.path) else { return (nil, nil, nil, nil) }
        guard let record = loadActiveRun(from: activeRunURL) else {
            return (nil, nil, "An unreadable active-run record was left unchanged for recovery.", .storage)
        }
        if existingRuns.contains(where: { $0.id == record.summary.id }) {
            do {
                try FileManager.default.removeItem(at: activeRunURL)
                return (nil, nil, nil, nil)
            } catch {
                return (nil, nil, "A saved run's recovery marker could not be removed.", .storage)
            }
        }

        let suite = record.suite
        var run = record.completedRun ?? EvaluationRun(
            id: record.summary.id,
            suiteID: suite.id,
            suiteName: suite.name,
            suiteVersion: suite.version,
            instructions: suite.instructions,
            criteria: suite.criteria,
            scoringMode: suite.scoringMode,
            repetitions: suite.repetitions,
            judgePromptVersion: nil,
            judgePassingScore: suite.scoringMode == .modelJudge ? EvaluationSuite.judgePassingScore : nil,
            plannedSampleCount: record.summary.totalSamples,
            suiteRevision: record.summary.suiteRevision,
            plannedCases: suite.cases,
            startedAt: record.summary.startedAt,
            completedAt: Date(),
            cancelled: false,
            terminationReason: "interrupted",
            environment: EvaluationEnvironment(
                operatingSystem: ProcessInfo.processInfo.operatingSystemVersionString,
                locale: Locale.current.identifier,
                model: "\(suite.modelConfiguration.provider.title) (interrupted)",
                modelContextSize: 0
            ),
            attachments: suite.attachments.map {
                EvaluationAttachmentTrace(
                    name: $0.name,
                    kind: $0.kind,
                    byteCount: $0.byteCount,
                    sha256: $0.sha256
                )
            },
            results: record.results ?? [],
            execution: EvaluationExecutionTrace(
                behaviorVersion: EvaluationModelConfiguration.currentBehaviorVersion,
                configuration: suite.modelConfiguration,
                modelDisplayName: suite.modelConfiguration.provider.title,
                capabilities: [],
                toolNames: [],
                features: suite.features
            ),
            projectID: record.summary.projectID,
            suiteDefinition: EvaluationSuiteDefinition(suite: suite),
            subjectEvidence: record.subjectEvidence
        )
        if run.historySequence == nil {
            let existingMaximum = max(minimumHistorySequence, existingRuns.compactMap(\.historySequence).max() ?? 0)
            let wallClockMicroseconds = UInt64(max(0, Date().timeIntervalSince1970 * 1_000_000))
            run.historySequence = max(existingMaximum + 1, wallClockMicroseconds)
        }
        do {
            try CanonicalJSON.data(for: run).write(
                to: runsDirectory.appending(path: "\(run.id.uuidString).json"),
                options: .atomic
            )
        } catch {
            var pending = record
            pending.completedRun = run
            pending.results = run.results
            pending.summary.completedSamples = run.results.count
            return (nil, pending, "The previous run could not be saved. Restore storage access and try again: \(error.localizedDescription)", .storage)
        }
        do {
            try FileManager.default.removeItem(at: activeRunURL)
            return (run, nil, "A run from the previous app session was preserved in history.", nil)
        } catch {
            return (run, nil, "The interrupted run was preserved, but its recovery marker could not be removed: \(error.localizedDescription)", .storage)
        }
    }

    private static var hasAuthorizedPrivateCloudComputeSignature: Bool {
        guard let task = SecTaskCreateFromSelf(nil),
              let entitlement = SecTaskCopyValueForEntitlement(
                task,
                "com.apple.developer.private-cloud-compute" as CFString,
                nil
              ),
              entitlement as? Bool == true,
              let teamIdentifier = SecTaskCopyValueForEntitlement(
                task,
                "com.apple.developer.team-identifier" as CFString,
                nil
              ) as? String else { return false }
        return !teamIdentifier.isEmpty
    }
}

enum EvaluationStoreError: LocalizedError, Sendable {
    case staleRevision(current: String)
    case runBusy
    case fileOperationBusy
    case invalidSuite(String)
    case deletionConfirmationRequired
    case resourceConflict(String)
    case resourceNotFound(String)
    case persistence(String)

    var errorDescription: String? {
        switch self {
        case .staleRevision(let current):
            "The suite changed. Read it again and retry with revision \(current)."
        case .runBusy:
            "Cancel or finish the current run before changing the suite."
        case .fileOperationBusy:
            "Wait for the current file operation to finish."
        case .invalidSuite(let issue):
            issue
        case .deletionConfirmationRequired:
            "Confirm case deletion before replacing the suite."
        case .resourceConflict(let message):
            message
        case .resourceNotFound(let resource):
            "\(resource) was not found."
        case .persistence(let message):
            "The change could not be saved: \(message)"
        }
    }
}

private struct AttachmentInput: Sendable {
    var id: UUID
    var name: String
    var mediaType: String
    var data: Data
}

struct PreparedAttachment: Sendable, Equatable {
    /// Writes validated bytes to a fresh image path within the specified private directory.
    nonisolated func writeImage(in directory: URL) throws -> URL {
        guard let imageData, let name = attachment.storedFilename else { throw ImportError.unreadableImage }
        let url = try EvaluationAttachmentStorage.storedFileURL(filename: name, attachmentID: attachment.id, in: directory)
        try imageData.write(to: url, options: .withoutOverwriting)
        return url
    }

    var attachment: EvaluationAttachment
    var imageData: Data?
    var truncated: Bool
}

private struct PersistedFileSnapshot {
    let url: URL
    let existed: Bool
    let data: Data?
}

private struct CandidateAdoptionSnapshot {
    let suite: EvaluationSuite
    let draft: EvaluationSuite
    let persistedEditorDraft: EvaluationSuite?
    let workspace: EvaluationWorkspaceCatalog
    let notice: String?
    let draftSaveFailed: Bool
    let hadPendingDraftSave: Bool
    let suiteFile: PersistedFileSnapshot
    let draftFile: PersistedFileSnapshot
    let catalogFile: PersistedFileSnapshot
    let stateFile: PersistedFileSnapshot
    let repositoryFile: PersistedFileSnapshot?
}

private struct ActiveRunRecord: Codable, Sendable {
    var summary: EvaluationActiveRun
    var suite: EvaluationSuite
    var results: [EvaluationSampleResult]?
    var completedRun: EvaluationRun? = nil
    var subjectEvidence: EvaluationSubjectEvidenceSnapshot? = nil
}

private struct PendingCompletedRuns: Codable, Sendable {
    var runs: [EvaluationRun]
    var experimentID: UUID?
}

private struct EvaluationPersistedRunLocation {
    var projectID: UUID
    var suiteID: UUID
    var runURL: URL
    var run: EvaluationRun
}

private struct SuiteDraftRecord: Codable {
    var canonicalRevision: String
    var suite: EvaluationSuite
}

private struct SuiteRevisionPayload: Codable {
    var id: UUID
    var name: String
    var version: String
    var instructions: String
    var rubricCriteria: [String]
    var scoringMode: ScoringMode
    var repetitions: Int
    var modelConfiguration: EvaluationModelConfiguration
    var features: EvaluationFeatureConfiguration
    var cases: [EvaluationCase]
    var attachments: [RevisionAttachment]
    var judgeConfiguration: EvaluationJudgeConfiguration
    var releasePolicy: EvaluationReleasePolicy
}

private struct RevisionAttachment: Codable {
    var id: UUID
    var name: String
    var kind: EvaluationAttachmentKind
    var byteCount: Int
    var sha256: String
}

extension EvaluationStore {
    /// Freezes the draft's execution/scoring setup and verified image bytes for production, excluding dataset cases.
    /// Requires idle admission and rejects changed image evidence or an encoded context larger than 64 MB.
    func productionSnapshot() throws -> NativeProductionContext {
        try productionSnapshot(of: draftSuite)
    }

    /// Freezes an explicit suite snapshot so agent revision checks bind the exact canonical content they inspected.
    /// Verifies the candidate's image bytes and retains the same idle and encoded-size admission as native draft snapshots.
    func productionSnapshot(of candidate: EvaluationSuite) throws -> NativeProductionContext {
        try requireIdle()
        guard !candidate.hasDocumentCases else {
            throw ProductionFailure.invalid("Document suites cannot be converted to production datasets yet. Run this suite in Cases and Results to preserve its source evidence and case criteria.")
        }
        var snapshot = candidate
        // Cases belong to the versioned dataset; retain only the execution/scoring contract here.
        snapshot.cases = []; snapshot.repetitions = 1
        let frozenImages = try zip(candidate.attachments.filter { $0.kind == .image }, imageInputs(for: candidate)).map { attachment, image in
            let bytes = try Data(contentsOf: image.url)
            guard bytes.count == attachment.byteCount, Self.sha256(bytes) == attachment.sha256 else {
                throw EvaluationStoreError.persistence("Image evidence does not match its saved digest.")
            }
            return NativeProductionContext.Image(label: image.label, bytes: bytes)
        }
        let context = NativeProductionContext(suite: snapshot, images: frozenImages)
        guard try ProductionCodec.encode(context).count <= 64_000_000 else {
            throw ProductionFailure.invalid("Frozen execution setup exceeds 64 MB.")
        }
        return context
    }
    /// Admits native production execution while idle and returns its owner token and optional resolved judge.
    /// Requires explicit external disclosure approval when configured and retains execution ownership until released.
    func beginProductionExecution(_ context: NativeProductionContext, externalDisclosureApproved: Bool) throws -> (UUID, EvaluationResolvedJudgeConnection?) {
        try requireIdle()
        if context.suite.judgeConfiguration.usesExternalConnection && !externalDisclosureApproved {
            throw ProductionFailure.invalid("Approve disclosure of this dataset's prompts, outputs and references to the configured external judge before running.")
        }
        // Legacy frozen suites omit their cases. Resolve conservatively when no dataset decision was frozen.
        let judge = try resolvedJudge(for: context.suite, needsJudge: context.requiresSemanticJudge ?? true)
        let owner = UUID(); snapshotExecutionOwnerID = owner
        return (owner, judge)
    }
    /// Releases production execution ownership only when the supplied token matches the current owner.
    func endProductionExecution(_ owner: UUID) {
        if snapshotExecutionOwnerID == owner { snapshotExecutionOwnerID = nil }
    }
}
