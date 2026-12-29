import SwiftUI

/// Instruction and progress live between the Playground picker and the controls they explain.
struct RefundWalkthrough: View {
    @Bindable var tutorial: WorkspaceTutorial
    let lesson: RefundLesson
    @State private var attempt = 1

    private var heading: String {
        switch tutorial.step {
        case .original: "Switch on Add “R”"
        case .change: "Select Compare prompts"
        case .repair: "Choose Postage to check a new message"
        case .verify: "The fix worked on a second message"
        }
    }

    private var explanation: String {
        switch tutorial.step {
        case .original:
            "The reply matches \(lesson.original.expected). Change one letter and watch the Exact check."
        case .change:
            "Both replies lost the dollar sign. Compare two instructions on this same input."
        case .repair:
            "B keeps the dollar sign. See if the same instruction works for a different refund."
        case .verify:
            "This email was kept out of the search. B returned \(lesson.separate.expected) twice. Choose Done to return to your work, or try your own prompt."
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            guidance
            if tutorial.mode == .debugger {
                DebuggerResults(report: lesson.report, running: false, selected: $tutorial.selectedInput, guided: true)
            } else {
                PromptToolAction(.compare(lesson.pair))
                comparison
            }
            if tutorial.step == .verify {
                HStack(spacing: 12) {
                    Button("Edit A and B") { tutorial.open(.pair) }
                    Spacer()
                    Button("Try my own prompt", systemImage: "pencil") { tutorial.open(.blank) }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
    }

    private var guidance: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 10) {
                Label("Recorded example", systemImage: "book")
                    .font(.callout.weight(.medium)).foregroundStyle(.tint)
                Text("Step \(tutorial.position) of 4").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                ProgressView(value: Double(tutorial.position), total: 4)
                    .frame(maxWidth: 112).accessibilityHidden(true)
                Spacer()
                Button("Open full report") { tutorial.open(.report) }.buttonStyle(.link)
                if tutorial.step == .verify {
                    Button("Done") { tutorial.finish() }
                        .tutorialTarget(.done)
                } else {
                    Button("Pause tutorial") { tutorial.pause() }
                }
            }
            Text(heading).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
            Text(explanation).foregroundStyle(WorkspaceStyle.secondaryText).fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .background(Color.accentColor.opacity(0.07), in: .rect(cornerRadius: 12))
    }

    private var comparison: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Text("Message")
                Picker("Message", selection: $tutorial.selectedExample) {
                    Text("Broken mug").tag(lesson.changed.id)
                    Text("Postage").tag(lesson.separate.id)
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
                    .tutorialTarget(.postage)
                Spacer()
                Picker("Attempt", selection: $attempt) {
                    Text("1").tag(1)
                    Text("2").tag(2)
                }.pickerStyle(.segmented).fixedSize()
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("B adds one instruction").font(.headline)
                Text(verbatim: lesson.instruction).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(12).workspaceInset()
            if let pair = BenchResults.rows(in: lesson.comparison, matching: .all).first(where: {
                $0.index == tutorial.selectedExample && $0.repetition == attempt
            }) {
                BenchPairRow(recipe: lesson.comparison.recipe, pair: pair,
                             title: tutorial.step == .verify ? "Held-out message" : "Changed input")
            }
        }
    }
}

/// Each cue is attached to a real control in the Playground's scrolling content.
enum TutorialTarget: Hashable {
    case edit, compare, postage, done
    case prompt, runPrompt, saveTest, turn, settings, swift, preview, startDebug
    case newSuite, importCases, discover, saveReview, promote, freeze, advanced, model, scoring, instructions

    /// The native segmented pickers divide their unlabelled control into equal-width segments.
    func frame(in control: CGRect, rightToLeft: Bool) -> CGRect {
        switch self {
        case .edit, .done, .prompt, .runPrompt, .saveTest, .turn, .settings, .swift, .preview, .startDebug,
             .newSuite, .importCases, .discover, .saveReview, .promote, .freeze, .advanced, .model, .scoring, .instructions:
            return control
        case .compare:
            let width = control.width / 3
            return CGRect(x: control.minX + width, y: control.minY, width: width, height: control.height)
        case .postage:
            return CGRect(x: rightToLeft ? control.minX : control.midX, y: control.minY,
                          width: control.width / 2, height: control.height)
        }
    }

    /// Aim at the trailing part of the target, inside the hit region and clear of the label.
    func tip(in frame: CGRect, rightToLeft: Bool) -> CGPoint {
        let inset = min(frame.width * 0.22, 20)
        return CGPoint(x: rightToLeft ? frame.minX + inset : frame.maxX - inset,
                       y: frame.maxY - min(5, frame.height / 4))
    }
}

extension WorkspaceTutorial {
    var cursorTarget: TutorialTarget? {
        guard walking else { return nil }
        switch step {
        case .original: return .edit
        case .change: return .compare
        case .repair: return .postage
        case .verify: return .done
        }
    }
}

private struct TutorialAnchors: PreferenceKey {
    static let defaultValue: [TutorialTarget: Anchor<CGRect>] = [:]

    /// A step can point across sibling views, including the picker above the debugger.
    static func reduce(value: inout [TutorialTarget: Anchor<CGRect>],
                       nextValue: () -> [TutorialTarget: Anchor<CGRect>]) {
        value.merge(nextValue(), uniquingKeysWith: { _, newest in newest })
    }
}

extension EnvironmentValues {
    @Entry var guideControl: TutorialTarget? = nil
}

/// Standalone buttons draw in their own scroll container, so a cue cannot float over another pane.
private struct GuideControl: ViewModifier {
    let target: TutorialTarget
    @Environment(\.guideControl) private var active

    /// The overlay supplies no gestures and never changes the button's layout or identity.
    func body(content: Content) -> some View {
        content.overlay {
            if target == active {
                GeometryReader { geometry in
                    TutorialPointer(target: target, control: CGRect(origin: .zero, size: geometry.size))
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }
}

extension View {
    /// Attach a workspace guide to an existing action outside the Playground canvas.
    func guideControl(_ target: TutorialTarget) -> some View {
        modifier(GuideControl(target: target))
    }

    /// Report layout without installing a gesture or changing the control's accessibility role.
    func tutorialTarget(_ target: TutorialTarget) -> some View {
        anchorPreference(key: TutorialAnchors.self, value: .bounds) { [target: $0] }
    }

    /// Resolve the selected control in a single coordinate space that scrolls with the page.
    func tutorialPointer(_ target: TutorialTarget?) -> some View {
        overlayPreferenceValue(TutorialAnchors.self) { anchors in
            if let target, let anchor = anchors[target] {
                GeometryReader { geometry in
                    TutorialPointer(target: target, control: geometry[anchor])
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }
}

/// Only this drawing moves. The user retains control of the mouse, keyboard and focus.
private struct TutorialPointer: View {
    let target: TutorialTarget
    let control: CGRect
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var arrived = false
    @State private var lifted = false

    var body: some View {
        let mirrored = layoutDirection == .rightToLeft
        let rect = target.frame(in: control, rightToLeft: mirrored)
        let tip = target.tip(in: rect, rightToLeft: mirrored)
        let start = CGPoint(x: tip.x + (mirrored ? -94 : 94), y: tip.y + 68)
        let point = arrived || reduceMotion ? tip : start
        let nudge: CGFloat = lifted && !reduceMotion ? 5 : 0
        let focus = RoundedRectangle(cornerRadius: min(11, rect.height / 2), style: .continuous)
        ZStack(alignment: .topLeading) {
            focus.fill(Color.accentColor.opacity(0.08))
                .overlay { focus.stroke(Color.accentColor.opacity(0.18), lineWidth: 7) }
                .overlay { focus.stroke(Color.accentColor, lineWidth: 2.5) }
                .frame(width: rect.width + 6, height: rect.height + 6)
                .position(x: rect.midX, y: rect.midY)

            GuideArrow()
                .fill(Color(red: 0.035, green: 0.29, blue: 0.91))
                .overlay { GuideArrow().stroke(.white, style: StrokeStyle(lineWidth: 2.2, lineJoin: .round)) }
                .frame(width: 25, height: 34)
                .shadow(color: .black.opacity(0.36), radius: 2.5, y: 2)
                .scaleEffect(x: mirrored ? -1 : 1, y: 1)
                .offset(x: mirrored ? -nudge : nudge, y: nudge)
                .position(x: point.x + (mirrored ? -12.5 : 12.5), y: point.y + 17)
                .animation(reduceMotion ? nil : .smooth(duration: 0.48), value: target)
                .animation(reduceMotion ? nil : .smooth(duration: 0.48), value: arrived)
        }
        .onAppear { arrived = true }
        .task(id: reduceMotion || scenePhase != .active ? nil : target) {
            lifted = false
            guard !reduceMotion, scenePhase == .active else { return }
            // Sleep between short nudges. Changing steps or leaving the lesson cancels this task.
            do {
                while !Task.isCancelled {
                    try await Task.sleep(for: .seconds(2))
                    withAnimation(.easeOut(duration: 0.32)) { lifted = true }
                    try await Task.sleep(for: .milliseconds(350))
                    withAnimation(.easeInOut(duration: 0.25)) { lifted = false }
                }
            } catch { return }
        }
    }
}

/// The path starts at the hotspot, which is also the origin of the drawing.
private struct GuideArrow: Shape {
    /// Draw the arrow from its tip down to its tail inside the proposed bounds.
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: .zero)
        path.addLine(to: CGPoint(x: 0.08 * rect.width, y: 0.84 * rect.height))
        path.addLine(to: CGPoint(x: 0.35 * rect.width, y: 0.63 * rect.height))
        path.addLine(to: CGPoint(x: 0.60 * rect.width, y: rect.height))
        path.addLine(to: CGPoint(x: 0.85 * rect.width, y: 0.91 * rect.height))
        path.addLine(to: CGPoint(x: 0.60 * rect.width, y: 0.54 * rect.height))
        path.addLine(to: CGPoint(x: rect.width, y: 0.53 * rect.height))
        path.closeSubpath()
        return path
    }
}
