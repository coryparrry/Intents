import CryptoKit
import Foundation

extension DebugReport {
    /// The interactive offline replay is a deliberately full-text export, never the default CLI output.
    public func replayHTML() throws -> String {
        guard phase == .finished else { throw BenchError("Finish the run before exporting a replay.") }
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        guard let url = bundle.url(forResource: "debugger-replay", withExtension: "html") else {
            throw BenchError("This build is missing the offline replay template.")
        }
        let template = try String(contentsOf: url, encoding: .utf8)
        guard let start = template.range(of: "<script>")?.upperBound,
              let end = template.range(of: "</script>", options: .backwards)?.lowerBound, start < end else {
            throw BenchError("The replay script is unavailable.")
        }
        let script = template[start..<end].replacingOccurrences(of: "\r\n", with: "\n")
        let hash = Data(SHA256.hash(data: Data(script.utf8))).base64EncodedString()
        return try template.replacingOccurrences(of: "{{SCRIPT_HASH}}", with: hash)
            .replacingOccurrences(of: "{{CAPTURE}}", with: replayData().base64EncodedString())
    }

    /// Keep data separate from markup. The browser decodes this as UTF-8 and renders it as text nodes.
    func replayData() throws -> Data {
        struct Mac: Encodable {
            let id: String
            let swift: String
            let reference: [MacCheck.Verdict]
        }
        struct Capture: Encodable {
            let version = 1
            let name: String
            let os: String
            let usesAppCode: Bool
            let instructions: String
            let prompt: String
            let check: BenchRecipe.Check
            let temperature: Double?
            let maxTokens: Int
            let outcome: Outcome
            let headline: String
            let requests: Int
            let smallest: Int?
            let reduction: DebugReduction?
            let editTitle: String?
            let reducedIndex: Int?
            let interaction: Bool
            let minimalFailures: [Int]
            let effects: [DebugEffect]
            let spans: [InputGrid.Span]
            let cells: [DebugCell]
            let original: [DebugCell.Verdict]
            let patched: [DebugCell.Verdict]
            let instruction: String?
            let screens: [PatchScreen]
            let candidates: [String]
            let repro: String?
            let recipe: String?
            let swift: String?
            let mac: Mac?
        }
        let example = smallest == nil ? nil : String(decoding: try reproduction().json(), as: UTF8.self)
        let comparison = patch == nil ? nil : try comparison()
        let settings = plan.recipe
        let check = !usesAppCode && smallest != nil ? try MacCheck(self) : nil
        let visible = cells.filter { !$0.verification || !$0.original.isEmpty || !$0.patched.isEmpty }
        let capture = Capture(
            name: settings.name, os: system, usesAppCode: usesAppCode,
            instructions: plan.original.instructions, prompt: plan.original.prompt, check: settings.check,
            temperature: settings.temperature, maxTokens: settings.maxTokens,
            outcome: outcome, headline: outcome.title, requests: requests, smallest: smallest,
            reduction: reduction, editTitle: reduction?.toggleTitle, reducedIndex: reduced == nil ? nil : visible.count - 1,
            interaction: interaction, minimalFailures: minimalFailures, effects: effects, spans: plan.grid.spans,
            cells: visible, original: visible.map { $0.verdict(.a) }, patched: visible.map { $0.verdict(.b) },
            instruction: patch?.instruction, screens: screens, candidates: screens.map { $0.patch.instruction },
            repro: example, recipe: try comparison.map { String(decoding: try $0.json(), as: UTF8.self) },
            swift: outcome == .verified && !usesAppCode ? try verifiedSwiftTest() : nil,
            mac: check.map { Mac(id: $0.id, swift: $0.swift, reference: $0.reference) }
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(capture)
    }
}
