# Run and review production batches

[Home](Home.md) · [Runs and results](Runs-and-results.md) · [Codex and MCP](Codex-and-MCP.md)

Open **Batch runs** in the sidebar for larger, resumable jobs or review of captured application outputs. This workspace has **Datasets**, **Jobs**, **Results**, **Reports**, and **Workers**. Suite **Review** is available from the suite editor.

## Create a batch

1. Configure the selected suite's instructions, model, tools, and scoring.
2. In **Datasets**, freeze the current suite or import a reviewed UTF-8 JSONL file. Confirm redaction when importing production data.
3. Give examples stable IDs and group related examples with a pseudonymous `sourceID`. Include verified expected answers when scoring needs them.
4. Select **New batch** from the dataset or from **Jobs**. Set the dataset, repetitions, target labels, limits, and release requirements. Confirm the suite name and planned responses. **Create batch** saves the configuration and opens **Jobs**. Run it separately.
5. Select **Run on this Mac** on a matching Mac. Read saved progress and worker provenance. Pause and resume to continue remaining requests.
6. Open **Reports** for pass rates, cohorts, distinct-source confidence, cost, latency, and gate failures.

For a saved batch, **Manage** opens its controls in **Jobs**. **Results** opens saved responses. From either **Results** or **Reports**, choose **Manage batch** to return to the controls.

A pass rate counts only passes and failures. Read the release decision above it and check for missing responses, errors and unscored trials. A partial cost includes known charges and can understate the total. A paid retry can appear even before a response is saved.

If batch creation is rejected, the form shows the error and keeps your entries
so you can correct them and retry.

The dataset preview checks the first few rows. If full import finds an error, the
form keeps the selected file, dataset name, and version. Correct the file in
place or update the form, then retry **Import**. If it contains production data,
review the corrected file and confirm redaction again before retrying.

The dataset and execution configuration are frozen for the job. Later suite edits apply to new jobs. **Repeat batch** creates a fresh job from the frozen setup. Cancellation is permanent for the selected job and retains checkpoints.

The app's native worker can retain conversations, structured output, configured tools, supported providers, rubric scoring, and traces. The standalone CLI's native worker supports on-device text with exact/contains scoring or collection. Command workers execute a developer-owned trusted executable. See the [full production guide](https://github.com/coryparrry/Intents/blob/main/docs/PRODUCTION_EVALS_GUIDE.md) for each backend's setup.

If a request reaches its deadline or is cancelled, the worker records the interrupted attempt and pauses the job. An executor may still be running if it ignores cancellation. Inspect its completion and any side effects before resuming. A late response cannot replace the saved interrupted result, and resuming continues with remaining requests without replaying that attempt.

## Review original outputs

Include `capturedOutput` and optional `feedback` in JSONL, then choose **Review captured outputs** in **Datasets**. Select **Run on this Mac** in **Jobs** to prepare the saved responses for review. Intents reuses the captured responses. Use **Results** to assign and label them. Disagreement remains uncertain until adjudicated. Reconcile interrupted actions only after verifying their saved state and outstanding cost.

Capture is opt-in and uses an application-owned sanitizer. An import's redaction confirmation is your review of the data; it does not redact the file automatically. Keep exports private until you have checked prompts, responses, metadata, traces, and artifacts.

## Qualify a candidate

A required baseline needs explicit approval of complete, eligible, current saved evidence. In **Reports**, read the baseline and select **Approve as baseline…** with a review note. Changes to results, reviews, or controls invalidate that approval. Paused or cancelled baselines cannot qualify another job.

If the suite has critical cases, imported examples must map them through the example ID, source ID, or `metadata.suiteCaseID`. Missing mappings block job creation. Every mapped critical source must pass every trial.

Missing, unscored, uncertain, or required cost/latency evidence prevents qualification. Cohort and critical-source gates apply the frozen policy. The desktop report shows a source pass rate and confidence interval once every planned response has a pass or fail. Those figures describe this dataset. Curated examples cannot establish a production failure rate.

## Workers and schedules

The Workers pane records worker labels and schedules. Start an unattended worker
in polling mode to create and run jobs as they come due. You can also tick a
schedule explicitly through the CLI or MCP, then run the created job in Jobs.
Leaving the desktop workspace open does not advance schedules. Shared storage
requires trusted users, coherent file locks, and atomic rename. Worker labels
report what the worker registered.

The [CLI, worker, baseline, and credential reference](https://github.com/coryparrry/Intents/blob/main/docs/PRODUCTION_EVALS_GUIDE.md) includes unattended commands and report exit codes. The [MCP guide](https://github.com/coryparrry/Intents/blob/main/docs/MCP_CONTROL_GUIDE.md) covers authenticated batch controls and safe retries.
