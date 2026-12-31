import Foundation

// A valid reconciled response may contain a 256 KiB artifact encoded as base64,
// plus escaped output and explanation strings.
private let maximumReviewBytes = 1_048_576

extension ProductionStorage {
    /// Locates the append-only review audit keyed by job and stable request UUID.
    func reviewURL(jobID: UUID, requestID: UUID) -> URL {
        root.appendingPathComponent("Reviews/\(jobID.uuidString)-\(requestID.uuidString).jsonl")
    }
    /// Resolves the current assignment, semantic outcome, reconciliation, and disagreement from a consistent review audit.
    /// - Throws: Invalid audit history, decoding errors, or file-system errors.
    public func review(jobID: UUID, requestID: UUID) throws -> ProductionReviewResolution {
        try transaction { try readReview(jobID: jobID, requestID: requestID) }
    }
    /// Reduces validated audit events using the latest reconciliation/adjudication and each subsequent reviewer label.
    /// Conflicting current labels resolve to `needsEvidence`; absent history yields an empty resolution.
    func readReview(jobID: UUID, requestID: UUID) throws -> ProductionReviewResolution {
        let url = reviewURL(jobID: jobID, requestID: requestID)
        var events: [ProductionReviewEvent] = []
        if FileManager.default.fileExists(atPath: url.path) {
            try ProductionLineReader.forEach(url, maximumLineBytes: maximumReviewBytes) { events.append(try ProductionCodec.decode(ProductionReviewEvent.self, $0)) }
        }
        guard events.count <= 10_000, events.allSatisfy({ event in
            guard event.requestID == requestID else { return false }
            if event.action == .settleCost {
                guard let amount = event.verifiedCost else { return false }
                return amount.isFinite && amount >= 0
            }
            return event.verifiedCost == nil
        }) else {
            throw ProductionFailure.integrity("Invalid review audit history.")
        }
        let assignee = events.last { $0.action == .assign }?.assignee
        let adjudicatedIndex = events.lastIndex { $0.action == .adjudicate || $0.action == .reconcile }
        let adjudicated = adjudicatedIndex.map { events[$0] }
        let subsequent = events.dropFirst(adjudicatedIndex.map { $0 + 1 } ?? 0).filter { $0.action == .label }
        var latest: [String: ProductionReviewEvent] = [:]
        for item in subsequent { latest[item.reviewer] = item }
        let outcomes = Set(latest.values.compactMap { $0.outcome?.rawValue })
        let conflict = outcomes.count > 1
        let adjudicatedOutcome = adjudicated?.action == .reconcile ? adjudicated?.reconciledResponse?.outcome : adjudicated?.outcome
        let outcome = conflict ? ProductionOutcome.needsEvidence : latest.values.first?.outcome ?? adjudicatedOutcome
        return .init(assignee: assignee, outcome: outcome, disagreement: conflict,
                     response: events.last { $0.action == .reconcile }?.reconciledResponse, events: events)
    }
    /// Validates and durably appends one review event for a committed result under the store transaction.
    /// Assignment controls adjudication/reconciliation authority; uncertain actions require verified response reconciliation before semantic labels.
    /// Reconciled cost evidence is published before ledger settlement for recovery.
    /// - Throws: Invalid action, reviewer, result identity, duplicate event, full history, or oversized evidence, plus storage errors.
    public func appendReview(jobID: UUID, slot: Int, event: ProductionReviewEvent) throws {
        try transaction {
            let job = try loadJob(jobID), value = try chunk(job, index: slot / job.configuration.chunkSize)
            guard let record = value.records[slot], event.requestID == record.response.requestID,
                  !event.reviewer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, event.reviewer.count <= 100,
                  !event.note.isEmpty, event.note.utf8.count <= 8_000, event.tags.count <= 6,
                  event.tags.allSatisfy({ !$0.isEmpty && $0.count <= 80 }) else {
                throw ProductionFailure.invalid("Review needs an existing result, reviewer, explanation and bounded tags.")
            }
            let current = try readReview(jobID: jobID, requestID: event.requestID)
            guard event.action == .settleCost || event.verifiedCost == nil else {
                throw ProductionFailure.invalid("Use cost settlement to record verified charges.")
            }
            if event.action == .settleCost {
                guard current.assignee == event.reviewer, current.verifiedCost == nil, record.response.cost == nil,
                      event.reconciledResponse == nil, event.outcome == nil, event.assignee == nil,
                      let charge = event.verifiedCost, charge.isFinite, charge >= 0,
                      (try auditedCostControl(job).reportedCost + charge).isFinite else {
                    throw ProductionFailure.invalid("Only the assigned reviewer can settle an unknown charge once using a finite nonnegative amount.")
                }
            } else if event.action == .assign {
                guard let assignee = event.assignee, !assignee.isEmpty, assignee.count <= 100 else {
                    throw ProductionFailure.invalid("Assignment needs a reviewer name.")
                }
            } else if event.action == .reconcile {
                guard current.assignee == event.reviewer, record.response.outcome == .needsEvidence, current.response == nil,
                      let response = event.reconciledResponse, ![.needsEvidence, .error, .unscored].contains(response.outcome),
                      response.cost == nil || current.verifiedCost == nil,
                      response.cost == nil || record.response.cost == nil || response.cost == record.response.cost,
                      event.outcome == nil || event.outcome == response.outcome else {
                    throw ProductionFailure.invalid("Only the assigned reviewer can reconcile an uncertain action with verified pass/fail evidence.")
                }
                try validateResponse(response, requestID: event.requestID)
            } else {
                guard let outcome = event.outcome, [.passed, .failed, .needsEvidence].contains(outcome),
                      ![.error, .needsEvidence].contains((current.response ?? record.response).outcome) || outcome == .needsEvidence else {
                    throw ProductionFailure.invalid("Execution errors and uncertain actions cannot receive semantic labels before reconciliation.")
                }
                if event.action == .adjudicate && current.assignee != event.reviewer {
                    throw ProductionFailure.invalid("Only the assigned reviewer can adjudicate disagreement.")
                }
            }
            guard current.events.count < 10_000 else { throw ProductionFailure.invalid("Review history limit reached; export it before continuing.") }
            var recorded = event; recorded.createdAt = Date()
            guard !current.events.contains(where: { $0.id == recorded.id }) else { throw ProductionFailure.invalid("Duplicate review event ID.") }
            var data = try ProductionCodec.encode(recorded)
            guard data.count <= maximumReviewBytes else { throw ProductionFailure.invalid("Encoded review exceeds its byte limit.") }
            data.append(10)
            let url = reviewURL(jobID: jobID, requestID: event.requestID)
            if !FileManager.default.fileExists(atPath: url.path) { FileManager.default.createFile(atPath: url.path, contents: nil) }
            let handle = try FileHandle(forWritingTo: url); defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: data); try handle.synchronize()
            if event.action == .reconcile || event.action == .settleCost, job.configuration.maximumCost != nil {
                // Publish the audit first; a crash before ledger settlement is recovered from this audit.
                try ProductionCodec.write(try auditedCostControl(job), to: jobDirectory(jobID).appendingPathComponent("control.json"))
            }
        }
    }
}
