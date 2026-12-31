import Foundation
import CoreFoundation

/// Bound the actual read, including when metadata changes during the product snapshot.
package func readNativeInput(_ url: URL, overflow: MacIntentTestingError) throws -> Data {
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    return try readNativeInput(handle, overflow: overflow)
}

/// Consume at most one byte past the limit, without depending on a prior file-size query.
func readNativeInput(_ handle: FileHandle, overflow: MacIntentTestingError) throws -> Data {
    let limit = 16 * 1024 * 1024
    let data = try handle.read(upToCount: limit + 1) ?? Data()
    guard data.count <= limit else { throw overflow }
    return data
}

extension MacIntentCatalog {
    /// Compiled metadata is a best-effort discovery index, not proof that the
    /// system runtime can invoke an action. Apple does not expose iterable definitions.
    /// Reads the current Info.plist directly so rebuilding an app at the same path cannot reuse Foundation's cached bundle metadata.
    /// - Returns: Discovered actions bound to a captured identity of the compiled native Mac app.
    /// - Throws: Invalid bundle, unavailable/unsupported metadata, changed build evidence, or file-read errors.
    public static func load(appURL: URL) throws -> MacIntentCatalog {
        let appURL = appURL.standardizedFileURL.resolvingSymlinksInPath()
        let infoURL = appURL.appendingPathComponent("Contents/Info.plist")
        guard appURL.pathExtension == "app",
              let infoData = try? Data(contentsOf: infoURL),
              let info = try? PropertyListSerialization.propertyList(from: infoData, options: [], format: nil) as? [String: Any],
              info["CFBundlePackageType"] as? String == "APPL",
              let identifier = info["CFBundleIdentifier"] as? String, !identifier.isEmpty,
              let executableName = info["CFBundleExecutable"] as? String, !executableName.isEmpty,
              executableName != ".", executableName != "..",
              !executableName.contains("/"), !executableName.contains("\0") else {
            throw MacIntentTestingError("Choose a compiled macOS .app with a bundle identifier and executable.", code: .notMacApplication)
        }
        guard FileManager.default.fileExists(atPath: appURL.appendingPathComponent("Contents/MacOS").path),
              info["LSRequiresIPhoneOS"] as? Bool != true else {
            throw MacIntentTestingError("Only native macOS application bundles are supported.", code: .notMacApplication)
        }
        let executable = appURL.appendingPathComponent("Contents/MacOS").appendingPathComponent(executableName)
            .standardizedFileURL.resolvingSymlinksInPath()
        guard executable.path.hasPrefix(appURL.path + "/"),
              FileManager.default.isExecutableFile(atPath: executable.path) else {
            throw MacIntentTestingError("The app's executable must be an executable file inside its bundle.")
        }
        let metadata = appURL.appendingPathComponent("Contents/Resources/Metadata.appintents/extract.actionsdata")
        let data: Data
        let overflow = MacIntentTestingError("The app’s App Intents metadata is too large to inspect.", code: .unsupportedActions)
        do { data = try readNativeInput(metadata, overflow: overflow) }
        catch let error as MacIntentTestingError { throw error }
        catch let error as CocoaError where [.fileReadNoSuchFile, .fileNoSuchFile].contains(error.code) {
            throw MacIntentTestingError("This build does not include App Intents. Build the Mac app with your Siri actions, then choose that updated build.", code: .missingActions)
        } catch {
            throw MacIntentTestingError("The app’s Siri actions could not be read. Choose the app again to grant access. \(error.localizedDescription)", code: .unreadableActions)
        }
        let decoded = try decode(data: data, bundleIdentifier: identifier, appURL: appURL)
        let identity = try MacIntentProductIdentity.capture(appURL)
        guard try readNativeInput(metadata, overflow: overflow) == data, try Data(contentsOf: infoURL) == infoData else {
            throw MacIntentTestingError("The app's metadata changed while its catalog was being read. Select the app again.")
        }
        return .init(bundleIdentifier: identifier, appURL: appURL, actions: decoded.actions, productIdentity: identity)
    }

    /// Parses version-one compiled action metadata, rejecting malformed actions, parameters, duplicates, or an empty catalog.
    static func decode(data: Data, bundleIdentifier: String, appURL: URL) throws -> MacIntentCatalog {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let version = root["version"] as? NSNumber, CFGetTypeID(version) != CFBooleanGetTypeID(), version == 1,
              let definitions = root["actions"] as? [String: Any] else {
            throw MacIntentTestingError("Unsupported compiled App Intents metadata schema; expected version 1 and an actions object.", code: .unsupportedActions)
        }
        var enums: [String: [String]] = [:]
        for item in root["enums"] as? [[String: Any]] ?? [] {
            guard let id = item["identifier"] as? String, let cases = item["cases"] as? [[String: Any]] else { continue }
            enums[id] = cases.compactMap { $0["identifier"] as? String }
        }
        var actions: [MacIntentAction] = []
        for key in definitions.keys.sorted() {
            guard let raw = definitions[key] as? [String: Any],
                  let id = raw["identifier"] as? String, id == key, !id.isEmpty,
                  let parameters = raw["parameters"] as? [[String: Any]] else {
                throw MacIntentTestingError("Malformed action metadata for \(key).")
            }
            var parsed: [MacIntentParameter] = []
            for p in parameters {
                guard let name = p["name"] as? String, !name.isEmpty,
                      let optional = p["isOptional"] as? Bool,
                      let valueType = p["valueType"] as? [String: Any] else {
                    throw MacIntentTestingError("Malformed parameter metadata in \(key).")
                }
                let enumID = ((valueType["linkEnumeration"] as? [String: Any])?["wrapper"] as? [String: Any])?["identifier"] as? String
                let entityID = ((valueType["entity"] as? [String: Any])?["wrapper"] as? [String: Any])?["typeName"] as? String
                let metadata = p["typeSpecificMetadata"] as? [Any] ?? []
                let hasDefault = metadata.contains { ($0 as? String) == "LNValueTypeSpecificMetadataKeyDefaultValue" }
                parsed.append(.init(id: name, name: title(p["title"]) ?? name,
                                    type: enumID == nil ? typeName(valueType) : "Enum",
                                    required: !optional && !hasDefault,
                                    enumIdentifier: enumID, enumCases: enumID.flatMap { enums[$0] } ?? [],
                                    entityIdentifier: entityID))
            }
            guard Set(parsed.map(\.id)).count == parsed.count else { throw MacIntentTestingError("Duplicate parameter identifiers in \(key).") }
            actions.append(.init(id: id, title: title(raw["title"]) ?? id, parameters: parsed,
                                 outputType: typeName(raw["outputType"] as? [String: Any] ?? [:])))
        }
        guard !actions.isEmpty else { throw MacIntentTestingError("The app's compiled metadata contains no App Intent definitions.", code: .missingActions) }
        return .init(bundleIdentifier: bundleIdentifier, appURL: appURL, actions: actions)
    }

    /// Extracts the localization key used as a metadata title when that object is present.
    private static func title(_ raw: Any?) -> String? { (raw as? [String: Any])?["key"] as? String }
    /// Maps supported integral primitive type identifiers to scalar Swift types and labels other metadata unsupported.
    private static func typeName(_ raw: [String: Any]) -> String {
        guard raw.count == 1, let primitive = raw["primitive"] as? [String: Any],
              let wrapper = primitive["wrapper"] as? [String: Any],
              let type = wrapper["typeIdentifier"] as? NSNumber,
              CFGetTypeID(type) != CFBooleanGetTypeID(),
              NSNumber(value: type.intValue) == type else { return "unsupported" }
        switch type.intValue {
        case 0: return "String"
        case 1: return "Bool"
        case 2: return "Int"
        case 7: return "Double"
        default: return "unsupported (primitive \(type))"
        }
    }
}
