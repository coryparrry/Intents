import Foundation

/// Repeated checks must agree on the reply as well as the score. A service failure is never a miss.
public struct DebugCell: Sendable, Codable, Identifiable {
    public enum Verdict: String, Codable, Sendable {
        case pending, passed, failed, variable, error
    }

    public var id: Int
    public let input: String
    public let expected: String
    public let verification: Bool
    public internal(set) var original: [BenchTrial] = []
    public internal(set) var patched: [BenchTrial] = []

    /// Two independent generations, with failures, missing data and differing replies kept separate.
    public func verdict(_ side: BenchRecipe.Side) -> Verdict {
        let trials = side == .a ? original : patched
        if trials.contains(where: { $0.outcome == .error }) { return .error }
        guard trials.count == 2 else { return .pending }
        guard trials[0].outcome == trials[1].outcome, let a = trials[0].reply, let b = trials[1].reply,
              a.utf8.elementsEqual(b.utf8) else { return .variable }
        return trials[0].outcome == .passed ? .passed : .failed
    }
}

/// Screens are exploratory trials. They never count toward verification.
public struct PatchScreen: Sendable, Codable {
    public let patch: DebugPlan.Patch
    public internal(set) var attempts: [BenchTrial] = []
    public var passed: Bool { attempts.count == 2 && attempts.allSatisfy { $0.outcome == .passed } }
}

/// The user can inspect any observed pair of inputs which differ by one change.
public struct DebugEffect: Sendable, Encodable, Identifiable {
    public let id: Int
    public let title: String
    public let breaks: [Int]
    public let restores: [Int]
    public let comparable: Int
}

public struct DebugReport: Sendable {
    public enum Phase: String, Codable, Sendable {
        case control, exploring, shrinking, screening, replaying, verifying, finished

        public var title: String {
            switch self {
            case .control: "Checking the original"
            case .exploring: "Testing input changes"
            case .shrinking: "Shrinking the failing edit"
            case .screening: "Trying instruction changes"
            case .replaying: "Rechecking every combination"
            case .verifying: "Checking separate inputs"
            case .finished: "Complete"
            }
        }
    }

    public enum Outcome: String, Codable, Sendable {
        case incomplete, error, variable, controlFailed, noFailure, noPatch, regression, unverified, verified

        public var title: String {
            switch self {
            case .incomplete: "Checks incomplete"
            case .error: "A model request failed"
            case .variable: "Replies varied across repeats"
            case .controlFailed: "The original input already fails"
            case .noFailure: "No failure found in these edits"
            case .noPatch: "No instruction change passed screening"
            case .regression: "The proposed change missed a check"
            case .unverified: "Passed the grid only"
            case .verified: "Repair passed the grid and separate checks"
            }
        }
    }

    public let plan: DebugPlan
    public internal(set) var system: String
    public internal(set) var usesAppCode = false
    public internal(set) var phase = Phase.control
    public internal(set) var cells: [DebugCell]
    public internal(set) var screens = [PatchScreen]()
    public internal(set) var reduction: DebugReduction?
    public internal(set) var patch: DebugPlan.Patch?
    public internal(set) var activeCell = 0
    public var grid: ArraySlice<DebugCell> { cells.prefix(plan.grid.inputs.count) }
    public var verification: ArraySlice<DebugCell> {
        cells.dropFirst(plan.grid.inputs.count).prefix(plan.verification.count)
    }
    public var reduced: DebugCell? {
        cells.count > plan.grid.inputs.count + plan.verification.count ? cells.last : nil
    }
    public var witness: Int? { reduced?.id ?? smallest }
    public var requests: Int {
        let trials = cells.reduce(0) { $0 + $1.original.count + $1.patched.count }
        let additional = (reduction?.calls ?? 0) - (reduced?.original.count ?? 0)
        return trials + screens.reduce(0) { $0 + $1.attempts.count } + additional
    }

    /// Initialize even empty cells so the replay layout stays fixed as results arrive.
    public init(plan: DebugPlan) {
        self.plan = plan
        let os = ProcessInfo.processInfo.operatingSystemVersion
        #if os(iOS)
        let platform = "iOS or iPadOS"
        #elseif os(visionOS)
        let platform = "visionOS"
        #else
        let platform = "macOS"
        #endif
        system = "\(platform) \(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"
        let inputs = plan.grid.inputs.enumerated().map {
            DebugCell(id: $0, input: $1, expected: plan.expected, verification: false)
        }
        cells = inputs + plan.verification.enumerated().map {
            DebugCell(id: inputs.count + $0, input: $1.input, expected: $1.expected, verification: true)
        }
    }

    /// Fewest toggled changes among repeatable failures, then shortest changed input, then mask.
    public var smallest: Int? {
        guard cells[0].verdict(.a) == .passed else { return nil }
        return grid.filter { $0.verdict(.a) == .failed }.min {
            ($0.id.nonzeroBitCount, $0.input.utf8.count, $0.id) < ($1.id.nonzeroBitCount, $1.input.utf8.count, $1.id)
        }?.id
    }

    /// Independent interactions still matter when some other edit can fail on its own.
    public var minimalFailures: [Int] {
        grid.compactMap { cell in
            guard cell.id > 0, cell.verdict(.a) == .failed else { return nil }
            let subsets = grid.filter { $0.id != cell.id && ($0.id & cell.id) == $0.id }
            return subsets.allSatisfy { $0.verdict(.a) == .passed } ? cell.id : nil
        }
    }
    public var interaction: Bool { minimalFailures.contains { $0.nonzeroBitCount > 1 } }

    /// Record exactly which pairs flip when one edit is added, holding every other edit fixed.
    public var effects: [DebugEffect] {
        plan.grid.titles.enumerated().map { i, title in
            let bit = 1 << i
            var breaks = [Int](), restores = [Int]()
            var comparable = 0
            for cell in grid where cell.id & bit == 0 {
                let next = cell.id | bit
                switch (cell.verdict(.a), cells[next].verdict(.a)) {
                case (.passed, .failed): breaks.append(next)
                case (.failed, .passed): restores.append(next)
                case (.passed, .passed), (.failed, .failed): break
                default: continue
                }
                comparable += 1
            }
            return DebugEffect(id: bit, title: title, breaks: breaks, restores: restores, comparable: comparable)
        }
    }

    /// Only a locked change with clean repeats on the full grid and new inputs earns verification.
    public var outcome: Outcome {
        guard phase == .finished else { return .incomplete }
        if reduction?.state == .error { return .error }
        let checks = cells.flatMap { [$0.verdict(.a), $0.verdict(.b)] }
        if checks.contains(.error) || screens.contains(where: { $0.attempts.contains { $0.outcome == .error } }) { return .error }
        if checks.contains(.variable) { return .variable }
        if cells[0].verdict(.a) == .failed { return .controlFailed }
        if grid.contains(where: { $0.verdict(.a) == .pending }) { return .incomplete }
        guard smallest != nil else { return .noFailure }
        guard patch != nil else { return .noPatch }
        if checks.contains(.pending) { return .incomplete }
        if cells.contains(where: { $0.verdict(.b) != .passed }) { return .regression }
        return verification.isEmpty ? .unverified : .verified
    }

    /// Exports require an actual selected change. A rejected change is still useful for comparison.
    public func comparison() throws -> BenchRecipe {
        guard phase == .finished, let patch else { throw BenchError("No completed repair comparison is available.") }
        var recipe = try plan.regression(patch: patch, reduced: reduced?.input)
        if usesAppCode { recipe.name = BenchRecipe.appFixtureName }
        return recipe
    }

    /// Carry both the scoring rule and the repeatability requirement back into Xcode.
    public func verifiedSwiftTest() throws -> String {
        guard !usesAppCode else { throw BenchError("Use your app’s original generation code to replay these inputs.") }
        guard outcome == .verified else { throw BenchError("A verified change is required to export a passing test.") }
        return try comparison().swiftTest(.b, requireIdenticalReplies: true)
    }

    /// Export the smallest observed failure with its passing control, without unrelated rows.
    public func reproduction() throws -> BenchRecipe {
        guard let index = witness else { throw BenchError("No repeatable change from pass to fail was observed.") }
        var recipe = try plan.regression(patch: patch, reduced: reduced?.input)
        recipe.name = usesAppCode ? BenchRecipe.appFixtureName : "Input regression"
        recipe.examples = [recipe.examples[0], recipe.examples[index]]
        return recipe
    }

    /// Counts, masks, and verdicts are safe for a shared terminal log. All user text is opt-in.
    public func summary() throws -> String {
        struct Summary: Encodable {
            let version = 1
            let outcome: Outcome
            let requests: Int
            let smallest: Int?
            let interaction: Bool
            let minimalFailures: [Int]
            let changes: [DebugEffect]
            let patch: DebugPlan.Patch?
            let gridCount: Int
            let verificationCount: Int
            let usesAppCode: Bool
            let shrinkState: DebugReduction.State?
            let initialEdits: Int?
            let remainingEdits: Int?
            let reducedIndex: Int?
            let original: [DebugCell.Verdict]
            let patched: [DebugCell.Verdict]
        }
        let value = Summary(outcome: outcome, requests: requests, smallest: smallest, interaction: interaction,
                            minimalFailures: minimalFailures, changes: effects, patch: patch,
                            gridCount: grid.count, verificationCount: verification.count, usesAppCode: usesAppCode,
                            shrinkState: reduction?.state, initialEdits: reduction?.initial,
                            remainingEdits: reduction?.remaining, reducedIndex: reduced?.id,
                            original: cells.map { $0.verdict(.a) }, patched: cells.map { $0.verdict(.b) })
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }
}
