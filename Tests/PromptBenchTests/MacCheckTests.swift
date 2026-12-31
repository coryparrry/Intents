import Foundation
import Testing
@testable import PromptBench
@testable import PromptBenchCLI

struct MacCheckTests {
    /// Only the precise control, reduced failure and relevant instructions go into the runnable program.
    @Test func narrowExport() async throws {
        let report = try DebugReport.recordedExample()
        let check = try MacCheck(report)
        let result = try await BenchCommand.execute(["example", "--mac-check"]) { _, _, _ in
            Issue.record("Generating a script must not run the model.")
            return ""
        }
        #expect(result.status == 0 && result.text == check.swift)
        #expect(check.requests == 8)
        #expect(check.reference == [.passed, .sameMiss, .passed, .passed])
        #expect(check.swift.contains("RCould you refund") && check.swift.contains(check.id))
        #expect(check.swift.contains("maximumResponseTokens = 128"))
        #expect(!check.swift.contains("subscription") && !check.swift.contains("Subject:"))
        #expect(!check.swift.contains(report.plan.recipe.name))
        let replay = try #require(try JSONSerialization.jsonObject(with: report.replayData()) as? [String: Any])
        let mac = try #require(replay["mac"] as? [String: Any])
        #expect(mac["swift"] as? String == result.text)
        #expect(mac["id"] as? String == check.id)
        #expect(mac["reference"] as? [String] == check.reference.map(\.rawValue))
    }

    /// Files from app-provided functions and investigations without a stable original failure are ineligible.
    @Test func unsupportedRuns() async throws {
        var report = try DebugReport.recordedExample()
        report.usesAppCode = true
        #expect(throws: BenchError.self) { try MacCheck(report) }
        let replay = try #require(try JSONSerialization.jsonObject(with: report.replayData()) as? [String: Any])
        #expect(replay["mac"] == nil)
        report.usesAppCode = false
        report.phase = .exploring
        #expect(throws: BenchError.self) { try MacCheck(report) }
        await #expect(throws: BenchError.self) {
            try await BenchCommand.execute(["debug", "@refunds", "--mac-check"]) { _, _, _ in "$12.40" }
        }
        await #expect(throws: BenchError.self) {
            try await BenchCommand.execute(["test", "@refunds", "--mac-check"])
        }
    }

    /// Avoid conflating a score switch with a reproduction of the actual wrong answer.
    @Test func distinctMiss() throws {
        let check = try MacCheck(.recordedExample())
        #expect(check.classify(["12.40", "12.40"], column: 1) == .sameMiss)
        #expect(check.classify(["12.40", "12.40"], column: 0) == .failed)
        #expect(check.classify(["12.40", "12.40"], column: 3) == .failed)
        #expect(check.classify(["12.4", "12.4"], column: 1) == .failed)
        #expect(check.classify(["é", "e\u{301}"], column: 1) == .variable)
        #expect(check.classify([nil, "12.40"], column: 1) == .error)
        #expect(check.classify([" $12.40", " $12.40"], column: 1) == .passed)
    }

    /// Exact settings, the selected instructions, the two inputs and the reference miss bind a result.
    @Test func matchingExperiment() throws {
        let recorded = try DebugReport.recordedExample()
        let check = try MacCheck(recorded)
        let value = MacCheck.Result(version: 1, experiment: check.id, macOS: [26, 5, 1], verdicts: check.reference)
        let data = try value.json()
        #expect(try check.decode(data) == value)
        #expect(value.system == "macOS 26.5.1")
        #expect(value.reproduced)
        let text = String(decoding: data, as: UTF8.self)
        #expect(!text.contains("refund") && !text.contains("12.40") && !text.contains("notation"))
        var other = recorded
        other.patch = .casing
        let second = try MacCheck(other)
        #expect(throws: BenchError.self) { try second.decode(data) }
        #expect(throws: BenchError.self) { try check.decode(Data(repeating: 32, count: MacCheck.maximumBytes + 1) + data) }
        for item in [
            MacCheck.Result(version: 2, experiment: check.id, macOS: [26, 5, 1], verdicts: value.verdicts),
            .init(version: 1, experiment: check.id, macOS: [], verdicts: value.verdicts),
            .init(version: 1, experiment: check.id, macOS: [26, -1, 0], verdicts: value.verdicts),
            .init(version: 1, experiment: check.id, macOS: [26, 5, 1], verdicts: [.passed, .sameMiss]),
            .init(version: 1, experiment: check.id, macOS: [26, 5, 1], verdicts: [.sameMiss, .sameMiss, .passed, .passed])
        ] {
            #expect(throws: BenchError.self) { try check.decode(item.json()) }
        }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try data.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(try check.read(file) == value)
        #expect(throws: BenchError.self) { try check.read(file.deletingLastPathComponent()) }
    }

    /// Confirm generated programs preserve a custom template and escape all source literals.
    @Test func templateAndEscaping() async throws {
        var recipe = try BenchStarter.refunds.load()
        recipe.a.instructions = #"A "quote" \("value")"#
        recipe.a.prompt = "Prefix {{input}} 🐥"
        recipe.temperature = nil
        recipe.check = .contains
        recipe.examples = [.init(input: "hello", expected: "café")]
        let plan = try DebugPlan(recipe, source: .difference("Bye"))
        let report = try await InputDebugger.runOnDevice(plan) { _, input, _ in input == "hello" ? "CAFE" : "wrong" }
        let check = try MacCheck(report)
        #expect(check.swift.contains(#"A \"quote\" \\(\"value\")"#))
        #expect(check.swift.contains(#""Prefix Bye \u{1f425}""#))
        #expect(check.swift.contains("temperature: Double? = nil"))
        #expect(check.swift.contains(".diacriticInsensitive"))
        #expect(check.classify(["cafe!", "cafe!"], column: 0) == .passed)
        #expect(check.requests == 4 && !check.hasChange)
    }

    #if os(macOS)
    /// Keep the checked-in example identical to both exports so it can be copied without the rest of the repo.
    @Test func standaloneExample() async throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("examples/OneLetter")
        let pair = try BenchRecipe.read(root.appendingPathComponent("Pair.json"))
        #expect(try pair == DebugReport.recordedExample().reproduction())
        for (option, relative) in [("--mac-check", "Check.swift"), ("--swift", "Tests/RefundTests/RefundRegressionTests.swift")] {
            let stored = try String(contentsOf: root.appendingPathComponent(relative), encoding: .utf8)
            let export = try await BenchCommand.execute(["example", option])
            #expect(stored.utf8.elementsEqual((export.text + "\n").utf8))
        }
    }

    /// Compile the exported code and check the constants match the originating experiment, without inference.
    @Test func scriptRejectsEdits() throws {
        let script = try MacCheck(.recordedExample()).swift
        let edited = script.replacingOccurrences(of: "let temperature: Double? = 0.0", with: "let temperature: Double? = 0.2")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".swift")
        defer { try? FileManager.default.removeItem(at: url) }
        for (source, code) in [(script, Int32(0)), (edited, Int32(2))] {
            try source.write(to: url, atomically: true, encoding: .utf8)
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
            process.arguments = ["swift", url.path, "--verify"]
            let output = Pipe()
            process.standardOutput = output
            try process.run()
            process.waitUntilExit()
            #expect(process.terminationStatus == code)
            #expect(output.fileHandleForReading.readDataToEndOfFile().isEmpty)
        }
    }

    /// The live quick check probes the exact recorded pair in two sweeps, even when a new search would be clean.
    @Test func checkOnThisMac() async throws {
        actor History {
            var rows = [String]()
            /// Track individual calls without using a model.
            func add(_ input: String) { rows.append(input) }
        }
        let history = History()
        let check = try MacCheck(.recordedExample())
        let result = try await check.run { variant, input, _ in
            let changed = variant != check.recipe.a
            await history.add((changed ? "B" : "A") + String(input.prefix(1)))
            return !changed && input.hasPrefix("R") ? "12.40" : "$12.40"
        }
        #expect(result.verdicts == check.reference && result.reproduced)
        #expect(await history.rows == ["AC", "AR", "BC", "BR", "BR", "BC", "AR", "AC"])
        #expect(try check.decode(result.json()) == result)
        let errors = try await check.run { _, input, _ in
            if input.hasPrefix("R") { throw BenchError("secret message") }
            return "$12.40"
        }
        #expect(!errors.reproduced && errors.verdicts == [.passed, .error, .passed, .error])
        #expect(try !String(decoding: errors.json(), as: UTF8.self).contains("secret"))
        await #expect(throws: CancellationError.self) {
            try await check.run { _, _, _ in throw CancellationError() }
        }
    }

    /// Original-only checks make four calls, do not imply a patch, and require a passing control.
    @Test func noRepair() async throws {
        let plan = try DebugPlan(BenchStarter.refunds.load())
        let respond: BenchRunner.Generate = { _, input, _ in input == plan.grid.inputs[0] ? plan.expected : "wrong" }
        let report = try await InputDebugger.runOnDevice(plan, generate: respond)
        let check = try MacCheck(report)
        let script = try await BenchCommand.execute(["debug", "@refunds", "--mac-check"], generate: respond)
        #expect(script.status == 1 && script.text == check.swift)
        let result = try await check.run { _, _, _ in "wrong" }
        #expect(!result.reproduced && result.verdicts == [.failed, .sameMiss])
        #expect(try check.decode(result.json()) == result)
    }
    #endif
}
