import Foundation

/// A search result describes which changes survived. It never claims global character minimality.
public struct DebugReduction: Codable, Sendable {
    public static let requestLimit = 40

    public enum State: String, Codable, Sendable {
        case searching, stopped, checked, budget, restricted, error

        public var explanation: String {
            switch self {
            case .searching: "Looking for a smaller edit with the same wrong reply."
            case .stopped: "Search stopped. Only completed reductions are shown."
            case .checked: "No single remaining edit could be removed while keeping the same miss twice."
            case .budget: "Request limit reached. A still smaller edit may exist."
            case .restricted: "Some inputs were skipped to keep verification separate or stay within the recipe limits."
            case .error: "A model error stopped the search. The best confirmed edit is shown."
            }
        }
    }

    public struct Step: Codable, Sendable {
        public let input: String
        public let remaining: Int
        public let attempts: [BenchTrial]
    }

    public let initial: Int
    public let grouped: Bool
    public internal(set) var state = State.searching
    public internal(set) var calls = 0
    public internal(set) var steps = [Step]()
    public internal(set) var spans = [InputGrid.Span]()
    public var remaining: Int { steps.last?.remaining ?? initial }

    /// Show a short, literal toggle for visible single-character edits. Never include this in count-only logs.
    public var toggleTitle: String {
        guard !grouped, remaining == 1, let span = spans.first(where: { $0.bit != 0 }) else {
            return "Reduced edit"
        }
        if span.before.isEmpty, let added = span.after.first, added.isLetter || added.isNumber {
            return "Add “\(added)”"
        }
        if span.after.isEmpty, let removed = span.before.first, removed.isLetter || removed.isNumber {
            return "Remove “\(removed)”"
        }
        return "One-character edit"
    }
}

/// Delta debugging over changed spans only. Unchanged words and punctuation are immutable.
/// A probe reverts a contiguous group of active edits toward the original, never deleting unrelated text.
struct EditReducer {
    struct Probe {
        let input: String
        let edits: IndexSet
    }

    private struct Piece {
        let before: String
        let after: String
        let index: Int?
    }

    private let pieces: [Piece]
    private(set) var active: IndexSet
    private var partitions = 2
    private var cursor = 0
    private var visited = Set<IndexSet>()
    let grouped: Bool

    /// Preserve the exact remaining changes so the inspector can distinguish edits inside a word.
    var spans: [InputGrid.Span] {
        var result = [InputGrid.Span]()
        var unchanged = ""
        for piece in pieces {
            if let id = piece.index, active.contains(id) {
                if !unchanged.isEmpty {
                    result.append(.init(before: unchanged, after: unchanged, bit: 0))
                    unchanged = ""
                }
                result.append(.init(before: piece.before, after: piece.after, bit: 1))
            } else {
                unchanged += piece.before
            }
        }
        if !unchanged.isEmpty { result.append(.init(before: unchanged, after: unchanged, bit: 0)) }
        return result
    }

    /// Split an active substitution into reversible character pairs. Coarsen very long spans for bounded work.
    init(grid: InputGrid, mask: Int) {
        let spans = grid.spans.flatMap { span -> [InputGrid.Span] in
            if span.bit & mask == 0 { return [.init(before: span.before, after: span.before, bit: 0)] }
            if span.before.isEmpty || span.after.isEmpty { return [span] }
            return InputGrid.diff(span.before, span.after, characters: true)
        }
        let count = spans.reduce(0) { sum, span in
            sum + (span.bit == 0 ? 0 : max(span.before.count, span.after.count))
        }
        let strideSize = max(1, (count + 255) / 256)
        grouped = strideSize > 1
        var output = [Piece]()
        var index = 0
        for span in spans {
            guard span.bit != 0 else {
                output.append(Piece(before: span.before, after: span.before, index: nil))
                continue
            }
            let left = Array(span.before), right = Array(span.after)
            for start in stride(from: 0, to: max(left.count, right.count), by: strideSize) {
                let original = String(left.dropFirst(start).prefix(strideSize))
                let changed = String(right.dropFirst(start).prefix(strideSize))
                if original.utf8.elementsEqual(changed.utf8) {
                    output.append(Piece(before: original, after: original, index: nil))
                } else {
                    output.append(Piece(before: original, after: changed, index: index))
                    index += 1
                }
            }
        }
        active = IndexSet(integersIn: 0..<index)
        pieces = output
    }

    /// Try large removals first, then subdivide down to one change. The control has already passed.
    mutating func next() -> Probe? {
        while active.count > 1 {
            partitions = min(partitions, active.count)
            if cursor == partitions {
                guard partitions < active.count else { return nil }
                partitions = min(active.count, partitions * 2)
                cursor = 0
            }
            let start = (cursor * active.count) / partitions
            cursor += 1
            let end = (cursor * active.count) / partitions
            let subset = active.subtracting(IndexSet(active.dropFirst(start).prefix(end - start)))
            guard visited.insert(subset).inserted else { continue }
            let input = pieces.map { piece in
                if let bit = piece.index, subset.contains(bit) { return piece.after }
                return piece.before
            }.joined()
            return Probe(input: input, edits: subset)
        }
        return nil
    }

    /// Restart on the smaller failing edit, preserving the search history across partitions.
    mutating func accept(_ probe: Probe) {
        active = probe.edits
        partitions = max(2, partitions - 1)
        cursor = 0
    }
}
