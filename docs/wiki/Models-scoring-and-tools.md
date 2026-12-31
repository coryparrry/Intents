# Set models, scoring, and tools

[Home](Home.md) · [Projects and suites](Projects-and-suites.md) · [Runs and results](Runs-and-results.md)

Open a suite’s **Setup** page. Use **Go to** to jump to **Instructions**, **Scoring** or **Model**. The **Advanced** menu opens **Tools**, **Structured output**, **Session profile** or **Performance**. The settings apply to all cases in that suite. Intents saves them with each run.

A connected app feature uses the model and tools inside that app. See [App feature runners](App-feature-runners.md).

## Select a scoring method

Open **Setup → Scoring** and select a method:

| Method | Pass rule | Use |
|---|---|---|
| **Exact text** | The complete response equals the expected response after removal of outer whitespace. | Use for a known output string. |
| **Contains text** | The response contains the required literal text. Case and accents do not matter. | Use for one required phrase. It is not a regular expression. |
| **AI rubric** | Each requirement scores at least 3 on a scale from 1 to 4. | Use for free-form responses with observable requirements. |
| **Collect only** | Intents gives no text score. JSON field checks can still give a pass or failure. | Use to collect responses and traces first. |

For **AI rubric**, write one observable requirement per line. You can add up to four requirements. The **Use Template** menu has examples. Add a known correct reference answer for a factual case. The judge still applies every requirement when a response matches that answer.

You can use a standalone `exact: "text"` requirement for exact equality within a rubric. Read AI judgments against examples that a person reviewed before you use them as a release gate.

Set **Repetitions** from 1 to 5. If a run exceeds a suite or sample limit, read its readiness message. Use **Cases → More options → Field checks** for exact checks on structured JSON.

## Select a model

Open **Setup → Model** and select a provider:

- **On device** runs Apple's Foundation Model on the Mac. It requires Apple Intelligence availability.
- **Private Cloud Compute** uses Apple's cloud model. It requires the correct entitlement, service, network, and quota. Select **Refresh cloud status** to read availability.
- **Custom local HTTP** calls a local model service. Set its endpoint, capabilities, context size, and timeout. The endpoint must use literal `127.0.0.1`. Intents rejects redirects and embedded credentials. See the [provider protocol](https://github.com/coryparrry/Intents/blob/main/docs/custom-provider-protocol.md).
- **Core AI model** loads a compatible folder with metadata, a model, and a tokenizer. Select the folder and **Load Model**. Then read its capabilities. See the [Core AI guide](https://github.com/coryparrry/Intents/blob/main/docs/coreai-provider.md).

The **Generation** controls set sampling, the response limit, an optional seed, and temperature. A token limit can stop a response in the middle of a sentence. Greedy or seeded sampling can improve repeatability. Model or OS changes can still change the output.

**Context and tool limits** set the input ceiling, large-input policy, reference delivery, and shared limit for tool calls. The selected provider decides which features are available.

A custom tokenizer receives the same generation request as the model, including prompt content. Leave its endpoint blank if you do not want that extra request. A local HTTP service controls what happens to the data it receives.

## Set advanced model behavior

Expand **Setup → Model → Advanced model options**. For the on-device provider, **Use case** can select Apple's content-tagging model. This model can have different capabilities and context limits. **Guardrails** and **Reasoning** depend on the provider. The model can still refuse a request.

**Schema guidance** and **Tool calling** affect how the model receives structured-output and tool instructions. A required tool call on every request can use the call limit quickly. The section also contains vision tools, error-history settings, and prewarm settings. Saved settings still apply while the section is collapsed.

If you need full transcript evidence, enable **Save full public transcript** under **Transcript and errors** before a run. It saves instructions, prompts, responses, tool inputs, tool outputs, and reference passages. JSON exports include this content. It can also support Apple feedback attachment export.

**On generation error** can keep a failed request and partial response in the session history. Alternatively, it can restore the history to its earlier state. You cannot export content that the app discards. Save only the evidence that you need.

## Prompt tools across the app

Choose **Prompt tools** beside a prompt, pick **Simulated** or **Real**, select sources and choose **Continue**. Review the inputs and request count before choosing **Run with tools**. **Edit → Prompt tools…** (⌥⌘T) starts a blank check in the main window where you can paste any prompt.

- **Playground and cases** replay earlier prompts in order and generate fresh replies in one session, with four tool calls shared across the conversation. Select an earlier turn to stop there.
- **Compare prompts** checks the answer and any required tool together. A correct answer with a missing call or wrong query fails. In a review-only comparison, replies that meet the tool requirement still need review. Generation errors have a separate count.
- **Input debugger and Mac check** evaluate the answers to find or reproduce a miss. The summary shows missed tool requirements separately, so check both lines. Use the Test menu to try just one rendered example. In debugger results, test the selected input with the original instructions and any displayed repair. Each independent request gets a fresh session.
- **Suites, experiments and improvement** let you test cases together or individually, including proposed instructions. In **Profile**, compare the original instructions with a version that includes the after-tool instructions from the start. This previews the combined text and skips the runtime transition. Each run allows up to 500 requests, including setup turns. Choose a smaller batch or shorten the conversation if it exceeds that limit.
- **Imports, document drafts, discovered prompts, quick edits, examples, reviews, run details and traces** let you try a copy. Where original and prepared text differ, you can choose between them.
- **Production, Siri and remote checks** let you try the displayed input on this Mac. A local result says nothing about how another app, provider or device will respond. External worker checks use only the prompt and reference answer, leaving out worker settings and extra input data. Imports can also include setup turns from matching suite snapshots. A native batch requires valid native case data when input is present.

These temporary checks use Apple Intelligence and the selected tools. They leave the original prompt, reports, grading, provider settings, attachments and saved history alone. Closing the sheet discards results. Real runs require confirmation each time and separate approval for each outgoing query.

**Add fixtures…** in Playground or a suite copies selected simulated tools and their fixed replies into the normal configuration after confirmation. Review the replies first. Configured providers can receive them during ordinary runs. Existing tools are retained. A duplicate name, failed simulation setting or excess tool count blocks the whole addition. Real access and call history never transfer. Single checks with default sampling, 512 response tokens and no earlier turns also support simulated check files.

## Try tools on Overview

In the development app, open **Overview → Check a prompt**. Enter “Find my holiday album”. Choose **Prompt tools**, leave **Simulated** selected, enable **Photos** and choose **Done → Run with tools**. Apple Intelligence runs once on this Mac. The model chooses whether to call a tool. Read each call, query, outcome and result above the model reply. A run permits up to four calls.

To test the decision, set **Expected tool** to **Photos only** and the optional query to `holiday`. A match requires a call with that query and no other tool names. You can also enter the exact reply you expect, ignoring surrounding whitespace. Choose **Simulate failure** to see how the model handles an error. A failed call then counts as the expected outcome for that simulated tool. Read the reply or specify an exact answer to assess how it handled the failure.

**Save simulated check** writes a JSON file containing your prompt, instructions, expectations and simulated settings, including edited fixtures. Review these fields before sharing. Each fixture returns the same text for any query. Use **Prompt tools → Load simulated check** to repeat the test. Model replies can vary. The file never grants access to real sources. Choose **Turn all off → Done** to return to three text checks and Swift or suite export.

### Real data

Choose **Real** and enable only the sources needed. Confirm each run and grant macOS access if requested. Intents reads metadata and displays it with the model response in your temporary check. Clear the check to discard it. Real calls and replies are excluded from simulated files. Avoid copying private information into the prompt or fixtures yourself.

| Source | What the model receives |
|---|---|
| Photos | Up to ten matching album titles from the first 5,000 albums, without images. PhotoKit requests library access. |
| Calendar | Busy titles and free gaps in the next 24 hours across accessible calendars. Events marked free are ignored. If the agenda is truncated, check Calendar before assuming a time is free. |
| Contacts | Names and first phone numbers matching a name. |
| Reminders | Open reminders by title or `overdue`, with due dates. |
| Files | Scans up to 5,000 entries under the selected folder and returns up to ten of the newest matching filenames and modification dates. Hidden files, packages and links are skipped. |
| Location | Approximate latitude and longitude rounded to two decimals. |
| Web | Google News UK headlines matching a topic. Internet access is required. |
| Custom | A named function with a description and a single string argument. A trusted local HTTP service receives a JSON POST such as `{"query":"123"}` and returns UTF-8 text. |

Results are capped at ten entries and 2 KiB per lookup. Calendar and Reminders require full macOS access for reads. The built-in readers do not modify records. Use System Settings → Privacy & Security to review permissions. Web and Custom each run alone in real mode. Review the exact query and destination before approving each request. A custom service at `http://127.0.0.1:PORT/path` can perform actions, so only connect a trusted read-only handler. Stopping cannot retract a sent request.

## Give the model tools

Open **Setup → Tools** to set Spotlight search or add custom tools. **Add Sample** creates a `lookupOrder` tool with a saved JSON response. **Add Tool** creates a blank tool. Set its name, description, argument schema, and implementation.

A saved tool response is a fixture. It does not call code in your app. **Local HTTP bridge** calls a loopback service that you control. See the [tool guide](https://github.com/coryparrry/Intents/blob/main/docs/foundation-model-features.md) for an example.

Custom, reference, image, and Spotlight tools share the **Tool call limit per sample** across turns. Intents saves tool arguments and outputs with the run. If you use a local HTTP service, make sure that you trust it. That service controls any further use of the data.

## Set output, sessions, and performance

- **Setup → Structured output** defines fields for generated JSON. You can set objects, arrays, choices, optional values, and constraints. With no fields, the model returns ordinary text. Use **Cases → More options → Field checks → Add Assertion** for fields that must pass.
- **Setup → Session profile** sets behavior across model turns. It can require a tool before the final answer. It can also give instructions after a tool finishes. Read the trace to see the actual calls.
- **Setup → Performance** can show partial response text and request prewarming. Time to first visible content means the first nonempty display update. It is not an exact first-token time. Prewarming does not guarantee lower latency.

If a feature is unavailable for the provider, read the message in Setup or Run readiness. Change the settings before you run the suite.

## Use an independent AI judge

For an AI rubric, **Setup → Scoring** can use the subject model or an independent judge. Add a judge connection in **Intents → Settings → Judges**. Then use the connection's test action. This sends a small test request without evaluation evidence. Saving the connection or replacing its key during a test discards that result. Test the saved settings again. Before deleting a connection, restore any unreadable suites so Intents can check which suites still use it.

An external judge receives the evidence that it needs to score a response. The app shows a disclosure and asks for approval before this transfer. Read that disclosure before you approve it. Intents keeps judge keys in the macOS Keychain.

Judging includes the frozen model-facing conversation before the scored response, including retained setup responses and restored history. This evidence is saved even when optional transcript tracing is off. The updated transfer policy requires fresh approval for external judging. Older multi-turn samples without this evidence remain readable, but must be run again before a new judgment can use their context. Unsupported or oversized history produces an unavailable judgment instead of a score based on incomplete context.

## Validate an external judge

Use [Review and judge checks](Review-and-judge-checks.md) to label saved successes and failures, keep Development and Held-out examples separate, and replay a configured judge. Check false acceptance, false rejection, and unavailable examples before using judgments in a release decision. Evidence-transfer approval still applies.

Judge API keys are bound to the saved connection ID, provider, and exact endpoint. Re-enter an older unbound key in judge settings before use. Changing the provider or endpoint requires key re-entry; changing only the model does not. Keys stay out of frozen batch configuration and evidence exports.
