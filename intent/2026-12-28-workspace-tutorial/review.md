# Workspace tutorial review

On 28 December 2026 at 13:25:33 UTC the independent reviewer `plan_review` accepted the following documents together under the delegated Plan gate at base `239a76143c8af4657e2b1a343dd8cd1748f03502`.

| Document | Accepted blob |
| --- | --- |
| [Intent](intent.md) | `be28a1ff3201ceaff3c3844a5d428c63cfb17c22` |
| [Specification](spec.md) | `98c4296012775a39c339ab8c55e9ed3ac8f379e3` |
| [Plan](plan.md) | `7d12aefa80aa1fef5a7e38335f8c0c76e7b4cda8` |

The reviewer identified two independent entry points and the need to keep the held-out cell distinct from the two-row reproduction. No material corrections were required. The reviewer called for retaining the direct debugger route and edit round trip.

## Implementation and regression evidence

At `bcae659e7` workspaceEntry failed because the debugger intercepted direct navigation. Start tutorial also queued no workspace navigation. The new hosted regression checks a visible mode picker, no sheet, a debugger edit, pause and resume, both replies and the held-out comparison. Direct debugger coverage retains its toggle, editor, selection and Siri assertions.

On 28 December 2026 at 13:36 UTC, independent reviewer `code_review` approved the diff from `239a76143c8af4657e2b1a343dd8cd1748f03502` to tree `62a8b9b058a36e26ff134e34791ce5b031412f80` with no material findings. The reviewer verified both entry paths, scratchpad isolation, both attempts from the separate verification cell, replacement guards, telemetry boundaries and the accepted documents. The reviewer requested coverage of entering during an active search and approved that additional test on the same day at tree `da83150cc52cbb65ec0dbda1ea45b7abe442c736`.

ContentView owns routing. WorkspaceOverviewView retains its existing callbacks. WorkspaceTutorialView supplies the invitation, menu commands and inline tool index. PlaygroundView binds the real mode picker to the active exercise. The lesson selects read-only cells in DebuggerResults and BenchPairRow. Only an explicit handoff proposes a change to real work. A project switch clears transient guidance. The recorded tutorial label and absence of model actions distinguish practice from live output.

The non-UI scheme from `python3 script/ci_core_scheme.py` built with `xcodebuild build-for-testing` for FoundationEvalsCoreCI, Debug, macOS, ad hoc signing and an isolated bundle ID. The focused `FoundationEvalsTests/TutorialTests` selection in `python3 script/ci_native_tests.py` went from 11 passes and one failed test to 13 passes. The subsequent full `FoundationEvalsTests` selection passed 1,154 with six opt-in skips. UI source parsing passed via `swiftc -frontend -parse FoundationEvals/FoundationEvalsUITests/EvaluationReviewUITests.swift`. The updated build opened in a separate preview workspace. No UI tests ran locally.

## Verification scope

The complete PR routes against `5cdc347422fa59453bcf1635b3a7669d96813713` matched the [integration record](../2026-12-27-guided-debugger/verification.md). Reused its 237 portable Swift tests, 413 script tests, 82 production tests, 89 CLI assertions, 43 site tests, example run and lint results. This revision touches only native app and test sources outside SwiftPM, the Mac walkthrough guides and change record. No shared model code, packages, examples, website, workflows, lint inputs or script implementation changed. Previous hosted UI results apply to the prior flow only. The updated PR is the source of current hosted results.

The reviewed tree was committed as `271c414cb3145119c3f20d2580d24af190a8dcc8`. Rebuilt with separate test products to leave the preview open. The full native runner then passed 1,155 tests including all 14 TutorialTests with zero failures and six opt-in skips. The synthetic search stayed active until deliberately stopped, then tutorial entry succeeded. Documentation checks passed for 380 changed functions and 3,040 overall. The two documentation detector modules passed 37 tests. The exact proposed PR metadata passed validation with eight curated entries. The UI route, current review state and final screenshots are tracked on [PR #215](https://github.com/coryparrry/Intents/pull/215).
