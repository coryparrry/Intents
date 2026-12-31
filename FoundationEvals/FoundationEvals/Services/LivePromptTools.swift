import Foundation
import os
import Photos
import Contacts
import EventKit
import CoreLocation

enum LivePromptTools {
    /// Resolve one authorized read. Never let an outbound call share a session with private data.
    static func read(_ kind: PromptTool, _ query: String, _ settings: PromptToolSettings,
                     _ approve: PromptApproval) async throws -> String {
        try Task.checkCancellation()
        guard settings.live, settings.enabled.contains(kind),
              settings.enabled.count == 1 || !settings.enabled.contains(where: \.external) else {
            throw PromptToolError("Check the selected real tools.")
        }
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        switch kind {
        case .photos: return try await photos(keyword)
        case .calendar: return try await agenda()
        case .contacts: return try await contacts(keyword)
        case .reminders: return try await reminders(keyword)
        case .files:
            guard let folder = settings.directory, folder.isFileURL else { throw PromptToolError("Choose a folder.") }
            return try files(folder, keyword)
        case .location: return try await PromptLocation().read()
        case .custom, .web: return try await PromptToolNetwork.fetch(kind, query, settings, approve)
        }
    }

    /// Report an empty search explicitly instead of leaving the model to infer it.
    static func results(_ lines: [String]) -> String {
        lines.isEmpty ? "No matches found." : lines.prefix(10).joined(separator: "\n")
    }

    /// Search regular album titles only. Do not access assets or return identifiers.
    private static func photos(_ query: String) async throws -> String {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard status == .authorized || status == .limited else { throw PromptToolError("Photos access denied.") }
        try Task.checkCancellation()
        let collections = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: nil)
        var lines = [String]()
        for i in 0..<min(collections.count, 5000) {
            try Task.checkCancellation()
            if let name = collections.object(at: i).localizedTitle,
               query.isEmpty || name.localizedStandardContains(query) { lines.append(name) }
            if lines.count == 10 { break }
        }
        return results(lines)
    }

    /// Return only the matched names and first phone numbers.
    private static func contacts(_ query: String) async throws -> String {
        guard !query.isEmpty else { throw PromptToolError("Supply a contact name.") }
        let store = CNContactStore()
        guard try await store.requestAccess(for: .contacts) else { throw PromptToolError("Contacts access denied.") }
        try Task.checkCancellation()
        let request = CNContactFetchRequest(keysToFetch: [CNContactGivenNameKey, CNContactFamilyNameKey, CNContactPhoneNumbersKey] as [CNKeyDescriptor])
        request.predicate = CNContact.predicateForContacts(matchingName: query)
        var lines = [String]()
        try store.enumerateContacts(with: request) { contact, stop in
            lines.append("\(contact.givenName) \(contact.familyName) · \(contact.phoneNumbers.first?.value.stringValue ?? "No phone")")
            if lines.count == 10 || Task.isCancelled { stop.pointee = true }
        }
        return results(lines)
    }

    /// Merge overlapping busy intervals and show gaps without exposing notes, locations or attendees.
    private static func agenda() async throws -> String {
        let store = EKEventStore()
        guard try await store.requestFullAccessToEvents() else { throw PromptToolError("Calendar access denied.") }
        try Task.checkCancellation()
        let now = Date()
        let end = now.addingTimeInterval(86400)
        let predicate = store.predicateForEvents(withStart: now, end: end, calendars: nil)
        let events = store.events(matching: predicate).filter { $0.availability != .free && $0.status != .canceled }
        return intervals(events.map { ($0.startDate, $0.endDate, $0.title ?? "Busy") }, now, end)
    }

    /// Clip to the requested window and stop before reporting any unverified free time.
    static func intervals(_ events: [(Date, Date, String)], _ start: Date, _ end: Date) -> String {
        var cursor = start
        var lines = [String]()
        for (from, to, title) in events.sorted(by: { $0.0 < $1.0 }) where to > start && from < end {
            if from > cursor { lines.append("Free \(cursor.formatted()) – \(from.formatted())") }
            lines.append("Busy \(max(start, from).formatted()) – \(min(end, to).formatted()) · \(title)")
            cursor = max(cursor, to)
            if lines.count > 10 { break }
        }
        if cursor < end { lines.append("Free \(cursor.formatted()) – \(end.formatted())") }
        let full = lines.joined(separator: "\n")
        guard lines.count > 10 || full.utf8.count > 2048 else { return full }
        // Preserve complete intervals. Never imply the remaining time was checked.
        var partial = ["Agenda truncated. Check Calendar for remaining events."]
        for line in lines.prefix(9) {
            guard partial.joined(separator: "\n").utf8.count + 1 + line.utf8.count <= 2048 else { break }
            partial.append(line)
        }
        if partial.last?.hasPrefix("Free ") == true { partial.removeLast() }
        return partial.joined(separator: "\n")
    }

    /// Search open reminders and treat date-only reminders as due at the end of their day.
    @MainActor private static func reminders(_ query: String) async throws -> String {
        let store = EKEventStore()
        guard try await store.requestFullAccessToReminders() else { throw PromptToolError("Reminders access denied.") }
        try Task.checkCancellation()
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        return try await fetchReminders(query) { receive in
            let token = store.fetchReminders(matching: predicate, completion: receive)
            return { store.cancelFetchRequest(token) }
        }
    }

    /// Allow a delayed reminder fetch to be exercised without granting personal access.
    @MainActor static func fetchReminders(_ query: String,
        start: (@escaping @Sendable ([EKReminder]?) -> Void) -> () -> Void) async throws -> String {
        try Task.checkCancellation()
        let stopped = OSAllocatedUnfairLock(initialState: false)
        let (stream, continuation) = AsyncThrowingStream<String, Error>.makeStream()
        let cancel = start { items in
            guard let items else {
                continuation.finish(throwing: PromptToolError("Could not load reminders."))
                return
            }
            var lines = [String]()
            for item in items {
                if stopped.withLock({ $0 }) { return }
                let title = item.title ?? "Untitled"
                let due = item.dueDateComponents
                let date = due.flatMap { ($0.calendar ?? Calendar.current).date(from: $0) }
                let cutoff = due?.hour == nil ? Calendar.current.startOfDay(for: Date()) : Date()
                let late = date.map { $0 < cutoff } ?? false
                if query.lowercased() == "overdue" ? late : (query.isEmpty || title.localizedStandardContains(query)) {
                    lines.append("\(late ? "Overdue" : "Open") · \(title) · \(date?.formatted() ?? "No date")")
                }
                if lines.count == 10 { break }
            }
            continuation.yield(results(lines))
            continuation.finish()
        }
        // EventKit suppresses the callback when cancelled. The stream independently unblocks the waiter.
        defer {
            stopped.withLock { $0 = true }
            if Task.isCancelled { cancel() }
        }
        for try await value in stream {
            try Task.checkCancellation()
            return value
        }
        throw CancellationError()
    }

    /// Enumerate visible names under the user-selected root without following links or reading files.
    static func files(_ folder: URL, _ query: String) throws -> String {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey]
        var failed = false
        guard let entries = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles, .skipsPackageDescendants], errorHandler: { _, _ in failed = true; return false })
        else { throw PromptToolError("Folder unavailable.") }
        var files = [(name: String, modified: Date?)]()
        var limited = false
        for (i, item) in entries.enumerated() {
            try Task.checkCancellation()
            if i >= 5000 { limited = true; break }
            guard let url = item as? URL else { continue }
            let values = try url.resourceValues(forKeys: keys)
            if values.isSymbolicLink == true { entries.skipDescendants(); continue }
            if values.isRegularFile == true && (query.isEmpty || url.lastPathComponent.localizedStandardContains(query)) {
                files.append((url.lastPathComponent, values.contentModificationDate))
            }
        }
        if failed { throw PromptToolError("Folder search incomplete. Check access.") }
        let ordered = files.sorted { ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast) }
        let names = ordered.prefix(10).map { "\($0.name) · modified \($0.modified?.ISO8601Format() ?? "unknown")" }
        return (limited ? "Partial search of 5,000 entries.\n" : "") + results(names)
    }
}

/// Retain the location delegate through exactly one fix, cancellation or timeout.
@MainActor private final class PromptLocation: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<String, Error>?

    /// Request a one-shot location on the main run loop and release the delegate on every exit.
    func read() async throws -> String {
        let timer = Task {
            try await Task.sleep(for: .seconds(20))
            finish(.failure(PromptToolError("Location timed out.")))
        }
        defer { timer.cancel(); manager.delegate = nil; manager.stopUpdatingLocation() }
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                self.continuation = continuation
                manager.desiredAccuracy = kCLLocationAccuracyKilometer
                manager.delegate = self
                manager.requestLocation()
            }
        } onCancel: {
            Task { @MainActor in self.finish(.failure(CancellationError())) }
        }
    }

    /// Ignore late delegate callbacks after a terminal event.
    private func finish(_ result: Result<String, Error>) {
        continuation?.resume(with: result)
        continuation = nil
    }

    /// Round returned coordinates before passing them to the on-device session.
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let fix = locations.last, fix.horizontalAccuracy >= 0 else { return }
        let point = String(format: "%.2f, %.2f", fix.coordinate.latitude, fix.coordinate.longitude)
        Task { @MainActor in finish(.success(point)) }
    }

    /// Avoid returning system diagnostics or precise coordinates on failure.
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in finish(.failure(PromptToolError("Location unavailable. Check Location Services."))) }
    }
}
