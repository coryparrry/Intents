import Foundation

extension MacCheck {
    /// Generate a reviewable Swift script with just the two rendered inputs, settings and scoring rule.
    /// Escape every user-provided literal, including interpolation, line separators and directional controls.
    public var swift: String {
        let literal = BenchRecipe.literal
        let prompts = recipe.examples.map { literal(recipe.a.render($0.input)) }.joined(separator: ",\n    ")
        let instructions = [recipe.a.instructions, recipe.b.instructions].prefix(hasChange ? 2 : 1)
            .map(literal).joined(separator: ",\n    ")
        return #"""
        // Intents · Check two inputs on this Mac. Review this file before running it.
        // Run in Terminal with Swift 6.2+ on macOS 26+ and Apple Intelligence enabled.
        // swift Check.swift > result.json
        // This script contains prompt data. Only the OS, experiment ID and verdicts go into the result.
        import CryptoKit
        import Foundation
        import FoundationModels

        let prompts = [
            \#(prompts)
        ]
        let instructions = [
            \#(instructions)
        ]
        let expected = \#(literal(recipe.examples[0].expected))
        let recordedMiss = "\#(wrongDigest)"
        let rule = "\#(recipe.check.rawValue)"
        let temperature: Double? = \#(recipe.temperature.map { String($0) } ?? "nil")
        let maximumResponseTokens = \#(recipe.maxTokens)

        /// Keep the machine-readable result separate from progress and errors.
        func log(_ text: String) {
            FileHandle.standardError.write(Data((text + "\n").utf8))
        }

        /// Require two identical replies. Check the exact failure only for the original edited prompt.
        func verdict(_ replies: [String?], column: Int) -> String {
            guard replies.count == 2, let first = replies[0], let second = replies[1] else { return "error" }
            guard first.utf8.elementsEqual(second.utf8) else { return "variable" }
            let passes = rule == "exact"
                ? first.trimmingCharacters(in: .whitespacesAndNewlines) == expected.trimmingCharacters(in: .whitespacesAndNewlines)
                : first.range(of: expected, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            if passes { return "passed" }
            let digest = SHA256.hash(data: Data(first.utf8)).map { String(format: "%02x", $0) }.joined()
            return column == 1 && digest == recordedMiss ? "sameMiss" : "failed"
        }

        // Prevent accidentally mixing results after an edit to this file. This does not authenticate the sender.
        let fields = ["Intents Mac check v1", rule, String(maximumResponseTokens),
                      temperature.map { String($0.bitPattern) } ?? "nil", recordedMiss, expected] + prompts + instructions
        let identity = fields.map { "\($0.utf8.count):\($0)" }.joined()
        let experiment = SHA256.hash(data: Data(identity.utf8)).map { String(format: "%02x", $0) }.joined()
        guard experiment == "\#(id)" else {
            log("This check has been edited. Export a new check from the matching investigation.")
            exit(2)
        }
        if CommandLine.arguments.dropFirst() == ["--verify"] {
            log("The inputs and settings match the exported check. No requests made.")
            exit(0)
        }
        guard CommandLine.arguments.count == 1 else {
            log("Use swift Check.swift [--verify]")
            exit(2)
        }
        guard #available(macOS 26, *), SystemLanguageModel.default.isAvailable else {
            log("The on-device system model is unavailable. Check macOS and Apple Intelligence settings.")
            exit(2)
        }
        let options = GenerationOptions(temperature: temperature, maximumResponseTokens: maximumResponseTokens)
        let columns = Array(0..<(instructions.count * 2))
        var replies = [[String?]](repeating: [], count: columns.count)
        log("Checking two inputs with \(columns.count * 2) on-device requests…")
        for column in columns + columns.reversed() {
            let session = LanguageModelSession(instructions: instructions[column / 2])
            do {
                let answer = try await session.respond(to: prompts[column % 2], options: options).content
                replies[column].append(answer)
            } catch {
                replies[column].append(nil)
            }
        }

        let os = ProcessInfo.processInfo.operatingSystemVersion
        let verdicts = columns.map { verdict(replies[$0], column: $0) }
        let result: [String: Any] = [
            "version": 1, "experiment": experiment, "verdicts": verdicts,
            "macOS": [os.majorVersion, os.minorVersion, os.patchVersion]
        ]
        let data = try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
        print(String(decoding: data, as: UTF8.self))
        let labels = ["passed": "pass", "sameMiss": "same wrong reply", "failed": "miss",
                      "variable": "replies varied", "error": "model error"]
        for i in instructions.indices {
            let name = i == 0 ? "Original" : "With change"
            let control = labels[verdicts[2 * i]] ?? "unknown"
            let edited = labels[verdicts[2 * i + 1]] ?? "unknown"
            log("\(name) · control \(control) · edited input \(edited)")
        }
        if verdicts.contains("error") { exit(2) }
        """#
    }
}
