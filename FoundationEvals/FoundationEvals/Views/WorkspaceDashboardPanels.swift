import Charts
import SwiftUI

// MARK: - Hero

/// Summarizes the project and shows a trend only when there are scores to plot.
struct HomeHero: View {
    let summaries: [SuiteOverviewSummary]
    let total: Int
    let isLoaded: Bool
    let compact: Bool

    private var passed: Int { summaries.filter { $0.state == .passed }.count }
    private var failing: Int { summaries.filter { $0.state == .failed }.count }
    private var outdated: Int { summaries.filter { $0.state.needsAttention && $0.state != .failed }.count }
    private var collected: Int { summaries.filter { $0.state == .collected }.count }
    private var cases: Int { summaries.reduce(0) { $0 + $1.caseCount } }
    private var latest: Date? { summaries.compactMap(\.lastCheckedAt).max() }

    /// Formats a suite count with singular or plural wording.
    private func suites(_ count: Int) -> String { "\(count) \(count == 1 ? "suite" : "suites")" }

    private var mark: WorkspaceStatusMark.State {
        if !isLoaded { return .running }
        if failing > 0 { return .failed }
        if outdated > 0 { return .attention }
        if total > 0, passed == total { return .passed }
        return .idle
    }

    private var headline: String {
        if !isLoaded { return "Loading your suites…" }
        if total == 0 { return "Create your first suite" }
        if failing > 0 { return "\(suites(failing)) failing" }
        if outdated > 0 { return "\(suites(outdated)) \(outdated == 1 ? "needs" : "need") a fresh run" }
        if passed == total { return total == 1 ? "Your suite is passing" : "All \(total) suites passing" }
        if passed == 0, collected > 0 { return "Responses ready to review" }
        if passed == 0 { return "Ready for a first run" }
        return "\(passed) of \(total) suites passing"
    }

    var body: some View {
        let points = HomeTrendChart.points(for: summaries)
        let layout = compact
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 18))
            : AnyLayout(HStackLayout(spacing: 28))
        layout {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 8) {
                    WorkspaceStatusMark(state: mark, size: 22)
                    Text(headline)
                        .font(.title2.weight(.semibold))
                        .contentTransition(.interpolate)
                        .accessibilityAddTraits(.isHeader)
                }
                HStack(alignment: .top, spacing: 24) {
                    WorkspaceFigure(title: "Suites passing", value: isLoaded ? "\(passed) of \(total)" : "–")
                    WorkspaceFigure(title: "Test cases",
                                    value: !isLoaded || summaries.contains { $0.loadError != nil } ? "–" : cases.formatted())
                    WorkspaceFigure(title: "Last run",
                                    value: latest.map { $0.formatted(.relative(presentation: .named)) } ?? "Never")
                }
            }
            .frame(maxWidth: compact ? .infinity : 360, alignment: .leading)
            if !points.isEmpty {
                Divider()
                HomeTrendChart(points: points)
                    .frame(maxWidth: .infinity)
                    .frame(height: 138)
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .workspaceSurface()
        .accessibilityElement(children: .contain)
    }
}

/// Every suite's scored pass rate over time. Hovering reveals the nearest run.
struct HomeTrendChart: View {
    let points: [Point]
    @State private var hovered: Date?

    struct Point: Identifiable {
        let id: UUID
        let suiteID: UUID
        let suite: String
        let date: Date
        let rate: Double
        let hasFailures: Bool
        let tint: Color
    }

    /// Keeps sparklines and chart series in sync as the suite list is filtered.
    static func seriesTint(at index: Int) -> Color {
        let palette: [Color] = [.accentColor, .teal, .purple, .indigo, .cyan]
        return palette[index % palette.count]
    }

    /// Flattens scored suite history into chart points, converting fractional rates to percentages and preserving failure markers.
    static func points(for summaries: [SuiteOverviewSummary]) -> [Point] {
        summaries.enumerated().flatMap { index, summary in
            summary.history.compactMap { point in
                point.rate.map {
                    Point(id: point.id, suiteID: summary.id, suite: summary.name,
                          date: point.date, rate: $0 * 100, hasFailures: point.hasFailures,
                          tint: seriesTint(at: index))
                }
            }
        }
    }

    private var selected: Point? {
        guard let hovered else { return nil }
        return points.min { abs($0.date.timeIntervalSince(hovered)) < abs($1.date.timeIntervalSince(hovered)) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Pass rate").font(.headline)
                Spacer()
                if let first = points.map(\.date).min() {
                    Text("Since \(first.formatted(.dateTime.month(.abbreviated).day()))")
                        .font(.subheadline).foregroundStyle(WorkspaceStyle.secondaryText)
                }
            }
            chart
        }
    }

    private var chart: some View {
        let selected = self.selected
        let singleSeries = points.allSatisfy { $0.suiteID == points.first?.suiteID }
        return Chart {
            ForEach(points) { point in
                if singleSeries {
                    AreaMark(x: .value("Date", point.date), y: .value("Pass rate", point.rate))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(LinearGradient(colors: [point.tint.opacity(0.22), point.tint.opacity(0)],
                                                        startPoint: .top, endPoint: .bottom))
                }
                LineMark(x: .value("Date", point.date), y: .value("Pass rate", point.rate), series: .value("Suite", point.suiteID.uuidString))
                    .interpolationMethod(.monotone)
                    .accessibilityLabel(point.suite)
                    .foregroundStyle(point.tint)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                PointMark(x: .value("Date", point.date), y: .value("Pass rate", point.rate))
                    .foregroundStyle(point.hasFailures ? WorkspaceStyle.failure : point.tint)
                    .symbolSize(point.id == selected?.id ? 90 : 30)
            }
            if let selected {
                RuleMark(x: .value("Date", selected.date))
                    .foregroundStyle(Color.primary.opacity(0.18))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .annotation(position: .top, spacing: 6, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                WorkspaceStatusDot(color: selected.tint)
                                Text(selected.suite).font(.callout.weight(.semibold)).lineLimit(2)
                            }
                            Text("\(Int(selected.rate.rounded()))% passed").font(.callout.monospacedDigit())
                            Text(selected.date.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption).foregroundStyle(WorkspaceStyle.secondaryText)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .workspaceChartCallout()
                        .allowsHitTesting(false)
                    }
            }
        }
        .chartYScale(domain: 0...100)
        .chartYAxis {
            AxisMarks(position: .leading, values: [0, 50, 100]) { value in
                AxisGridLine().foregroundStyle(Color.primary.opacity(0.07))
                AxisValueLabel { Text("\(value.as(Int.self) ?? 0)%").font(.caption) }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisValueLabel().font(.caption)
            }
        }
        .chartXSelection(value: $hovered)
        .animation(.snappy(duration: 0.2), value: selected?.id)
        .accessibilityLabel("Pass rate over time")
    }
}

// MARK: - First run

/// An offline example demonstrates the actual scoring rule before any model request.
struct HomeOnboarding: View {
    let disabled: Bool
    var showingTutorial = false
    let createExample: (Bool) -> Void
    let discover: () -> Void
    let explore: () -> Void
    let openSiri: () -> Void
    let createStarter: (EvaluationStarterPack) -> Void
    @State private var corrected = false
    private static let example = EvaluationStarterPack.firstCheck.makeSuite().cases[0]

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 12) {
                shortcut("Playground", "Try a prompt", "text.bubble", .blue, action: explore)
                shortcut("Inspect a project", "Find Swift code", "folder", .indigo, action: discover)
                shortcut("Test Siri", "Try Siri Studio", "waveform", .teal, action: openSiri)
            }
            VStack(alignment: .leading, spacing: 10) {
                WorkspaceSectionTitle("Delivery example") {
                    Menu("More examples") {
                        Button("Check receipt fields", systemImage: "receipt") { createStarter(.structuredExtraction) }
                        Button("Test a conversation", systemImage: "bubble.left.and.bubble.right") { createStarter(.conversationBehaviour) }
                    }.fixedSize().help("Create a suite from a different example")
                }
                HStack(alignment: .top, spacing: 20) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Prompt").font(.headline)
                        Text(Self.example.prompt)
                            .accessibilityIdentifier("Example Prompt")
                        HStack {
                            Text("Expected answer").foregroundStyle(.secondary)
                            Text(Self.example.expected).bold().accessibilityIdentifier("Example Expected answer")
                        }
                        let create = Button("Create example suite", systemImage: "plus") { createExample(corrected) }
                            .help("Open an editable copy without running the model")
                        if showingTutorial { create } else { create.buttonStyle(.borderedProminent) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Divider()
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Sample replies · No model run").font(.callout).foregroundStyle(.secondary)
                        HStack(spacing: 12) {
                            result("Lyon")
                            if corrected {
                                Image(systemName: "arrow.right").foregroundStyle(.secondary).accessibilityHidden(true)
                                result(Self.example.expected)
                            }
                        }
                        Text(corrected ? EvaluationStarterPack.correction : "The reply missed the change of city. Try adding an instruction.")
                            .fixedSize(horizontal: false, vertical: true)
                        Button(corrected ? "Reset example" : "Try the correction") { corrected.toggle() }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(20).workspaceSurface()
            }
        }
        .disabled(disabled)
    }

    /// Keeps navigation separate from actions that create a persistent suite.
    private func shortcut(_ title: String, _ detail: String, _ symbol: String, _ tint: Color,
                          action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.title3.weight(.medium))
                    .foregroundStyle(tint).frame(width: 34, height: 34)
                    .background(tint.opacity(0.11), in: .rect(cornerRadius: 9))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline)
                    Text(detail).font(.callout).foregroundStyle(.secondary)
                }.lineLimit(1).minimumScaleFactor(0.9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, minHeight: 42, alignment: .leading)
            .padding(12).workspaceSurface().contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(title).accessibilityHint(detail)
    }

    /// Uses the exact-text scorer used by the editable suite.
    private func result(_ answer: String) -> some View {
        let passed = MetricScorer.evaluate(mode: .exactMatch, expected: Self.example.expected, response: answer).status == .passed
        return Label("\(answer) · \(passed ? "Passed" : "Failed")", systemImage: passed ? "checkmark.circle.fill" : "xmark.circle.fill")
            .font(.headline).foregroundStyle(passed ? Color.green : Color.red)
    }
}

// MARK: - Suites

/// One suite in the overview list: how it stands, its recent trend, and a quick way to run it.
struct SuiteRow: View {
    let summary: SuiteOverviewSummary?
    let seriesTint: Color
    let name: String
    let isRunning: Bool
    let disabled: Bool
    let open: () -> Void
    let run: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var title: String { summary?.name ?? name }

    private var detail: String {
        guard let summary else { return "Loading…" }
        if isRunning { return "Running…" }
        if summary.loadError != nil { return summary.state.title }
        return "\(summary.caseCount) \(summary.caseCount == 1 ? "case" : "cases") · \(summary.state.title)"
    }

    private var lastRunDescription: String {
        guard let summary, let date = summary.lastCheckedAt else { return warning ?? "" }
        let timestamp = "Last run " + date.formatted(date: .abbreviated, time: .shortened)
        let score = summary.latestPassRate.map { $0.formatted(.percent.precision(.fractionLength(0))) + " passed" }
        return [timestamp, score, warning].compactMap { $0 }.joined(separator: ", ")
    }

    private var warning: String? {
        if let error = summary?.loadError { return error }
        return summary?.repositoryChanged == true ? "Repository definition changed" : nil
    }

    var body: some View {
        ZStack(alignment: .trailing) {
            Button(action: open) {
                HStack(spacing: 10) {
                    WorkspaceStatusMark(state: isRunning ? .running : summary?.state.mark ?? .running, size: 24)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title).font(.headline).lineLimit(1)
                        Text(detail).font(.callout).foregroundStyle(WorkspaceStyle.secondaryText).lineLimit(1)
                            .contentTransition(.opacity)
                        if let warning {
                            Label(warning, systemImage: "exclamationmark.triangle.fill")
                                .font(.callout).foregroundStyle(WorkspaceStyle.warning).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 8)
                    if let summary, let date = summary.lastCheckedAt {
                        if summary.latestPassRate != nil || summary.history.count(where: { $0.rate != nil }) >= 2 {
                            SuiteSparkline(summary: summary, tint: seriesTint)
                                .frame(width: 96, height: 26)
                        }
                        if let rate = summary.latestPassRate {
                            Text(rate.formatted(.percent.precision(.fractionLength(0))))
                                .font(.headline.monospacedDigit())
                                .frame(width: 50, alignment: .trailing)
                                .help("Pass rate in the last run")
                        }
                        Text(date.formatted(.relative(presentation: .named)))
                            .font(.callout)
                            .foregroundStyle(WorkspaceStyle.secondaryText)
                            .frame(width: 110, alignment: .trailing)
                            .help(date.formatted(date: .abbreviated, time: .shortened))
                    }
                }
                .padding(.leading, 18).padding(.trailing, 70).padding(.vertical, 11)
                .contentShape(.rect)
            }
            .buttonStyle(WorkspaceRowButtonStyle())
            .disabled(disabled)
            .accessibilityLabel("\(title), \(detail)")
            .accessibilityValue(lastRunDescription)

            Group {
                if isRunning {
                    ProgressView().controlSize(.small).accessibilityLabel("Running suite")
                } else {
                    Button(action: run) {
                        Image(systemName: "play.fill").font(.system(size: 11, weight: .semibold))
                            .frame(width: 18, height: 18)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .accessibilityLabel("Run \(title)")
                    .help(summary?.loadError ?? "Run this suite")
                    .disabled(disabled || summary == nil || summary?.state == .unavailable)
                }
            }
            .frame(width: 36)
            .transition(.blurReplace)
            .padding(.trailing, 18)
        }
        .animation(reduceMotion ? nil : WorkspaceStyle.stateMotion, value: isRunning)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("Suite overview \(name)")
    }
}

/// A tiny trend of the suite's recent pass rates, or its latest split when there is only one run.
struct SuiteSparkline: View {
    let summary: SuiteOverviewSummary
    let tint: Color

    private var scored: [SuiteHistoryPoint] { summary.history.filter { $0.rate != nil } }

    var body: some View {
        if scored.count >= 2 {
            Chart(scored) { point in
                AreaMark(x: .value("Date", point.date), y: .value("Rate", (point.rate ?? 0) * 100))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(LinearGradient(colors: [tint.opacity(0.18), tint.opacity(0)],
                                                    startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Date", point.date), y: .value("Rate", (point.rate ?? 0) * 100))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(tint)
                    .lineStyle(StrokeStyle(lineWidth: 1.6, lineCap: .round))
                if point.id == summary.latestScoredRunID {
                    PointMark(x: .value("Date", point.date), y: .value("Rate", (point.rate ?? 0) * 100))
                        .foregroundStyle(point.hasFailures ? WorkspaceStyle.failure : tint)
                        .symbolSize(30)
                }
            }
            .chartYScale(domain: -6...106)
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .accessibilityHidden(true)
        } else {
            WorkspaceProportionBar(segments: [
                WorkspaceRingSegment(count: summary.passedCount, color: WorkspaceStyle.success),
                WorkspaceRingSegment(count: summary.failedCount, color: WorkspaceStyle.failure),
                WorkspaceRingSegment(count: summary.errorCount, color: WorkspaceStyle.warning)
            ])
        }
    }
}

// MARK: - Recent runs

/// The latest runs across every suite, newest first.
struct RecentRunsTimeline: View {
    struct Item: Identifiable {
        let id: UUID
        let suite: SuiteOverviewSummary
        let point: SuiteHistoryPoint
    }

    let summaries: [SuiteOverviewSummary]
    let disabled: Bool
    let open: (SuiteOverviewSummary, UUID) -> Void
    @State private var showsAllRuns = false

    private var items: [Item] { Self.recentItems(in: summaries) }
    private var visibleItems: [Item] { Array(items.prefix(showsAllRuns ? items.count : 3)) }

    /// Returns up to six history items across suites, newest first by saved sequence and then date.
    static func recentItems(in summaries: [SuiteOverviewSummary]) -> [Item] {
        Array(summaries.flatMap { summary in summary.history.map { Item(id: $0.id, suite: summary, point: $0) } }
            .sorted { ($0.point.historySequence ?? 0, $0.point.date) > ($1.point.historySequence ?? 0, $1.point.date) }
            .prefix(6))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(visibleItems.enumerated()), id: \.element.id) { index, item in
                    Button { open(item.suite, item.id) } label: {
                        HStack(alignment: .center, spacing: 11) {
                            WorkspaceStatusMark(state: item.point.state.mark, size: 18)
                            Text(item.suite.name).font(.body.weight(.medium)).lineLimit(1)
                            Spacer(minLength: 8)
                            Text(item.point.date, format: .dateTime.month(.abbreviated).day().hour().minute())
                                .font(.callout).foregroundStyle(WorkspaceStyle.secondaryText)
                                .help(item.point.date.formatted(date: .complete, time: .shortened))
                            Text(item.point.state.title)
                                .font(.callout.weight(.medium))
                                .frame(width: 84, alignment: .trailing)
                            Text(item.point.rate?.formatted(.percent.precision(.fractionLength(0))) ?? "–")
                                .font(.body.monospacedDigit())
                                .frame(width: 48, alignment: .trailing)
                                .accessibilityLabel(item.point.rate.map { $0.formatted(.percent) + " of scored responses passed" } ?? "No score")
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.medium)).foregroundStyle(.tertiary)
                                .accessibilityHidden(true)
                        }
                        .padding(.horizontal, 18).padding(.vertical, 11)
                        .contentShape(.rect)
                    }
                    .buttonStyle(WorkspaceRowButtonStyle())
                    .disabled(disabled)
                    .accessibilityElement(children: .combine)
                    if index < visibleItems.count - 1 {
                        Divider().padding(.leading, 47)
                    }
                }
                if items.count > 3 {
                    Button(showsAllRuns ? "Show fewer recent runs" : "Show more recent runs") { showsAllRuns.toggle() }
                        .buttonStyle(.borderless).foregroundStyle(Color.accentColor).padding(.horizontal, 18).padding(.vertical, 11)
                }
            }
            .padding(.vertical, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .workspaceSurface()
    }
}

extension SuiteCheckState {
    var color: Color {
        switch self {
        case .passed: WorkspaceStyle.success
        case .failed: WorkspaceStyle.failure
        case .changed, .incomplete, .unavailable: WorkspaceStyle.warning
        case .notRun, .collected: .secondary
        }
    }

    var needsAttention: Bool {
        switch self {
        case .changed, .failed, .incomplete, .unavailable: true
        case .notRun, .passed, .collected: false
        }
    }
}
