import AppKit
import CryptoKit
import Foundation
import SwiftUI
import Testing
@testable import FoundationEvals

@MainActor
struct EditorPerformanceTests {
    @Test func contextSizeIsReusedUntilModelChangesOrRefreshes() {
        var reads = 0
        let cache = ModelContextSizeCache { _ in reads += 1; return 4096 }
        var configuration = EvaluationModelConfiguration()
        for _ in 0..<100 { #expect(cache.value(for: configuration) == 4096) }
        #expect(reads == 1)
        configuration.maximumResponseTokens = 512
        #expect(cache.value(for: configuration) == 4096)
        #expect(reads == 1)
        configuration.customizationSettings.useCase = .contentTagging
        #expect(cache.value(for: configuration) == 4096)
        #expect(reads == 2)
        cache.invalidate()
        #expect(cache.value(for: configuration) == 4096)
        #expect(reads == 3)
    }

    @Test func unavailableOnDeviceContextSizeUsesDocumentedWindow() {
        var reads = 0
        let cache = ModelContextSizeCache { _ in reads += 1; return 0 }

        #expect(cache.value(for: EvaluationModelConfiguration()) == 4_096)
        #expect(cache.value(for: EvaluationModelConfiguration()) == 4_096)
        #expect(reads == 1)
    }

    @Test func typingBurstSavesOnlyLatestDraftAfterPause() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = EvaluationStore(supportDirectory: directory)
        let original = try Data(contentsOf: suiteDirectory(store, in: directory).appending(path: "suite.json"))
        for index in 0..<20 {
            store.draftSuite.name = "Typed name \(index)"
            store.scheduleSuiteSave()
        }
        #expect(store.isDraftSavePending)
        #expect(try Data(contentsOf: suiteDirectory(store, in: directory).appending(path: "suite.json")) == original)
        await waitForSave(store)
        #expect(EvaluationStore(supportDirectory: directory).draftSuite.name == "Typed name 19")
    }

    @Test func pendingSaveWaiterFollowsRescheduledDraft() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = EvaluationStore(supportDirectory: directory)
        store.draftSuite.name = "Superseded draft"
        store.scheduleSuiteSave()

        var hasRescheduled = false
        await store.waitForScheduledSuiteSave {
            guard !hasRescheduled else { return }
            hasRescheduled = true
            store.draftSuite.name = "Latest draft"
            store.scheduleSuiteSave()
        }

        #expect(hasRescheduled)
        #expect(!store.isDraftSavePending)
        #expect(EvaluationStore(supportDirectory: directory).draftSuite.name == "Latest draft")
    }

    @Test func terminationFlushesIncompleteDraftWithoutWaitingForDebounce() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = EvaluationStore(supportDirectory: directory)
        store.draftSuite.name = "Latest unsaved edit"
        store.draftSuite.cases[0].prompt = ""
        store.scheduleSuiteSave()
        let runtime = FoundationEvalsMCPRuntime(store: store)
        await runtime.prepareForTermination()
        #expect(!store.isDraftSavePending)
        #expect(EvaluationStore(supportDirectory: directory).draftSuite == store.draftSuite)
    }

    /// The quit decision precedes teardown. If both writes fail, edit again, repair storage and recover the latest input.
    @Test(arguments: [true, false])
    func quitProtectsBufferedSuiteEdits(incomplete: Bool) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = EvaluationStore(supportDirectory: directory)
        let runtime = FoundationEvalsMCPRuntime(store: store, control: EvaluationAppControl(store: store, isolatedStorage: directory))
        let old = store.suite
        let location = suiteDirectory(store, in: directory)
        let retained = directory.appending(path: "Retained")
        try FileManager.default.moveItem(at: location, to: retained)
        try Data("Unavailable storage".utf8).write(to: location)
        store.editPrompt("Edit before quitting", for: old.cases[0].id)
        #expect(!runtime.persistAuthoredDraftsForTermination())
        #expect(runtime.unsavedDraftKind == "suite draft")
        #expect(store.draftSaveFailed && store.notice != nil)
        #expect(store.promptText(for: old.cases[0].id) == "Edit before quitting")
        let latest = incomplete ? "" : "Latest after repair"
        store.draftSuite.name = "Still editable"
        store.editPrompt(latest, for: old.cases[0].id)
        try FileManager.default.removeItem(at: location)
        try FileManager.default.moveItem(at: retained, to: location)
        try #require(runtime.persistAuthoredDraftsForTermination())
        #expect(runtime.unsavedDraftKind == nil)
        #expect(!store.draftSaveFailed && !store.isDraftSavePending)
        let saved = EvaluationStore(supportDirectory: directory)
        #expect(saved.draftSuite.name == "Still editable")
        #expect(saved.draftSuite.cases[0].prompt == latest)
        if incomplete { #expect(saved.suite == old) }
        await runtime.prepareForTermination()
        #expect(EvaluationStore(supportDirectory: directory).draftSuite == saved.draftSuite)
    }

    /// Two canonically equivalent spellings can be different model inputs. Preserve what was pasted, even on quit.
    @Test(arguments: ["prompt", "instructions", "expected", "incomplete"], [false, true])
    func savesOriginalUTF8(field: String, debounce: Bool) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = EvaluationStore(supportDirectory: directory)
        let first = "Caf\u{e9}"
        let pasted = "Cafe\u{301}"
        try #require(first == pasted && !first.utf8.elementsEqual(pasted.utf8))
        store.draftSuite.instructions = first
        store.draftSuite.cases[0].prompt = first
        store.draftSuite.cases[0].expected = first
        try #require(store.saveSuite())
        let revision = store.suiteRevision
        if field == "incomplete" {
            store.draftSuite.cases[0].prompt = ""
            try #require(!store.saveSuite() && !store.draftSaveFailed)
        }
        let editor = EvaluationStore(supportDirectory: directory)
        switch field {
        case "prompt": editor.editPrompt(pasted, for: editor.suite.cases[0].id)
        case "expected": editor.draftSuite.cases[0].expected = pasted
        default: editor.draftSuite.instructions = pasted
        }
        if debounce {
            if field != "prompt" { editor.scheduleSuiteSave() }
            await editor.waitForScheduledSuiteSave()
        } else {
            let runtime = FoundationEvalsMCPRuntime(store: editor,
                control: EvaluationAppControl(store: editor, isolatedStorage: directory))
            try #require(runtime.persistAuthoredDraftsForTermination())
        }
        let reopened = EvaluationStore(supportDirectory: directory)
        let stored: String
        switch field {
        case "prompt": stored = reopened.draftSuite.cases[0].prompt
        case "expected": stored = reopened.draftSuite.cases[0].expected
        default: stored = reopened.draftSuite.instructions
        }
        #expect(Array(stored.utf8) == Array(pasted.utf8))
        #expect((reopened.suiteRevision == revision) == (field == "incomplete"))
        if field == "incomplete" { #expect(reopened.draftSuite.cases[0].prompt.isEmpty) }
    }

    /// A byte-only edit must veto quit until it is durable or the actual saved bytes have been restored.
    @Test func byteOnlyEditBlocksQuitUntilUndone() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = EvaluationStore(supportDirectory: directory)
        store.draftSuite.instructions = "Caf\u{e9}"
        try #require(store.saveSuite())
        let location = suiteDirectory(store, in: directory)
        try FileManager.default.moveItem(at: location, to: directory.appending(path: "Retained"))
        try Data("Offline".utf8).write(to: location)
        store.draftSuite.instructions = "Cafe\u{301}"
        #expect(!store.saveEditorIfNeeded() && store.draftSaveFailed)
        store.draftSuite.instructions = store.suite.instructions
        #expect(store.saveEditorIfNeeded() && !store.draftSaveFailed)
    }

    /// Observe the real edit signal. Reading the saved copy while the view is mounted excludes its disappearance save.
    @Test func observedByteOnlyEditDebouncesBeforeLeaving() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = EvaluationStore(supportDirectory: root)
        store.draftSuite.instructions = "Caf\u{e9}"
        try #require(store.saveSuite())
        let pasted = "Cafe\u{301}"
        let frame = NSRect(x: -20_000, y: -20_000, width: 40, height: 40)
        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let observer = NSHostingView(rootView: SuiteAutosaveObserver(store: store))
        window.contentView = observer
        defer { window.orderOut(nil); window.contentView = nil }
        try #require(NSScreen.screens.allSatisfy { !$0.frame.intersects(window.frame) })
        window.orderBack(nil)
        observer.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(100))
        store.draftSuite.instructions = pasted
        let deadline = ContinuousClock.now.advanced(by: .seconds(4))
        while !store.suite.instructions.utf8.elementsEqual(pasted.utf8), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        let reloaded = EvaluationStore(supportDirectory: root)
        #expect(reloaded.suite.instructions.utf8.elementsEqual(pasted.utf8))
    }

    /// A successfully recovered incomplete draft needs no fresh write simply to exit.
    @Test func cleanRecoveredDraftCanQuitWithUnavailableStorage() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let original = EvaluationStore(supportDirectory: directory)
        original.draftSuite.cases[0].prompt = ""
        try #require(!original.saveSuite() && !original.draftSaveFailed)
        let store = EvaluationStore(supportDirectory: directory)
        let runtime = FoundationEvalsMCPRuntime(store: store, control: EvaluationAppControl(store: store, isolatedStorage: directory))
        try #require(store.draftSuite != store.suite)
        let location = suiteDirectory(store, in: directory)
        try FileManager.default.moveItem(at: location, to: directory.appending(path: "Retained"))
        try Data("Unavailable".utf8).write(to: location)
        #expect(runtime.persistAuthoredDraftsForTermination())
        await runtime.prepareForTermination()
        #expect(!store.draftSaveFailed)
    }

    /// Undoing an unsaved edit should restore the saved status without requiring write access.
    @Test func undoAfterFailedAutosaveRestoresCleanStatus() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = EvaluationStore(supportDirectory: directory)
        let location = suiteDirectory(store, in: directory)
        try FileManager.default.moveItem(at: location, to: directory.appending(path: "Retained"))
        try Data("Unavailable".utf8).write(to: location)
        store.draftSuite.name = "Cannot save"
        try #require(!store.saveEditorIfNeeded() && store.draftSaveFailed)
        store.draftSuite.name = store.suite.name
        #expect(store.saveEditorIfNeeded())
        #expect(!store.draftSaveFailed)
        #expect(!store.isDraftSavePending)
    }

    @Test func resetCannotBeOverwrittenByPendingAutosave() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = EvaluationStore(supportDirectory: directory)
        store.draftSuite.name = "Discarded edit"
        store.scheduleSuiteSave()
        try store.resetSuite()
        await waitForSave(store)
        #expect(EvaluationStore(supportDirectory: directory).draftSuite == store.draftSuite)
        #expect(store.draftSuite.name == "Untitled Suite")
    }

    @Test func remoteReplacementCannotDiscardPendingLocalText() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = EvaluationStore(supportDirectory: directory)
        let previousRevision = store.suiteRevision
        var remote = store.suite
        remote.name = "Remote edit"
        store.draftSuite.name = "Local typing"
        store.scheduleSuiteSave()
        #expect(throws: (any Error).self) {
            try store.replaceSuite(remote, expectedRevision: previousRevision, confirmDeletes: true)
        }
        #expect(store.draftSuite.name == "Local typing")
        #expect(EvaluationStore(supportDirectory: directory).draftSuite.name == "Local typing")
        #expect(store.suiteRevision != previousRevision)
    }

    @Test func revertingToCanonicalRemovesAnOlderIncompleteDraft() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = EvaluationStore(supportDirectory: directory)
        let original = store.suite
        store.draftSuite.cases[0].prompt = ""
        #expect(!store.saveSuite())
        store.draftSuite = original
        store.scheduleSuiteSave()
        await waitForSave(store)
        #expect(EvaluationStore(supportDirectory: directory).draftSuite == original)
        #expect(!FileManager.default.fileExists(atPath: suiteDirectory(store, in: directory).appending(path: "suite-draft.json").path))
    }

    @Test func blockedPendingSaveWaiterReturnsAndPreservesPendingState() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        _ = EvaluationStore(supportDirectory: directory)

        let catalogURL = directory.appending(path: EvaluationWorkspacePersistence.catalogFilename)
        let corruptCatalog = Data("{ damaged catalog".utf8)
        try corruptCatalog.write(to: catalogURL, options: .atomic)
        let digest = SHA256.hash(data: corruptCatalog).map { String(format: "%02x", $0) }.joined()
        let backupURL = directory.appending(path: "workspace-v1-unreadable-\(digest).json")
        try Data("conflicting backup".utf8).write(to: backupURL, options: .atomic)

        let store = EvaluationStore(supportDirectory: directory)
        store.draftSuite.name = "Pending while workspace is blocked"
        store.scheduleSuiteSave()

        await store.waitForScheduledSuiteSave()

        #expect(store.isDraftSavePending)
        #expect(store.draftSaveFailed)
        #expect(store.notice?.contains("could not be preserved") == true)
    }

    private func waitForSave(_ store: EvaluationStore) async {
        await store.waitForScheduledSuiteSave()
        #expect(!store.isDraftSavePending)
    }

    private func suiteDirectory(_ store: EvaluationStore, in directory: URL) -> URL {
        EvaluationWorkspacePersistence.suiteDirectory(
            supportDirectory: directory, projectID: store.selectedProjectID, suiteID: store.selectedSuiteID
        )
    }
}
