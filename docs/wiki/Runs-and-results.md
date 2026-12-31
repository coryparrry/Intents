# Run a suite and understand its results

[Home](Home.md) · [Getting started](Getting-started.md) · [Models and scoring](Models-scoring-and-tools.md)

## Start or cancel a run

1. Open a suite.
2. Select the run destination beside **Run**.
3. For a local run, select **This Mac · built-in evaluator**.
4. For an app run, select a connected device and its registered feature.
5. Select **Run**, or press **⌘↩**.

The local destination uses the suite's model and tools. A connected app uses its registered feature. If that device is unavailable, Intents does not change the destination to This Mac.

The toolbar and suite banner show the number of completed responses. Select **Cancel**, or press **⌘.**, to request cancellation. Each case runs one to five times, according to **Repetitions**.

For a local run, open **Run Details** in the destination menu to read planned response and request counts. If **Run** is disabled, point to it to read its reason. Common causes include missing expected text, an unavailable model, invalid tool settings, or an incomplete file import.

If **Retry Save** appears after a run, the app did not save it. Restore storage access. Then select **Retry Save** before you start another run.

## Read a saved run

1. Select a run in the suite's **Runs** page or the sidebar **Runs** list.
2. Select **Report**, **Workflow trace** or **Performance** at the top of the run. The sidebar’s **Traces** page opens the timeline directly.

Select a response in **Report** and choose **Inspect trace** to follow that same case and repetition. The trace preserves the original outcome and warns when the selected assessment is unavailable. The report uses the selected assessment. Human corrections appear separately and leave the score intact.

**Workflow trace** shows a timeline for one case and repetition. Expand a span and select it to read its time, metadata, and available input or output. Work can overlap on the timeline. Do not add nested durations together. The trace does not show hidden model reasoning or internal inference timing.

**Report** shows counts, saved responses, scores, explanations, analysis, and the run's settings. Select **All**, **Passed**, **Failed**, or **Issues** to filter samples. Read the response and tool output before you rely on a score.

**AI rubric scores are advisory.** A judge can pass an answer that omits a requirement. Compare the reply with each requirement before approving a baseline or relying on a release report. The reminder follows the selected assessment, including after reassessment. The release policy still uses the automated scores.

Select **Export Run as JSON** in the toolbar to save a copy of the run. If a span has a transcript export, that export contains the complete saved transcript. The preview in the app can be shorter. Review prompts, references, responses, tool arguments, and outputs before you share an export.

## Work from one failed reply

In the [development build](../../README.md#build-from-source), select **Report → Failed** and choose a reply. For a plain on-device exact-text failure, look below the response for the first difference. Choose **Recheck prompt…** to copy the saved instructions, prompt and expected answer to Overview. If you already have a temporary check, replacing it clears its fields and replies. Choose **Cancel** to keep it.

You decide when to run the check. It makes three fresh on-device requests with default sampling and a 256-token response limit. The suite, its original settings and its history stay unchanged. You can try a different instruction and save a Swift test.

The recorded request must agree with the saved case and any separate snapshot of the model input. If these disagree, the shortcut is unavailable. For tools, documents, conversations, other providers and older runs with incomplete evidence, use the original suite.

To change the suite itself, **Edit case** opens a single failed text check if the case still exists and the scoring method matches the report. Otherwise, open the suite’s **Cases** page to find or add the case. Check the expected answer, clarify the prompt and select **Run** to add a new report.

## Correct an AI judgment

In the development build, select the reply in **Report** and choose **Correct judgment…**. You can also choose **Review and release → Correct a judgment**. The menu lists the result position, case and reply number. Verify the displayed answer, choose the correct status and explain the decision. An optional score must agree with that assessment’s pass threshold. Unscored replies have no numeric score.

**Save correction** records the reason on this reply and assessment. Reopen the reply to see the latest correction alongside the original judgment. The run totals, release checks and baseline stay unchanged. **Keep as a known-good judge check** is a separate choice for eligible examples. [Check a judge against human decisions](../EVAL_REVIEW_GUIDE.md#check-a-judge-against-human-decisions) before relying on its scores.

Choose **Corrected** above the results to see just the replies with corrections. The filter appears when the selected assessment has a matching note. Each reply appears once, even after several corrections. The last correction determines what the report shows and which passes it flags. If you reassess an exact-text run with a rubric, the report shows the scorer and corrections for the selected assessment. Switch back to see the earlier assessment’s notes.

If you kept a judge example, a later note leaves its expected verdict in place. The correction sheet tells you which expectation remains. To change it, find the reply and assessment in **Review → Judge checks**, remove the outdated example and explicitly add the replacement. You can still save the correction on its own.

If a reviewer changes an automatic pass to failed or unscored, the report flags the disputed pass. Baseline confirmation and **Release report** remind you that the automated score still counts. Read the reply and requirements before you approve it. A missing warning only means there is no matching dispute recorded for this assessment. These notes live in the suite's local state. They are separate from the exported run and automated release policy.

## Read scores

- **Exact text** compares the whole response after it removes whitespace at both ends.
- **Contains text** looks for literal required text. It ignores letter case and accents.
- **AI rubric** gives each requirement a score from 1 to 4. Every requirement must score at least 3 for a pass.
- **Collect only** saves responses without a text score. JSON field checks can still give a pass or failure.
- An error or an unscored sample is different from a failed check.

The suite's **Runs** page shows the latest pass rate alongside scored/planned and saved/planned counts and completion status. Pass rates use scored samples. A directional change appears only for compatible, uninterrupted, fully scored runs; a missing comparison is different from a zero-point change. In **Analysis**, latency percentiles exclude errors from the subject request. Read the full report for a canceled or incomplete run. A pass-rate number cannot describe missing evidence.

## Compare a change

1. Run the suite before the change. Run it again after the change.
2. Keep case IDs, scoring, and the relevant model or app environment stable for a direct comparison.
3. Open **Runs → Compare runs**. Select the run to inspect. Use **All runs** to return to history.
4. In **Analysis**, select an earlier run as the baseline.
5. Read compatibility warnings, changes for each case, pass rates, and latency.

Changes to cases, a rubric, or judge settings can limit a comparison.

Under **Runs → Compare runs → Instruction experiments**, select **New Experiment**. Enter a name and proposed instructions. Select **Create experiment**. Then select **Run** on its row to run both versions. Expand **Compare instructions** to read both versions. Read the results and use **Record decision**. **Adopt candidate** replaces the suite’s shared instructions.

To generate suggestions, choose **Improve instructions** in **Runs → Compare runs → Instruction experiments** or **Setup → Instructions**. Intents tries two alternatives on Practice cases. If a suggestion improves the Practice pass rate, Intents compares the best suggestion with the original on reserved Final check cases. Review the comparison before applying any changes. [Improve suite instructions](../instruction-improvement.md).

In **Comparison details**, runner messages call Practice **Development** and Final check **Held-out**.

Open completed instruction-improvement trials from run history to inspect their saved traces. **Cases** and **Overview** keep showing the latest suite check.

## Approve a baseline or read release requirements

1. Open a saved run’s **Report** and choose **Review and release**.
2. Read the run's responses and checks.
3. If the evidence is suitable, select **Approve as baseline**. Confirm the run and choose **Use as baseline** to replace the previous reference.

A comparison selection in **Performance** is temporary. Only baseline approval changes the saved reference. Use **Release report** to evaluate the release policy.

For an AI-assessed run, the selected assessment is part of the approval. The panel can also reassess saved responses with a configured judge. It can record a corrected judgment and preserve the original. Select **Release report** to read the run's release check. The open report updates when the run's evidence or baseline approval changes.

Use **Setup → Scoring → Release requirements** to set limits for errors, pass-rate changes, latency, and critical cases. The suite checks the pass-rate drop when it requires a baseline. A batch with a comparison baseline also uses the configured limit. A release report applies these saved limits. It does not replace a review of unclear evidence.

If you edit a suite after its latest run, run it again to update the status in **Overview**.

## Delete evidence

Use a run's sidebar context menu to delete its results and trace. The suite toolbar's **Start from Scratch** menu offers more reset choices. These choices can reset the suite, clear its runs and traces, or do both. The app asks for confirmation. It cannot undo these actions. Export evidence that you need before you delete it.

## Keep human review and batch evidence separate

The suite's [Review page](Review-and-judge-checks.md) stores human labels against the recorded source without replacing automated scores. Its Patterns and Judge checks panes help improve cases and evaluate a judge. Baseline approval and a release report still use their selected saved assessment and policy.

[Batch runs](Production-batches.md) has its own dataset, result audit, report, and baseline approval. Approve the current eligible evidence in **Reports → Approve as baseline…**. Changing results, reviews, or controls invalidates that approval. Paused or cancelled baselines do not qualify another batch. Missing required critical-source mappings block job creation; missing or uncertain report evidence blocks qualification.
