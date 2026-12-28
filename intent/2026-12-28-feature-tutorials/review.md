# Tutorial review

Independent reviewer plan_review accepted the combined Plan gate under the maintainer delegation on 28 December 2026 at 15:23:33 UTC against dec95102d. Verified intent 6fe583496183d0620c0b5e90bf378dd44f327c74, spec 24c9165753cf10ecf35000d7a6a2c5a36159c2c5 and plan 32e83f65ad2823a2bc60fea6de858268575ff7b9. No material concerns. Check run identity on return and distinguish resuming instructions from restoring work.

## Implementation review

On 28 December 2026, independent reviewer code_review traced dec95102d855ee81a82088d307eb15b0c645cad9 through e46d3713ab4e0eb43d59d2cb7c339cbcf4bf698f. The reviewer verified the plan hashes, the original five-suite test result and the storage boundary. No new evidence transfer was found. No hosted evidence was claimed.

- Opening Tutorials from Project discovery during an active scan returned Overview. The discovery view clears an active scan on disappearance. A synthetic scan against an empty directory reproduced the route to Overview and two failed expectations before the fix. The test is checkpointed at 7abcbfdf8. The revised ContentView passes the active discovery model to the same dispatch guard as Playground. Both the recording and library must leave the source selected and the scan active until completion or cancellation.
- The conversation and field-check guides omitted the collapsed More options group and the exact Conversation setup title. Checked SuiteCasesView and ConversationConfigurationEditor. The corrected paths appear in the catalog, the wiki and search tests. A separate task teaches the adjacent quick actions, including reviewing text before accepting it.

## Scope and recovery

The catalog contains 52 tasks under 12 topics. The main exercise points to the prompt, run and save controls. Receiving a current reply, saving a new test and opening a report for that suite can advance it. Other steps use learner confirmation. Selected buttons across discovery, setup, cases, reviews and batches have visual cues. The guide does not inspect whether arbitrary work is correct. The controls in sheets and Settings remain the ordinary app controls. Read the complete steps before entering those screens.

Pause retains a single guide key and bounded offset in the local defaults domain. A separate flag hides the Overview card. The recording keeps its existing preference. A new guide replaces the previous bookmark. Reopening help after launch restores instructions only. No paths, contents or report identities are persisted by the tutorial. Dropping the guides does not require any migration of evaluations. The CI dependency map routes the new source through the native tutorial tests and review UI shard.

## Final local verification

Independent reviewer code_review revisited the two Important findings in tree c3288c8c6da7a23aed6b1a3b01f7e42803c0dd9e and confirmed both corrections on 28 December 2026. The remaining change to that tree is this evidence.

- The initial clean build stopped for low disk space. A lower-storage Swift compiler pass with previously built dependencies ran 64 tests across five suites on the first implementation. A separate type-check overlapped edits and was discarded. The final Xcode build below includes both review fixes and supersedes those checks.
- Generated the FoundationEvalsCoreCI scheme and used xcodebuild build-for-testing on macOS in Debug with two jobs, ad hoc signing, a separate bundle identifier and derived data, existing pinned package checkouts, no indexing and no debug symbols. Build succeeded. The full FoundationEvalsTests selection in script/ci_native_tests.py passed. The result bundle reports 1,162 passes, zero failures and six skips, including 21 passing TutorialTests. Both protectScan and catalogCoverage passed. The runner excludes manual live model methods.
- All 111 route and documentation detector tests passed after installing the locked documentation parsers. Function documentation checks reported 40/40 changed and 3,058/3,058 overall. Diff checks and parsing EvaluationReviewUITests.swift passed.
- Retained the isolated result bundle and logs locally under .validation/features-final*. Copied the built app as dist/Intents Tutorials.app in the main checkout. Its binaries matched and strict deep signature verification passed. Launched the copy in the background with separate preview storage and MCP autostart disabled, and verified that its process stayed open. The isolated preview uses per-launch preferences.
- The maintainer excluded local UI tests. Hosted UI interaction, screenshots and visual review remain outstanding. The hosted cases cover live navigation and saving without inference, guide search and resume, and the existing example. No hosted checks, model quality, external services, distribution signing, push or release are claimed for this revision.
