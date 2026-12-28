import Foundation

struct SwiftFinding: Identifiable, Equatable, Sendable {
    enum Kind: String, CaseIterable, Identifiable, Sendable {
        case session = "Model sessions"
        case prompt = "Prompts"
        case instructions = "Instructions"
        case schema = "Structured output"
        case tool = "Tools"
        case intent = "App Intents"
        case evaluation = "Evaluations"
        var id: Self { self }
    }

    let kind: Kind
    let symbol: String
    let file: String
    let line: Int
    let column: Int
    var id: String { "\(file):\(line):\(column):\(kind.rawValue)" }
}

/// Locates candidate call sites and declarations without loading a compiler, running build scripts or retaining prompt text.
enum SwiftDiscovery {
    private struct Token {
        let text: String
        let line: Int
        let column: Int
        var literalRange: Range<Int>?
    }

    /// Collapses comments and literals while retaining original source positions. Raw strings may use multiple hashes.
    private static func tokens(_ source: String) -> [Token] {
        let bytes = Array(source.utf8)
        var result = [Token]()
        var i = 0, line = 1, lineStart = 0
        var commentDepth = 0
        var stringEnd: [UInt8] = []
        var literalStart = 0
        /// Peeks ahead without stepping beyond the end of the file.
        func byte(_ offset: Int = 0) -> UInt8 { i + offset < bytes.count ? bytes[i + offset] : 0 }
        /// Keeps non-ASCII identifier bytes together until UTF-8 decoding.
        func identifier(_ b: UInt8) -> Bool {
            b == 95 || b >= 128 || (48...57).contains(b) || (65...90).contains(b) || (97...122).contains(b)
        }
        while i < bytes.count {
            let current = byte()
            if current == 10 { line += 1; lineStart = i + 1; i += 1; continue }
            if !stringEnd.isEmpty {
                if current == 34, bytes[i...].starts(with: stringEnd) {
                    i += stringEnd.count
                    result[result.count - 1].literalRange = literalStart..<i
                    stringEnd = []
                } else if current == 92, stringEnd.last != 35, byte(1) != 10 {
                    i += 2
                } else { i += 1 }
                continue
            }
            if current == 47, byte(1) == 42 { commentDepth += 1; i += 2; continue }
            if commentDepth > 0 {
                if current == 42, byte(1) == 47 { commentDepth -= 1; i += 2 } else { i += 1 }
                continue
            }
            if current == 47, byte(1) == 47 {
                while i < bytes.count && byte() != 10 { i += 1 }
                continue
            }
            if current <= 32 || current == 96 { i += 1; continue }
            let start = i
            while byte() == 35 { i += 1 }
            if byte() == 34 {
                let quotes = byte(1) == 34 && byte(2) == 34 ? 3 : 1
                stringEnd = Array(repeating: 34, count: quotes) + Array(repeating: 35, count: i - start)
                literalStart = start
                i += quotes
                result.append(Token(text: "…", line: line, column: start - lineStart + 1))
                continue
            }
            if i > start { continue }
            i += 1
            if identifier(current) {
                while identifier(byte()) { i += 1 }
            }
            result.append(Token(text: String(decoding: bytes[start..<i], as: UTF8.self), line: line, column: start - lineStart + 1))
        }
        return result
    }

    /// Bind a direct literal to the exact token chosen by the user. Never return just the prefix of an expression.
    static func literal(for finding: SwiftFinding, in source: String) -> SwiftPromptLiteral? {
        guard finding.kind == .prompt || finding.kind == .instructions else { return nil }
        let words = tokens(source)
        guard let index = words.firstIndex(where: {
            $0.line == finding.line && $0.column == finding.column && $0.text == finding.symbol
        }) else { return nil }
        /// Return a sentinel for incomplete or malformed source.
        func word(_ position: Int) -> String { words.indices.contains(position) ? words[position].text : "" }
        let separator = word(index + 1)
        var start = index + 2
        if separator == "(", word(start) == "to", word(start + 1) == ":" { start += 2 }
        if separator == ":", ["String", "Prompt", "Instructions"].contains(word(start)), word(start + 1) == "=" {
            start += 2
        }
        guard words.indices.contains(start), let range = words[start].literalRange,
              range.count <= 32_768 else { return nil }
        let following = word(start + 1)
        if word(start - 1) == "=" {
            if !following.isEmpty, ![";", "}"].contains(following) {
                let identifier = following.first.map { $0.isLetter || $0 == "_" } == true
                guard words[start + 1].line > words[start].line, identifier,
                      !["as", "is"].contains(following) else { return nil }
            }
        } else if separator == "{" {
            guard following == "}" else { return nil }
        } else {
            guard [",", ")"].contains(following) else { return nil }
        }
        let bytes = source.utf8
        return SwiftPromptLiteral.parse(String(decoding: bytes.dropFirst(range.lowerBound).prefix(range.count), as: UTF8.self))
    }

    private static let protocols: [String: SwiftFinding.Kind] = {
        var result: [String: SwiftFinding.Kind] = ["Tool": .tool, "Evaluation": .evaluation, "Generable": .schema]
        for name in [
            "AppIntent", "AssistantIntent", "AssistantSchemaIntent", "CancellableIntent", "ForegroundContinuableIntent",
            "DeprecatedAppIntent", "LongRunningIntent", "ProgressReportingIntent", "SetValueIntent", "SnippetIntent",
            "TargetContentProvidingIntent", "UndoableIntent", "CustomIntentMigratedAppIntent", "PredictableIntent",
            "URLRepresentableIntent", "ShowInAppSearchResultsIntent", "PlayVideoIntent", "SetFocusFilterIntent",
            "SystemIntent", "AudioPlaybackIntent", "AudioStartingIntent", "AudioRecordingIntent", "CameraCaptureIntent",
            "DeleteIntent", "LiveActivityIntent", "LiveActivityStartingIntent", "OpenIntent", "PauseWorkoutIntent",
            "PushToTalkTransmissionIntent", "ResumeWorkoutIntent", "StartDiveIntent", "StartWorkoutIntent", "ToolIntent",
            "ControlConfigurationIntent", "WidgetConfigurationIntent"
        ] { result[name] = .intent }
        return result
    }()

    /// Matches common Swift spellings, including qualified protocols, attributes and multiline declarations.
    static func findings(in source: String, file: String) -> [SwiftFinding] {
        let words = tokens(source)
        var matches = [SwiftFinding]()
        /// An absent neighbour cannot match a Swift token.
        func word(_ i: Int) -> String { words.indices.contains(i) ? words[i].text : "" }
        for (i, token) in words.enumerated() {
            if matches.count >= 2001 || Task.isCancelled { break }
            /// Keep only the symbol and original position, never the source line.
            func add(_ kind: SwiftFinding.Kind, _ name: String) {
                matches.append(.init(kind: kind, symbol: name, file: file, line: token.line, column: token.column))
            }
            let name = token.text
            let call = ["(", "{"].contains(word(i + 1))
            if name == "LanguageModelSession" && call { add(.session, name) }
            if name == "Instructions" && call || name == "instructions" && ["=", ":"].contains(word(i + 1)) {
                add(.instructions, name)
            }
            if (name == "Prompt" && call) || (["respond", "streamResponse"].contains(name) && word(i - 1) == "." && call)
                || (name == "prompt" && ["=", ":"].contains(word(i + 1))) { add(.prompt, name) }
            if name == "evaluates", word(i - 1) == ".", call { add(.evaluation, ".evaluates") }
            guard ["struct", "class", "enum", "actor", "extension"].contains(name) else { continue }
            let symbol = word(i + 1)
            guard !symbol.isEmpty else { continue }
            var kinds = Set<SwiftFinding.Kind>()
            var j = i - 1
            while j >= max(0, i - 64), !["{", "}", ";", "struct", "class", "enum", "actor", "extension"].contains(word(j)) {
                if word(j - 1) == "@" || word(j - 1) == "." && word(j - 3) == "@" {
                    if word(j) == "Generable" { kinds.insert(.schema) }
                    if word(j) == "AppIntent" { kinds.insert(.intent) }
                }
                j -= 1
            }
            var inherits = false, depth = 0
            for k in (i + 2)..<max(i + 2, min(i + 66, words.count)) {
                if ["{", "}", "where", ";"].contains(word(k)) { break }
                if word(k) == "<" { depth += 1; continue }
                if word(k) == ">" { depth = max(0, depth - 1); continue }
                guard depth == 0 else { continue }
                if word(k) == ":" { inherits = true }
                if inherits, let kind = protocols[word(k)] { kinds.insert(kind) }
            }
            for kind in SwiftFinding.Kind.allCases where kinds.contains(kind) { add(kind, symbol) }
        }
        return matches
    }
}
