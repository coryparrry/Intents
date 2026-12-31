# Organize projects, suites, and cases

[Home](Home.md) · [Getting started](Getting-started.md) · [Models and scoring](Models-scoring-and-tools.md)

A **project** groups suites for one app or area of work. A **suite** contains shared instructions, model settings, scoring settings, reference files, and cases. Each **case** has a prompt. Some scoring methods also require expected text. Runs belong to the selected suite.

## Manage projects and suites

**Review outputs** opens the selected suite’s **Review** tab. Select the suite name to return to its previous tab. Choosing **Cases**, **Runs** or **Setup** also highlights the suite in the sidebar.

Use the **Project** menu at the top of the sidebar to change projects. This menu also has **New project…** and **Manage projects…**. The manager can create, rename, duplicate, and archive projects and suites.

Select **New Suite** at the bottom of the sidebar or in **Overview**. To duplicate or archive an existing suite, open its sidebar context menu.

**Blank suite** starts with no cases. Add or import your own cases before running it; starter suites retain their examples.

To recover archived work, open **Manage projects… → Archived projects and suites** and choose **Restore project** or **Restore suite**. Restore preserves its identity, saved runs, and reviews. Open the restored item in the manager's active lists. Projects and suites with the same name remain separate items.

Use **New Suite → From document…** to draft and review questions, reference answers, and case-specific rubrics from a local specification or guide. See [Document suites](Document-suites.md) for source review, context limits, and export behavior.

**Overview** shows each active suite's latest check against its current definition. Search for a suite by name, or show only suites that need attention. Select a suite to open it. Select its play button to run it. Select **Refresh** to reload saved results. The count beside **Suites** follows your search and filter. The project totals and pass-rate chart cover all active suites. Hover over the chart to see a scored run’s suite, date and pass rate.

The sidebar **Runs** list belongs to the selected suite. Its filter accepts a suite name or version. The run context menu can delete a saved run. This deletes its results and trace from this Mac. The app cannot undo the deletion.

The suite editor has four pages:

| Page | Purpose |
|---|---|
| **Cases** | Edit, add, duplicate, delete, or import cases. |
| **Runs** | Read run history and the pass-rate chart. Select **Compare runs** to compare saved evidence and inspect instruction experiments. |
| **Review** | Inspect saved outputs, record human reviews, find patterns, create regression cases, and check a judge. |
| **Setup** | Set instructions, scoring, the model, tools, output, the session profile, and performance. |

Intents saves suite edits automatically. Before you leave the suite, read the save status near its name. This is especially useful after a storage error.

## Write cases

1. Open **Cases**. Select **Add Case** if the suite is empty, or select an existing case in the left panel.
2. Enter a name and the exact prompt to send to the model.
3. Enter the expected value that your scoring method requires.
4. Use **Case actions** to duplicate or delete the case. A suite keeps at least one case. Deleting a critical case also removes its release requirement.

The case field has a different label for each scoring method. **Exact text** uses **Expected response**. **Contains text** uses **Required text**. **AI rubric** has an optional **Reference answer**. **Collect only** has no expected-text field.

In **Cases**, select the case and expand **More options** below the latest response. You can then do any of the following.

- Use **Rewrite** or **Grammar** to preview a change to the prompt. Compare the suggestion with the original before choosing **Keep** or **Discard**.
- Open **Field checks → Add Assertion** to verify structured JSON. For example, use the pointer `/city` and the JSON string `"Paris"` for an equality check. Keep the quotes.
- Open **Conversation setup → Add Turn** to supply earlier messages. The case prompt remains the final scored turn.

Read [Models, scoring, and tools](Models-scoring-and-tools.md) before you combine field checks, tools, and an AI rubric.

## Import many cases

1. In **Cases**, select **Import Cases** beside **Add Case**.
2. Select a UTF-8 **CSV** or **JSON Lines** file.
3. Make sure that the selected format is correct.
4. Map a **Prompt** column. For **Exact text** or **Contains text**, map **Expected** and supply an answer for every row. **Name** is optional.
5. Read the preview and its warnings.
6. Select **Import _N_ Cases** after the preview accepts the rows.

Each line in a JSON Lines file is a JSON object. Every column must contain a string or `null`, including unmapped columns. In CSV, double any quote inside a quoted field and follow the closing quote with a comma or the end of the record. Nothing enters the suite before the preview accepts the file. The import button shows the number of cases that fit in the suite. After import, review expected text against the suite's scoring method.

When only part of a file fits, the preview shows the valid source count and how many cases would be omitted. Explicitly acknowledge a partial import, or choose the new blank suite option to keep the mapped file ready in an empty destination. Reimporting the original file does not resume from the omitted rows: it can duplicate the prefix already imported. Interactive suite and repetition limits still apply in a new suite; use [Batch runs](Production-batches.md) for larger datasets.

## Add reference files to a suite

1. Open **Setup → Instructions → Reference files**.
2. Select **Add Files**, or drop files in the reference area.
3. Wait until the app finishes processing the files.

Intents accepts text, JSON, CSV, PDF, and image files. A suite can contain up to four images. Every case uses these shared files. If you remove a file, future runs omit it. Saved runs keep their recorded context.

Use **Setup → Model → Context and tool limits** to choose how the model receives reference text. Direct inclusion puts text in the request. Lookup delivery lets the model request relevant text with a tool. The input ceiling and context policy can limit large requests.

For image input, Intents cannot always count all input tokens. Read the saved admission and error details in the run. Before you import sensitive material, read [Data and privacy](Data-and-troubleshooting.md).

## Freeze a suite for batch work

[Batch runs](Production-batches.md) is a separate sidebar workspace. Freeze the selected suite as a dataset or import JSONL, then create a job with explicit limits. Dataset and execution revisions remain frozen; editing the suite changes only new jobs. Ordinary case imports still use the interactive suite limits.

Use [Review](Review-and-judge-checks.md) to inspect the suite's saved samples and promote confirmed failures before creating your next batch.
