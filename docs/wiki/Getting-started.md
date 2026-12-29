# Install Intents and run your first suite

[Home](Home.md) · [Projects and suites](Projects-and-suites.md) · [Runs and results](Runs-and-results.md)

## Before you begin

Intents requires **macOS 27 or later**. The default on-device model also requires a Mac that supports Apple Intelligence. Enable Apple Intelligence and download the model before you use this provider.

Other providers have different requirements. See [Models, scoring, and tools](Models-scoring-and-tools.md). Mac App Intent tests and source builds require Xcode 27+. A normal on-device suite does not require Xcode.

1. Download the macOS disk image from the [latest release](https://github.com/coryparrry/Intents/releases/latest).
2. Open the disk image.
3. Drag **Intents** to **Applications**.
4. Eject the disk image.
5. Open **Intents** from Applications.

You can also install the signed app using [Homebrew](https://brew.sh):

```sh
brew install --cask coryparrry/tap/intents
```

The cask requires Apple Silicon and macOS 27 or later. To upgrade with Homebrew,
run `brew update && brew upgrade --cask --greedy coryparrry/tap/intents`.

## Check a prompt and keep the test

In the [development build](../../README.md#build-from-source), open **Overview**. If you already have run history, choose **Check a prompt**. Use a short text task with a known answer. For a conversation, image, tool or structured output, start in **Playground** instead.

1. Paste the exact message into **Prompt** and any system instructions into **Instructions**, or choose **Use an example** in a blank check. Enter the **Expected answer**. For the delivery example, that’s `Paris`.
2. Select **Run 3 checks** or press Command-Return. Intents creates three fresh on-device Foundation Models sessions in sequence, using the default temperature and a 256-token response limit. The answer is never appended to the prompt.
3. Read each reply. Surrounding whitespace is ignored. `Paris.` misses because of the period. Request errors are counted separately. Three matches are a useful smoke test. They cannot tell you how often the prompt will fail in production.
4. Edit just the instructions and run again. Previous counts appear for the same prompt and expected answer. Choose **Compare prompts** from the results to run both versions together or **Debug input** to see which edits change the answer. Check the number of requests before starting either tool.

**Swift test** previews the current fields, including private fixture text. Give the test a useful name, such as `Final delivery city`. Choose **Save Swift file…** and include the file in an Xcode test target with Foundation Models and Swift Testing, or use **Copy Swift test**. No extra package is needed. Run it on a supported device with Apple Intelligence ready. It checks the plain text request in fresh sessions. Your app’s own wrappers, tools and session history need separate tests.

**No single right answer?** Enter your prompt and leave the expected answer empty. Choose **Try without scoring in Playground** to move a copy of the prompt and instructions into an on-device draft. Intents asks before replacing an existing conversation. Nothing runs automatically.

**Save as suite…** creates a named test in the current project. Run it there to start a saved history. Both actions work before running a check. Leaving Overview stops unfinished requests. Switching projects or quitting clears the temporary check and replies.

When a saved exact-text run fails, select the failed reply in **Report**. Use [**Recheck prompt…**](Runs-and-results.md#work-from-one-failed-reply) to try its original text on Overview without changing the suite.

## Run your first test with inline guidance

In the [development build](../../README.md#build-from-source), choose **Overview → Start tutorial**. The 1.8.0 installer predates these guides. In Playground, the instructions sit beside the controls you’ll use. The pointer highlights the current field or action. A guide never starts a request or creates a suite for you.

1. In **Single prompt**, click **Try a prompt** below **Ask the model**. The sample asks for the final delivery city after a change from Lyon to Paris. You can also type your own question with a known answer. Click **Next** once the prompt is ready.
2. Select **On device**, turn off **Compare** and click **Run prompt**. In **Response**, check whether the model replied with just `Paris`. A successful reply moves the guide to the save step. If you can’t run the prompt, click **Next** to save it for later.
3. Click **Turn into a test**, name the suite and enter `Paris` in **Verified answer** for the sample. For your own question, use the answer you know is correct. Click **Create test**. Leaving the answer blank collects replies without grading them.
4. Open **Cases** and check the saved prompt. Select **This Mac** beside **Run**, then choose **Run**. If disabled, hover over **Run** to learn why.
5. Open the new **Report**. Compare the actual reply to the verified answer. `Paris.` fails the exact check because of the period. Clarify the prompt, run it again and compare both reports.

### Find a guide while working

Open **Tutorials** in the sidebar or **Help → Intents Tutorials**. The current topic appears first. Search for a task, a control such as **Add Assertion**, or a term such as **JSON**. Choose the title to read every step before opening a sheet. **Start** takes you to the relevant workspace. For Settings, use the Intents menu as directed.

| When you want to… | Search for… | What to look for |
|---|---|---|
| Bring in a prompt from code | Project discovery | A preview with the right interpolation values |
| Compare prompts or isolate a failure | Regressions or input edits | A previously passing case that fails after one change |
| Build a suite | Cases, CSV or document | Saved inputs, reviewed answers and source evidence |
| Configure the model | Setup, scoring, tools or JSON | A compatible model and checks that match your output |
| Inspect a saved result | Report, traces or release | The case, repetition and evidence behind the verdict |
| Review a judge | Human labels or judge checks | False acceptances, false rejections and missing evidence |
| Evaluate a dataset | Batch runs | Frozen settings, progress and incomplete trials |
| Check your app | Feature, Siri or Direct Action | The selected build, observed calls and returned values |
| Manage connections and data | Judges, MCP or privacy | Which service can receive data and what is saved |

Choose **Next** when you’re ready. **Back** appears from step two. Open the step menu to jump to any instruction. The first guide also reacts to a completed reply, a saved test and opening a report. Advancing steps never certifies that an action succeeded.

Choose **Hide instructions** for more room. **Show instructions** brings them back, and moving to another step expands them automatically. Choose **Pause tutorial** to keep your place. **Resume tutorial** restores the latest guide and step. Starting another guide replaces that bookmark. Unsaved drafts and the original project or report are not stored in it. Reopen the correct work before continuing.

## Start with the guided example

Choose **Overview → Recorded example** or **Help → Recorded Refund Example**. Everything in this exercise comes from a recorded run on synthetic email. You can learn the controls without setting up a model.

Follow the blue arrow to the outlined control. It waits for you to click and leaves your mouse free. With Reduce Motion on, the arrow stays still at each step.

1. **Input debugger** opens inside Playground. Compare the recorded reply with the expected `$12.40`. Turn on **Add “R”**. You can switch it off again to see the original.
2. **Inspect the miss.** The reply changed to `12.40`. An Exact check needs the whole reply to match after trimming surrounding whitespace. Select **Compare prompts** at the top of Playground.
3. **Compare the instructions.** B adds a rule to preserve currency symbols. Compare both replies on the broken mug request, then choose **Postage**.
4. **Verify the fix.** This email was held back during the search. Compare A and B on it and switch between attempts 1 and 2. B returned `$6.85` twice.

**Pause tutorial** returns to your own Playground. **Resume example** in Tutorials picks up the recording separately from your task guide. **Done** hides the Overview invitation. You can always return through Help.

### Choose your next task

| I want to… | Start here |
|---|---|
| See the full experiment | Choose **Open full report**. Toggle edits or pick a square to inspect its recorded attempts. |
| Try my own input | Choose **Try my own prompt** at the end. Give the debugger an input and an answer it should return, then choose how to vary the input. |
| Try both versions from the example | Choose **Edit A and B** at the end. Check both prompts and both inputs before running the eight requests. |
| Just ask the model a question | Choose **Playground → Single prompt**. Enter a message, then choose **Run prompt**. |
| Keep the example I wrote | In **Single prompt**, choose **Turn into a test**. A suite stores instructions, cases and scoring rules for future runs. |


## Explore in Playground

For a recorded failure you can inspect without a model, open **Overview → Tools → Debug input** in a development build. [Follow the one-letter example](Input-debugger.md) to see the replies, test the same edit on your Mac and export a Swift regression test.

In a development build, choose **Playground → Single prompt**. To compare instructions instead of models, open [Compare prompts](Prompt-comparison.md). Type a prompt or select **Try a prompt**. **Run prompt** streams the reply by default. **Add turn** moves the current prompt into the conversation history. Every run regenerates earlier turns, so their answers may change. Switch on **Compare** for side-by-side replies. Models run one at a time. The second reply shows **Waiting** while the first runs. **On device** and **Content tagging** run on your Mac. Private Cloud Compute requires an authorised build, a quota check and confirmation before sending data to Apple. If the cloud model is unavailable, select a local model to run. You can still save the test or view Swift.

Choose **Settings** to adjust temperature or response length, define fields under **Structured output** or try a **Local tool** with a fixed reply. Close Settings to see a summary of your changes. Use **Add image** in the prompt area for image input. Expand a tool call in the answer to see its arguments and output. For a plain single-turn request on the default model, check the text token count and maximum reply before running. The model still needs room for session overhead. **View Swift** gives you an example that returns one complete response. Add image and tool handling separately.

Choose **Turn into a test** to save the current inputs in a new suite. Give it a name or keep the suggested one. If you compared models, choose which one to save. Enter a verified answer to require an exact match or leave it blank to collect responses. A generated answer is never used as a reference automatically. Experiments stay in memory until you clear them, change projects or close the window. They do not populate Runs. **New conversation** asks before clearing prompts, settings and replies.

## Turn JSON into Swift

In a development build, choose **Playground → Single prompt → Start from JSON**. Paste an example object or choose **Use sample receipt**. Inspect the fields, then choose **Copy @Generable** for the type alone or **Use fields** to try guided generation. The sample values stay out of the prompt and the generated source. Field names are part of the schema, so check them before sharing.

To replace a shape later, use **Settings → Structured output → Start from JSON**. Review optional properties and numeric types. A missing or null property becomes optional if another object supplies its type. Give arrays a representative item. All-null, empty and incompatible shapes need a clearer sample. Use up to 32 KiB of JSON, eight fields per object, four levels and 32 schema nodes. Field names must use letters, digits and underscores and cannot start with a digit.

Choose **View Swift** to copy a complete generation function. With a schema and no prompt, the function takes a prompt argument. Simple objects and arrays generate typed Swift. Swift keywords use backticks to preserve the JSON key. For fields that conflict with generated members such as `generatedContent`, use **Use fields → View Swift**. These names, constrained numbers and reusable definitions use the encoded generation schema and return `GeneratedContent`. Review generated code and any embedded text before adding it to your project.

## Inspect an Xcode project

Choose **Project discovery** in a development build. Drop a local `.xcodeproj` or Swift source folder onto that page, or select **Choose project or folder**. Use **Change project** to inspect a different folder or project. For a workspace with several projects, choose one project at a time. The scanner reads the project’s groups and local Swift files. Selecting a folder checks its Swift tree, including files outside any build target.

Open **All matches** to filter by model session, prompt, instruction, structured output, tool, App Intent or evaluation. Search by file or symbol. Each match has a relative file path and line number. **Show in Finder** reveals the source file. Rebuilds are unnecessary. Select **Scan again** after editing to refresh results with the same filters. Use **Clear** to forget the results.

Use **Preview** next to a prompt or instruction. Intents checks the selected file against the scan, then reads the chosen literal. Enter sample values for simple interpolations like `\(customer.name)`. For a computed expression, paste the runtime text instead. **Open in Playground** starts a fresh on-device draft. You can explicitly keep the other prompt or instruction as you combine the two. Replacing a conversation requires confirmation. Nothing runs until you choose Run.

The scan uses Swift spelling and cannot resolve custom wrappers, conditional compilation or target membership. Counts describe possible matches, including call sites and declarations. It skips links, hidden folders, external project paths and common build folders. A single Swift file may be up to 1 MiB. Scans stop at 4,000 files, 64 MiB of source or 2,000 findings. No project code runs or goes to a model. Opening Playground or App Intents leaves source in place. To test a real production feature, use the [Swift integration guide](../DEVELOPER_SWIFT_INTEGRATION.md).

## Try an example

In the **1.8.0 installer**, open **Overview**, preview the example prompt and expected answer, then choose **Create example suite**. Continue at step 2. The interactive correction in step 1 requires a [development build](../../README.md#build-from-source).

1. In the development build, choose **Overview → Tools → Delivery example**. Select **Try the correction** to compare two illustrative answers scored on your Mac. This adds the correction rule to your example. **Reset example** removes it. No model runs during this preview. Select **Create example suite** to open an editable copy. **More examples** creates a receipt or conversation suite.
2. Read the prompt and expected answer in **Cases**. The example checks that the response is exactly `Paris` after removing surrounding whitespace.
3. With **This Mac** selected as the run destination, select **Run**. If you can’t run yet, the suite shows what needs attention.
4. When the run finishes, read its **Report** to see the expected answer, response, and verdict. **Exact text** checks the whole response, so `Paris.` fails if the expected answer is `Paris`.
5. If the check fails, select **Edit case**. Correct the expected answer if it’s wrong, or clarify the prompt if the answer is right. Select **Run** again. Both runs stay in the sidebar for comparison.

## Create your own evaluation

1. Select **New Suite** at the bottom of the sidebar.
2. Enter a suite name. Select **Blank suite** for your own cases, or select a starter pack for editable examples.
3. Select **Create suite**.
4. Open the suite's **Cases** page. For a blank suite, select **Add Case**; for a starter pack, select an example. Enter a case name and prompt.
5. Select **Add Case** to add another question.
6. Open **Setup → Instructions**. Enter instructions that apply to every case. If each prompt is complete, leave this field empty.
7. Open **Setup → Scoring**. Select **Contains text** for a first literal-text check.
8. Enter **Required text** in each case. Set **Repetitions** to 1.
9. Open **Setup → Model**. Make sure that the selected model is ready.
10. Make sure that the run destination shows **This Mac · built-in evaluator**.
11. Select **Run** in the toolbar. Wait until the response count is complete.
12. Select the new saved run in the sidebar.
13. The run opens on **Report**, where you can read each response and score. Select **Workflow trace** to inspect the recorded execution steps.

If **Run** is disabled, read the reason under the suite name. Open **Run Details** from the destination menu for the planned requests and responses.

For practice, use the prompt `Send my bag to Lyon. Correction, send it to Paris. Return only the final city.` and the required text `Paris`. **Contains text** passes when the response includes that text. If extra words must cause a failure, use **Exact text**.

## Understand the first result

- **Passed** and **Failed** reflect the selected scoring rule and the saved responses.
- **Collect only** can leave samples without scores. JSON field checks can still give a pass or failure.
- A repetition makes another response to the same case. A small number of repetitions cannot establish statistical certainty.
- A run keeps its suite definition, model, environment, responses, and available traces. Later suite edits do not change that run.
- **Overview** can show **Out of date** after you edit a suite. Run it again to check the edited version.

## Choose what to test next

- To draft an evaluation from a text-based PDF, Markdown, or text file, select **New Suite → From document…**. Review the generated questions, answers, and scoring criteria before creating the suite. [Document suites](Document-suites.md).
- To send suite cases to a feature in your own iPhone, iPad, or Mac app, pair a developer runner and select its feature from the run destination menu. [App feature runners](App-feature-runners.md).
- To call an action in a built macOS app with explicit inputs, open **App Intents** in the sidebar. Choose a development-signed build and enter the action's JSON inputs and optional expected result. [Mac App Intent tests](Mac-App-Intent-tests.md).

The sidebar also opens **Review outputs** for human review, **Batch runs** for resumable jobs, and **Traces** for saved execution evidence.

## Review the output before expanding the test

Open **Review → Samples**, select the saved sample, and record a human verdict and note before revealing its AI judgment. Use **Create regression case** for a confirmed failure with a verified expected answer. Read [Review and judge checks](Review-and-judge-checks.md) for patterns and held-out judge validation.

When you need a larger resumable job or want to label captured application outputs, use [Production batches](Production-batches.md). A small suite pass, a human review, and an approved release baseline are separate evidence decisions.
