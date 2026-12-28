import Foundation
import FoundationModels
import Testing
@testable import FoundationEvals

struct PlaygroundJSONTests {
    /// Keys and structure survive. Pasted payloads, including nested values, must not reach generated code.
    @Test func receipt() throws {
        let fields = try PlaygroundJSON.fields(from: PlaygroundJSON.example)
        #expect(fields.map(\.name) == ["items", "merchant", "total"])
        #expect(fields.map(\.type) == [.array, .string, .number])
        let item = try #require(fields.first?.children.first)
        #expect(item.type == .object)
        #expect(item.children.map(\.type) == [.string, .integer])
        var draft = PlaygroundDraft()
        draft.features.outputFields = fields
        let swift = try draft.swiftSource(for: .general)
        #expect(swift.contains("var items: [ModelDetail1]"))
        #expect(swift.contains("func generate(_ prompt: String)"))
        #expect(!swift.contains("Maple Cafe") && !swift.contains("Coffee"))
        let schema = try EvaluationSchemaBuilder.schema(fields: fields, name: "EvaluationOutput")
        _ = try JSONDecoder().decode(GenerationSchema.self, from: JSONEncoder().encode(schema))
    }

    /// Merge optional keys and numeric arrays without interpreting JSON booleans as numbers.
    @Test func optionalProperties() throws {
        let source = #"""
        {"active":true,"years":[1,2],"prices":[1,2.5],"people":[
          {"verified":null,"name":"a"},{"verified":true,"name":"b"},{"name":"c","title":"Dr"}
        ]}
        """#
        let fields = try PlaygroundJSON.fields(from: source)
        #expect(fields.first?.type == .boolean)
        let people = try #require(fields.first { $0.name == "people" }?.children.first)
        #expect(people.children.map(\.isOptional) == [false, true, true])
        #expect(people.children.map(\.type) == [.string, .string, .boolean])
        #expect(fields.first { $0.name == "prices" }?.children.first?.type == .number)
        #expect(fields.first { $0.name == "years" }?.children.first?.type == .integer)
    }

    /// Missing information or shapes the editor cannot represent are rejected, never silently guessed.
    @Test(arguments: [
        "", "[]", "{}", "1", #"{"name":null}"#, #"{"items":[]}"#, #"{"key-name":1}"#,
        #"{"items":[1,"2"]}"#, #"{"items":[1,true]}"#, #"{"items":[false,null]}"#,
        #"{"a":{"b":{"c":{"d":{"e":1}}}}}"#, #"{"items":[{}]}"#,
        #"{"a":1,"b":2,"c":3,"d":4,"e":5,"f":6,"g":7,"h":8,"i":9}"#
    ])
    func rejectsAmbiguity(_ text: String) {
        #expect(throws: BenchError.self) { try PlaygroundJSON.fields(from: text) }
    }

    /// A schema member that would collide with macro output must retain its wire key in dynamic Swift.
    @Test(arguments: ["generatedContent", "generationSchema", "partiallyGenerated", "_"])
    func reservedProperties(key: String) throws {
        var draft = PlaygroundDraft()
        draft.features.outputFields = [.init(name: key, type: .string)]
        let source = try draft.swiftSource(for: .general)
        #expect(source.contains("schema: schema"))
        #expect(source.contains("\\\"\(key)\\\":"))
        #expect(!source.contains("@Guide(key:"))
        #expect(throws: BenchError.self) { try PlaygroundJSON.swiftType(for: draft.features.outputFields) }
    }

    /// Changes to editable fields must never turn constraints into an unconstrained Swift property.
    @Test func dynamicSchema() throws {
        var draft = PlaygroundDraft()
        draft.prompt = "Choose"
        draft.features.outputFields = [.init(name: "rank", type: .integer, constraints: .init(integerMinimum: 2))]
        let code = try draft.swiftSource(for: .general)
        #expect(code.contains("JSONDecoder().decode(GenerationSchema.self"))
        #expect(code.contains("schema: schema"))
        draft.features.outputFields[0].name = "not valid"
        #expect(throws: (any Error).self) { try draft.swiftSource(for: .general) }
    }

    /// Both blank spellings should accept a prompt argument, and object item instructions must survive export.
    @Test func preserveObjectGuidance() throws {
        var draft = PlaygroundDraft()
        draft.prompt = "\n  "
        draft.features.outputFields = try PlaygroundJSON.fields(from: PlaygroundJSON.example)
        draft.features.outputFields[0].children[0].description = "Copy one line per purchase"
        let source = try draft.swiftSource(for: .general)
        #expect(source.contains("func generate(_ prompt: String)"))
        #expect(source.contains("Copy one line per purchase"))
    }

    /// A type-only copy excludes the current prompt. Replacing a schema keeps an already selected null policy.
    @Test func copyAndReplace() throws {
        let fields = try PlaygroundJSON.fields(from: PlaygroundJSON.example)
        var draft = PlaygroundDraft()
        draft.prompt = "Personal request"
        draft.features.outputRepresentNilExplicitlyInGeneratedContent = true
        draft.features.outputSchemaDefinitions = [.init(name: "Old")]
        draft.useSampleFields(fields)
        #expect(draft.features.outputRepresentNilExplicitlyInGeneratedContent)
        #expect(draft.features.outputSchemaDefinitions.isEmpty)
        #expect(draft.prompt == "Personal request")
        let source = try PlaygroundJSON.swiftType(for: fields)
        #expect(source.contains("@Generable") && !source.contains("Personal request") && !source.contains("Maple Cafe"))
    }

    /// Compile the actual generated examples with the selected Xcode toolchain. No model requests or app UI are involved.
    @Test func typeCheckExports() throws {
        var draft = PlaygroundDraft()
        draft.features.outputFields = try PlaygroundJSON.fields(from: PlaygroundJSON.example)
        draft.features.outputFields[0].children[0].description = "Items purchased"
        draft.features.outputFields += [
            .init(name: "class", description: #"Quoted "key" \(value)"#, isOptional: true),
            .init(name: "URL", type: .boolean),
            .init(name: "_value4", type: .integer)
        ]
        let typed = try draft.swiftSource(for: .general)
        #expect(typed.contains("@Generable"))
        #expect(!typed.contains("@Guide(key:"))
        #expect(typed.contains("var `class`: String?"))
        #expect(typed.contains("var URL: Bool"))
        #expect(typed.contains("var _value4: Int"))
        draft.features.outputFields[0].constraints.arrayMaximumCount = 10
        draft.prompt = "Output the requested data."
        let dynamic = try draft.swiftSource(for: .tagging)
        draft.features.outputFields = []
        draft.turns = [.init(prompt: "First turn")]
        let cloud = try draft.swiftSource(for: .cloud)
        let examples = [typed, dynamic, cloud].enumerated().map { index, source in
            source.replacingOccurrences(of: "func generate(", with: "func generate\(index)(")
        }.joined(separator: "\n\n")
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "Examples.swift")
        try Data(examples.utf8).write(to: file)
        let compiler = Process()
        compiler.executableURL = URL(filePath: "/usr/bin/xcrun")
        compiler.arguments = ["--sdk", "macosx", "swiftc", "-swift-version", "6", "-typecheck", file.path]
        let diagnostics = Pipe()
        compiler.standardError = diagnostics
        try compiler.run()
        let output = diagnostics.fileHandleForReading.readDataToEndOfFile()
        compiler.waitUntilExit()
        #expect(compiler.terminationStatus == 0, "\(String(decoding: output, as: UTF8.self))")
    }
}
