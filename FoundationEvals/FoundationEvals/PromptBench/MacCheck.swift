import CryptoKit
import Foundation

/// One fixed pair, independent of the order in which a new debugger search would find failures.
public struct MacCheck: Sendable, Identifiable {
    public enum Verdict: String, Codable, Sendable {
        case passed, sameMiss, failed, variable, error

        public var title: String {
            switch self {
            case .passed: "Pass"
            case .sameMiss: "Same miss"
            case .failed: "Miss"
            case .variable: "Varies"
            case .error: "Error"
            }
        }
    }

    /// Results carry no prompt, reply, device name, timestamp or error details. The digest links runs of this pair.
    public struct Result: Codable, Equatable, Sendable {
        public let version: Int
        public let experiment: String
        public let macOS: [Int]
        public let verdicts: [Verdict]
        public var system: String { "macOS " + macOS.map(String.init).joined(separator: ".") }
        public var reproduced: Bool { verdicts.prefix(2).elementsEqual([.passed, .sameMiss]) }

        /// Produce the same small, text-free record as the standalone Swift program.
        public func json() throws -> Data {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            return try encoder.encode(self)
        }
    }

    public let id: String
    public let referenceSystem: String
    public let reference: [Verdict]
    let recipe: BenchRecipe
    let wrongDigest: String
    public var requests: Int { reference.count * 2 }
    public var hasChange: Bool { reference.count == 4 }
    public static let maximumBytes = 4_096

    /// Accept only a completed on-device observation with a passing control and a stable miss.
    public init(_ report: DebugReport) throws {
        guard report.phase == .finished, !report.usesAppCode, let index = report.witness,
              report.cells[0].verdict(.a) == .passed, report.cells[index].verdict(.a) == .failed,
              let wrong = report.cells[index].original.first?.reply else {
            throw BenchError("A repeatable on-device miss is required to compare Macs.")
        }
        let pair = try report.reproduction()
        recipe = pair
        referenceSystem = report.system
        wrongDigest = Self.digest(Data(wrong.utf8))
        var verdicts = [Verdict.passed, .sameMiss]
        if report.patch != nil {
            for cell in [report.cells[0], report.cells[index]] {
                guard cell.verdict(.b) != .pending else { throw BenchError("Finish checking the change first.") }
                verdicts.append(Self.classify(cell.verdict(.b)))
            }
        }
        reference = verdicts
        let instructions = [pair.a.instructions, pair.b.instructions].prefix(verdicts.count / 2)
        let fields = ["Intents Mac check v1", pair.check.rawValue, String(pair.maxTokens),
                      pair.temperature.map { String($0.bitPattern) } ?? "nil", wrongDigest, pair.examples[0].expected]
            + pair.examples.map { pair.a.render($0.input) } + instructions
        let identity = fields.map { "\($0.utf8.count):\($0)" }.joined()
        id = Self.digest(Data(identity.utf8))
    }

    /// The digest distinguishes equal-looking inputs with different UTF-8 representations.
    static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// A pending observation has no usable result.
    private static func classify(_ value: DebugCell.Verdict) -> Verdict {
        switch value {
        case .passed: .passed
        case .failed: .failed
        case .variable: .variable
        case .pending, .error: .error
        }
    }

    /// Compare the recorded miss byte for byte only on the changed input with the original instructions.
    func classify(_ replies: [String?], column: Int) -> Verdict {
        guard replies.count == 2, let first = replies[0], let second = replies[1] else { return .error }
        guard first.utf8.elementsEqual(second.utf8) else { return .variable }
        if recipe.check.score(first, expected: recipe.examples[0].expected) == .passed { return .passed }
        return column == 1 && Self.digest(Data(first.utf8)) == wrongDigest ? .sameMiss : .failed
    }

    #if os(macOS)
    /// Fresh sessions, two sweeps in reverse order. No prompts are selected or tuned by this operation.
    func run(generate: BenchRunner.Generate? = nil,
             progress: @Sendable (Int) async -> Void = { _ in }) async throws -> Result {
        if generate == nil, let reason = BenchRunner.unavailableReason { throw BenchError(reason) }
        let respond = generate ?? BenchRunner.generate
        let columns = Array(reference.indices)
        var replies = [[String?]](repeating: [], count: columns.count)
        for (i, column) in (columns + columns.reversed()).enumerated() {
            try Task.checkCancellation()
            let side: BenchRecipe.Side = column < 2 ? .a : .b
            do {
                let answer = try await respond(recipe.variant(side), recipe.examples[column % 2].input, recipe)
                replies[column].append(answer)
            } catch is CancellationError { throw CancellationError() }
            catch { replies[column].append(nil) }
            try Task.checkCancellation()
            await progress(i + 1)
        }
        try Task.checkCancellation()
        let os = ProcessInfo.processInfo.operatingSystemVersion
        return Result(version: 1, experiment: id, macOS: [os.majorVersion, os.minorVersion, os.patchVersion],
                      verdicts: columns.map { classify(replies[$0], column: $0) })
    }
    #endif

    /// Refuse incomplete files, outcomes from a different check and unsupported versions.
    public func decode(_ data: Data) throws -> Result {
        guard data.count <= Self.maximumBytes,
              let value = try? JSONDecoder().decode(Result.self, from: data),
              value.version == 1, value.macOS.count == 3, value.macOS[0] >= 26,
              value.macOS.allSatisfy({ (0...999).contains($0) }),
              value.verdicts.count == reference.count,
              !value.verdicts.enumerated().contains(where: { $0.offset != 1 && $0.element == .sameMiss })
        else { throw BenchError("Choose a result JSON file from the exported Mac check.") }
        guard value.experiment == id else {
            throw BenchError("This result belongs to a different input, reply or prompt.")
        }
        return value
    }

    /// Read data only. The app never accepts executable Swift source as a result.
    public func read(_ url: URL) throws -> Result {
        guard url.isFileURL, try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw BenchError("Choose a local JSON file.")
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        return try decode(handle.read(upToCount: Self.maximumBytes + 1) ?? Data())
    }
}
