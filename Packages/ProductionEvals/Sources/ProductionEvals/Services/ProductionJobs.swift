import Foundation

extension ProductionStorage {
    static let maximumJobBytes = 100_000_000
    // Each of 100 records may retain a 256 KiB example's metadata, a ~784 KB
    // escaped/base64 response and a 20 KB worker; attempts retain workers too.

    /// Freezes a verified dataset, execution configuration, target matrix, and compatible optional baseline into a resumable job.
    /// - Parameter resolveCriticalCaseIDs: Resolves example IDs and suite-case metadata links to source IDs before freezing the gate.
    /// - Returns: A newly installed job or the existing identical job for the supplied ID.
    /// - Throws: Invalid configuration, source mapping, baseline compatibility, dataset integrity, or persistence errors.
    public func createJob(name: String, datasetRevision: String, configuration: ProductionJobConfiguration,
                          id: UUID = UUID(), resolveCriticalCaseIDs: Bool = false) throws -> ProductionJob {
        let reader = try ProductionDatasetReader(storage: self, revision: datasetRevision)
        let dataset = reader.dataset
        var configuration = configuration
        if resolveCriticalCaseIDs {
            configuration.gate.criticalSourceIDs = try resolveCriticalSources(configuration.gate.criticalSourceIDs, reader: reader)
        } else {
            try validateCriticalSources(configuration.gate.criticalSourceIDs, reader: reader)
        }
        try Self.validate(configuration)
        guard configuration.gate.requiredCohorts.count + configuration.gate.cohortMinimumPassRates.count <= 2_000 else {
            throw ProductionFailure.invalid("Configure at most 2,000 required cohort rules.")
        }
        let total = dataset.count * configuration.repetitions * configuration.targets.count
        guard !name.isEmpty, name.count <= 200, total <= 10_000_000 else {
            throw ProductionFailure.invalid("Provide a job name and at most ten million planned responses.")
        }
        if let baselineID = configuration.baselineJobID {
            let baseline = try loadJob(baselineID)
            guard baseline.datasetRevision == datasetRevision,
                  baseline.configuration.scoringRevision == configuration.scoringRevision,
                  baseline.configuration.repetitions == configuration.repetitions,
                  baseline.configuration.targets == configuration.targets else {
                throw ProductionFailure.invalid("Baseline dataset, scoring, repetitions and target matrix must match.")
            }
        }
        var job = ProductionJob(id: id, name: name, datasetRevision: datasetRevision, configuration: configuration,
                                plannedCount: total, createdAt: Date(), revision: "")
        job.revision = ProductionCodec.digest(try ProductionCodec.encode(job))
        return try transaction { try installJob(job) }
    }
    // Caller holds the store lock, including scheduled creation/advancement.
    /// Installs staged job and control files, or returns the identical job already assigned this ID.
    /// The caller must hold the store transaction; a conflicting frozen job is rejected.
    func installJob(_ job: ProductionJob) throws -> ProductionJob {
            let id = job.id, datasetRevision = job.datasetRevision, configuration = job.configuration
            let directory = jobDirectory(id)
            if FileManager.default.fileExists(atPath: directory.path) {
                let existing = try loadJob(id)
                guard existing.name == job.name, existing.datasetRevision == datasetRevision, existing.configuration == configuration else {
                    throw ProductionFailure.invalid("Job ID already belongs to a different frozen job.")
                }
                return existing
            }
            let staging = root.appendingPathComponent("Jobs/.new-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: staging) }
            try FileManager.default.createDirectory(at: staging.appendingPathComponent("Chunks"), withIntermediateDirectories: true)
            try ProductionCodec.write(job, to: staging.appendingPathComponent("job.json"), maximumBytes: Self.maximumJobBytes)
            try ProductionCodec.write(ProductionControl(), to: staging.appendingPathComponent("control.json"))
            try FileManager.default.moveItem(at: staging, to: directory)
            return job
    }
    /// Loads and validates frozen job identity, configuration, dataset, and planned response count.
    /// Accepts the current or legacy date encoding when verifying the job revision.
    /// - Throws: Integrity errors for changed identity, plus configuration, decoding, or file errors.
    public func loadJob(_ id: UUID) throws -> ProductionJob {
        // The 64 MB execution context expands by 4/3 when JSON encodes it as base64.
        let job = try ProductionCodec.read(ProductionJob.self, from: jobDirectory(id).appendingPathComponent("job.json"), maximumBytes: Self.maximumJobBytes)
        var unhashed = job; unhashed.revision = ""
        let dataset = try loadDataset(job.datasetRevision)
        try Self.validate(job.configuration)
        var validRevision = ProductionCodec.digest(try ProductionCodec.encode(unhashed)) == job.revision
        if !validRevision { validRevision = ProductionCodec.digest(try ProductionCodec.legacyEncode(unhashed)) == job.revision }
        guard job.id == id, validRevision,
              job.plannedCount == dataset.count * job.configuration.repetitions * job.configuration.targets.count else {
            throw ProductionFailure.integrity("Frozen job identity changed.")
        }
        return job
    }
    /// Returns validated jobs newest first, rejecting malformed job-directory names or frozen job evidence.
    public func jobs() throws -> [ProductionJob] {
        try FileManager.default.contentsOfDirectory(at: root.appendingPathComponent("Jobs"), includingPropertiesForKeys: nil)
            .filter { !$0.lastPathComponent.hasPrefix(".") }.map {
                guard let id = UUID(uuidString: $0.lastPathComponent) else { throw ProductionFailure.integrity("Invalid job directory.") }
                return try loadJob(id)
            }.sorted { $0.createdAt > $1.createdAt }
    }
    /// Reads the bounded mutable pause, cancellation, timing, and cost ledger for a frozen job.
    public func control(_ job: ProductionJob) throws -> ProductionControl {
        try ProductionCodec.read(ProductionControl.self, from: jobDirectory(job.id).appendingPathComponent("control.json"), maximumBytes: 1_000_000)
    }
    /// Reads a control revision bound to the flags and their latest mutation, excluding timing and cost changes.
    public func controlRevision(_ job: ProductionJob) throws -> String {
        let value = try control(job)
        return Self.controlRevision(value)
    }
    /// Hashes control flags and their mutation identity so a restored flag value cannot authorize a stale update.
    /// Timing and cost checkpoints do not invalidate this optimistic control revision.
    public static func controlRevision(_ value: ProductionControl) -> String {
        ProductionCodec.digest(Data("\(value.paused)/\(value.cancelled)/\(value.evidenceMutationID?.uuidString ?? "legacy")".utf8))
    }
    /// Changes supplied control flags under the store lock and invalidates baseline evidence when flags change.
    /// - Parameter expectedControlRevision: Optional pause/cancel revision that must still match.
    /// - Throws: A conflict for stale state or an attempt to reverse permanent cancellation, plus storage errors.
    public func setControl(jobID: UUID, paused: Bool? = nil, cancelled: Bool? = nil, expectedControlRevision: String? = nil,
                           requireUnfinished: Bool = false) throws {
        try transaction {
            let job = try loadJob(jobID); var value = try control(job)
            if let expectedControlRevision, try controlRevision(job) != expectedControlRevision { throw ProductionFailure.invalid("Control state changed. Reread pause/cancel state before changing it.") }
            if requireUnfinished, try readProgress(job, control: value).completed == job.plannedCount {
                throw ProductionFailure.invalid("This batch has already finished. Its status was left unchanged.")
            }
            let changesEvidence = paused.map { $0 != value.paused } == true || cancelled.map { $0 != value.cancelled } == true
            if let paused { value.paused = paused }
            if value.cancelled && cancelled == false { throw ProductionFailure.invalid("Cancellation is permanent. Clone this job to run again.") }
            if let cancelled { value.cancelled = cancelled }
            if changesEvidence { value.evidenceMutationID = UUID() }
            try ProductionCodec.write(value, to: jobDirectory(jobID).appendingPathComponent("control.json"))
        }
    }
    /// Validates worker provenance and persists it under a digest of its identifier.
    /// - Throws: Invalid or oversized provenance, encoding errors, or storage errors.
    public func register(_ worker: ProductionWorker) throws {
        try Self.validateWorker(worker)
        try transaction {
            let key = ProductionCodec.digest(Data(worker.id.utf8))
            try ProductionCodec.write(worker, to: root.appendingPathComponent("Workers/\(key).json"), maximumBytes: ProductionStorageLimits.encodedWorkerBytes)
        }
    }
    /// Checks required worker provenance strings and the encoded worker byte limit.
    private static func validateWorker(_ worker: ProductionWorker) throws {
        guard !worker.id.isEmpty, worker.id.count <= 200, !worker.name.isEmpty, worker.name.count <= 200,
              [worker.platform, worker.operatingSystem, worker.hardware, worker.locale, worker.model].allSatisfy({ !$0.isEmpty && $0.count <= 200 }),
              try ProductionCodec.encode(worker).count <= ProductionStorageLimits.encodedWorkerBytes else {
            throw ProductionFailure.invalid("Worker provenance is incomplete.")
        }
    }
    /// Reads bounded worker descriptors and returns them sorted by display name.
    public func workers() throws -> [ProductionWorker] {
        try FileManager.default.contentsOfDirectory(at: root.appendingPathComponent("Workers"), includingPropertiesForKeys: nil)
            .map { try ProductionCodec.read(ProductionWorker.self, from: $0,
                                           maximumBytes: ProductionStorageLimits.encodedWorkerBytes) }.sorted { $0.name < $1.name }
    }
    /// Computes the number of chunks needed to cover all planned response slots.
    public func chunkCount(_ job: ProductionJob) -> Int { (job.plannedCount + job.configuration.chunkSize - 1) / job.configuration.chunkSize }
    /// Locates one numbered chunk within the frozen job directory.
    func chunkURL(_ job: ProductionJob, _ index: Int) -> URL { jobDirectory(job.id).appendingPathComponent("Chunks/\(index).json") }
    /// Persists a chunk using the bound derived from maximum record, response, and worker sizes.
    func writeChunk(_ chunk: ProductionChunk, job: ProductionJob, index: Int) throws {
        try ProductionCodec.write(chunk, to: chunkURL(job, index), maximumBytes: ProductionStorageLimits.encodedChunkBytes)
    }
    /// Loads a chunk or returns an empty chunk when no file exists, then checks slot, request, and attempt ownership.
    /// - Throws: An invalid index or integrity error for foreign evidence, plus storage/decoding errors.
    public func chunk(_ job: ProductionJob, index: Int) throws -> ProductionChunk {
        guard (0..<chunkCount(job)).contains(index) else { throw ProductionFailure.invalid("Chunk index is out of range.") }
        let url = chunkURL(job, index)
        let value = FileManager.default.fileExists(atPath: url.path)
            ? try ProductionCodec.read(ProductionChunk.self, from: url,
                                       maximumBytes: ProductionStorageLimits.encodedChunkBytes) : ProductionChunk(index: index)
        let range = slots(job, chunk: index)
        guard value.index == index, value.records.count <= job.configuration.chunkSize,
              value.attempts.count <= job.configuration.chunkSize,
              value.records.allSatisfy({ range.contains($0.key) && $0.key == $0.value.slot
                  && $0.value.response.requestID == requestID(job, slot: $0.key) }),
              value.attempts.allSatisfy({ range.contains($0.key) && $0.value.requestID == requestID(job, slot: $0.key)
                  && (1...job.configuration.maximumAttempts).contains($0.value.number) }) else {
            throw ProductionFailure.integrity("Chunk contains foreign or invalid evidence.")
        }
        return value
    }
    /// Maps a chunk index to its half-open response-slot range, truncating the final chunk at the planned count.
    public func slots(_ job: ProductionJob, chunk: Int) -> Range<Int> {
        let start = chunk * job.configuration.chunkSize
        return start..<min(job.plannedCount, start + job.configuration.chunkSize)
    }
    /// Maps a response slot to its position in the frozen target matrix.
    public func targetIndex(_ job: ProductionJob, slot: Int) -> Int { slot % job.configuration.targets.count }
    /// Derives a stable request UUID from the frozen job revision and response slot for recovery and duplicate detection.
    public func requestID(_ job: ProductionJob, slot: Int) -> UUID { ProductionCodec.stableID("\(job.revision)/\(slot)") }
    /// Builds the request for a zero-based slot, selecting its example, target, repetition, and timeout deadline.
    /// - Throws: An invalid-slot error or a dataset read/validation error.
    public func request(_ job: ProductionJob, slot: Int, reader: ProductionDatasetReader, now: Date = Date()) throws -> ProductionRequest {
        guard (0..<job.plannedCount).contains(slot) else { throw ProductionFailure.invalid("Slot is out of range.") }
        let matrixSize = job.configuration.targets.count, repetitions = job.configuration.repetitions
        return ProductionRequest(requestID: requestID(job, slot: slot), jobID: job.id, jobRevision: job.revision,
            datasetRevision: job.datasetRevision, slot: slot, repetition: (slot / matrixSize) % repetitions + 1,
            targetIndex: targetIndex(job, slot: slot), example: try reader.example(at: slot / (matrixSize * repetitions)),
            configuration: job.configuration, deadline: now.addingTimeInterval(job.configuration.timeoutSeconds))
    }
    /// Returns whether an interrupted attempt must finish as evidence without replay because it has side effects or exhausted its attempt budget.
    func canFinalizeWithoutExecution(_ job: ProductionJob, attempt: ProductionAttempt?) -> Bool {
        guard let attempt else { return false }
        return job.configuration.replaySafety == .sideEffects || attempt.number >= job.configuration.maximumAttempts
    }
    /// Leases an unfinished chunk containing work for this worker, skipping live leases and completed prefixes.
    /// Paused or cancelled jobs yield no claim; expired elapsed budgets still permit interrupted attempts to be finalized without execution.
    /// - Returns: The leased chunk, or `nil` when no eligible chunk is available.
    /// - Throws: A budget error after recovery work is exhausted, or worker/chunk/storage errors.
    public func claim(_ job: ProductionJob, worker: ProductionWorker, now: Date = Date()) throws -> ProductionChunk? {
        try eligibleChunk(job, worker: worker, now: now, acquire: true)
    }

    /// Probe before verifying large datasets, then repeat eligibility under lock when acquiring the lease.
    func eligibleChunk(_ job: ProductionJob, worker: ProductionWorker, now: Date, acquire: Bool) throws -> ProductionChunk? {
        try Self.validateWorker(worker)
        return try transaction {
            var settings = try control(job)
            guard !settings.paused, !settings.cancelled else { return nil }
            let elapsed = settings.startedAt.map { now.timeIntervalSince($0) >= job.configuration.maximumElapsedSeconds } ?? false
            var blockedByElapsedBudget = false
            for index in claimStartIndex(job)..<chunkCount(job) {
                var value = try chunk(job, index: index)
                guard value.lease == nil || value.lease!.expiresAt <= now else { continue }
                if value.records.count == slots(job, chunk: index).count {
                    advanceClaimPrefix(job, completedIndex: index)
                    continue
                }
                let pending = slots(job, chunk: index).filter { slot in
                    job.configuration.targets[targetIndex(job, slot: slot)].matches(worker)
                    && value.records[slot] == nil
                }
                guard !pending.isEmpty else { continue }
                // Admission may be exhausted while interrupted actions still need
                // a result for review. Scan later chunks before reporting the budget.
                if elapsed && !pending.contains(where: { canFinalizeWithoutExecution(job, attempt: value.attempts[$0]) }) {
                    blockedByElapsedBudget = true
                    continue
                }

                guard acquire else { return value }
                if settings.startedAt == nil {
                    settings.startedAt = now
                    try ProductionCodec.write(settings, to: jobDirectory(job.id).appendingPathComponent("control.json"))
                }
                value.lease = ProductionLease(token: UUID(), workerID: worker.id,
                    expiresAt: now.addingTimeInterval(max(300, job.configuration.timeoutSeconds * 3)))
                try writeChunk(value, job: job, index: index); return value
            }
            if blockedByElapsedBudget {
                throw ProductionFailure.budget("Job elapsed-time budget was exhausted; evidence was retained.")
            }
            return nil
        }
    }
    /// Applies and persists a chunk mutation only while the supplied lease token is current and unexpired.
    /// A retained lease is extended; clearing it releases ownership.
    /// - Throws: `ProductionFailure.staleLease`, mutation errors, or persistence errors.
    public func updateChunk(_ job: ProductionJob, index: Int, token: UUID, now: Date = Date(),
                            update: (inout ProductionChunk) throws -> Void) throws {
        try transaction {
            var value = try chunk(job, index: index)
            guard value.lease?.token == token, let expiry = value.lease?.expiresAt, expiry > now else { throw ProductionFailure.staleLease }
            try update(&value)
            if value.lease != nil { value.lease?.expiresAt = now.addingTimeInterval(max(300, job.configuration.timeoutSeconds * 3)) }
            try writeChunk(value, job: job, index: index)
        }
    }
    /// Checks request identity, payload byte limits, and finite nonnegative latency and optional cost.
    /// - Throws: `ProductionFailure.invalid` for foreign, oversized, or invalid numeric evidence.
    public func validateResponse(_ response: ProductionResponse, requestID: UUID) throws {
        guard response.requestID == requestID, response.output.utf8.count <= ProductionStorageLimits.outputBytes,
              (response.explanation?.utf8.count ?? 0) <= ProductionStorageLimits.explanationBytes,
              (response.artifact?.count ?? 0) <= ProductionStorageLimits.artifactBytes,
              response.latencyMilliseconds.isFinite, response.latencyMilliseconds >= 0,
              response.estimatedCost == nil || (response.estimatedCost!.isFinite && response.estimatedCost! >= 0),
              response.cost == nil || (response.cost!.isFinite && response.cost! >= 0) else {
            throw ProductionFailure.invalid("Worker returned foreign, oversized or non-finite evidence.")
        }
    }
    /// Validates frozen context identity, execution/retry limits, target count, budgets, and gate thresholds.
    static func validate(_ config: ProductionJobConfiguration) throws {
        try ProductionCodec.validateDigest(config.scoringRevision)
        guard config.executionRevision == ProductionCodec.digest(config.executionContext), config.executionContext.count <= 64_000_000,
              (1...ProductionStorageLimits.chunkRecords).contains(config.chunkSize), (1...20).contains(config.repetitions), (1...5).contains(config.maximumAttempts),
              (1...32).contains(config.targets.count), config.timeoutSeconds.isFinite, (0.1...3600).contains(config.timeoutSeconds),
              config.maximumElapsedSeconds.isFinite, (1...2_592_000).contains(config.maximumElapsedSeconds),
              config.maximumCost == nil || (config.maximumCost!.isFinite && config.maximumCost! > 0
                && config.maximumCostPerAttempt != nil && config.maximumCostPerAttempt!.isFinite && config.maximumCostPerAttempt! >= 0),
              config.gate.minimumPassRate.isFinite, (0...1).contains(config.gate.minimumPassRate), config.gate.maximumErrors >= 0,
              config.gate.maximumAverageMilliseconds == nil || (config.gate.maximumAverageMilliseconds!.isFinite && config.gate.maximumAverageMilliseconds! >= 0),
              config.gate.maximumP95Milliseconds == nil || (config.gate.maximumP95Milliseconds!.isFinite && config.gate.maximumP95Milliseconds! >= 0),
              config.gate.maximumPassRateRegression.isFinite, (0...1).contains(config.gate.maximumPassRateRegression),
              config.gate.cohortMinimumPassRates.count <= 100,
              config.gate.cohortMinimumPassRates.values.allSatisfy({ $0.isFinite && (0...1).contains($0) }) else {
            throw ProductionFailure.invalid("Invalid job limits, gate policy or frozen execution context.")
        }
    }
}
