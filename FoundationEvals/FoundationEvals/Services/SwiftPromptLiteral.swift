import Foundation

/// A deliberately small subset of Swift string literals. Values are provided by the developer, never evaluated.
struct SwiftPromptLiteral: Equatable, Sendable {
    private enum Part: Equatable, Sendable { case text(String), field(String) }
    private var parts: [Part] = []
    private(set) var fields: [String] = []

    /// Substitution walks the original parts once, including repeated keys. Inserted text is always data.
    func render(_ values: [String: String]) -> String {
        parts.map { part in
            switch part {
            case .text(let text): text
            case .field(let name): values[name].flatMap { $0.isEmpty ? nil : $0 } ?? "‹\(name)›"
            }
        }.joined()
    }

    /// Parse one complete literal, including its delimiters. Unsupported syntax falls back to manual input.
    static func parse(_ source: String) -> Self? {
        guard source.utf8.count <= 32_768 else { return nil }
        let hashes = String(source.prefix { $0 == "#" })
        let remainder = source.dropFirst(hashes.count)
        guard hashes.count <= 16, remainder.hasPrefix("\"") else { return nil }
        let multiline = remainder.hasPrefix("\"\"\"")
        let quotes = multiline ? "\"\"\"" : "\""
        let delimiter = quotes + hashes
        guard remainder.hasSuffix(delimiter), remainder.count >= quotes.count + delimiter.count else { return nil }
        var body = String(remainder.dropFirst(quotes.count).dropLast(delimiter.count))
        if multiline {
            guard let normalized = unindent(body) else { return nil }
            body = normalized
        } else if body.contains(where: \.isNewline) { return nil }
        return decode(body, hashes: hashes, delimiter: delimiter)
    }

    /// Swift strips indentation matching the closing delimiter and omits the outer line breaks.
    private static func unindent(_ body: String) -> String? {
        let lines = body.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        guard lines.count >= 2, lines.first == "", let indent = lines.last,
              indent.allSatisfy({ $0 == " " || $0 == "\t" }) else { return nil }
        var output: [String] = []
        for line in lines.dropFirst().dropLast() {
            guard line.isEmpty || line.hasPrefix(indent) else { return nil }
            output.append(String(line.dropFirst(indent.count)))
        }
        return output.joined(separator: "\n")
    }

    /// Recognize escapes only with the literal's matching number of hashes.
    private static func decode(_ body: String, hashes: String, delimiter: String) -> Self? {
        let escape = "\\" + hashes
        var rest = body[...]
        var text = ""
        var result = Self()
        while !rest.isEmpty {
            guard !rest.hasPrefix(delimiter) else { return nil }
            guard rest.hasPrefix(escape) else { text.append(rest.removeFirst()); continue }
            rest.removeFirst(escape.count)
            guard let next = rest.popFirst() else { return nil }
            switch next {
            case "n": text += "\n"
            case "r": text += "\r"
            case "t": text += "\t"
            case "0": text += "\0"
            case "\"", "'", "\\": text.append(next)
            case "u":
                guard rest.popFirst() == "{", let end = rest.firstIndex(of: "}") else { return nil }
                let digits = rest[..<end]
                guard (1...8).contains(digits.count), digits.allSatisfy(\.isHexDigit),
                      let code = UInt32(digits, radix: 16), let scalar = Unicode.Scalar(code) else { return nil }
                text.unicodeScalars.append(scalar)
                rest = rest[rest.index(after: end)...]
            case "(":
                guard let end = rest.firstIndex(of: ")") else { return nil }
                let name = rest[..<end].trimmingCharacters(in: .whitespaces)
                guard name.utf8.count <= 100, name.wholeMatch(of: /[A-Za-z_][A-Za-z0-9_]*(\.[A-Za-z_][A-Za-z0-9_]*)*/) != nil,
                      result.parts.count < 64 else { return nil }
                if !result.fields.contains(name) { result.fields.append(name) }
                guard result.fields.count <= 8 else { return nil }
                result.parts.append(.text(text))
                result.parts.append(.field(name))
                text = ""
                rest = rest[rest.index(after: end)...]
            default: return nil
            }
        }
        result.parts.append(.text(text))
        return result
    }
}
