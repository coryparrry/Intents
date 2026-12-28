# Integrate the guided debugger

The [intent](intent.md) and [specification](spec.md) are pinned to Git blobs `1839e6a4bbe11dd3744d351f9b22212c99d04721` and `770ccb633f59db86d4fb1b708806e52e983bc687`. This plan addresses the local development work described in [the entry plan](../../docs/intents-entry.md), originally built on a checkout that diverged from #211. The PR target `5cdc347422fa` has no Playground, project discovery, prompt bench or debugger. It has additional navigation fixes and the [1.8.0 installer](https://github.com/coryparrry/Intents/releases/tag/v1.8.0). Prior isolated checks cannot prove integration with that revision.

## Order and scope

1. Start from the fetched main branch. Port the missing Overview, Playground and Swift discovery prerequisites, including their services, tests, routes and installer guidance. Preserve the base’s review fixture, sidebar and evaluation fixes. Exclude unrelated policy changes, old workspace revisions, plugin updates and release files. Keep local main intact.
2. Integrate the comparison, schema and debugger changes, then the walkthrough and confirmation fixes. The native entries are `FoundationEvals/FoundationEvals/{ContentView,FoundationEvalsApp}.swift`, their Stores, Views and Services. Keep `PromptBench` canonical for `Package.swift`, `Sources/PromptBenchCLI` and `Sources/IntentsTesting`. Compare the file manifest and check `script/shared_app_sources.json`.
3. Preserve the regression cases in `FoundationEvals/FoundationEvalsTests/TutorialTests.swift`. The earlier local suite reproduced 11 failed assertions across misplaced directions, canceled handoffs, transferred input and invalid validation advice. Keep cases for every tool and both accepted and canceled replacements. Compare source before and after each integration conflict.
4. Refresh `website/dist` via its generator and align README, wiki, examples, release links and contributor guidance. Retain the remote CI rules while adding the new paths to `script/ci_routes.py` and `script/ci_native_routes.py`.
5. Route the full diff against the fetched base. Check scripts, documentation, packaging, generated data and native code. Request a separate review of the stable integrated diff. Validate release entries, push one feature branch and open one PR. Track hosted CI and report exact limits. No release or production mutation.

## Verification

| Criteria | Evidence and failure cases |
|---|---|
| 1–2 | Native non-UI tutorial, Playground, debugger and persistence tests. For every tool verify the destination. For confirmation, verify cancel preserves drafts and accept alone advances. Missing assets must leave navigation available. Hosted CI owns UI checks. |
| 3–4 | SwiftPM selection, focused Mac tests, standalone examples and CLI export checks. Compare the recorded answers, reduced input, repeated verdicts, separate checks, embedded script digest and Swift files. Check invalid or incomplete runs and user text omissions. |
| 5 | Diff target and source map checks, routing tests, link and metadata checks, clean build, PR title and release-note validation. Check the active head’s CI and reviews separately. |

Synthetic input and immutable run snapshots make these checks repeatable. A mismatch between the captured reply and the asserted verdict, loss of a draft, or an unintended change to upstream release data blocks integration until corrected. Deployment, signed qualification and real-world adoption remain separate. Keep implementation serialized and assign read-only review independently. See [review](review.md) for the decision and verification evidence.
