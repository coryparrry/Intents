import Foundation
import PromptBench
import Testing

/// A single invocation of an app's own model code. Expected answers and the other fixtures are never passed in.
public struct PromptRequest: Sendable {
    public let instructions: String
    public let prompt: String
    public let input: String
    public let temperature: Double?
    public let maximumResponseTokens: Int
}

/// CI logs are text-free by default. Explicit replay attachments include all tested inputs, responses and errors.
public enum PromptEvidence: Sendable {
    case summary
    case replay
}

/// Assert that the original prompt passes twice for every edit combination, including the unedited input.
///
/// The check always reports a problem with the original, even if a repair candidate passes.
/// Extra examples are used to verify a selected repair and never to tune it. The default generator
/// uses a fresh on-device LanguageModelSession per request. To test a feature, forward the supplied
/// instructions and prompt to your own implementation in the optional trailing closure.
public func expectStablePrompt(
    _ instructions: String,
    input: String,
    expected: String,
    changes: InputGrid.Source = .formatting,
    verifyRepairOn: [(input: String, expected: String)] = [],
    template: String = "{{input}}",
    check: BenchRecipe.Check = .exact,
    temperature: Double? = 0,
    maximumResponseTokens: Int = 256,
    shrink: Bool = false,
    evidence: PromptEvidence = .summary,
    sourceLocation: SourceLocation = #_sourceLocation,
    respond: (@Sendable (PromptRequest) async throws -> String)? = nil
) async throws {
    let plan = try DebugPlan(instructions: instructions, input: input, expected: expected, changes: changes,
                             verification: verifyRepairOn, template: template, check: check,
                             temperature: temperature, maximumResponseTokens: maximumResponseTokens, shrink: shrink)
    let result: DebugReport
    if let respond {
        result = try await InputDebugger.run(plan) { variant, input, settings in
            try await respond(PromptRequest(instructions: variant.instructions, prompt: variant.render(input),
                                            input: input, temperature: settings.temperature,
                                            maximumResponseTokens: settings.maxTokens))
        }
    } else {
        if let reason = BenchRunner.unavailableReason { throw BenchError(reason) }
        result = try await InputDebugger.run(plan)
    }
    guard let failure = try PromptFailure(result, evidence: evidence) else { return }
    for file in failure.attachments {
        Attachment.record(Array(file.text.utf8), named: file.name, sourceLocation: sourceLocation)
    }
    Issue.record(Comment(rawValue: failure.message), sourceLocation: sourceLocation)
}

/// Diagnostics never interpolate a prompt, model reply, error message or user label into the issue.
struct PromptFailure {
    let message: String
    let attachments: [(name: String, text: String)]

    /// Keep failures actionable even on runners that discard test attachments.
    init?(_ report: DebugReport, evidence: PromptEvidence) throws {
        guard report.outcome != .noFailure else { return nil }
        let prefix: String
        if let index = report.smallest {
            prefix = "The original prompt failed twice with \(report.plan.grid.label(index))."
        } else {
            prefix = "The original prompt did not pass repeatably."
        }
        message = "\(prefix) \(report.outcome.title). \(report.requests) requests."
        var files = [("input-check.json", try report.summary())]
        if evidence == .replay {
            files.append(("input-replay.html", try report.replayHTML()))
            if report.smallest != nil {
                let name = report.usesAppCode ? "app-input-fixtures.json" : "input-reproduction.json"
                files.append((name, String(decoding: try report.reproduction().json(), as: UTF8.self)))
            }
        }
        attachments = files
    }
}
