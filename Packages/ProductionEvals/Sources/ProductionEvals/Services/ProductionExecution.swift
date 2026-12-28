import Foundation

public typealias ProductionExecutor = @Sendable (ProductionRequest) async throws -> ProductionResponse

public struct ProductionBatchRunner: Sendable {
    public let storage: ProductionStorage
    var dispatchTime: @Sendable () -> Date = { Date() }
    /// Uses the supplied local store for chunk claims, attempt journals, and durable result commits.
    public init(storage: ProductionStorage) { self.storage = storage }
    /// Returns the number of newly committed responses. Another worker may still own remaining chunks.
    /// onCommit runs after each durable result, including progress before a later error.
    /// Attempts are journaled before execution; interrupted side effects require evidence instead of automatic replay.
    /// A timeout, cancellation, or unrepresentable accumulated charge pauses the job and records uncertain/error evidence before further work; cancellation is then rethrown.
    /// - Throws: Job, budget, lease, or persistence errors, or cancellation. Ordinary executor failures become recorded responses.
    public func run(jobID: UUID, worker: ProductionWorker, maximumResponses: Int = .max,
                    onCommit: (@Sendable () -> Void)? = nil,
                    execute: @escaping ProductionExecutor) async throws -> Int {
        let job = try storage.loadJob(jobID)
        var verifiedReader: ProductionDatasetReader?
        var worker = worker; worker.lastSeen = Date(); try storage.register(worker)
        var committed = 0
        while committed < maximumResponses, !Task.isCancelled, let claimed = try storage.claim(job, worker: worker) {
            guard let token = claimed.lease?.token else { throw ProductionFailure.staleLease }
            do {
                if verifiedReader == nil {
                    verifiedReader = try ProductionDatasetReader(storage: storage, revision: job.datasetRevision)
                }
                guard let reader = verifiedReader else { throw ProductionFailure.integrity("Dataset unavailable.") }
                for slot in storage.slots(job, chunk: claimed.index) where committed < maximumResponses {
                    let control = try storage.control(job)
                    if control.paused || control.cancelled || Task.isCancelled { break }
                    guard job.configuration.targets[storage.targetIndex(job, slot: slot)].matches(worker) else { continue }
                    let current = try storage.chunk(job, index: claimed.index)
                    if current.records[slot] != nil { continue }
                    if let started = control.startedAt, Date().timeIntervalSince(started) >= job.configuration.maximumElapsedSeconds,
                       !storage.canFinalizeWithoutExecution(job, attempt: current.attempts[slot]) {
                        // Other slots in this chunk may still have interrupted evidence
                        // to finalize. claim reports the budget after recovery is drained.
                        continue
                    }
                    var request = try storage.request(job, slot: slot, reader: reader)
                    var attempt = current.attempts[slot]?.number ?? 0
                    var accumulatedCost = current.attempts[slot]?.reportedCost ?? 0
                    var unknownCost = current.attempts[slot].map { $0.hasUnknownCost ?? true } ?? false
                    var response: ProductionResponse
                    var responseWorker = worker
                    var interrupted = false
                    var cancelled = false
                    if let previous = current.attempts[slot], job.configuration.replaySafety == .sideEffects {
                        responseWorker = previous.worker
                        response = .init(requestID: request.requestID, outcome: .needsEvidence,
                                         explanation: "The previous action was interrupted. Verify its app state and reconcile this request before retrying.", latencyAvailable: false)
                    } else if attempt >= job.configuration.maximumAttempts {
                        responseWorker = current.attempts[slot]?.worker ?? worker
                        response = .init(requestID: request.requestID, outcome: .error, explanation: "Attempt budget exhausted after interruption.", latencyAvailable: false)
                    } else {
                        repeat {
                            let latestControl = try storage.control(job)
                            guard !latestControl.paused, !latestControl.cancelled, !Task.isCancelled else { throw CancellationError() }
                            let started = Date()
                            let remaining = latestControl.startedAt.map { job.configuration.maximumElapsedSeconds - started.timeIntervalSince($0) } ?? job.configuration.maximumElapsedSeconds
                            guard remaining > 0 else { throw ProductionFailure.budget("Job elapsed-time budget was exhausted.") }
                            attempt += 1
                            request.deadline = started.addingTimeInterval(min(job.configuration.timeoutSeconds, remaining))
                            try storage.reserveCost(job, requestID: request.requestID, slot: slot, attempt: attempt)
                            var priorAttempt: ProductionAttempt?
                            try storage.updateChunk(job, index: claimed.index, token: token) { chunk in
                                priorAttempt = chunk.attempts[slot]
                                chunk.attempts[slot] = .init(requestID: request.requestID, number: attempt, startedAt: started, worker: worker)
                                chunk.attempts[slot]?.reportedCost = accumulatedCost
                                chunk.attempts[slot]?.hasUnknownCost = true
                            }
                            // Journal writes may wait behind long reports. A request that never
                            // left this worker is safe to restore without consuming a retry.
                            let dispatchControl = try storage.control(job)
                            let stopped = dispatchControl.paused || dispatchControl.cancelled || Task.isCancelled
                            if stopped || dispatchTime() >= request.deadline {
                                try storage.undoUndispatched(job, index: claimed.index, token: token, slot: slot,
                                                           attempt: attempt, previous: priorAttempt)
                                if stopped { throw CancellationError() }
                                throw ProductionFailure.budget("Request deadline expired before dispatch. The slot remains pending.")
                            }
                            do {
                                let frozenRequest = request
                                response = try await ProductionRequestDeadline.run(deadline: request.deadline) {
                                    try Task.checkCancellation()
                                    guard Date() < frozenRequest.deadline else { throw ProductionRequestDeadline.Exceeded() }
                                    return try await execute(frozenRequest)
                                }
                                try storage.validateResponse(response, requestID: request.requestID)
                            } catch {
                                cancelled = error is CancellationError
                                interrupted = cancelled || error is ProductionRequestDeadline.Exceeded
                                // A timed-out executor may still be running. Do
                                // not automatically retry it or dispatch more
                                // work from this job until explicit resumption.
                                if interrupted { try storage.setControl(jobID: job.id, paused: true) }
                                var explanation = String(decoding: (cancelled
                                    ? "The request was cancelled. Its operation may still be running. The job is paused; inspect its evidence before resuming."
                                    : error.localizedDescription).utf8.prefix(8_000), as: UTF8.self)
                                if explanation.utf8.count > 8_000 { explanation.removeLast() }
                                response = .init(requestID: request.requestID, outcome: job.configuration.replaySafety == .sideEffects ? .needsEvidence : .error,
                                                 explanation: explanation,
                                                 latencyMilliseconds: Date().timeIntervalSince(started) * 1000, retryable: !interrupted && error is ProductionTransientFailure)
                            }
                            if response.pauseBatch == true {
                                response.retryable = false
                                interrupted = true
                                try storage.setControl(jobID: job.id, paused: true)
                            }
                            if let cost = response.cost {
                                let subtotal = accumulatedCost + cost
                                if !subtotal.isFinite {
                                    // Preserve the bounded response and prior subtotal, but
                                    // retain this charge as outstanding uncertain evidence.
                                    response.cost = nil; response.outcome = .needsEvidence; response.retryable = false
                                    response.explanation = "Accumulated attempt cost exceeds the supported numeric range. The job is paused; verify its outstanding charges before resuming."
                                    unknownCost = true; interrupted = true
                                    try storage.setControl(jobID: job.id, paused: true)
                                } else { accumulatedCost = subtotal }
                            } else { unknownCost = true }
                            try storage.checkpointCost(job, index: claimed.index, token: token, slot: slot, attempt: attempt,
                                cost: response.cost, accumulatedCost: accumulatedCost, unknown: unknownCost)
                            if job.configuration.replaySafety == .sideEffects && response.outcome == .error {
                                response.outcome = .needsEvidence; response.retryable = false
                            }
                            if response.outcome == .error, response.retryable, attempt < job.configuration.maximumAttempts,
                               !Task.isCancelled {
                                try await Task.sleep(for: .milliseconds(min(2_000, 100 * attempt)))
                            } else { break }
                        } while true
                    }
                    response.cost = unknownCost ? nil : accumulatedCost
                    let record = ProductionRecord(slot: slot, sourceID: request.example.sourceID, exampleID: request.example.id,
                        partition: request.example.partition, metadata: request.example.metadata, targetIndex: request.targetIndex,
                        repetition: request.repetition, attempt: max(1, attempt), worker: responseWorker, response: response, completedAt: Date())
                    try storage.updateChunk(job, index: claimed.index, token: token) { chunk in
                        guard chunk.records[slot] == nil else { throw ProductionFailure.integrity("Duplicate result commit.") }
                        chunk.records[slot] = record
                    }
                    committed += 1; onCommit?(); worker.lastSeen = Date(); try storage.register(worker)
                    if cancelled { throw CancellationError() }
                    if interrupted { break }
                }
                try storage.updateChunk(job, index: claimed.index, token: token) { $0.lease = nil }
            } catch {
                try? storage.updateChunk(job, index: claimed.index, token: token) { $0.lease = nil }
                throw error
            }
        }
        return committed
    }
}

public struct ProductionTransientFailure: Error, LocalizedError, Sendable {
    public let message: String
    /// Marks an executor failure as eligible for configured retries by retaining its localized explanation.
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}
