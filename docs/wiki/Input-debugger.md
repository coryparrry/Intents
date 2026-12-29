# Find the edit that breaks a prompt

[Recorded refund example](../../website/dist/examples/refund-replay.html) · [Recipe format](Prompt-comparison.md#write-a-recipe) · [Build the app](../../README.md#build-from-source)

The debugger answers a specific question. When two inputs should get the same answer, which edits change a passing reply into a repeatable miss?

These features are in the development checkout. The published 1.8.0 installer predates them. The desktop app targets macOS 27. The Swift package uses Swift tools 6.2. For live system-model calls on a Mac, use macOS 26 or later with Apple Intelligence available.

## Explore a recorded run

For your own prompt, open **Tutorials** and search for **input edits**. To practise offline, use the refund example. In the development app, choose **Overview → Recorded example** to [walk through the saved replies](Getting-started.md#start-with-the-guided-example). Turn on **Add “R”** in the inspector, select **Compare prompts**, then choose **Postage**. **Overview → Tools → Debug input** always opens the regular debugger directly. During the tutorial, **Open full report** switches to the recorded investigation.

Open `website/dist/examples/refund-replay.html` from the checkout. Follow the four steps or choose **Skip to report**. The **Tutorial** button reopens the guide from the full report. Personal HTML exports open the report directly. Verified exact checks with a reduced input, a separate check, instructions and a plain `{{input}}` template can also offer the guide.

In the full report, explore the recorded results without making another request.

1. Toggle **Add “R”**. A single letter at the start of a refund request changed `$12.40` to `12.40`. Both attempts agreed in each condition.
2. Select **Full trigger** to see the old subject line that first produced this failure. Add the quoted reply with the signature off. The original answer recovers. Switch on the signature and the miss returns.
3. Select **Show reduced input** and expand the reductions. Intents kept the request body intact and removed pieces of the 32-character subject until one character remained.
4. Inspect the added instruction. It asks for the original currency notation, punctuation and trailing zeroes. It contains no example amount.
5. Check the two separate examples. One also dropped the dollar sign in the original. Both passed twice with the change. Download the two-input reproduction or the standalone Swift test.

The recording uses synthetic email and the on-device system model on macOS 27.4.0. It contains 16 original grid calls, 17 reduction calls, two screening calls, 18 repair calls and eight calls on separate examples. The final two successful reduction probes also supply the reduced input’s original replies. The repair passed on 11 inputs twice. This is a selected demonstration. It does not establish how often a failure occurs or explain the model’s internal reasoning.

## Compare Macs

Choose **Compare Macs** in the recording or **Use results → Compare Macs** after finding a repeatable on-device miss. The comparison always uses the control and the smallest confirmed miss, even if you are inspecting another input. Review both prompts and the recorded wrong reply before running.

- **Check this Mac** makes four requests for the original and four more if a change was selected. It leaves the full investigation untouched. **Check again** asks before replacing a local result. Save it first if you need the old verdicts, since failed requests can produce error verdicts. Clearing imported results also asks for confirmation and leaves your local result and saved files intact.
- **Save Check.swift** creates a standalone file for another Mac with Swift 6.2 or later, macOS 26 or later and Apple Intelligence. Anyone with the replay can also download this file. The script includes the rendered inputs, instructions and expected answer, plus a digest of the original wrong reply. It excludes other rows. Review the contents before sharing or executing a script.
- **Import result** accepts the compact JSON written on another Mac. **Save my result** writes that same format. The table groups identical imports with the same OS version and verdicts. Results stay in memory for this investigation.

To try the [standalone check](../../examples/OneLetter/Check.swift) in Terminal, use the directory containing the downloaded file.

```sh
swift Check.swift --verify
swift Check.swift > result.json
```

The first command checks the embedded inputs and settings without calling the model. The second checks the fixed pair twice. Import `result.json` in the matching investigation or the offline replay. A passing control and **Same miss** on the edit mean both replies matched the recorded wrong answer byte for byte. A new miss, variation or service error is a different result. The comparison checks just that pair. Use the full regression test to verify the remaining examples.

Each result contains a format version, experiment ID, macOS version and verdicts. It omits device names, prompts and replies. The ID lets people correlate matching results. It does not authenticate the sender. A macOS version alone cannot identify the underlying model or explain a difference.

## Investigate your own input

In **Playground → Input debugger**, select **Start → My prompt**. Enter instructions, a passing input and an independently verified answer. Choose **Exact** for the entire reply after trimming outer whitespace, or **Contains** for a case- and accent-insensitive substring. The default template is `{{input}}`. Keep that marker exactly once if editing the template.

| Choose | What changes |
|---|---|
| **Two inputs** | Paste a second text that should have the same answer. The debugger groups changed text into up to four independent edits. Long inputs can form a single group. |
| **Formatting** | Toggle an input label, quotation marks and line breaks. |
| **Email thread** | Add an old refund subject, a signature and quoted history. This preset targets email tasks where only the current request should count. |

Preview the inputs. **Check that the answer is still valid for each one.** A partial edit can change meaning. If a receipt total, label or date legitimately changes, edit the input set before treating the result as a regression.

Add up to four distinct examples under **Separate checks**. Vary the answer, vocabulary and format. These inputs are reserved for checking a selected change. At least one is needed for a verified repair. A 16-input grid with shrinking enabled leaves room for three separate examples in a 20-row recipe.

Select **Shrink a failing edit** to spend up to 40 requests shortening the change, plus two to check the repair on a shorter input. The app shows a maximum request count before running. **Stop** preserves the progress received so far. Leaving the workspace cancels active work. Switching projects clears the unsaved investigation.

### Start with existing work

- **Single prompt → Debug input** copies a plain text prompt, instructions, response limit and temperature. Supply an answer. A copied cloud or specialized request runs as a new, ordinary on-device text session.
- **Compare prompts → Use in project → Debug inputs for A or B** copies the chosen version. Use the swap control on a separate example to make it the original. A two-row pair with one answer opens as two inputs.
- **Input debugger → Start → Open reproduction JSON** opens a two-input attachment from a test or CLI. Review it before running. Open full comparison recipes in **Compare prompts → Recipes → Open JSON**.
- For an app feature with its own transcript, tools or structured generation, [exercise the feature directly](#run-your-own-feature).

### Read the evidence

In the Mac app, select **Copy exact input** to copy the selected variant. The Changes view shows deleted text for comparison. The copied prompt excludes those deletions.

Intents checks the control twice before testing changes. If the control already fails, fix that first. Each available combination is tested twice, in opposite sweep orders, using a fresh session per call. A changing reply is marked **Varies** even if both replies satisfy the same substring check. Errors and incomplete trials do not count as misses.

Each dot in the map corresponds to one edit, in order. Select any combination to read its raw replies and timings. An interaction means the edits failed together while every proper subset passed twice. Each pair under **What flipped the answer?** differs by just one edit. The smallest failing combination has the fewest enabled changes among those tested.

The optional reduction search tries undoing pieces of changed text. It accepts only a smaller edit that reproduces the same wrong UTF-8 reply twice. Long changes use groups. A limit, skipped candidate or service error can stop the search short. It does not search every possible string. Review the meaning of any reduced example.

For a repeatable miss, Intents ranks up to three fixed instruction additions based on the mismatch and input format. The first to pass the failing input and control is locked. Fresh calls test it on the full grid and any reduced input. Only then are the separate cases tried with both versions. A failed verification never causes a second round of tuning on those examples.

### Use the result

**Use results** can save a standalone HTML replay or a small reproduction. A selected change can open in **Compare prompts** with the original as A and the candidate as B. Use that workspace to create a separate suite. A verified repair also offers a dependency-free Swift test that checks both the expected answer and agreement between attempts.

The **Swift test** option in the editor exports an investigation of the original prompt, even before a model run. This test fails when the original breaks, including when a suggestion succeeds. Link `IntentsTesting` to the test target.

## Command line

From a checkout, use a bundled recipe or a path to local JSON. The default is version A with the email edits. Select one input mode at a time.

```sh
swift run intents-bench example --html > recorded.html
swift run intents-bench example --mac-check > Check.swift
swift run intents-bench example --swift > InputRegressionTests.swift
swift run intents-bench debug @refunds --shrink
swift run intents-bench debug @refunds --shrink --html > investigation.html
swift run intents-bench debug @refunds --shrink --repro > pair.json
swift run intents-bench debug pair.json --pair
swift run intents-bench debug @routing --side B --formatting
swift run intents-bench debug my-recipe.json --against second-input.txt
```

Each `debug` invocation runs a new experiment. Download the files from an HTML replay to keep evidence from one run together. `--against` reads a UTF-8 file up to 8 KiB and preserves its final newline. `--pair` consumes two rows with identical expected answers, leaving no separate verification rows. The debugger always uses two repeats.

| Output | Contents |
|---|---|
| Default | Counts, edit masks, outcomes and patch identifier. No inputs, replies or raw error messages. Bit 0 is the first edit. |
| `--html` | Offline interactive replay with actual instructions, inputs, answers, replies, timings and available errors. |
| `--repro` | Control and shortest confirmed trigger, plus instructions and settings. Requires a repeatable miss. |
| `--recipe` | Full [comparison JSON](Prompt-comparison.md), including the selected candidate. Check its verdict before use. |
| `--swift` | Standalone Swift Testing source for a verified repair. |
| `--mac-check` | Standalone Swift script to recheck the fixed control and miss on another Mac. |

`debug` returns 0 for a clean grid or a verified repair, 1 for an unresolved investigation, and 2 for invalid arguments, unavailable inference, an unavailable export or other errors. Use the Swift assertion below to fail CI on the **original** prompt.

## Run your own feature

Add the local checkout as a Swift package in Xcode and link its **IntentsTesting** product to a test target. For a SwiftPM consumer, add `.package(name: "Intents", path: "../Intents")` to your dependencies and `.product(name: "IntentsTesting", package: "Intents")` to your test target.

Generate a test without running inference.

```sh
swift run intents-bench test @refunds --shrink > InputStabilityTests.swift
```

The optional `--attach-replay` flag generates a test that attaches full text. By default only a summary is attached on failure. To test a real feature, supply a trailing closure. Forward the supplied instructions and rendered prompt each time. A closure can also evaluate a typed output and return one stable property.

```swift
import IntentsTesting
import Testing

@Test func routeTicket() async throws {
    try await expectStablePrompt(
        "Choose Billing, Access or Bug. Reply with the label alone.",
        input: "I paid twice.",
        expected: "Billing",
        changes: .difference("Re: payment\n\nI paid twice."),
        verifyRepairOn: [("My password expired.", "Access")],
        shrink: true
    ) { request in
        // Replace this call with your feature's existing entry point.
        try await ticketRouter.route(
            instructions: request.instructions,
            message: request.prompt
        ).queue.rawValue
    }
}
```

The closure receives only the active instructions, rendered prompt, input, temperature and response limit. It controls the provider, network access and side effects. Use isolated state and test doubles for actions. A fixture alone cannot recreate this code. The full replay marks app-provided outputs and omits the plain session test of the repair.

To save attachments from SwiftPM, use an existing absolute output directory.

```sh
mkdir -p .test-evidence
swift test --attachments-path "$PWD/.test-evidence"
```

A failing run attaches `input-check.json`. With `evidence: .replay`, it also attaches `input-replay.html` and, when there is a confirmed trigger, `input-reproduction.json` or `app-input-fixtures.json`. Xcode exposes attachments in the test report. [Apple’s Swift Testing attachments guide](https://developer.apple.com/documentation/testing/attachments) covers the underlying mechanism.

**Review files before sharing.** Test source, JSON fixtures and full HTML may contain sensitive information. Base64 leaves the contents readable. Use synthetic inputs in public CI. The system generator runs on device. Your own closure can use external services.
