# Guided debugger integration review

## Plan gate

On 2026-12-28 at 11:01:15 UTC the independent non-author agent `plan_review` accepted the following revisions together under the [maintainer’s delegated authority](../../docs/sdlc/workflow.md#who-can-accept-intent-spec-and-plan).

| Artifact | Git blob |
| --- | --- |
| [Intent](intent.md) | `1839e6a4bbe11dd3744d351f9b22212c99d04721` |
| [Spec](spec.md) | `770ccb633f59db86d4fb1b708806e52e983bc687` |
| [Plan](plan.md) | `ad3fe9d1371083eff6b6adecdfc4ae70ebcf96de` |

The reviewer checked the app entry, fixture, sidebar, native tests and routing at `5cdc347422fa59453bcf1635b3a7669d96813713` against the local app and tutorial. The original failing run recorded 11 issues in TutorialTests. Cases cover cancellation, acceptance, transfers, recording fidelity, missing assets and navigation. No material revisions were required. The existing hosted Playground test alone cannot prove walkthrough interactions. Record that gap separately from model-level tests.

See the [verification record](verification.md) for integration results. PR review, human merge approval and release authorization are separate.

## Independent code review

On 28 December 2026, independent reviewer `code_review` examined `5cdc347422fa59453bcf1635b3a7669d96813713` through `9dfb52c9c6a01efb01ec4f86b731528bc662629f` for [PR #215](https://github.com/coryparrry/Intents/pull/215).

- **Bugs and spec §2.** Important finding. The original Check again button in MacCheckSheet.swift called MacCheckSession.run directly. Each run could replace the sole unsaved row. A failed provider call also produces a result with error verdicts. Regression checkpoint `491952ac9` reproduced the loss for successful and failing requests. The session now requires explicit replacement and the sheet offers cancellation. Clearing imports has a separate confirmation.
- **Privacy.** No material finding. The reviewer followed fixed telemetry categories, local source previews, summary and full replay boundaries and the bundled-only public generator.
- **Plan.** The reviewer verified the three accepted blobs, upstream fixture, isolated defaults, handoff checks, independent repair checks, package resources and routing. The comparison finding blocked acceptance of the first revision. Current-head CI, visual qualification and human approval are distinct from source review.

On 28 December the original reviewer rechecked the result replacement finding at `aab64368e2245bd67113b8b586cde165ee68aab9` and confirmed it resolved. The reviewer checked the early return, explicit replacement call, separate clear action and red and green regression evidence.

## Scope and provenance of the accepted plan

The maintainer @coryparrry requested this integration. Codex authored the intent on 2026-12-27 at 19:57:35 UTC. The gate above was a prerequisite and passed before implementation on this integration branch. No reserved technical decision or separate approval was required for this scope. Refer any expansion or reserved decision to the maintainer, obtain separate approvals from their owners and reopen independent acceptance for material deviations. The pinned intent, spec and plan remain unchanged.

The governing versions of AGENTS.md, REVIEW.md, docs/sdlc/workflow.md, docs/contributing.md and docs/telemetry.md are the files at the pinned base. The source brief was to make Foundation Models debugging useful and understandable, teach the UI and integrate the work in one PR without running local UI tests. The public replay comes from the synthetic refund recording via website/scripts/refund-replay.mjs. See [verification](verification.md) for the checks and open limitations. Distribution, adoption, signed installation and behavior on other Macs remain unqualified.

## Hosted review evidence

- The email edit is subdivided by the character loop in EditReducer.init. Its stride is one for the 32-character subject. The oneCharacter regression and the recorded example both reach the single letter.
- The restricted case has a reduction but no chosen patch. DebuggerReplay filters untried verification rows. It exports eight grid rows and one reduced row, so the assertion of nine is intentional. Both disputed tests passed again.
- The example CLI path loads the recording directly. The injected generator in frozenExample is a tripwire for accidental future calls. It also compares the output with the recording’s own HTML.
- The native discovery test scans a real temporary Swift file, filters findings and checks both prompt and instruction previews with both keep choices. The comparison tests apply every picker option to paired replies including reversed execution order. These test the same logic as the views, without requiring a file picker or a live model. Native tests also cover the exact context limit and the values to either side.
- The hosted review suite exercises the four-step walkthrough, Overview shortcuts, recorded debugger toggles, the editor and JSON copy and replacement. Live inference, file picker interaction and saving a comparison through the system dialog remain outside the automated UI evidence.

## Follow-up review

On 28 December 2026 UTC, independent reviewer `code_review` approved the changes from `af3810d745296ba67bd34ae45e8c93e4deb6a510` through `203f26fc39cebea1b9da3689e6abccfc26156c83` with no material findings. The review covered the generated Swift, the crash report, the selectable input, link roles and Touch Bar disambiguation. The reviewer suggested scoping Done to the same window as Close and verified that correction on the committed revision.

The same reviewer approved the subsequent six-file change on 28 December 2026 UTC with no material findings. The reviewed tree `eeb518cc9df4c3576b54431288ffc6ca0dee40fb` was committed unchanged as `6027b59d9b3a6a3d9f79d7d7bc72ca2083f4259d`. It covers the additional reserved-key assertion, isolated comparison fixture and the shared example export. The fixture checks the clipboard, filename and JSON passed to the save panel. The system panel and file write are outside this interaction check. See [the PR](https://github.com/coryparrry/Intents/pull/215) for the exact pushed revision and hosted test outcomes.
