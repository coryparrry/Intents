# Intents user guide

Intents is a macOS app for testing Apple Foundation Models and features in your own app. A **suite** contains repeatable test cases. You can run a suite on this Mac or through a connected app. Intents saves each response and its evidence. Suite **Review** adds human labels, failure patterns, regression cases, and judge checks. **Batch runs** handles frozen datasets, resumable jobs, and review of captured outputs.

**App Intents** is the workspace for testing a built Mac app. **Direct Action** calls an action with explicit JSON inputs. **Siri Studio** checks which actions Siri chooses and how it responds during a conversation.

## Start here

In the development app, [check a prompt and copy a Swift test](Getting-started.md#check-a-prompt-and-keep-the-test) directly from Overview. Choose **Overview → Start tutorial** to [run your first test](Getting-started.md#run-your-first-test-with-inline-guidance). Search **Tutorials** in the sidebar for help with the task in front of you. The [recorded example](Getting-started.md#start-with-the-guided-example) works without a model.

1. [Install Intents and run your first suite](Getting-started.md)
2. [Organize projects, suites, cases, and reference files](Projects-and-suites.md)
3. [Read results, traces, comparisons, and release checks](Runs-and-results.md)

## Choose your task

| I want to… | Read… |
|---|---|
| Find the edit that breaks a prompt and replay it in Swift Testing | [Input debugger](Input-debugger.md) |
| Compare two prompts and generate a Swift test from source | [Prompt comparison](Prompt-comparison.md) |
| Turn an example response into an `@Generable` type | [JSON to Swift](Getting-started.md#turn-json-into-swift) |
| Create questions and scoring criteria from a PDF, Markdown, or text file | [Document suites](Document-suites.md) |
| Compare suggested suite instructions on reserved cases before applying them | [Improve suite instructions](../instruction-improvement.md) |
| Change the model, scoring, tools, structured output, or performance settings | [Models, scoring, and tools](Models-scoring-and-tools.md) |
| Test App Intents in a built Mac app | [Mac App Intent tests](Mac-App-Intent-tests.md) |
| Check Siri’s replies and action choices across a conversation | [Siri Studio](Siri-Studio.md) |
| Run checks on a feature in my iPhone, iPad, or Mac app | [Connect an app feature runner](App-feature-runners.md) |
| Review saved outputs, find recurring failures, or check a judge | [Review and judge checks](Review-and-judge-checks.md) |
| Run larger jobs or review original production outputs | [Production batches](Production-batches.md) |
| Let Codex manage the shared workspace and read saved evidence | [Connect Codex through MCP](Codex-and-MCP.md) |
| Find saved data or solve a setup problem | [Data, privacy, and troubleshooting](Data-and-troubleshooting.md) |

## Types of evidence

| Test | What runs | What a pass means |
|---|---|---|
| Suite on **This Mac** | The selected model uses the suite's prompts, settings, references, and tools. | The saved responses passed the selected scoring method. |
| Suite on a **connected app** | A feature that the app registered with Intents. | The app's feature returned responses that passed the suite's checks. |
| **Direct Action** | A selected action from a built macOS app. | The action completed and, if requested, its return value matched the expected JSON value. |
| **Siri Studio** | A conversation with Siri and the selected development build. | The saved conversation and captured run met its configured checks. |

Intents saves runs and reports on this Mac. A score, an Xcode test result, and a release check measure different things. Read the saved evidence before you approve a baseline or release a change. Human review and judge calibration do not themselves approve a baseline. Batch reports apply the frozen dataset and job policy; their source-grouped confidence does not establish real-world prevalence for curated data.

The input debugger, prompt comparison, JSON to Swift and project discovery require a development build. Some workflows require a model, judge, app runner, Xcode, or physical device.
