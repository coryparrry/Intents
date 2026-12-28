import Foundation
import FoundationModels

/// Keep text examples small and expose a usable return type when guided generation is configured.
extension PlaygroundDraft {
    /// Reuse the application's checked schema for constraints and references a Swift struct cannot express directly.
    func swiftSource(for model: PlaygroundModel) throws -> String {
        let provider: String = switch model {
        case .general: "SystemLanguageModel.default"
        case .tagging: "SystemLanguageModel(useCase: .contentTagging)"
        case .cloud: "PrivateCloudComputeLanguageModel()"
        }
        let history = turns.map { "    _ = try await session.respond(to: \(String(reflecting: $0.prompt)), options: options)\n" }.joined()
        let shape = try PlaygroundOutputSource(features)
        let parameterized = prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !features.outputFields.isEmpty
        let argument = parameterized ? "_ prompt: String" : ""
        let input = parameterized ? "prompt" : String(reflecting: prompt)
        return """
        import Foundation
        import FoundationModels

        \(shape.declarations)func generate(\(argument)) async throws -> \(shape.type) {
            let model = \(provider)
            let session = LanguageModelSession(model: model, instructions: \(String(reflecting: instructions)))
            let options = GenerationOptions(temperature: \(temperatureEnabled ? String(temperature) : "nil"), maximumResponseTokens: \(limit))
        \(history)\(shape.setup)    let response = try await session.respond(to: \(input)\(shape.argument), options: options)
            return response.content
        }
        """
    }
}

extension PlaygroundJSON {
    /// A portable type declaration for the reviewed sample, without copying any existing Playground text.
    static func swiftType(for fields: [EvaluationSchemaField]) throws -> String {
        let shape = try PlaygroundOutputSource(.init(outputFields: fields))
        guard !shape.declarations.isEmpty else { throw BenchError("Use View Swift for this dynamic schema.") }
        return "import FoundationModels\n\n" + shape.declarations
    }
}

private struct PlaygroundOutputSource {
    var declarations = ""
    var setup = ""
    var type = "String"
    var argument = ""

    /// Emit typed code for simple shapes. Preserve complex guides in the dynamic schema.
    init(_ features: EvaluationFeatureConfiguration) throws {
        let fields = features.outputFields
        guard !fields.isEmpty else { return }
        let schema = try EvaluationSchemaBuilder.schema(
            fields: fields, name: "EvaluationOutput", definitions: features.outputSchemaDefinitions,
            representNilExplicitlyInGeneratedContent: features.outputRepresentNilExplicitlyInGeneratedContent
        )
        if features.outputSchemaDefinitions.isEmpty, !features.outputRepresentNilExplicitlyInGeneratedContent,
           fields.allSatisfy(Self.supported) {
            type = "ModelOutput"
            var builder = GenerableSource()
            builder.declare(fields, name: type)
            declarations = builder.declarations
            argument = ", generating: \(type).self"
        } else {
            type = "GeneratedContent"
            let data = try JSONEncoder().encode(schema)
            let literal = BenchRecipe.literal(String(decoding: data, as: UTF8.self))
            setup = "    let schema = try JSONDecoder().decode(GenerationSchema.self, from: Data(\(literal).utf8))\n"
            argument = ", schema: schema"
        }
    }

    /// Avoid silently dropping a constraint, a choice, a custom null policy or a reusable definition.
    private static func supported(_ field: EvaluationSchemaField) -> Bool {
        guard field.constraints == .init(), !field.representNilExplicitlyInGeneratedContent else { return false }
        switch field.type {
        case .string, .integer, .number, .boolean: return true
        case .array, .object: return !field.children.isEmpty && field.children.allSatisfy(supported)
        default: return false
        }
    }
}

private struct GenerableSource {
    var declarations = ""
    private var nextObject = 0

    /// Emit nested types before their owner, using compiler-safe synthetic names for unusual JSON keys.
    mutating func declare(_ fields: [EvaluationSchemaField], name: String, description: String = "") {
        var properties = [String]()
        for (index, field) in fields.enumerated() {
            let type = swiftType(field)
            let identifier = Self.property(field.name, index: index)
            var guide = [String]()
            if identifier != field.name { guide.append("key: " + BenchRecipe.literal(field.name)) }
            if !field.description.isEmpty { guide.append("description: " + BenchRecipe.literal(field.description)) }
            if !guide.isEmpty { properties.append("    @Guide(\(guide.joined(separator: ", ")))") }
            properties.append("    var \(identifier): \(type)\(field.isOptional ? "?" : "")")
        }
        let metadata = description.isEmpty ? "" : "(description: \(BenchRecipe.literal(description)))"
        declarations += "@Generable\(metadata)\nstruct \(name) {\n" + properties.joined(separator: "\n") + "\n}\n\n"
    }

    /// Validate ordinary property spelling independently of schema validation. Remap Swift keywords and macro members.
    private static func property(_ key: String, index: Int) -> String {
        let reserved: Set<String> = [
            "associatedtype", "class", "deinit", "enum", "extension", "fileprivate", "func", "import", "init", "inout",
            "internal", "let", "open", "operator", "private", "precedencegroup", "protocol", "public", "rethrows",
            "static", "struct", "subscript", "typealias", "var", "break", "case", "catch", "continue", "default",
            "defer", "do", "else", "fallthrough", "for", "guard", "if", "in", "repeat", "return", "switch",
            "where", "while", "as", "any", "false", "is", "nil", "self", "some", "super", "throw", "throws",
            "true", "try", "await", "async", "isolated", "nonisolated", "generatedContent", "generationSchema",
            "partiallyGenerated", "description", "hashValue", "type", "actor", "macro", "package", "borrowing", "consuming"
        ]
        guard key.wholeMatch(of: /[a-z][A-Za-z0-9_]*/) != nil, !reserved.contains(key) else { return "_value\(index + 1)" }
        return key
    }

    /// The source builder is only used after validating the complete schema and array item count.
    private mutating func swiftType(_ field: EvaluationSchemaField) -> String {
        switch field.type {
        case .string: return "String"
        case .integer: return "Int"
        case .number: return "Double"
        case .boolean: return "Bool"
        case .array: return "[\(swiftType(field.children[0]))]"
        case .object:
            nextObject += 1
            let name = "ModelDetail\(nextObject)"
            declare(field.children, name: name, description: field.description)
            return name
        default: preconditionFailure("Unsupported schema routed to static output")
        }
    }
}
