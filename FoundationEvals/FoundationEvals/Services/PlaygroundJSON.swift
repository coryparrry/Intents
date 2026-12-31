import Foundation

/// Infer a bounded response shape locally. The resulting fields never contain sample values.
enum PlaygroundJSON {
    static let example = """
    {
      "merchant": "Maple Cafe",
      "total": 8.50,
      "items": [
        { "name": "Coffee", "quantity": 2 },
        { "name": "Cake", "quantity": 1 }
      ]
    }
    """

    /// Collapse multiple objects in an array into a single item schema with optional missing properties.
    static func fields(from text: String) throws -> [EvaluationSchemaField] {
        guard text.utf8.count <= 32_768 else { throw BenchError("Use a JSON sample smaller than 32 KiB.") }
        guard let root = try? JSONSerialization.jsonObject(with: Data(text.utf8), options: [.fragmentsAllowed]),
              let object = root as? [String: Any], !object.isEmpty else {
            throw BenchError("Paste a JSON object with at least one named field.")
        }
        let result = try properties([object], path: "", depth: 1)
        if let issue = EvaluationFeatureConfiguration.schemaValidationIssue(fields: result, context: "Response") {
            throw BenchError(issue)
        }
        return result
    }

    /// Use a stable order and enforce the same property names and nesting limits as the suite editor.
    private static func properties(_ objects: [[String: Any]], path: String, depth: Int) throws -> [EvaluationSchemaField] {
        let names = Set(objects.flatMap(\.keys))
        guard !names.isEmpty, names.count <= EvaluationFeatureConfiguration.maximumOutputFields else {
            throw BenchError("Use 1–8 fields in \(path.isEmpty ? "the root object" : path).")
        }
        return try names.sorted().map { key in
            guard EvaluationIdentifier.isValid(key, maximumCharacters: EvaluationSchemaField.maximumNameCharacters) else {
                throw BenchError("Rename “\(key.prefix(64))” using letters, digits and underscores, starting with a letter or underscore.")
            }
            let child = path.isEmpty ? key : path + "." + key
            let values = objects.compactMap { $0[key] }.filter { !($0 is NSNull) }
            var field = try infer(values, name: key, path: child, depth: depth)
            field.isOptional = values.count < objects.count
            return field
        }
    }

    /// Widen integer and floating-point mixtures, but never conflate JSON booleans with 0 and 1.
    private static func infer(_ values: [Any], name: String, path: String, depth: Int) throws -> EvaluationSchemaField {
        guard depth <= EvaluationFeatureConfiguration.maximumSchemaDepth else {
            throw BenchError("Reduce nesting at \(path). The maximum depth is four.")
        }
        guard !values.isEmpty else { throw BenchError("Provide a non-null example for \(path).") }
        if let objects = values as? [[String: Any]] {
            return .init(name: name, type: .object, children: try properties(objects, path: path, depth: depth + 1))
        }
        if let arrays = values as? [[Any]] {
            let items = arrays.flatMap { $0 }
            guard !items.isEmpty, !items.contains(where: { $0 is NSNull }) else {
                throw BenchError("Give \(path) at least one item and omit null items.")
            }
            return .init(name: name, type: .array, children: [
                try infer(items, name: "item", path: path + "[]", depth: depth + 1)
            ])
        }
        if values.allSatisfy({ $0 is String }) { return .init(name: name, type: .string) }
        if let numbers = values as? [NSNumber] {
            let flags = numbers.map { CFGetTypeID($0) == CFBooleanGetTypeID() }
            if flags.allSatisfy({ $0 }) { return .init(name: name, type: .boolean) }
            if !flags.contains(true) {
                let integer = numbers.allSatisfy { Int($0.stringValue) != nil }
                return .init(name: name, type: integer ? .integer : .number)
            }
        }
        throw BenchError("Use one consistent type for \(path).")
    }
}

extension PlaygroundDraft {
    /// Replace the schema tree while preserving the user's root null policy, request and generation options.
    mutating func useSampleFields(_ fields: [EvaluationSchemaField]) {
        features.outputFields = fields
        features.outputSchemaDefinitions = []
    }
}
