import Foundation
import Testing
@testable import FoundationEvals

struct SwiftPromptTests {
    /// Scan real Swift source and preview both kinds of finding with each keep-or-clear choice.
    @MainActor @Test(arguments: [false, true])
    func discoveryHandoff(keeping: Bool) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let code = #"""
        let session = LanguageModelSession(instructions: "Be brief")
        session.respond(to: "Hello \(user.name)")
        """#
        try Data(code.utf8).write(to: folder.appending(path: "Greeting.swift"))
        let inventory = try ProjectScanner.scan(folder)
        var current = PlaygroundDraft()
        current.primary = .cloud
        current.prompt = "Old prompt"
        current.instructions = "Old instructions"
        for kind in [SwiftFinding.Kind.prompt, .instructions] {
            let visible = inventory.filtered(kind: kind, search: "Greeting.swift")
            #expect(visible.count == 1)
            let finding = try #require(visible.first)
            let literal = try #require(try ProjectScanner.preview(finding, in: inventory))
            let draft = DiscoveredPromptSheet.draft(isPrompt: kind == .prompt,
                                                    text: literal.render(["user.name": "Rae"]),
                                                    keeping: keeping, from: current)
            #expect(draft.prompt == (kind == .prompt ? "Hello Rae" : (keeping ? "Old prompt" : "")))
            #expect(draft.instructions == (kind == .instructions ? "Be brief" : (keeping ? "Old instructions" : "")))
            #expect(draft.primary == .general && draft.turns.isEmpty && !draft.compare)
        }
    }

    /// Resolve exactly the chosen argument, including two calls on the same line and Swift comments.
    @Test func exactSite() throws {
        let code = #"""
        let session = LanguageModelSession(instructions: "Be brief")
        let café = "☕️"; session.respond(to: "Hi \(user.name)!"); session.streamResponse(to: /* A */ "New\nline", options: opts)
        let prompt: String = "Last prompt"
        """#
        let findings = SwiftDiscovery.findings(in: code, file: "Example.swift")
        let matches = findings.filter { $0.kind == .prompt || $0.kind == .instructions }
        let literals = try matches.map { item in try #require(SwiftDiscovery.literal(for: item, in: code)) }
        #expect(literals.map { $0.render(["user.name": "Taylor"]) } == ["Be brief", "Hi Taylor!", "New\nline", "Last prompt"])
        #expect(literals[1].fields == ["user.name"])
        #expect(literals[1].render([:]) == "Hi ‹user.name›!")
    }

    /// Support common Prompt builders, multiline indentation, Unicode scalars, raw escapes and repeated slots.
    @Test func builders() throws {
        let source = ##"""
        Prompt {
            """
            Summarize:
              \(message)
            Cite \(message)
            """
        }
        Instructions(#"Keep \n but insert \#(value)"#)
        Prompt("Quote \"Hello\" \u{1F642} \\")
        """##
        let matches = SwiftDiscovery.findings(in: source, file: "Example.swift")
        let literals = try matches.map { item in try #require(SwiftDiscovery.literal(for: item, in: source)) }
        try #require(literals.count == 3)
        #expect(literals[0].fields == ["message"])
        #expect(literals[0].render(["message": #"\(value)"#]) == "Summarize:\n  \\(value)\nCite \\(value)")
        #expect(literals[1].render(["value": "name"]) == "Keep \\n but insert name")
        #expect(literals[2].render([:]) == "Quote \"Hello\" 🙂 \\")
    }

    /// A new statement can begin with an ordinary function or variable name.
    @Test(arguments: ["print(prompt)", "session.prewarm()", "consume(value: prompt)"])
    func nextStatement(_ statement: String) throws {
        let source = "let prompt = \"Selected text\"\n\(statement)"
        let item = try #require(SwiftDiscovery.findings(in: source, file: "A.swift").first)
        #expect(SwiftDiscovery.literal(for: item, in: source)?.render([:]) == "Selected text")
    }

    /// Unsupported expressions and incomplete strings must never be partially copied.
    @Test(arguments: [
        #"session.respond(to: "first" + suffix)"#, #"session.respond(to: variable)"#,
        #"session.respond(to: "Hello \(user.displayName())")"#, #"Prompt("abc".uppercased())"#,
        #"let prompt = "one" + "two""#, #"let prompt = "unfinished"#,
        #"Prompt { "one"; "two" }"#, #"let instructions = "wrong \u{FFFFFFFF}""#,
        "let prompt = \"one\"\n + more", "let prompt = \"one\"\n.uppercased()"
    ])
    func expressionFallback(_ source: String) throws {
        let item = try #require(SwiftDiscovery.findings(in: source, file: "Example.swift").first)
        #expect(SwiftDiscovery.literal(for: item, in: source) == nil)
    }

    /// Scan results keep file digests, never prompt text. Re-read only the selected file and reject stale locations.
    @Test func staleFiles() throws {
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appending(path: UUID().uuidString)
        try manager.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: folder) }
        let file = folder.appending(path: "Prompt.swift")
        let source = Data(#"session.respond(to: "Private phrase")"#.utf8)
        try source.write(to: file)
        let report = try ProjectScanner.scan(folder)
        let finding = try #require(report.findings.first)
        #expect(!String(reflecting: report).contains("Private phrase"))
        #expect(try ProjectScanner.preview(finding, in: report)?.render([:]) == "Private phrase")
        try Data(#"session.respond(to: "Other phrase")"#.utf8).write(to: file)
        #expect(throws: (any Error).self) { try ProjectScanner.preview(finding, in: report) }
        try manager.removeItem(at: file)
        let target = folder.appending(path: "Other.swift")
        try source.write(to: target)
        try manager.createSymbolicLink(at: file, withDestinationURL: target)
        #expect(throws: (any Error).self) { try ProjectScanner.preview(finding, in: report) }
    }
}
