import Foundation
import PromptBench

extension BenchCommand {
    /// Parse switches separately from filenames. Only an explicit output option can disclose free text.
    static func debug(_ arguments: [String], directory: URL,
                      generate: BenchRunner.Generate?, exportTest: Bool) async throws -> (text: String, status: Int32) {
        var args = arguments[...]
        guard let name = args.popFirst() else { throw BenchError(help) }
        var source: InputGrid.Source?
        var side: BenchRecipe.Side?
        var output: String?
        var shrink = false
        var recipe = try resolve(name, directory: directory)
        while let flag = args.popFirst() {
            switch flag {
            case "--shrink" where !shrink:
                shrink = true
            case "--side" where side == nil:
                guard let value = args.popFirst(), let choice = BenchRecipe.Side(rawValue: value) else {
                    throw BenchError("Choose A or B after --side.")
                }
                side = choice
            case "--formatting" where source == nil:
                source = .formatting
            case "--pair" where source == nil:
                guard let second = recipe.pairedInput else {
                    throw BenchError("Use two distinct examples with the same answer for --pair.")
                }
                recipe.examples.removeLast()
                source = .difference(second)
            case "--against" where source == nil:
                guard let path = args.popFirst() else { throw BenchError("Choose a second input file.") }
                source = .difference(try secondInput(resolveURL(path, directory: directory)))
            case "--html", "--recipe", "--repro", "--swift", "--mac-check":
                guard !exportTest, output == nil else { throw BenchError("Choose just one debug output format.") }
                output = flag
            case "--attach-replay" where exportTest && output == nil:
                output = flag
            default: throw BenchError(help)
            }
        }
        let plan = try DebugPlan(recipe, side: side ?? .a, source: source ?? .email, shrink: shrink)
        if exportTest { return (try plan.discoveryTest(attachReplay: output == "--attach-replay"), 0) }
        if generate == nil, let reason = BenchRunner.unavailableReason { throw BenchError(reason) }
        let report = try await InputDebugger.runOnDevice(plan, generate: generate ?? BenchRunner.generate)
        let status: Int32 = switch report.outcome {
        case .verified, .noFailure: 0
        case .error, .incomplete: 2
        default: 1
        }
        switch output {
        case "--html": return (try report.replayHTML(), status)
        case "--repro": return (String(decoding: try report.reproduction().json(), as: UTF8.self), status)
        case "--recipe": return (String(decoding: try report.comparison().json(), as: UTF8.self), status)
        case "--swift": return (try report.verifiedSwiftTest(), status)
        case "--mac-check": return (try MacCheck(report).swift, status)
        default: return (try report.summary(), status)
        }
    }

    /// Preserve whitespace, including a final newline, since it can be the edit under investigation.
    private static func secondInput(_ file: URL) throws -> String {
        guard file.isFileURL, try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw BenchError("Choose a regular text file for the second input.")
        }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: 8193) ?? Data()
        guard data.count <= 8192, let text = String(data: data, encoding: .utf8) else {
            throw BenchError("Use a UTF-8 second input of at most 8 KiB.")
        }
        return text
    }
}
