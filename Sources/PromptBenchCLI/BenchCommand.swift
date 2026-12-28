import Foundation
import PromptBench

/// A small stdout-only interchange surface, suitable for shell scripts and CI.
@main
struct BenchCommand {
    static let help = """
    intents-bench · Compare two prompts on this Mac
      list                           List built-in recipes
      show  <recipe>                 Write editable JSON
      check <recipe>                 Validate without running a model
      run   <recipe>                 Write JSON results without reply or error text
      run   <recipe> --replies       Include model replies and error text in JSON
      run   <recipe> --markdown      Write a Markdown table without free text
      swift <recipe> A|B             Write a Swift Testing regression test
      example --html                 Write the recorded sample as HTML
      example --mac-check            Write a standalone Swift check of the recorded edit
      example --swift                Write the recorded repair's Swift Testing regression
      debug <recipe> [options]       Find a failing input and check a repair
      test  <recipe> [options]       Generate an IntentsTesting discovery test

    debug tests A twice on every edit combination. It uses the first example
    as a control and reserves up to four more for verification. Options:
      --side B                       Use B as the original prompt
      --pair                         Isolate edits between two same-answer rows
      --shrink                       Narrow a failing edit, up to 42 extra calls
      --formatting | --against FILE  Format edits or a second UTF-8 input
                                     (default edits add synthetic email history)
      --html | --repro | --recipe | --swift | --mac-check
                                     Full interactive replay, two-row failure,
                                     repair comparison, verified Swift test,
                                     or Swift script to check the pair on any Mac.
                                     All include private text. Default:
                                     JSON counts and verdicts only.
    debug returns 0 for clean checks or a verified repair, 1 for unresolved
    checks, and 2 for errors. Review the answer for every edit before use.
    test supports the same input options as debug, without running inference.
    Add --attach-replay to include private text in failed test attachments.

    <recipe> is a built-in name (e.g. @routing) or a path to JSON.
    run returns 1 for a failed B check, 2 for errors, 0 otherwise.
    Review-only runs measure replies without asserting quality.
    """

    /// Keep diagnostics on stderr so JSON and Swift files can be piped directly.
    static func main() async {
        do {
            let result = try await execute(Array(CommandLine.arguments.dropFirst()))
            print(result.text)
            exit(result.status)
        } catch {
            FileHandle.standardError.write(Data("intents-bench: \(error.localizedDescription)\n".utf8))
            exit(2)
        }
    }

    /// A caller-provided directory need not end in a slash.
    static func resolveURL(_ path: String, directory: URL) -> URL {
        URL(fileURLWithPath: path, relativeTo: URL(fileURLWithPath: directory.path, isDirectory: true))
    }

    /// A local filename must never silently select a different built-in recipe.
    static func resolve(_ name: String, directory: URL) throws -> BenchRecipe {
        if name.hasPrefix("@"), let starter = BenchStarter(rawValue: String(name.dropFirst())) {
            return try starter.load()
        }
        let file = resolveURL(name, directory: directory)
        if let starter = BenchStarter(rawValue: name) {
            guard !FileManager.default.fileExists(atPath: file.path) else {
                throw BenchError("Ambiguous recipe. Use ./\(name) for the file or @\(name) for the built-in.")
            }
            return try starter.load()
        }
        return try BenchRecipe.read(file)
    }

    /// Accept only explicitly supported argument combinations and never run on import.
    static func execute(_ args: [String],
                        directory: URL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath),
                        generate: BenchRunner.Generate? = nil) async throws -> (text: String, status: Int32) {
        if args.isEmpty || args == ["--help"] || args == ["-h"] { return (help, 0) }
        if args == ["example", "--html"] { return (try DebugReport.recordedExample().replayHTML(), 0) }
        if args == ["example", "--mac-check"] { return (try MacCheck(.recordedExample()).swift, 0) }
        if args == ["example", "--swift"] { return (try DebugReport.recordedExample().verifiedSwiftTest(), 0) }
        if args == ["list"] {
            return (try BenchStarter.allCases.map { "\($0.rawValue)\t\(try $0.load().name)" }.joined(separator: "\n"), 0)
        }
        if (args.first == "debug" || args.first == "test"), args.count >= 2 {
            return try await debug(Array(args.dropFirst()), directory: directory, generate: generate, exportTest: args[0] == "test")
        }
        guard args.count == 2 || args.count == 3 else { throw BenchError(help) }
        let recipe = try resolve(args[1], directory: directory)
        let option = args.count == 3 ? args[2] : nil
        switch (args[0], option) {
        case ("show", nil):
            return (String(decoding: try recipe.json(), as: UTF8.self), 0)
        case ("check", nil):
            return ("Valid · \(recipe.examples.count) examples · \(recipe.requestCount) requests · \(recipe.check.rawValue)", 0)
        case ("swift", let version?):
            guard let side = BenchRecipe.Side(rawValue: version) else { throw BenchError("Choose A or B.") }
            return (try recipe.swiftTest(side), 0)
        case ("run", nil), ("run", "--replies"), ("run", "--markdown"):
            if generate == nil, let reason = BenchRunner.unavailableReason { throw BenchError(reason) }
            let report = try await BenchRunner.run(recipe, generate: generate ?? BenchRunner.generate)
            let status: Int32 = report.trials.contains { $0.outcome == .error } ? 2 : report.summary(.b).failed > 0 ? 1 : 0
            if option == "--markdown" { return (report.markdown, status) }
            return (String(decoding: try report.json(includeReplies: option == "--replies"), as: UTF8.self), status)
        default:
            throw BenchError(help)
        }
    }
}
