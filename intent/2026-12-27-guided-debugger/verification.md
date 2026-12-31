# Guided debugger integration checks

The [plan](plan.md) covers the app, CLI, examples, source discovery, site and tutorial. Start from GitHub main at `5cdc347422fa59453bcf1635b3a7669d96813713`. Use the [review record](review.md) for Plan acceptance. The code review and hosted results belong to the PR.

## Integration

The original app entry and the upstream review fixture both owned window creation. Keeping the upstream workspace helper and passing its isolated defaults into the tutorial preserves both launch paths. The SwiftPM tools use the same PromptBench folder as the app. No plugin-owned source, version file, release workflow or installer changed.

- A walkthrough displays only the bundled synthetic recording. To resume after closing, the step must stay stored until explicit dismissal. A canceled handoff leaves the destination untouched. TutorialTests covers these paths including missing recordings. The development run before the fixes recorded 11 issues across 11 tests. The hosted review suite now includes a close and resume scenario.
- A reproducible failure needs a passing control and a stable miss. A repair needs independent evidence. Compare the reduced input, recorded replies, original and repaired results against the sample. An incomplete run or a pair with no holdout must never be promoted to a verified repair.
- The public replay must be generated from the sample. The CLI generator accepts no private replay input. The new page changed the sitemap from 15 to 16 entries. After the old dry-run count failed, its regression now checks the canonical replay URL and 16 distinct entries.
- GitHub's 1.8.0 DMG digest matched the published Homebrew cask on 28 December 2026. The installer predates these tools. No signing, install, deployment or upgrade test was performed.

## Local routing and validation

Used the [complete diff procedure](../../docs/contributing.md#validation-before-pushing) against the fetched base. The package manifest selects all ordinary checks. The SDK consumer flag selects the Mac regression job. The standalone plugin workflow does not match these paths. No local UI execution or visual inspection was performed at the maintainer’s request. The four hosted groups are `native-intents`, `review+runs`, `suite-editor`, `traces`. The optional picker repeat is outside this selection.

- Ran `python3 script/ci_run_tests.py python` with each routed array as `CI_TEST_SELECTION`. The 29 regular modules passed 400 tests. The two macOS modules passed 13. The affected runner module also passed 15 tests again after a comment change.
- `npm ci --prefix Tools/DocstringCoverage --ignore-scripts --no-audit --no-fund`, `python3 -m unittest script.tests.test_docstring_coverage script.tests.test_changed_function_docs` (37 tests), `python3 script/docstring_coverage.py --minimum 81` (3,036/3,036) and `python3 script/changed_function_docs.py --base 5cdc347422fa` (359/359) passed. The initial changed-function check found two undocumented test functions, now documented.
- `go run github.com/rhysd/actionlint/cmd/actionlint@v1.7.12 -color -ignore 'label "xcode-27" is unknown'` and `python3 -m compileall -q examples` passed. `shellcheck script/*.sh` passed with the Ubuntu 24.04 runner’s ShellCheck 0.9.0. Homebrew 0.12.0 flags SC2337 on the unchanged symbol upload script at line 34. The archive script is outside this change.
- In `website`, `node --check dist/app.js`, `node --check dist/demo-data.mjs`, `node --check dist/demo-interactions.mjs`, `node scripts/inline-styles.mjs --check` and `node --test tests/*.test.mjs` passed (43 tests). This includes the offline script digest, two attempts per repaired input and byte agreement with all three example downloads.
- Checked the local relative file links in the changed Markdown guides and plans. Kept historical test and deployment claims in [the development record](../../docs/intents-entry.md) separate from this checkout.

<details>
<summary>Selected Python modules</summary>

```text
script.tests.test_changed_function_docs
script.tests.test_ci_core_scheme
script.tests.test_ci_failure_summary
script.tests.test_ci_gate
script.tests.test_ci_macos_signing
script.tests.test_ci_native_cache
script.tests.test_ci_native_routes
script.tests.test_ci_native_tests
script.tests.test_ci_production_evals
script.tests.test_ci_route_outputs
script.tests.test_ci_routes
script.tests.test_ci_run_tests
script.tests.test_ci_ui_display
script.tests.test_ci_ui_xctestrun
script.tests.test_ci_workflow
script.tests.test_docstring_coverage
script.tests.test_document_quality_report
script.tests.test_document_semantic_report
script.tests.test_local_app_build
script.tests.test_package_installer_workflow
script.tests.test_release_dispatch
script.tests.test_release_notes
script.tests.test_release_pr
script.tests.test_release_validation
script.tests.test_shared_app_sources
script.tests.test_update_feed
script.tests.test_update_homebrew
script.tests.test_upload_posthog_symbols
script.tests.test_wait_release_ci
script.tests.test_foundation_evals_cli
script.tests.test_update_signature
```

</details>

## Swift and fixture results

- `bash script/ci_production_evals.sh` passed 82 production tests and 89 CLI assertions. The scale test completed 10,000 fixture responses across 5,000 distinct sources with no duplicate execution after pause and resume.
- `CI_TEST_SELECTION='["*"]' python3 script/ci_run_tests.py swift` passed 235 tests across six test products. The runner excludes the opt-in signed Siri test. The unchanged SiriStudioTests.swift produced a redundant optional assertion warning.
- `node website/scripts/refund-replay.mjs` and `node website/scripts/refund-replay.mjs --check` passed. Regeneration left the staged page unchanged. `.build/debug/intents-bench check examples/OneLetter/Pair.json` validated the two-row recipe. The CLI's `example --mac-check` and `example --swift` outputs matched Check.swift and RefundRegressionTests.swift byte for byte.
- `swift examples/OneLetter/Check.swift --verify` passed. `swift test --package-path examples/OneLetter -j 2` passed one standalone test with 22 local model requests on synthetic inputs. This retested the repair on one Mac. The original failure and the reduction in the tutorial are recorded evidence.
- Xcode 27.3 on macOS 27.4, isolated bundle ID, ad hoc signing. Ran `python3 script/ci_core_scheme.py`, `xcodebuild build-for-testing` with the generated `FoundationEvalsCoreCI` scheme, then `CI_TEST_SELECTION='["FoundationEvalsTests"]' python3 script/ci_native_tests.py --products "$DD/Build/Products" --result "$PWD/.validation/core.xcresult"`. The xcresult summary reports 1,146 passes, zero failures and six skipped document generation or quality cases. All 11 tutorial tests passed. The runner separately excludes the two manual model checks.

## Review corrections

- For the comparison finding, the first Xcode method filter selected zero cases. Running the entire DebuggerSessionTests suite with the native runner reproduced both failures in `491952ac9`. After the confirmation fix, rebuilt with the same core scheme and reran the complete native selection. The result bundle reports 1,148 passed, zero failures and six opt-in document cases skipped. Both variants passed, including acceptance, cancellation and a later rerun.
- The first PR analysis flagged case-sensitive script matching in the website regression. The test now checks the full set of opening script tags case-insensitively and requires the two expected scripts. The website commands passed again (43 tests). The documentation checks passed at 361/361 changed declarations and 3,036/3,036 overall.
- The full diff still selects the same coverage. Reused the initial passing production, SwiftPM, example, script, lint and tool installation results. Only app-specific comparison state, controls and native tests, the replay test and documentation changed since the first push. Package inputs, the shared experimental logic, generated downloads, tools, environment and workflows are unchanged. UI remains hosted only.

## Automated review corrections

- At `87086b91d`, `swift test -j 2 --filter 'recordedScreenIdentity|stopAtFinalUpdate'` reproduced 12 issues. Both final callback cancellations returned normally. The recording accepted each of five changes to either screening trial. The loader now checks the failure and control identities, side, repetition, absence of error and score from the actual reply. The runner checks for cancellation again after the last update. The same command now passes all variants.
- The full Swift selection passed 237 tests. The standalone regression passed another 22 on-device requests and the generated page and exports still match. The first new discovery test needed an explicit throwing call in its assertion. After that correction the full core build and native selection passed 1,151 tests, zero failures, six opt-in skips.
- The website commands passed 43 tests including distinct holdouts. `python3 -m unittest script.tests.test_ci_native_routes` passed seven routing tests including both omitted suite assertions. Documentation checks passed for 372 changed functions and 3,039 overall. The initial production job, script modules other than native routing, and lint results still apply. No production evaluation package, production CLI, plugin, dependency, manifest, shell script or workflow changed in the follow-up.
- New interaction coverage is for hosted CI only. Local checks do not establish that the controls are reachable on a running desktop.

## Swift compiler compatibility

The [hosted native result](https://github.com/coryparrry/Intents/actions/runs/52287426063/job/161709056721) on `af3810d74` failed PlaygroundJSONTests.typeCheckExports. The CI compiler rejected `@Guide(key:)` on the generated class, URL and underscore keys. Xcode 27.3 accepted that spelling locally. The hosted core result bundle and the regression checkpoint `bb356a1b0` distinguish the original compiler error from the new compatibility checks. The local core scheme’s PlaygroundJSONTests reported 16 issues with the old generator.

PlaygroundSwiftSource now preserves identifier spelling, escapes keywords and uses the dynamic schema for keys that conflict with generated members. Macro expansion verified the three sample wire names on the local toolchain. The rebuilt non-UI suite passed 1,152 tests with six opt-in skips, including export compilation and all four reserved-key cases. The changed declaration check passed 373/373 and overall documentation remained 3,039/3,039. This change affects only the native export, its tests and documentation. The last passing package, CLI, script, website and lint results remain applicable. The hosted compiler needs its own rerun.

## Hosted walkthrough regressions

[The review and runs job](https://github.com/coryparrry/Intents/actions/runs/52287426063/job/161709056826) on `af3810d74` reproduced three failures. The other three hosted UI groups passed. The crash report from testWalkthroughResumesAtTheChangedInput identified a main-thread stack overflow in SwiftUI and AppKit resolving an accessibility label after Add “R”. InputDiffText in DebuggerEditor.swift now supplies an independent plain-text accessibility representation of the resulting input. The visible attributed diff remains selectable. The recording still uses the same cells.

The snapshot from testOverviewRoutesAndRecordedEdits identified Skip to report as a link (type 42). The new selectors use the link role for both report actions and stable IDs on the two kinds of edit in DebuggerResults.swift. The JSON replacement snapshot contained two buttons with the same title, one in the Touch Bar and one in the window. EvaluationReviewUITests now scopes those button actions to the window. These same three tests remain in the hosted suite.

The rerun of the non-UI core scheme passed 1,152 tests with six opt-in skips. The UI source passed a Swift frontend parse. Both documentation checks passed (373 changed and 3,039 overall). The affected paths do not change the previous Swift package, script, CLI, production, site or lint inputs. No local UI tests ran. The hosted rerun must check the accessibility tree and actual interaction.

## Comparison actions and serialized field names

The reservedProperties cases now require the escaped JSON property name and separator inside the generated Swift. The four cases passed on the native runner. In the Debug-only ReviewControlFixture, a two-pair report drives BenchResults. The hosted test filters to the second pair, checks the copied summary against the synthetic report and verifies that the shared BenchExport initializer produces the correct filename, prompts and single example. The fixture runs only with isolated acceptance storage and the explicit comparison scenario. It avoids the model and system file dialog.

The full non-UI build and test commands above passed again (1,152 passed, six opt-in skips, zero failures). The UI source parsed with `swiftc -frontend -parse FoundationEvals/FoundationEvalsUITests/EvaluationReviewUITests.swift`. Both detector suites passed 37 tests. Documentation checks reported 375/375 changed functions and 3,040/3,040 overall. The route selection was unchanged. Only native app, native test and review record paths changed, so the previous portable package, script, production fixture, site and lint evidence applies. Hosted checks cover actual UI interaction.

## First-use Siri Studio routing

[GitHub on 203f26fc3](https://github.com/coryparrry/Intents/actions/runs/52293609514/job/161725470425) passed the walkthrough, JSON replacement, Playground suite creation and discovery. The hosted core suite also passed, including Swift export compilation. The Overview test completed the debugger edits and returned from the editor with the selection preserved. Its last assertion incorrectly required a Siri Studio page picker in fresh storage. The failure snapshot shows the guided first step, app chooser and Back to Direct Action. SiriStudioView exposes the picker only after an app catalog exists. EvaluationReviewUITests now verifies all three first-use controls and the absence of that picker, consistent with MacIntentTestingUITests. This change only affects the hosted assertion. The native and other passing checks immediately above remain applicable.
