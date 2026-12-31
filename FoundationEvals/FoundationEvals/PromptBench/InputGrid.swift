import Foundation

/// An immutable set of related inputs. Bit i always toggles change i, including in exported replays.
public struct InputGrid: Sendable {
    public enum Source: Equatable, Sendable {
        case email
        case formatting
        case difference(String)
    }

    /// One unchanged span or one independently reversible edit.
    public struct Span: Equatable, Codable, Sendable {
        public let before: String
        public let after: String
        public let bit: Int

        /// Select a version of this span without reapplying a replacement to another edit.
        public func text(_ mask: Int) -> String { mask & bit == 0 ? before : after }
    }

    public let titles: [String]
    public let spans: [Span]
    public let inputs: [String]
    public let source: Source

    /// Generate at most sixteen combinations. Reject ambiguous grids before spending model calls.
    public init(input: String, source: Source) throws {
        guard input.utf8.count <= 8192, !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw BenchError("Provide a nonempty starting input of at most 8 KiB.")
        }
        self.source = source
        let original = Span(before: input, after: input, bit: 0)
        switch source {
        case .email:
            titles = ["Old subject", "Signature", "Quoted reply"]
            spans = [
                Span(before: "", after: "Subject: Re: Refund for $97.50\n\n", bit: 1),
                original,
                Span(before: "", after: "\n\nThanks,\nLee\nSpend $50 for free shipping", bit: 2),
                Span(before: "", after: "\n\n> On Tuesday, Priya wrote:\n> Please refund the $84.95 from the previous invoice.", bit: 4)
            ]
        case .formatting:
            titles = ["Label", "Quotation marks", "Line breaks"]
            spans = [
                Span(before: "", after: "Input: ", bit: 1),
                Span(before: "", after: "“", bit: 2),
                Span(before: "", after: "\n\n", bit: 4),
                original,
                Span(before: "", after: "\n", bit: 4),
                Span(before: "", after: "”", bit: 2)
            ]
        case .difference(let other):
            guard other.utf8.count <= 8192, !other.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw BenchError("Paste a second input of at most 8 KiB with the same expected answer.")
            }
            guard !input.utf8.elementsEqual(other.utf8) else { throw BenchError("Change the second input to isolate an edit.") }
            spans = Self.diff(input, other)
            titles = spans.filter { $0.bit != 0 }.enumerated().map { index, span in
                let action = span.before.isEmpty ? "Insertion" : span.after.isEmpty ? "Deletion" : "Replacement"
                return "\(action) \(index + 1)"
            }
        }
        let pieces = spans
        inputs = (0..<(1 << titles.count)).map { mask in pieces.map { $0.text(mask) }.joined() }
        guard Set(inputs.map { Data($0.utf8) }).count == inputs.count,
              inputs.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.utf8.count <= 8192 })
        else { throw BenchError("Some combinations repeat, are empty or exceed 8 KiB. Try a smaller, distinct edit.") }
    }

    /// Stable, human-readable edit names in ascending bit order.
    public func label(_ mask: Int) -> String {
        if mask == 0 { return "Original" }
        return titles.indices.compactMap { mask & (1 << $0) == 0 ? nil : titles[$0] }.joined(separator: " + ")
    }

    private struct Edit {
        var before: Range<Int>
        var after: Range<Int>
    }

    /// Use byte equality to keep canonically equivalent Unicode text untouched in both endpoints.
    private static func tokens(_ text: String) -> [Data] {
        var result = [Data]()
        var previous: Int?
        for character in text {
            let kind = character.isWhitespace ? 0 : character.isLetter || character.isNumber ? 1 : 2
            if previous != kind || kind == 2 { result.append(Data()) }
            result[result.count - 1].append(contentsOf: String(character).utf8)
            previous = kind
        }
        return result
    }

    /// Bound CollectionDifference for long documents while retaining common text at both ends.
    private static func editRanges(_ left: [Data], _ right: [Data]) -> [Edit] {
        if max(left.count, right.count) > 512 {
            let prefix = zip(left, right).prefix { $0 == $1 }.count
            let suffix = zip(left.dropFirst(prefix).reversed(), right.dropFirst(prefix).reversed())
                .prefix { $0 == $1 }.count
            return [Edit(before: prefix..<(left.count - suffix), after: prefix..<(right.count - suffix))]
        }
        let difference = right.difference(from: left)
        var removed = Set<Int>()
        var inserted = Set<Int>()
        for change in difference {
            switch change {
            case .remove(let i, _, _): removed.insert(i)
            case .insert(let j, _, _): inserted.insert(j)
            }
        }
        var edits = [Edit]()
        var i = 0, j = 0
        while i < left.count || j < right.count {
            if !removed.contains(i), !inserted.contains(j) { i += 1; j += 1; continue }
            let startI = i, startJ = j
            while removed.contains(i) { i += 1 }
            while inserted.contains(j) { j += 1 }
            edits.append(Edit(before: startI..<i, after: startJ..<j))
        }
        return edits
    }

    /// Coalesce words into at most four toggles for a grid. Align characters afresh when shrinking one toggle.
    static func diff(_ original: String, _ replacement: String, characters: Bool = false) -> [Span] {
        let left = characters ? original.map { Data(String($0).utf8) } : tokens(original)
        let right = characters ? replacement.map { Data(String($0).utf8) } : tokens(replacement)
        var edits = editRanges(left, right)
        while !characters && edits.count > 4 {
            var best = 0
            var gap = Int.max
            for k in 1..<edits.count {
                let distance = edits[k].before.lowerBound - edits[k - 1].before.upperBound
                if distance < gap { best = k - 1; gap = distance }
            }
            let next = edits.remove(at: best + 1)
            edits[best].before = edits[best].before.lowerBound..<next.before.upperBound
            edits[best].after = edits[best].after.lowerBound..<next.after.upperBound
        }
        var spans = [Span]()
        var cursor = 0
        for (index, edit) in edits.enumerated() {
            if cursor < edit.before.lowerBound {
                let common = String(decoding: left[cursor..<edit.before.lowerBound].joined(), as: UTF8.self)
                spans.append(Span(before: common, after: common, bit: 0))
            }
            spans.append(Span(before: String(decoding: left[edit.before].joined(), as: UTF8.self),
                              after: String(decoding: right[edit.after].joined(), as: UTF8.self), bit: characters ? 1 : 1 << index))
            cursor = edit.before.upperBound
        }
        if cursor < left.count {
            let tail = String(decoding: left[cursor...].joined(), as: UTF8.self)
            spans.append(Span(before: tail, after: tail, bit: 0))
        }
        return spans
    }
}
