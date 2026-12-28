import AppKit
import SwiftUI
import Testing
@testable import FoundationEvals

@MainActor
struct EntryPresentationTests {
    /// Missing SF Symbols silently render a gap on the drop page and in the sidebar.
    @Test(arguments: [ProjectDiscovery.symbol, "text.bubble", "waveform", "folder", "app.badge.checkmark"])
    func entrySymbols(name: String) {
        #expect(NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil)
    }

    /// Check the actual SwiftUI controls in a hidden window, without opening the user's workspace.
    @Test(arguments: [false, true])
    func hosting(dark: Bool) async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = EvaluationStore(supportDirectory: root)
        let original = store.suite
        let session = PlaygroundSession()
        session.draft.prompt = "Which city should the bag go to after the correction?"
        session.draft.compare = true
        session.draft.primary = .tagging
        session.draft.secondary = dark ? .general : .cloud
        if dark {
            session.draft.instructions = "Reply with the city name."
            session.draft.turns = [.init(prompt: "Send my bag to Lyon. Correction, send it to Paris.")]
            session.draft.limit = 256
        }
        let discovery = ProjectDiscovery()
        if dark {
            let folder = root.appending(path: "Orders")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let code = "struct Buy: AppIntent {}\n@Generable struct Order {}\nlet session = LanguageModelSession()"
            try Data(code.utf8).write(to: folder.appending(path: "Orders.swift"))
            discovery.inspect(folder)
            for _ in 0..<250 where discovery.scanning { try await Task.sleep(for: .milliseconds(20)) }
            try #require(discovery.inventory?.findings.count == 3)
        }
        let bounds = NSRect(x: 0, y: 0, width: dark ? 980 : 680, height: 660)
        let runners = DeveloperRunnerStore(evaluationStore: store, desktopID: UUID(), runnerSnapshots: { [] })
        let screens: [(String, AnyView)] = [
            ("Overview", AnyView(WorkspaceOverviewView(store: store).environment(runners))),
            ("Prompt", AnyView(PlaygroundView(store: store, session: PlaygroundSession()))),
            ("Playground", AnyView(PlaygroundView(store: store, session: session))),
            ("Save", AnyView(PlaygroundSaveSheet(store: store, item: .init(project: store.selectedProjectID, input: session.draft)))),
            ("Discovery", AnyView(ProjectDiscoveryView(model: discovery, store: store)))
        ]
        for (name, screen) in screens {
            let host = NSHostingView(rootView: screen
                .frame(width: bounds.width, height: bounds.height, alignment: .topLeading)
                .background(WorkspaceStyle.detailBackground)
                .environment(\.colorScheme, dark ? .dark : .light))
            let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: bounds.width, height: bounds.height),
                                  styleMask: [.borderless], backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.isReleasedWhenClosed = false
            window.contentView = host
            defer { window.orderOut(nil); window.contentView = nil }
            try #require(NSScreen.screens.allSatisfy { !$0.frame.intersects(window.frame) })
            window.orderBack(nil)
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(100))
            window.displayIfNeeded()
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.layoutSubtreeIfNeeded()
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let png = try #require(bitmap.representation(using: .png, properties: [:]))
            #expect(png.count > 4_000)
            Attachment.record(png, named: "\(name)-\(dark ? "dark" : "light").png")
        }
        #expect(store.suite == original && store.runs.isEmpty)
    }

    /// Deliver the default button click to the sheet in an isolated window. Failures must stay in the sheet.
    @Test(arguments: PlaygroundModel.allCases, [true, false])
    func saveButton(model: PlaygroundModel, valid: Bool) throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = EvaluationStore(supportDirectory: root)
        let original = store.suite
        var draft = PlaygroundDraft()
        draft.primary = model
        draft.prompt = valid ? "Give me a city" : ""
        let request = PlaygroundSaveRequest(project: store.selectedProjectID, input: draft)
        let host = NSHostingView(rootView: PlaygroundSaveSheet(store: store, item: request))
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -20_000, y: -20_000), size: host.fittingSize),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.orderOut(nil); window.contentView = nil }
        try #require(NSScreen.screens.allSatisfy { !$0.frame.intersects(window.frame) })
        window.orderBack(nil)
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        let initialHeight = host.fittingSize.height
        let point = NSPoint(x: host.bounds.width - 65, y: 36)
        for (index, type) in [NSEvent.EventType.leftMouseDown, .leftMouseUp].enumerated() {
            let event = try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                eventNumber: index + 1, clickCount: 1, pressure: index == 0 ? 1 : 0))
            window.sendEvent(event)
        }
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        #expect(store.notice == nil)
        if valid {
            #expect(store.suite.cases.first?.prompt == draft.prompt)
            #expect(store.selection == .suite)
        } else {
            #expect(store.suite == original)
            #expect(host.fittingSize.height > initialHeight)
        }
    }
}
