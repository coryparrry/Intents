import Foundation
import Testing
@testable import FoundationEvals

struct ProjectDiscoveryTests {
    /// The same declarations should survive multiline spellings and qualified protocol names.
    @Test(arguments: [" ", "\n", "\t", " /* nested /* comment */ */ "])
    func swiftSyntax(space: String) {
        let input = """
        @Generable\(space)struct Receipt {}
        actor Lookup:\(space)FoundationModels.Tool {}
        struct Book: Sendable,\(space)AppIntents.AppIntent {}
        @AppIntent(.tool) struct Deliver {}
        struct Quality: Evaluations.Evaluation {}
        @Test(.evaluates(Quality())) func quality() {}
        let session = LanguageModelSession\(space)(instructions: "a hidden instruction")
        let result = try await session.streamResponse(to: "a hidden prompt")
        """
        let matches = SwiftDiscovery.findings(in: input, file: "Feature.swift")
        #expect(Set(matches.map(\.kind)) == Set(SwiftFinding.Kind.allCases))
        #expect(matches.filter { $0.kind == .intent }.map(\.symbol) == ["Book", "Deliver"])
        #expect(matches.filter { $0.kind == .evaluation }.count == 2)
        #expect(Set(matches.map(\.id)).count == matches.count)
        #expect(!matches.contains { $0.symbol.contains("hidden") })
    }

    /// Source-like text inside comments and raw, escaped or multiline strings is data.
    @Test(arguments: ["// LanguageModelSession()", "/* a /*nested*/ struct X: Tool {} */",
                      "let a = \"\\\" @Generable struct X {}\"", "let a = ##\"struct X: AppIntent {}\"##",
                      "let a = \"\"\"\nstruct X: Evaluation {}\n\"\"\""])
    func ignoresNonCode(_ prefix: String) {
        let matches = SwiftDiscovery.findings(in: prefix + "\nstruct Live: Tool {}", file: "A.swift")
        #expect(matches.map(\.symbol) == ["Live"])
        #expect(matches.first?.line == prefix.components(separatedBy: "\n").count + 1)
    }

    /// Generic constraints never make the enclosing type an intent. Concrete inherited protocols do.
    @Test(arguments: ["AppIntent", "LiveActivityIntent", "OpenIntent", "SetValueIntent",
                      "WidgetConfigurationIntent", "AudioPlaybackIntent", "ToolIntent"])
    func intentInheritance(protocolName: String) {
        let source = """
        struct Container<T: \(protocolName)> {}
        struct Nested<T>: Wrapper<Tool> {}
        struct Action<T: Tool>: AppIntents.\(protocolName) {}
        """
        let findings = SwiftDiscovery.findings(in: source, file: "Feature.swift")
        #expect(findings.map(\.symbol) == ["Action"])
        #expect(findings.first?.kind == .intent)
    }

    /// Reaching the overall byte limit must distinguish a partial report from a complete scan.
    @Test(arguments: [1, 2, 3, 4])
    func totalBudget(files: Int) throws {
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? manager.removeItem(at: folder) }
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        var bytes = Data(repeating: 32, count: 128)
        bytes.replaceSubrange(0..<2, with: "//".utf8)
        for i in 0..<files { try bytes.write(to: folder.appending(path: "\(i).swift")) }
        let report = try ProjectScanner.scan(folder, maximumBytes: 256)
        #expect(report.files == min(files, 2))
        #expect(report.limited == (files > 2))
    }

    /// Both project formats must exclude unrelated siblings, traversal, links and build artifacts.
    @Test(arguments: [true, false])
    func projectScope(synchronized: Bool) throws {
        let manager = FileManager.default
        let parent = manager.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? manager.removeItem(at: parent) }
        let root = parent.appending(path: "App")
        let project = root.appending(path: "Orders.xcodeproj")
        let source = root.appending(path: "Sources")
        try manager.createDirectory(at: project, withIntermediateDirectories: true)
        try manager.createDirectory(at: source.appending(path: "DerivedData"), withIntermediateDirectories: true)
        let hidden = parent.appending(path: "Secret.swift")
        for file in [hidden, root.appending(path: "Unrelated.swift"), source.appending(path: "DerivedData/Test.swift")] {
            try Data("struct Hidden: Tool {}".utf8).write(to: file)
        }
        try manager.createSymbolicLink(at: source.appending(path: "Link.swift"), withDestinationURL: hidden)
        try Data("struct Order: AppIntent {}".utf8).write(to: source.appending(path: "Order.swift"))
        let type = synchronized ? "PBXFileSystemSynchronizedRootGroup" : "PBXGroup"
        let manifest = """
        // !$*UTF8*$!
        { rootObject = project; objects = {
            project = { isa = PBXProject; mainGroup = main; };
            main = { isa = PBXGroup; children = (group, outside, main); };
            group = { isa = \(type); path = Sources; children = (file, link); };
            file = { isa = PBXFileReference; path = Order.swift; };
            link = { isa = PBXFileReference; path = Link.swift; };
            outside = { isa = PBXFileReference; path = "../Secret.swift"; };
        }; }
        """
        try Data(manifest.utf8).write(to: project.appending(path: "project.pbxproj"))
        let report = try ProjectScanner.scan(project)
        #expect(report.findings.map(\.symbol) == ["Order"])
        #expect(report.findings.first?.file == "Sources/Order.swift")
        for match in report.findings {
            #expect(ProjectScanner.permitted(report.root.appending(path: match.file), under: report.root))
        }
        #expect(report.skipped >= 2)
        #expect(try ProjectScanner.scan(source).findings.map(\.symbol) == ["Order"])
    }

    /// A search and type filter must agree even with mixed case, extra whitespace and repeated names.
    @Test(arguments: SwiftFinding.Kind.allCases)
    func reportFilters(kind: SwiftFinding.Kind) {
        var report = ProjectInventory(name: "Sample", root: URL(filePath: "/"), files: 1)
        report.findings = SwiftFinding.Kind.allCases.map {
            SwiftFinding(kind: $0, symbol: "Buy", file: "Orders.swift", line: 1, column: 1)
        }
        for query in ["  BUY ", "orders", "  "] {
            #expect(report.filtered(kind: kind, search: query).map(\.kind) == [kind])
        }
        #expect(report.filtered(kind: nil, search: "BUY") == report.findings)
        #expect(report.filtered(kind: kind, search: "missing").isEmpty)
        report.findings = Array(report.findings.prefix(1))
        #expect(report.summary == "1 Swift file · 1 match")
    }

    /// Check that the actual application project and synchronized group layout are readable.
    @Test func appProject() throws {
        let project = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "FoundationEvals.xcodeproj")
        let report = try ProjectScanner.scan(project)
        #expect(report.files > 0)
        #expect(report.findings.contains { $0.kind == .session })
    }
}
