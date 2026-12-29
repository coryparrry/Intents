import CryptoKit
import Darwin
import Foundation
import Observation

/// Unconfirmed edits are local drafts, kept separately from labels and exported suites.
@MainActor @Observable
final class EvaluationReviewDraftStore {
    struct Draft: Codable, Equatable {
        var reviewID: UUID
        var verdict: EvaluationReviewVerdict
        var note: String
        var tags: String

        /// Preserve the original spelling, including canonically equivalent Unicode input.
        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.reviewID == rhs.reviewID && lhs.verdict == rhs.verdict
                && lhs.note.utf8.elementsEqual(rhs.note.utf8) && lhs.tags.utf8.elementsEqual(rhs.tags.utf8)
        }
    }

    private enum Change {
        case write(Draft)
        case remove(retaining: Draft?)
    }

    private let directory: URL
    private var saved: [String: Draft] = [:]
    private var pending: [String: Change] = [:]
    @ObservationIgnored private var tasks: [String: Task<Void, Never>] = [:]
    private var writeErrors: [String: String] = [:]
    private var readError: String?
    var error: String? { writeErrors.values.first ?? readError }

    /// Creates a main-actor review draft cache backed by the supplied directory, loading values lazily.
    init(directory: URL) { self.directory = directory }

    /// Hashes suite, run, sample, and source-digest identity so drafts remain bound to their reviewed evidence.
    static func key(for sample: EvaluationReviewSample) -> String {
        let identity = "\(sample.run.suiteID)/\(sample.run.id)/\(sample.sample.id)/\(sample.sourceDigest)"
        return SHA256.hash(data: Data(identity.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// Keep the previous value available until a requested removal succeeds, even during storage outages.
    func draft(for key: String) -> Draft? {
        switch pending[key] {
        case .write(let draft): return draft
        case .remove(let previous): return previous
        case nil: break
        }
        if let value = saved[key] { return value }
        let url = url(for: key)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        do {
            let value = try CanonicalJSON.decode(Draft.self, from: Data(contentsOf: url))
            saved[key] = value
            return value
        } catch {
            readError = "Could not restore the unfinished review: \(error.localizedDescription)"
            return nil
        }
    }

    /// Returning to a reply must not turn a pending removal back into an edit.
    func draftForEditing(_ key: String) -> Draft? {
        if case .remove = pending[key] { return nil }
        return draft(for: key)
    }

    /// Debounce only a new edit. Undo to the durable value cancels both a pending write and a pending clear.
    func update(_ draft: Draft, for key: String) {
        tasks[key]?.cancel()
        tasks[key] = nil
        guard draft != saved[key] else {
            pending[key] = nil
            writeErrors[key] = nil
            return
        }
        pending[key] = .write(draft)
        tasks[key] = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
            self?.flush(key)
        }
    }

    /// Cancel the timer and retain any failed operation for a later flush.
    func flush(_ key: String) {
        try? persist(key)
    }

    /// A clear supersedes an earlier edit, even when the first removal attempt fails.
    func clear(_ key: String) throws {
        pending[key] = .remove(retaining: draft(for: key))
        try persist(key)
    }

    /// Complete only the latest requested change. Unlink a single file without recursively removing a directory.
    private func persist(_ key: String) throws {
        tasks[key]?.cancel()
        tasks[key] = nil
        guard let change = pending[key] else { return }
        let url = url(for: key)
        do {
            switch change {
            case .write(let value):
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                try CanonicalJSON.data(for: value).write(to: url, options: .atomic)
                saved[key] = value
            case .remove:
                if unlink(url.path) != 0 {
                    let code = errno
                    if code != ENOENT { throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO) }
                }
                saved[key] = nil
            }
            pending[key] = nil
            writeErrors[key] = nil
            readError = nil
        } catch {
            switch change {
            case .write:
                writeErrors[key] = "Unfinished review is retained in this session but could not be saved: \(error.localizedDescription)"
            case .remove:
                writeErrors[key] = "Could not remove the unfinished review: \(error.localizedDescription)"
            }
            throw error
        }
    }

    /// Retry pending changes even after timers fired. A past read error alone cannot veto quitting.
    @discardableResult
    func flushPendingDrafts() -> Bool {
        for key in pending.keys.sorted() { flush(key) }
        return pending.isEmpty
    }

    /// Returns the JSON file path for a draft key in this store's directory.
    private func url(for key: String) -> URL { directory.appending(path: key + ".json") }
}
