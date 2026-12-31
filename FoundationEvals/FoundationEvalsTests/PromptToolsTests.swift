import Foundation
import EventKit
import SwiftUI
import Testing
@testable import FoundationEvals

@MainActor
struct PromptToolsTests {
    private let input = PromptCheckInput(example: .init(input: "Find my holiday album", expected: ""))

    /// A saved simulation must not depend on future built-in sample strings.
    @Test(arguments: PromptTool.allCases)
    func pinnedFixture(_ kind: PromptTool) throws {
        let settings = PromptToolSettings(fixtures: .init(enabled: [kind]))
        let loaded = try PromptToolSettings.load(settings.document(input))
        #expect(loaded.1.fixtures.replies[kind] == kind.info.sample)
    }

    /// An invalid attempted call must be visibly rejected before any data is requested.
    @Test(arguments: [String(repeating: "x", count: 257), String(repeating: "é", count: 129)])
    func oversizedQuery(_ value: String) async throws {
        let settings = PromptToolSettings(fixtures: .init(enabled: [.contacts]), live: true)
        let runner = PromptToolRunner(settings: settings, approve: { _, _ in false }, lookup: { _, _, _, _ in
            Issue.record("A rejected call accessed a provider")
            return ""
        })
        _ = try? await runner.call(.contacts, query: value)
        let traces = await runner.recorder.snapshot()
        #expect(traces.count == 1 && traces.first?.outcome == .rejected)
    }

    /// Cancel an outstanding read before a late reminder callback reaches the caller.
    @Test func cancelReminderRead() async throws {
        var callback: (@Sendable ([EKReminder]?) -> Void)?
        var cancelled = false
        let task = Task {
            try await LivePromptTools.fetchReminders("overdue") { receive in
                callback = receive
                return { cancelled = true }
            }
        }
        for _ in 0..<100 where callback == nil { try await Task.sleep(for: .milliseconds(10)) }
        let deliver = try #require(callback)
        task.cancel()
        for _ in 0..<20 where !cancelled { try await Task.sleep(for: .milliseconds(10)) }
        #expect(cancelled)
        deliver([])
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    /// Dispatch every capability through its actual tool handler, including the simulated failure path.
    @Test(arguments: PromptTool.allCases)
    func dispatch(_ kind: PromptTool) async throws {
        var settings = PromptToolSettings()
        settings.fixtures.enabled = [kind]
        settings.fixtures.required = kind
        settings.fixtures.query = "holiday"
        settings.directory = URL(fileURLWithPath: "/synthetic")
        settings.endpoint = "http://127.0.0.1:8989/private"
        for fail in [false, true] {
            if fail { settings.fixtures.failures = [kind] }
            settings.fixtures.replies[kind] = fail ? nil : kind.info.sample
            let runner = PromptToolRunner(settings: settings, approve: { _, _ in Issue.record("Unexpected approval"); return false },
                lookup: { _, _, _, _ in Issue.record("Unexpected real lookup"); return "" })
            let text = try await runner.call(kind, query: "holiday")
            #expect(text == (fail ? "Tool error: Simulated failure." : kind.info.sample))
            let traces = await runner.recorder.snapshot()
            #expect(traces.first?.toolName == kind.info.name)
            #expect(PromptToolResult(traces, reply: "ok", error: nil, input: input, fixtures: settings.fixtures).passed == true)
            var wrong = settings.fixtures
            wrong.query = "different"
            #expect(PromptToolResult(traces, reply: "ok", error: nil, input: input, fixtures: wrong).passed == false)
            #expect(PromptToolResult([], reply: "ok", error: nil, input: input, fixtures: wrong).passed == false)
            let data = try settings.document(input)
            let raw = String(decoding: data, as: UTF8.self)
            #expect(!raw.contains("8989") && !raw.contains("synthetic"))
            let loaded = try PromptToolSettings.load(data)
            #expect(loaded.0 == input && loaded.1.fixtures == settings.fixtures)
            #expect(!loaded.1.live && loaded.1.directory == nil)
        }
        settings.live = true
        #expect(throws: PromptToolError.self) { try settings.document(input) }
        let live = PromptToolRunner(settings: settings, approve: { _, _ in false }, lookup: { tool, query, _, _ in
            "\(tool.rawValue) \(query)"
        })
        #expect(try await live.call(kind, query: "test") == "\(kind.rawValue) test")
    }

    /// Live access requires deliberate choices even if someone edits an exported simulation.
    @Test func boundaries() async throws {
        let check = PromptCheck()
        #expect(!check.hasWork && check.tools.enabled.isEmpty && !check.tools.live)
        check.tools.fixtures.enabled = [.photos]
        #expect(check.hasWork)
        check.input = input
        check.tools.fixtures.replies[.contacts] = "Hidden sample"
        check.tools.fixtures.customHelp = "Hidden description"
        let saved = try check.tools.document(input)
        #expect(!String(decoding: saved, as: UTF8.self).contains("Hidden"))
        var object = try #require(JSONSerialization.jsonObject(with: check.tools.document(input)) as? [String: Any])
        object["live"] = true
        object["endpoint"] = "http://127.0.0.1:8989/edited"
        let loaded = try PromptToolSettings.load(JSONSerialization.data(withJSONObject: object))
        #expect(!loaded.1.live && !loaded.1.endpoint.contains("edited"))
        object["version"] = 2
        #expect(throws: (any Error).self) { try PromptToolSettings.load(JSONSerialization.data(withJSONObject: object)) }
        check.tools.live = true
        check.runTools()
        #expect(!check.running)
        for outbound in [PromptTool.web, .custom] {
            check.tools.fixtures.enabled = [.contacts, outbound]
            #expect(check.tools.issue(input) != nil)
            check.tools.fixtures.enabled = [outbound]
            let runner = PromptToolRunner(settings: check.tools, approve: { destination, query in
                #expect(destination.contains(outbound == .web ? "news.google.com" : "127.0.0.1"))
                #expect(query == "fixture")
                return false
            })
            #expect(try await runner.call(outbound, query: "fixture") == "Tool error: Request declined.")
        }
        check.tools.endpoint = "https://example.com"
        #expect(check.tools.issue(input) != nil)
        check.tools.fixtures.enabled = [.files]
        #expect(check.tools.issue(input) != nil)
        check.clear()
        #expect(!check.hasWork)
    }

    /// Project replacement resolves pending approval and discards a late reply.
    @Test func pendingConsent() async throws {
        let playground = PlaygroundSession()
        let check = playground.check
        check.input = input
        check.tools.live = true
        check.tools.fixtures.enabled = [.web]
        check.runTools(consent: true, execute: { runner, input in
            let allowed = await runner.approve("example", "query")
            #expect(!allowed)
            return PromptToolResult([], reply: "late", error: nil, input: input, fixtures: runner.settings.fixtures)
        })
        let job = try #require(check.task)
        for _ in 0..<100 where check.approval == nil { try await Task.sleep(for: .milliseconds(10)) }
        let request = try #require(check.approval)
        playground.clear()
        check.decide(request.id, allow: true)
        await job.value
        #expect(check.toolResult == nil && !playground.check.hasWork && check.approval == nil)
    }

    /// Bound calls across tools and distinguish a genuine empty result from access denial.
    @Test func callLimit() async throws {
        let runner = PromptToolRunner(settings: .init(fixtures: .init(enabled: [.photos, .calendar])), approve: { _, _ in false })
        for kind in [PromptTool.photos, .calendar, .photos, .calendar] { _ = try await runner.call(kind, query: "") }
        await #expect(throws: (any Error).self) { try await runner.call(.photos, query: "") }
        let calls = await runner.recorder.snapshot()
        #expect(calls.last?.outcome == .rejected)
        #expect(LivePromptTools.results([]) == "No matches found.")
    }

    /// Exercise the real file provider with disposable filenames and an out-of-scope link.
    @Test func folderSearch() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let folder = root.appending(path: "visible")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try Data("contents".utf8).write(to: folder.appending(path: "Invoice 1.pdf"))
        let older = folder.appending(path: "Invoice 0.pdf")
        try Data().write(to: older)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1600000000)], ofItemAtPath: older.path)
        try Data().write(to: root.appending(path: "Invoice 2.pdf"))
        try FileManager.default.createSymbolicLink(at: folder.appending(path: "Invoice 3.pdf"),
                                                  withDestinationURL: root.appending(path: "Invoice 2.pdf"))
        let settings = PromptToolSettings(fixtures: .init(enabled: [.files]), live: true, directory: folder)
        let runner = PromptToolRunner(settings: settings, approve: { _, _ in false })
        let output = try await runner.call(.files, query: "invoice")
        let lines = output.components(separatedBy: "\n")
        #expect(lines.count == 2 && lines.first?.hasPrefix("Invoice 1.pdf · modified") == true)
        #expect(lines.last?.hasPrefix("Invoice 0.pdf · modified 2020") == true)
        #expect(!output.contains("contents"))
        #expect(try await runner.call(.files, query: "../") == "No matches found.")
    }

    /// Both cancellation exits must close the admitted call without recording its private output.
    @Test(arguments: [true, false])
    func cancelledLookup(_ throwing: Bool) async throws {
        var settings = PromptToolSettings()
        settings.live = true
        settings.fixtures.enabled = [.photos]
        let runner = PromptToolRunner(settings: settings, approve: { _, _ in false }, lookup: { _, _, _, _ in
            if throwing { throw CancellationError() }
            withUnsafeCurrentTask { $0?.cancel() }
            return "Discard this result"
        })
        let task = Task { try await runner.call(.photos, query: "") }
        await #expect(throws: CancellationError.self) { try await task.value }
        let trace = try #require(await runner.recorder.snapshot().first)
        #expect(trace.outcome == .cancelled && trace.output == nil)
    }

    /// A free interval at the cutoff cannot silently displace the following event.
    @Test(arguments: [false, true])
    func agendaLimit(_ long: Bool) {
        let start = Date(timeIntervalSince1970: 0)
        var events = [(Date, Date, String)]()
        for index in 0..<7 {
            let from = start + Double(index * 1800)
            events.append((from, from + 900, long ? String(repeating: "日", count: 1200) : "Event \(index)"))
        }
        let result = LivePromptTools.intervals(events, start, start + 86400)
        #expect(result.contains("truncated"))
        #expect(result.utf8.count <= 2048)
        #expect(result.split(separator: "\n").count <= 10)
        #expect(result.split(separator: "\n").last?.hasPrefix("Free ") == false)
    }

    /// Verify overlapping busy times and feed parsing without accessing a calendar or sending a request.
    @Test func sourceFormats() throws {
        let rss = "<rss><channel><title>Ignore</title><item><title>Example &amp; Co</title></item></channel></rss>"
        #expect(try PromptToolNetwork.Headlines.parse(Data(rss.utf8)) == "Example & Co")
        #expect(throws: PromptToolError.self) { try PromptToolNetwork.Headlines.parse(Data("bad".utf8)) }
        let now = Date()
        let events = [(now, now + 3600, "A"), (now + 1800, now + 5400, "B")]
        let lines = LivePromptTools.intervals(events, now, now + 7200).components(separatedBy: "\n")
        #expect(lines.count == 3)
        #expect(lines.last?.hasPrefix("Free \((now + 5400).formatted())") == true)
    }

    /// Preserve literal query characters without letting them override the edition or destination.
    @Test(arguments: ["railways", "C++", "a&gl=US", "Été #1", "50% off"])
    func newsEdition(_ topic: String) throws {
        let url = try #require(PromptToolNetwork.newsURL(topic))
        let parts = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(parts.host == "news.google.com" && parts.path == "/rss/search")
        #expect(parts.percentEncodedQuery?.contains("+") == false)
        #expect(parts.queryItems == [URLQueryItem(name: "q", value: topic), URLQueryItem(name: "hl", value: "en-GB"),
                                     URLQueryItem(name: "gl", value: "GB"), URLQueryItem(name: "ceid", value: "GB:en")])
    }

    /// A query without an edition redirects. Verify the real service only under explicit network opt-in.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["INTENTS_NEWS_LIVE"] == "1"))
    func newsWithoutRedirect() async throws {
        let settings = PromptToolSettings(fixtures: .init(enabled: [.web]), live: true)
        let runner = PromptToolRunner(settings: settings, approve: { destination, query in
            destination == "https://news.google.com/rss/search" && query == "railways"
        })
        let output = try await runner.call(.web, query: "railways")
        let traces = await runner.recorder.snapshot()
        #expect(traces.first?.outcome == .succeeded)
        #expect(!output.isEmpty && output != "No matches found.")
    }

    /// Verify the actual no-redirect policy before either network provider can follow a new destination.
    @Test func redirects() async throws {
        let session = EvaluationHTTPPolicy.isolatedSession(timeout: 1)
        defer { session.invalidateAndCancel() }
        let delegate = try #require(session.delegate as? EvaluationNoRedirectDelegate)
        let url = try #require(URL(string: "https://example.com"))
        let response = try #require(HTTPURLResponse(url: url, statusCode: 302, httpVersion: nil, headerFields: nil))
        let task = session.dataTask(with: url)
        delegate.urlSession(session, task: task, willPerformHTTPRedirection: response, newRequest: URLRequest(url: url)) {
            #expect($0 == nil)
        }
    }

    /// Run the real on-device model against synthetic album names only and capture the resulting prompt.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["INTENTS_TOOLS_LIVE"] == "1"))
    func holidayAlbum() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = EvaluationStore(supportDirectory: root)
        let playground = PlaygroundSession()
        let check = playground.check
        check.input = input
        check.tools.fixtures.enabled = [.photos]
        check.tools.fixtures.required = .photos
        try await EntryPresentationTests.capture(PromptToolsView(check: check), named: "Simulated albums",
            bounds: NSRect(x: 0, y: 0, width: 540, height: 560))
        check.runTools()
        let job = try #require(check.task)
        await job.value
        let result = try #require(check.toolResult)
        #expect(result.error == nil && result.reply != nil && result.passed == true)
        #expect(result.traces.first?.output == PromptTool.photos.info.sample)
        try await EntryPresentationTests.capture(PromptCheckView(playground: playground, store: store, busy: false).padding(),
            named: "Holiday albums", bounds: NSRect(x: 0, y: 0, width: 680, height: 850))
        check.input.example.input = "Changed"
        #expect(check.toolResult == nil && store.runs.isEmpty)
    }
}
