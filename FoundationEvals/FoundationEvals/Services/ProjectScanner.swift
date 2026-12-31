import CryptoKit
import Foundation

struct ProjectInventory: Sendable {
    let name: String
    let root: URL
    var files = 0
    var skipped = 0
    var limited = false
    var findings: [SwiftFinding] = []
    var promptFiles: [String: Data] = [:]
}

/// Resolves local Xcode groups and explicit folder selections. External file references are never followed.
enum ProjectScanner {
    private static let excluded = Set(["DerivedData", "build", "Build", "Carthage", "Pods", "SourcePackages", "node_modules", "vendor"])
    private static let maximumFiles = 4_000
    private static let maximumFindings = 2_000
    private static let maximumEntries = 40_000

    /// Stops directory traversal before reading a link, hidden component or sibling beyond the granted root.
    static func permitted(_ file: URL, under root: URL) -> Bool {
        let base = root.standardizedFileURL.pathComponents
        let parts = file.standardizedFileURL.pathComponents
        guard file.isFileURL, parts.starts(with: base), parts.count <= base.count + 64 else { return false }
        var current = root
        for part in parts.dropFirst(base.count) {
            guard !part.hasPrefix("."), !excluded.contains(part) else { return false }
            current.append(path: part)
            guard (try? current.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == false else { return false }
        }
        return true
    }

    /// Runs off the main actor. A project selects its groups while choosing a folder explicitly scans its Swift tree.
    static func scan(_ selection: URL, maximumBytes: Int = 64 * 1_024 * 1_024) throws -> ProjectInventory {
        let access = selection.startAccessingSecurityScopedResource()
        defer { if access { selection.stopAccessingSecurityScopedResource() } }
        guard selection.isFileURL, try selection.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true,
              try selection.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
            throw EvaluationStoreError.invalidSuite("Choose a local Xcode project or source folder.")
        }
        let project = selection.pathExtension == "xcodeproj"
        let root = (project ? selection.deletingLastPathComponent() : selection).standardizedFileURL.resolvingSymlinksInPath()
        guard root.pathComponents.count > 1, !["xcworkspace", "app"].contains(selection.pathExtension) else {
            throw EvaluationStoreError.invalidSuite("Select the .xcodeproj inside this workspace or choose its source folder.")
        }
        var inventory = ProjectInventory(name: selection.lastPathComponent, root: root)
        var bytes = 0, visited = Set<String>()
        var files = [URL]()
        if project {
            let manifest = root.appending(path: selection.lastPathComponent).appending(path: "project.pbxproj")
            guard permitted(manifest, under: root) else { throw EvaluationStoreError.invalidSuite("Cannot open project.pbxproj.") }
            files = try references(manifest, root: root, inventory: &inventory)
        } else { files = [root] }
        var examined = 0
        while let item = files.popLast() {
            try Task.checkCancellation()
            examined += 1
            if examined > maximumEntries || inventory.files >= maximumFiles || inventory.findings.count >= maximumFindings {
                inventory.limited = true
                break
            }
            guard visited.insert(item.path).inserted else { continue }
            guard permitted(item, under: root) else { inventory.skipped += 1; continue }
            do {
                let values = try item.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey, .fileSizeKey, .isPackageKey])
                if values.isDirectory == true {
                    guard item == root || values.isPackage != true else { continue }
                    var unreadable = false
                    guard let entries = FileManager.default.enumerator(at: item, includingPropertiesForKeys: nil,
                        options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants],
                        errorHandler: { _, _ in unreadable = true; return false }) else {
                        inventory.skipped += 1
                        continue
                    }
                    let available = maximumEntries - examined - files.count
                    var children = [URL]()
                    for case let child as URL in entries {
                        try Task.checkCancellation()
                        guard children.count < available else { inventory.limited = true; break }
                        children.append(child)
                    }
                    if unreadable { inventory.skipped += 1 }
                    files.append(contentsOf: children.sorted { $0.path > $1.path })
                } else if values.isRegularFile == true && item.pathExtension == "swift" {
                    let budget = min(1_048_576, maximumBytes - bytes)
                    guard let size = values.fileSize, size <= 1_048_576 else { inventory.skipped += 1; continue }
                    guard size <= budget else { inventory.skipped += 1; inventory.limited = true; continue }
                    let data = try EvaluationAttachmentStorage.readCaseImportFile(at: item, maximumBytes: budget)
                    bytes += data.count
                    guard let source = String(data: data, encoding: .utf8) else { inventory.skipped += 1; continue }
                    inventory.files += 1
                    let relative = item.standardizedFileURL.pathComponents
                        .dropFirst(root.standardizedFileURL.pathComponents.count).joined(separator: "/")
                    let matches = SwiftDiscovery.findings(in: source, file: relative)
                    let slots = maximumFindings - inventory.findings.count
                    if matches.count > slots { inventory.limited = true }
                    inventory.findings.append(contentsOf: matches.prefix(slots))
                    if matches.prefix(slots).contains(where: { $0.kind == .prompt || $0.kind == .instructions }) {
                        inventory.promptFiles[relative] = Data(SHA256.hash(data: data))
                    }
                }
            } catch is CancellationError { throw CancellationError() }
            catch { inventory.skipped += 1 }
        }
        try Task.checkCancellation()
        return inventory
    }

    /// Reopen just the explicitly selected source file. A moved or edited file requires a fresh scan.
    static func preview(_ finding: SwiftFinding, in inventory: ProjectInventory) throws -> SwiftPromptLiteral? {
        let root = inventory.root
        let file = root.appending(path: finding.file)
        let moved = EvaluationStoreError.invalidSuite("The source changed or moved. Scan the project again.")
        guard inventory.findings.contains(finding), let fingerprint = inventory.promptFiles[finding.file],
              root.resolvingSymlinksInPath().standardizedFileURL.path == root.standardizedFileURL.path,
              permitted(file, under: root) else { throw moved }
        let data = try EvaluationAttachmentStorage.readCaseImportFile(at: file, maximumBytes: 1_048_576)
        guard Data(SHA256.hash(data: data)) == fingerprint, let source = String(data: data, encoding: .utf8) else {
            throw moved
        }
        try Task.checkCancellation()
        return SwiftDiscovery.literal(for: finding, in: source)
    }

    /// Reads the project as a property list. Build settings, scripts and external paths are deliberately not evaluated.
    private static func references(_ manifest: URL, root: URL, inventory: inout ProjectInventory) throws -> [URL] {
        let data = try EvaluationAttachmentStorage.readCaseImportFile(at: manifest, maximumBytes: 8_388_608)
        guard let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let objects = plist["objects"] as? [String: [String: Any]], let project = plist["rootObject"] as? String,
              let group = objects[project]?["mainGroup"] as? String else {
            throw EvaluationStoreError.invalidSuite("Cannot read the Xcode groups. Choose a local source folder instead.")
        }
        var result = [URL]()
        var pending = [(group, root)]
        var seen = Set<String>()
        while let (key, parent) = pending.popLast() {
            try Task.checkCancellation()
            guard seen.insert(key).inserted, let object = objects[key] else { continue }
            let kind = object["isa"] as? String
            let path = object["path"] as? String ?? ""
            let tree = object["sourceTree"] as? String ?? "<group>"
            guard ["<group>", "SOURCE_ROOT"].contains(tree), !path.hasPrefix("/"), !path.contains("$(") else {
                if path.hasSuffix(".swift") { inventory.skipped += 1 }
                continue
            }
            let base = tree == "SOURCE_ROOT" ? root : parent
            let url = path.isEmpty ? base : base.appending(path: path).standardizedFileURL
            if kind == "PBXGroup" || kind == "PBXVariantGroup" {
                guard permitted(url, under: root) else { inventory.skipped += 1; continue }
                for child in object["children"] as? [String] ?? [] { pending.append((child, url)) }
            } else if kind == "PBXFileSystemSynchronizedRootGroup" ||
                        (kind == "PBXFileReference" && url.pathExtension == "swift") {
                result.append(url)
            }
        }
        return result
    }
}
