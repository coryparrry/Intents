import SwiftUI
import UniformTypeIdentifiers

struct PromptToolsView: View {
    let check: PromptCheck
    let allowLoad: Bool
    let inputNotice: String?
    let finish: ((Bool) -> Void)?
    @State private var settings: PromptToolSettings
    @State private var folder = false
    @State private var importing = false
    @State private var imported: (PromptCheckInput, PromptToolSettings)?
    @State private var message: String?
    @Environment(\.dismiss) private var dismiss

    /// Stage settings until Done, so cancelling a change preserves the current trace.
    init(check: PromptCheck, allowLoad: Bool = true, inputNotice: String? = nil, finish: ((Bool) -> Void)? = nil) {
        self.allowLoad = allowLoad
        self.inputNotice = inputNotice
        self.finish = finish
        self.check = check
        _settings = State(initialValue: check.tools)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Prompt tools").font(.title2.bold())
                Spacer()
                if allowLoad { Button("Load simulated check…") { importing = true } }
            }
            if let inputNotice {
                Text(inputNotice).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Picker("Data", selection: $settings.live) {
                Text("Simulated").tag(false)
                Text("Real").tag(true)
            }.pickerStyle(.segmented)
            Text(settings.live
                 ? "Only enable sources you trust. Intents asks before each run. Web and Custom each run alone."
                 : "Each tool returns your example for any query. No personal data or network access is needed.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(PromptTool.allCases, id: \.self) { kind in
                        tool(kind)
                        Divider()
                    }
                    if !settings.enabled.isEmpty {
                        Picker("Expected tool", selection: $settings.fixtures.required) {
                            Text("Any or none").tag(nil as PromptTool?)
                            ForEach(PromptTool.allCases.filter(settings.enabled.contains), id: \.self) { kind in
                                Text(kind.rawValue + " only").tag(Optional(kind))
                            }
                        }
                        if settings.fixtures.required != nil {
                            TextField("Expected query (optional, exact)", text: $settings.fixtures.query)
                        }
                    }
                }.padding(.trailing, 12)
            }
            if let message { Text(message).foregroundStyle(.red) }
            HStack {
                Button("Turn all off") { settings = PromptToolSettings() }
                Spacer()
                Button("Cancel") { close(check.applyPicker(nil)) }.keyboardShortcut(.cancelAction)
                Button(finish == nil ? "Done" : "Continue") {
                    close(check.applyPicker(settings))
                }.keyboardShortcut(.defaultAction)
            }
        }
        .textFieldStyle(.roundedBorder).padding(22).frame(width: 540, height: 560)
        .fileImporter(isPresented: $folder, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { settings.directory = url }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            do {
                let handle = try FileHandle(forReadingFrom: result.get())
                defer { try? handle.close() }
                imported = try PromptToolSettings.load(handle.read(upToCount: 512 * 1024 + 1) ?? Data())
            } catch { message = "Choose a valid simulated check under 512 KiB." }
        }
        .confirmationDialog("Replace the temporary prompt, tools and replies?",
                            isPresented: Binding(get: { imported != nil }, set: { if !$0 { imported = nil } }),
                            titleVisibility: .visible, presenting: imported) { loaded in
            Button("Load simulated check", role: .destructive) {
                close(check.applyPicker(loaded.1, replacing: loaded.0))
            }
        }
    }

    /// Use the same picker both as an Overview sheet and as the first step of a contextual run.
    private func close(_ changed: Bool) {
        if let finish { finish(changed) } else { dismiss() }
    }

    /// Show the relevant permission or fixture beside each selected capability.
    @ViewBuilder private func tool(_ kind: PromptTool) -> some View {
        let enabled = settings.enabled.contains(kind)
        Toggle(isOn: Binding(get: { settings.enabled.contains(kind) }, set: { selected in
            if selected { settings.fixtures.enabled.insert(kind) }
            else {
                settings.fixtures.enabled.remove(kind)
                if settings.fixtures.required == kind { settings.fixtures.required = nil; settings.fixtures.query = "" }
            }
        })) {
            Text(kind.rawValue).fontWeight(.medium)
        }
        if enabled {
            VStack(alignment: .leading, spacing: 6) {
                if kind == .custom {
                    TextField("Function name", text: $settings.fixtures.customName)
                    TextField("When to use this function", text: $settings.fixtures.customHelp)
                } else {
                    Text(kind.info.help).foregroundStyle(.secondary)
                }
                if !settings.live {
                    Toggle("Simulate failure", isOn: Binding(get: { settings.fixtures.failures.contains(kind) }, set: { value in
                        if value { settings.fixtures.failures.insert(kind) } else { settings.fixtures.failures.remove(kind) }
                    }))
                    if !settings.fixtures.failures.contains(kind) {
                        TextField("Simulated result", text: Binding(get: { settings.fixtures.reply(kind) },
                            set: { settings.fixtures.replies[kind] = $0 }), axis: .vertical).lineLimit(1...5)
                    }
                } else if kind == .files {
                    Button("Choose folder…") { folder = true }
                    if let path = settings.directory?.path { Text(verbatim: path).font(.caption) }
                } else if kind == .custom {
                    TextField("Local HTTP endpoint", text: $settings.endpoint)
                    Text("POST sends a JSON query. A local service can perform actions. Use a trusted read-only handler.")
                        .foregroundStyle(.secondary)
                }
            }.padding(.leading, 23)
        }
    }
}

struct PromptToolOutput: View {
    let result: PromptToolResult

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            HStack {
                Text("Tool calls · \(result.traces.count)").font(.headline)
                Spacer()
                if result.error == nil, result.reply != nil, let passed = result.passed {
                    Label(passed ? "Match" : "Miss", systemImage: passed ? "checkmark.circle" : "xmark.circle")
                }
            }
            if result.traces.isEmpty { Text("The model didn’t call a tool.").foregroundStyle(.secondary) }
            ForEach(result.traces) { call in
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(call.toolName) · \(call.outcome.rawValue)").fontWeight(.medium)
                    Text(verbatim: call.argumentsJSON).font(.callout.monospaced())
                    Text(verbatim: call.output ?? call.errorDescription ?? "No output")
                }.padding(10).frame(maxWidth: .infinity, alignment: .leading).workspaceInset()
            }
            if let reply = result.reply {
                Text("Model reply").font(.headline)
                Text(verbatim: reply)
            }
            if let error = result.error { Text(verbatim: error).foregroundStyle(.red) }
        }.textSelection(.enabled)
    }
}
