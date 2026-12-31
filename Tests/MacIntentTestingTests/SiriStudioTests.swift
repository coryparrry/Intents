import Darwin
import Foundation
import Testing
@testable import MacIntentTesting

/// Covers document compatibility, input safety, and generation from actual fixture metadata.
struct SiriStudioTests {
    private static let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private static let fixture = root.appending(path: "Tests/Fixtures/SiriStudio")

    /// Execute the generated evidence predicates against synthetic recordings without launching Siri.
    @Test func offlineRecordingGates() throws {
        let source = SiriStudioGeneratedSupport.source
        let start = try #require(source.range(of: "#expect(Set(recorded.keys)")?.lowerBound)
        let end = try #require(source.range(of: "let means =", range: start..<source.endIndex)?.lowerBound)
        let gates = source[start..<end].replacingOccurrences(of: "#expect(", with: "check(")
            .replacingOccurrences(of: "Issue.record(", with: "reject(")
        let program = """
        import Foundation
        struct Errors { var inferenceFailureCount: Int; var evaluatorFailureCount: Int }
        struct Result { var errors: Errors }
        func accepts(_ recorded: [Int: Data], inference: Int = 0, evaluator: Int = 0) -> Bool {
            let samples = [0, 1], turnIDs = ["one", "two"]
            let result = Result(errors: Errors(inferenceFailureCount: inference, evaluatorFailureCount: evaluator))
            var valid = true
            func check(_ value: Bool) { valid = valid && value }
            func reject(_ message: String) { valid = false }
            func attach(_ body: [String: Any], kind: String, suffix: String) {}
            \(gates)
            return valid
        }
        let good = Data(#"{"status":"ran","turns":[{"turnID":"one"},{"turnID":"two"}]}"#.utf8)
        let both = [0: good, 1: good]
        precondition(accepts(both))
        precondition(!accepts([0: good]))
        precondition(!accepts([0: good, 2: good]))
        precondition(!accepts(both, inference: 1))
        precondition(!accepts(both, evaluator: 1))
        precondition(!accepts([0: good, 1: Data()]))
        for bad in ["blocked", "reordered", "missing"] {
            var payload = try JSONSerialization.jsonObject(with: good) as! [String: Any]
            if bad == "blocked" { payload["status"] = bad }
            else { payload["turns"] = (bad == "missing" ? ["one"] : ["two", "one"]).map { ["turnID": $0] } }
            let data = try JSONSerialization.data(withJSONObject: payload)
            precondition(!accepts([0: good, 1: data]))
        }
        """
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).swift")
        defer { try? FileManager.default.removeItem(at: file) }
        try program.write(to: file, atomically: true, encoding: .utf8)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/swift")
        process.arguments = [file.path]
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
    }

    /// Runs and exports a complete selection while preserving unfinished drafts and document-wide safety checks.
    @Test func selectedConversationIgnoresUnfinishedContentButPreservesGlobalChecks() throws {
        let catalog = try fixtureCatalog()
        let sample = try SiriStudioDocument.read(from: Self.root.appending(path: "examples/SiriStudioSample/scenarios.json"))
        let finished = try #require(sample.scenarios.first)
        let draft = SiriStudioScenario(name: "Unfinished draft")
        let document = SiriStudioDocument(bundleIdentifier: catalog.bundleIdentifier, scenarios: [finished, draft])
        try SiriStudioValidation.validate(document, catalog: catalog, scenarioIDs: [finished.id])
        let source = try SiriStudioSource.tests(document: document, catalog: catalog, scenarioIDs: [finished.id])
        #expect(source.contains(finished.id.uuidString) && !source.contains(draft.id.uuidString))
        #expect(throws: MacIntentTestingError.self) { try SiriStudioValidation.validate(document, catalog: catalog) }
        for ids in [Set([draft.id]), Set<UUID>(), Set([UUID()])] {
            #expect(throws: MacIntentTestingError.self) { try SiriStudioSource.tests(document: document, catalog: catalog, scenarioIDs: ids) }
        }
        /// Checks global identity and envelope failures even when they are outside the selected conversation.
        func reject(_ edit: (inout SiriStudioDocument) -> Void) {
            var changed = document
            edit(&changed)
            #expect(throws: MacIntentTestingError.self) {
                try SiriStudioSource.tests(document: changed, catalog: catalog, scenarioIDs: [finished.id])
            }
        }
        reject { $0.scenarios[1].id = finished.id }
        reject { $0.scenarios[1].turns[0].id = finished.turns[0].id }
        reject { $0.scenarios[1].scenarioExpectations.calls = [.init(id: finished.id, actionIdentifier: "Unknown")] }
        reject { $0.bundleIdentifier = "another.app" }
        reject { $0.version += 1 }
        reject { $0.appLaunchArguments = ["bad\nargument"] }
        reject { $0.scenarios += (0..<200).map { _ in SiriStudioScenario(name: "Draft") } }
    }

    /// Confirms all four checked-in scenarios generate the known stand-alone Swift file.
    @Test func fixtureGeneratesGoldenSwiftFromCompiledCatalog() throws {
        let document = try SiriStudioDocument.read(from: Self.root.appending(path: "examples/SiriStudioSample/scenarios.json"))
        let catalog = try fixtureCatalog()
        #expect(catalog.actions.first { $0.id == "AddPlayerIntent" }?.parameters.first { $0.id == "team" }?.entityIdentifier == "TeamEntity")
        let generated = try SiriStudioSource.tests(document: document, catalog: catalog)
        #expect(Data(generated.utf8) == (try Data(contentsOf: Self.fixture.appending(path: "Scenarios.swift.golden"))))
        let configuration = MacIntentRunConfiguration(developerDirectory: URL(filePath: "/Xcode"),
            signingIdentity: "Apple Development", teamIdentifier: "EXAMPLE", outputDirectory: URL(filePath: "/tmp"))
        let directory = FileManager.default.temporaryDirectory.appending(path: "siri-source-test-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let generatedURL = try SiriStudioSource.prepareProject(in: directory, source: generated,
                                                              configuration: configuration, identifier: UUID())
        #expect(try Data(contentsOf: generatedURL) == Data(generated.utf8))
        let project = try String(contentsOf: directory.appending(path: "project.json"), encoding: .utf8)
        #expect(project.contains("bundle.ui-testing") && project.contains("27.3") && project.contains("EXAMPLE"))
    }

    /// Rejects the specified invalid authoring cases before Swift generation.
    @Test func rejectsUnknownIDsInvalidMatchersRegexAndContradictions() throws {
        let catalog = try fixtureCatalog()
        let original = try SiriStudioDocument.read(from: Self.root.appending(path: "examples/SiriStudioSample/scenarios.json"))
        /// Mutates an isolated copy and checks the reason shared by the editor and export.
        func reject(_ expected: String, _ change: (inout SiriStudioDocument) -> Void) {
            var edited = original
            change(&edited)
            do {
                _ = try SiriStudioSource.tests(document: edited, catalog: catalog)
                Issue.record("Expected a validation error containing \(expected).")
            } catch { #expect(error.localizedDescription.contains(expected)) }
        }
        reject("Unknown action") { $0.scenarios[0].turns[0].expectations.calls[0].actionIdentifier = "Unknown" }
        reject("Unknown parameter") { $0.scenarios[0].turns[0].expectations.calls[0].arguments[0].parameterIdentifier = "Unknown" }
        reject("not allowed") { $0.scenarios[0].turns[0].expectations.calls[0].arguments[0].matcher = .boolEquals(true) }
        reject("Invalid regular expression") { $0.scenarios[0].turns[0].expectations.calls[0].arguments[0].matcher = .containsRegex("[") }
        reject("both required and forbidden") {
            $0.scenarios[0].scenarioExpectations.forbidden.append(.init(actionIdentifier: "AddPlayerIntent"))
        }
        reject("at least one expectation") { $0.scenarios[0].turns[0].expectations = .init() }
        reject("Duplicate authored ID") { $0.scenarios[0].turns[0].id = $0.scenarios[0].id }
        reject("Setup: Unknown action") { $0.scenarios[0].setup?.actionIdentifier = "Unknown" }
    }

    /// Keeps source-like text inside literals, and emits only the requested scenario and active metrics.
    @Test func selectedExportEscapesUntrustedTextAndParameterIdentifiers() throws {
        let payload = #"quoted "line" \(fatalError())"#
        let argument = "x\n) { injected() }"
        let catalog = MacIntentCatalog(bundleIdentifier: "dev.intents.test", appURL: URL(filePath: "/tmp/Test.app"),
            actions: [.init(id: "Act", title: "Act", parameters: [.init(id: argument, name: "Text", type: "String", required: false)])])
        let turn = SiriStudioTurn(utterance: payload,
            expectations: .init(calls: [.init(actionIdentifier: "Act", arguments: [
                .init(parameterIdentifier: argument, matcher: .equals(payload))
            ])]))
        let selected = SiriStudioScenario(name: payload, repeatCount: 2, turns: [turn])
        let other = SiriStudioScenario(name: "Other Scenario", turns: [.init(utterance: "Other",
            expectations: .init(replyContains: [.init(text: "OK")]))])
        let document = SiriStudioDocument(bundleIdentifier: catalog.bundleIdentifier, scenarios: [selected, other])
        let swift = try SiriStudioSource.tests(document: document, catalog: catalog, scenarioIDs: [selected.id])
        #expect(swift.contains(String(reflecting: payload)))
        #expect(swift.contains(String(reflecting: argument)))
        #expect(!swift.contains(argument))
        #expect(swift.contains("0..<2"))
        #expect(swift.contains("#expect(Set(recorded.keys) == Set(samples.indices))"))
        #expect(swift.contains("#expect(reached == turnIDs)"))
        #expect(swift.contains("#expect(result.errors.inferenceFailureCount == 0)"))
        #expect(swift.contains("#expect(result.errors.evaluatorFailureCount == 0)"))
        #expect(swift.contains("Metric.intentsAllPass"))
        #expect(!swift.contains("Metric.siriResponseAllPass"))
        #expect(!swift.contains(other.id.uuidString))
        let digest = try selected.contentDigest(bundleIdentifier: catalog.bundleIdentifier)
        #expect(swift.contains("authoredDigest: \(String(reflecting: digest))"))
        #expect(swift.contains("object[\"authoredDigest\"] = authoredDigest"))
    }

    /// Reopens a two-turn document and verifies revisions track saved content rather than repeated writes.
    @Test func savedDocumentIsStableAndRevisionAdvancesOnce() throws {
        let original = try SiriStudioDocument.read(from: Self.root.appending(path: "examples/SiriStudioSample/scenarios.json"))
        let target = FileManager.default.temporaryDirectory.appending(path: "siri-document-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: target) }
        try original.write(to: target)
        let bytes = try Data(contentsOf: target)
        var reopened = try SiriStudioDocument.read(from: target)
        #expect(reopened == original && reopened.scenarios[1].turns.count == 2)
        try reopened.write(to: target)
        #expect(try Data(contentsOf: target) == bytes)
        reopened.scenarios[1].turns[1].utterance = "The jersey number is 12."
        reopened.updateRevisions(from: original)
        #expect(reopened.scenarios[1].revision == original.scenarios[1].revision + 1)
        #expect(reopened.scenarios[0].revision == original.scenarios[0].revision)
        let saved = reopened
        reopened.updateRevisions(from: saved)
        #expect(reopened == saved)
    }

    /// Rejects old platform versions and oversized scenario selections before build.
    @Test func preflightVersionAndTimeBudgets() throws {
        #expect(!SiriStudioRunner.supportedXcode("Xcode 27.2\nBuild version beta"))
        #expect(SiriStudioRunner.supportedXcode("Xcode 27.3\nBuild version 27C5020n"))
        #expect(throws: MacIntentTestingError.self) {
            try SiriStudioRunner.requireSupportedOS(.init(majorVersion: 27, minorVersion: 2, patchVersion: 9))
        }
        let scenario = SiriStudioScenario(name: "Long", repeatCount: 10, turns: Array(repeating: .init(), count: 12))
        let (allowance, timeout) = try SiriStudioSource.timeouts(for: [scenario], allowance: nil, timeout: nil)
        #expect(allowance == 1800 && timeout == 2400)
        #expect(throws: MacIntentTestingError.self) {
            _ = try SiriStudioSource.timeouts(for: Array(repeating: scenario, count: 8), allowance: nil, timeout: nil)
        }
    }

    /// Makes an existing public destination private even when authoring validation blocks execution.
    @MainActor @Test func blockedRunSecuresExistingOutputDirectory() async throws {
        let files = FileManager.default
        let directory = files.temporaryDirectory.appending(path: "siri-private-run-\(UUID())")
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: directory) }
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path)
        let catalog = try fixtureCatalog()
        let document = SiriStudioDocument(bundleIdentifier: catalog.bundleIdentifier, scenarios: [.init(name: "Unfinished")])
        let configuration = MacIntentRunConfiguration(developerDirectory: URL(filePath: "/missing-xcode"),
            signingIdentity: "", teamIdentifier: "", outputDirectory: directory)
        let record = try await SiriStudioRunner().run(document: document, catalog: catalog, configuration: configuration)
        #expect(record.state == .blocked)
        #expect(try SiriStudioRunRecord.read(from: directory).document == document)
        let permissions = try #require(files.attributesOfItem(atPath: directory.path)[.posixPermissions] as? NSNumber)
        #expect(permissions.intValue & 0o777 == 0o700)
    }

    /// Neither run nor import may overwrite existing evidence or change a symlink target's permissions.
    @MainActor @Test(arguments: [false, true]) func outputDestinationsRejectExistingEvidenceAndSymlinks(importing: Bool) async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appending(path: "siri-output-rejection-\(UUID())")
        let destination = root.appending(path: "evidence")
        try files.createDirectory(at: destination, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: root) }
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: destination.path)
        let original = Data("Saved evidence".utf8)
        let savedRun = destination.appending(path: "run.json")
        try original.write(to: savedRun)
        let catalog = try fixtureCatalog()
        let document = SiriStudioDocument(bundleIdentifier: catalog.bundleIdentifier, scenarios: [.init(name: "Unfinished")])
        let runner = SiriStudioRunner()
        /// Exercises public admission without launching Xcode or a subject app.
        func reject(_ output: URL) async {
            await #expect(throws: MacIntentTestingError.self) {
                if importing {
                    _ = try await runner.importResult(root.appending(path: "fixture.xcresult"), document: document,
                        developerDirectory: URL(filePath: "/missing-xcode"), outputDirectory: output)
                } else {
                    _ = try await runner.run(document: document, catalog: catalog,
                        configuration: .init(developerDirectory: URL(filePath: "/missing-xcode"),
                            signingIdentity: "", teamIdentifier: "", outputDirectory: output))
                }
            }
        }
        await reject(destination)
        #expect(try Data(contentsOf: savedRun) == original)
        try files.removeItem(at: savedRun)
        let link = root.appending(path: "linked-evidence")
        try files.createSymbolicLink(at: link, withDestinationURL: destination)
        await reject(link)
        #expect(try files.contentsOfDirectory(atPath: destination.path).isEmpty)
        let permissions = try #require(files.attributesOfItem(atPath: destination.path)[.posixPermissions] as? NSNumber)
        #expect(permissions.intValue & 0o777 == 0o755)
    }

    /// Reproduces inherited read access despite private mode bits, then rejects the ACL-bearing destination before evidence is written.
    @MainActor @Test(arguments: [false, true]) func outputDestinationsRejectInheritedReadAccess(importing: Bool) async throws {
        let files = FileManager.default
        let directory = files.temporaryDirectory.appending(path: "siri-output-acl-\(UUID())")
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: directory) }
        let chmod = Process()
        chmod.executableURL = URL(filePath: "/bin/chmod")
        chmod.arguments = ["+a", "everyone allow read,search,file_inherit,directory_inherit", directory.path]
        try chmod.run()
        chmod.waitUntilExit()
        try #require(chmod.terminationStatus == 0)
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        let probe = directory.appending(path: "access-probe")
        try #require(files.createFile(atPath: probe.path, contents: Data("Synthetic evidence".utf8),
            attributes: [.posixPermissions: 0o600]))
        let acl = try #require(acl_get_file(probe.path, ACL_TYPE_EXTENDED))
        defer { acl_free(UnsafeMutableRawPointer(acl)) }
        var entry: acl_entry_t?
        try #require(acl_get_entry(acl, Int32(ACL_FIRST_ENTRY.rawValue), &entry) == 0)
        let inherited = try #require(entry)
        var tag = ACL_EXTENDED_ALLOW
        #expect(acl_get_tag_type(inherited, &tag) == 0 && tag == ACL_EXTENDED_ALLOW)
        var permissions: acl_permset_t?
        try #require(acl_get_permset(inherited, &permissions) == 0)
        #expect(acl_get_perm_np(try #require(permissions), ACL_READ_DATA) == 1)
        let mode = try #require(files.attributesOfItem(atPath: probe.path)[.posixPermissions] as? NSNumber)
        #expect(mode.intValue & 0o777 == 0o600)
        try files.removeItem(at: probe)
        let catalog = try fixtureCatalog()
        let document = SiriStudioDocument(bundleIdentifier: catalog.bundleIdentifier, scenarios: [.init(name: "Unfinished")])
        let runner = SiriStudioRunner()
        await #expect(throws: MacIntentTestingError.self) {
            if importing {
                _ = try await runner.importResult(directory.appending(path: "fixture.xcresult"), document: document,
                    developerDirectory: URL(filePath: "/missing-xcode"), outputDirectory: directory)
            } else {
                _ = try await runner.run(document: document, catalog: catalog,
                    configuration: .init(developerDirectory: URL(filePath: "/missing-xcode"),
                        signingIdentity: "", teamIdentifier: "", outputDirectory: directory))
            }
        }
        #expect(try files.contentsOfDirectory(atPath: directory.path).isEmpty)
    }

    /// Opens actual compiled metadata from the synthetic Courtside app.
    private func fixtureCatalog() throws -> MacIntentCatalog {
        try MacIntentCatalog.decode(data: Data(contentsOf: Self.fixture.appending(path: "Courtside.actions.json")),
            bundleIdentifier: "dev.intents.samples.Courtside", appURL: URL(filePath: "/tmp/Courtside.app"))
    }
}
