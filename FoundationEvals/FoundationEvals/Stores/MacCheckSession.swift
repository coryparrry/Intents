import Foundation
import Observation

/// Ephemeral results are tied to one completed investigation. An import never starts inference.
@Observable @MainActor
final class MacCheckSession: Identifiable {
    let check: MacCheck
    let recordedReply: String
    private(set) var local: MacCheck.Result?
    private(set) var imported = [MacCheck.Result]()
    private(set) var completed = 0
    private(set) var isImporting = false
    private(set) var task: Task<Void, Never>?
    private var generation = UUID()
    var confirmingRerun = false
    var issue: String?
    var busy: Bool { task != nil }
    var hasResults: Bool { local != nil || !imported.isEmpty }

    /// Freeze the source to the displayed result, including its original miss.
    init(_ report: DebugReport) throws {
        check = try MacCheck(report)
        guard let index = report.witness, let reply = report.cells[index].original.first?.reply else {
            throw BenchError("This investigation has no recorded miss.")
        }
        recordedReply = reply
    }

    /// A cancelled rerun preserves the previous complete result, even if a request responds late.
    func stop() {
        confirmingRerun = false
        generation = UUID()
        task?.cancel()
        task = nil
        isImporting = false
        completed = 0
    }

    /// Keep the last local verdicts until the developer explicitly agrees to replace them.
    func run(replacingLocal: Bool = false, generate: BenchRunner.Generate? = nil) {
        guard !busy else { return }
        guard local == nil || replacingLocal else {
            confirmingRerun = true
            return
        }
        confirmingRerun = false
        let token = UUID()
        generation = token
        issue = nil
        completed = 0
        task = Task {
            defer { if generation == token { task = nil } }
            do {
                let result = try await check.run(generate: generate) { count in
                    await self.receive(count, token: token)
                }
                guard generation == token else { return }
                local = result
            } catch is CancellationError {
                return
            } catch {
                if generation == token { issue = error.localizedDescription }
            }
        }
    }

    /// Progress from a previous run cannot advance a later one.
    private func receive(_ value: Int, token: UUID) {
        if generation == token { completed = value }
    }

    /// Only store the validated experiment ID, version and verdicts. Discard input paths.
    func load(_ file: URL) {
        guard !busy else { return }
        let token = UUID()
        generation = token
        isImporting = true
        issue = nil
        task = Task {
            let value = await Task.detached { [check] in
                let access = file.startAccessingSecurityScopedResource()
                defer { if access { file.stopAccessingSecurityScopedResource() } }
                return try check.read(file)
            }.result
            guard generation == token else { return }
            isImporting = false
            task = nil
            switch value {
            case .success(let result):
                if imported.contains(result) {
                    issue = "This macOS version and result are already in the table."
                } else {
                    imported.append(result)
                }
            case .failure(let error): issue = error.localizedDescription
            }
        }
    }

    /// Clearing comparisons leaves the recording and personal result unchanged.
    func clearImports() {
        guard !busy else { return }
        imported.removeAll()
        issue = nil
    }
}
