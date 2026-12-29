# Compare prompts and take the result to Xcode

[Getting started](Getting-started.md) · [All recipes](../../FoundationEvals/FoundationEvals/PromptBench/Recipes) · [Contributing](../contributing.md)

These features are in the development checkout. The 1.8.0 installer predates them. The native app requires macOS 27 and Xcode 27 to build. The standalone SwiftPM command targets macOS 26 and uses a Swift 6.2 package. Local verification used macOS 27 and Xcode 27.

## Try the difference a single instruction makes

If you have a passing example but no failing case, choose **Use in project → Debug inputs for A** or **B**. The [input debugger](Input-debugger.md) checks combinations of changes to one version. A two-row reproduction with one shared expected answer opens as two endpoints.

In **Overview → Tools → Compare prompts**, start with **Triage support tickets**. A asks for a classification. B specifies the allowed queues and asks for just the label. The first input is “I was charged twice for April.” Your app needs the exact string `Billing`. A sentence explaining that the issue concerns billing will fail that contract.

1. Select **Preview**. Check what replaces `{{input}}` for each example. This literal marker must occur once in each prompt. Instructions stay constant. Values inserted into a prompt are never expanded a second time.
2. Choose **Run 6 requests** to run both versions against all three examples. Each request gets a fresh on-device session. Intents alternates which version goes first. There is no cloud fallback. If the model is unavailable, you can still edit, preview, save and export.
3. Look for **Regressions** in Replies. A pass that becomes a failure is a regression. A failure that becomes a pass is a fix. Different replies with the same verdict are reported separately. Errors never count as fixes. Interrupted comparisons show completed requests only.
4. Select **Edit prompts**, change B and run again. **Repeat** runs each pair up to five times. Median time excludes failed requests that returned no answer. Variation counts examples with different successful replies on the same side. Small runs are useful for debugging and do not establish a significant improvement.
5. Choose **Use in project**. Save the recipe to keep both versions, create an editable suite from one version, or export its Swift test. In Results, exports use the shown run. In the editor, they use your current edits. Creating a suite starts a new history.

**Exact** trims outer whitespace and compares the entire reply. **Contains** ignores case and accents. **Review** has no automatic verdict and allows optional reference text. A standalone Swift test requires verified answers in Exact or Contains mode. Review text still travels with JSON and suites.

Single prompt mode keeps its own conversation. **Try A/B** copies the current plain-text prompt, instructions, temperature and response limit into a comparison. It starts with identical versions so you can change one thing. Comparisons always use the default on-device model. Images, tools, schemas and earlier turns stay in Single prompt. Leaving Playground stops active work. Closing the window or changing projects discards these scratchpads.

## Run from a checkout

From the repository root, try the offline commands first.

```sh
swift run intents-bench list
swift run intents-bench show @routing > tickets.json
swift run intents-bench check tickets.json
swift run intents-bench swift tickets.json B > TicketPromptTests.swift
```

Open `tickets.json` with **Playground → Compare prompts → Recipes → Open JSON**. You can edit its fields with a text editor and review changes in Git. Add the generated Swift file to a Swift Testing target that can import FoundationModels. The test creates a fresh session per example and repetition, requires model availability, and checks the selected version. It uses no Intents runtime. Run it only where Apple Intelligence is available.

For local inference, enable Apple Intelligence and wait for the model to download. Choose the output suited to your audience.

```sh
swift run intents-bench run tickets.json --markdown
swift run intents-bench run tickets.json > results.json
swift run intents-bench run tickets.json --replies
```

| Status | Meaning |
|---|---|
| `0` | All scored B checks passed, or a review-only run completed. A review-only success says nothing about answer quality. |
| `1` | At least one B check failed. A failures alone do not fail the command. |
| `2` | Bad arguments, invalid input, unavailable model or a generation error on either side. |

Validation alone is suitable for a machine without a downloaded model. The executable still requires the Apple framework. Use a capable Mac for an inference gate. A bare starter name that also exists as a file needs an explicit choice, such as `@routing` or `./routing`.

## Share safely

Found a regression? Choose **Save example** beside the pair. The JSON contains both prompts, generation settings, the selected input and its reference. It excludes the original recipe name, other examples and model replies. Open it as a recipe on another Mac to rerun the same inputs. Redact sensitive text before attaching it to an issue.

**Copy summary** and `--markdown` contain counts and timings. Default JSON results also include trial positions and outcomes. None of these include recipe names, input text, expected answers, model replies or raw errors. **Save recipe** includes the prompts, instructions, rows and references. Swift files contain the chosen version and its test data. The `--replies` flag includes reply and error text. Review those files and test diagnostics before sharing.

## Write a recipe

Start from a [complete example](../../FoundationEvals/FoundationEvals/PromptBench/Recipes/bench-routing.json). Version 1 uses one JSON object.

| Field | Contract |
|---|---|
| `version`, `name` | Integer `1` and a short, nonblank title of up to 100 characters. |
| `a`, `b` | Each has string `instructions` and `prompt` fields. The latter contains one `{{input}}`. |
| `examples` | 1–20 objects with string `input` and `expected` fields. Use an empty expected string for review without a reference. |
| `check` | `exact`, `contains` or `review`. |
| `repetitions`, `maxTokens` | 1–5 repetitions and 128–4096 maximum reply tokens. These are ceilings. The model still enforces its context window. |
| `temperature` | Optional number from 0 to 1. Omit to use the model default. |

The reader bounds each instruction, template, example input and expected answer to 8 KiB of UTF-8. The file and its formatted export must fit within 256 KiB. No scripts, URLs, credentials or workspace history are needed. A recipe is portable text. To test the real tools or side effects of an application, use the [app feature runner](App-feature-runners.md).
