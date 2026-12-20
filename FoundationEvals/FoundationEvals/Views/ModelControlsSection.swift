import SwiftUI
import FoundationModels

struct ModelControlsSection: View {
    @Bindable var store: EvaluationStore

    private var configuration: EvaluationModelConfiguration {
        store.draftSuite.modelConfiguration
    }

    var body: some View {
        EditorSection(
            "Model controls",
            description: "Choose a model and set the limits for each response.",
            showsHeader: false
        ) {
            VStack(alignment: .leading, spacing: 18) {
                providerAndReasoning
                Divider()
                decodingControls
                Divider()
                DisclosureGroup("Context and tool limits") {
                    contextAndToolControls.padding(.top, 12)
                }
                capabilitySummary
                Divider()
                DisclosureGroup("Advanced model options") {
                    ModelCustomizationSection(
                        configuration: $store.draftSuite.modelConfiguration,
                        supportsReasoning: store.selectedModelCapabilities.contains(.reasoning)
                    )
                    .padding(.top, 12)
                }
                Text("Saved advanced settings apply even when this section is collapsed.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .disabled(store.isRunning || store.isProcessingFiles)
        }
        .task(id: configuration.provider) {
            if configuration.provider == .privateCloudCompute {
                await store.refreshCloudMetadata()
            }
        }
    }

    private var providerAndReasoning: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Execution")
                .font(.headline)

            Picker("Model provider", selection: $store.draftSuite.modelConfiguration.provider) {
                ForEach(EvaluationModelProvider.allCases) { Text($0.title).tag($0) }
            }
            .accessibilityIdentifier("Model provider")
            .accessibilitySelectionActions(
                EvaluationModelProvider.allCases,
                selection: $store.draftSuite.modelConfiguration.provider,
                title: \.title
            )
            Text(configuration.provider.detail)
                .font(.caption)
                .foregroundStyle(.secondary)
            if configuration.provider == .customHTTP {
                CustomProviderControls(configuration: $store.draftSuite.modelConfiguration.customProviderSettings)
            } else if configuration.provider == .coreAI {
                CoreAIModelControls(
                    configuration: $store.draftSuite.modelConfiguration.coreAISettings,
                    status: store.coreAIControlStatus,
                    onLoad: { await store.loadCoreAIModel() }
                )
            } else if configuration.provider == .privateCloudCompute {
                CloudStatusCard(status: store.modelStatus, refreshing: store.isRefreshingCloud,
                                canRefresh: store.canRefreshCloudMetadata) {
                    Task { await store.refreshCloudMetadata() }
                }
            }
        }
    }

    private var decodingControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Generation")
                .font(.headline)

            VStack(alignment: .leading, spacing: 16) {
                LabeledContent("Sampling") {
                    Picker("Sampling", selection: $store.draftSuite.modelConfiguration.samplingMode) {
                        ForEach(EvaluationSamplingMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .accessibilitySelectionActions(
                        EvaluationSamplingMode.allCases,
                        selection: $store.draftSuite.modelConfiguration.samplingMode,
                        title: \.title
                    )
                    .labelsHidden()
                    .frame(width: 190)
                    .help("Sampling controls how the model chooses the next piece of text. Greedy uses the most likely choice. Random modes allow more variation.")
                }

                LabeledContent("Response limit") {
                    Picker("Response limit", selection: $store.draftSuite.modelConfiguration.maximumResponseTokens) {
                        ForEach([256, 512, 1_024, 2_048, 4_096], id: \.self) { limit in
                            Text("\(limit.formatted()) tokens").tag(limit)
                        }
                    }
                    .accessibilitySelectionActions(
                        [256, 512, 1_024, 2_048, 4_096],
                        selection: $store.draftSuite.modelConfiguration.maximumResponseTokens,
                        title: { "\($0.formatted()) tokens" }
                    )
                    .labelsHidden()
                    .frame(width: 150)
                    .help("The maximum response length in tokens. Tokens are pieces of text, often shorter than a word.")
                }
            }

            if configuration.samplingMode == .topK {
                Stepper("Top K: \(configuration.topK)", value: $store.draftSuite.modelConfiguration.topK, in: 1...1_000)
                    .help("Choose randomly from this many of the most likely next tokens.")
            } else if configuration.samplingMode == .probability {
                HStack(alignment: .firstTextBaseline) {
                    Text("Probability threshold")
                    Spacer()
                    Slider(value: $store.draftSuite.modelConfiguration.probabilityThreshold, in: 0.05...1, step: 0.05)
                        .accessibilityLabel("Probability threshold")
                        .help("Choose from likely tokens whose combined probability reaches this value. Lower values narrow the choices.")
                        .frame(width: 180)
                    Text(configuration.probabilityThreshold.formatted(.number.precision(.fractionLength(2))))
                        .monospacedDigit()
                        .frame(width: 38, alignment: .trailing)
                }
            }

            if configuration.samplingMode == .topK || configuration.samplingMode == .probability {
                Toggle("Use a fixed seed", isOn: $store.draftSuite.modelConfiguration.seedEnabled)
                    .help("Reuse the starting value for random choices to make repeated runs more consistent.")
                if configuration.seedEnabled {
                    TextField("Seed", value: $store.draftSuite.modelConfiguration.seed, format: .number)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 180)
                }
            }

            Toggle("Set temperature", isOn: $store.draftSuite.modelConfiguration.temperatureEnabled)
                .help("Lower values favor more likely choices. Higher values allow more varied responses.")
            if configuration.temperatureEnabled {
                HStack(alignment: .firstTextBaseline) {
                    Text("Temperature")
                    Spacer()
                    Slider(value: $store.draftSuite.modelConfiguration.temperature, in: 0...1, step: 0.05)
                        .accessibilityLabel("Temperature")
                        .frame(width: 180)
                    Text(configuration.temperature.formatted(.number.precision(.fractionLength(2))))
                        .monospacedDigit()
                        .frame(width: 38, alignment: .trailing)
                }
            }

            Text("Response limits can stop generation mid-sentence without an error. Greedy or seeded sampling improves repeatability but cannot guarantee identical output across model or OS versions.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var contextAndToolControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Context and references")
                .font(.headline)

            VStack(alignment: .leading, spacing: 16) {
                LabeledContent("Requested input ceiling") {
                    Picker("Requested input ceiling", selection: $store.draftSuite.modelConfiguration.maximumInputTokens) {
                        Text("Automatic").tag(Int?.none)
                        ForEach([2_048, 4_096, 8_192, 16_384, 32_768], id: \.self) { limit in
                            Text("\(limit.formatted()) tokens").tag(Int?.some(limit))
                        }
                    }
                    .accessibilitySelectionActions(
                        [nil, 2_048, 4_096, 8_192, 16_384, 32_768],
                        selection: $store.draftSuite.modelConfiguration.maximumInputTokens,
                        title: { $0.map { "\($0.formatted()) tokens" } ?? "Automatic" }
                    )
                    .labelsHidden()
                    .frame(width: 170)
                }

                LabeledContent("When input is too large") {
                    Picker("Context policy", selection: $store.draftSuite.modelConfiguration.contextPolicy) {
                        ForEach(EvaluationContextPolicy.allCases) { policy in
                            Text(policy.title).tag(policy)
                        }
                    }
                    .accessibilitySelectionActions(
                        EvaluationContextPolicy.allCases,
                        selection: $store.draftSuite.modelConfiguration.contextPolicy,
                        title: \.title
                    )
                    .labelsHidden()
                    .frame(width: 170)
                }
            }

            Picker("Text references", selection: $store.draftSuite.modelConfiguration.referenceMode) {
                ForEach(EvaluationReferenceMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("Text reference delivery")

            if configuration.referenceMode == .lookupTool {
                Stepper(
                    "Maximum tool calls per sample: \(configuration.maximumToolCalls)",
                    value: $store.draftSuite.modelConfiguration.maximumToolCalls,
                    in: 1...4
                )
                Text(referenceToolPrivacyText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("Reference text is included directly. Fit reference text truncates only imported text; Require full input stops the sample instead of changing it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Text("Instructions, prompts, images, tool definitions and outputs, responses, reasoning, and guided-generation schemas all share the selected model's context window.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var referenceToolPrivacyText: String {
        let destination: String
        switch configuration.provider {
        case .onDevice, .coreAI:
            destination = "Returned excerpts stay on this Mac."
        case .customHTTP:
            destination = "Returned excerpts are sent to the configured local model service."
        case .privateCloudCompute:
            destination = "Returned excerpts are sent to Apple's Private Cloud Compute as model context."
        }
        return "The app searches imported text locally and read-only, returning at most two bounded excerpts per call. \(destination) Saved traces omit query text and returned passages."
    }

    private var capabilitySummary: some View {
        let names = store.selectedModelCapabilities.evaluationNames
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: "info.circle")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("Available capabilities: \(names.isEmpty ? "none reported" : names.joined(separator: ", ")). \(store.modelStatus.detail)")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .workspaceInset(radius: 9)
    }
}


/// Presents cloud availability without initiating any provider requests on its own.
struct CloudStatusCard: View {
    let status: ModelStatus
    let refreshing: Bool
    let canRefresh: Bool
    let refresh: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(status.label).font(.subheadline.weight(.medium))
                Text(status.detail).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            if refreshing { ProgressView().controlSize(.small) }
            Button("Refresh cloud status", action: refresh)
                .disabled(refreshing || !canRefresh)
        }.padding(12).workspaceInset()
    }
}
