# Verification record

Independent plan acceptance at 2026-12-29 11:26 UTC by read-only non-author plan_gate under REVIEW.md. Accepted all three documents at f78c3be095918b7677b5d69c6a190ed10731e748 against d3f1cf5356b681052cfe7a95b6fac860b5d8a411. No material planning objections. Verify exactly three generate calls, capture the project before saving, and exercise keyboard routing with a runnable suite and Tutorials.

## Reproduced before editing

[Hosted review and runs shard](https://github.com/coryparrry/Intents/actions/runs/52377339848/job/162011104470) at the base failed two existing EvaluationReviewUITests. The downstream compile gate reported that worker failure. The artifact ui-results-review+runs confirms two different causes.

- testGuideFollowsPromptIntoSuite reached the saved case. In attachment FBBA118E the 1000 × 752 window at (210,226) contained a 1000 × 3002 split view. Pause was at y=3132. The “Saved case” screenshot 7BC6E8A1 shows neither the guide nor sidebar footer. Retain the click and require containment of both controls. Check multiple sizes with a native host.
- testWalkthroughResumesAtTheChangedInput searched for a button. In attachment 749DA065 the item exists at (619,428) as a link. Present navigation actions as buttons with consistent roles across both entry and resume. Keep testing their behavior.

## Local evidence

- The first native pass at 40ceeae30 passed 1,188 tests with six explicit document checks skipped. The external Core AI resource test was excluded. After adding the named Swift file and open-ended draft path, the focused run passed 38 tests with no skips. The live delivery fixture in PromptCheckTests called the on-device model three times and recorded three exact matches. The original generator was also compiled in a clean Swift package. Its delivery test ran three more fresh sessions and passed.
- The before images in [evidence](evidence) are the original hosted attachments CA42FDE1 and 7BC6E8A1. The diagnostic images are native views with synthetic inputs. The refund views use real model replies. The other result screens use fixtures. The detail captures omit macOS window chrome. The empty detail has no tutorial object. The full saved-case window is hidden and inactive, which affects vibrancy and the sidebar selection. The two sizing checks use 1,000 × 700 and 1,180 × 780 viewports. The mixed replies are injected to demonstrate a failure. No captured customer data was used.
- The script runner passed all 402 selected Python tests before the archive regression was added. ShellCheck 0.12.0 found SC2337 in the existing verify-only path. At 25dc43469 the new verbose signature fixture failed on the unmodified script. At a6f03d2f7 all eight local archive tests passed and shell lint was clean. Every codesign and upload invocation in those unit tests is a fixture.
- The [readiness review](review.md) distinguishes source traces, native fixtures, live model calls and outstanding release checks. Passing a native render or building an automation target does not establish a hosted UI pass.

## Additional readiness findings

The independent plan reviewer accepted the revised intent, specification and plan together at ca830cb0099cded3412eb3d195b97aec908f1489 against 69856b60432784baee6c95ebce8f4b342d850daa at 12:16 UTC, under the maintainer’s delegated plan gate. This covers the editor and review quit checks discovered in the coverage audit and the sidebar warning investigation.

Before the shutdown repair the focused six-suite run reported 69 passes and four failures. Buffered edits and failed review notes did not prevent shutdown, a recovered incomplete draft was written again despite unavailable storage, and closing a clean linked editor recreated a removed repository definition. All four used isolated files. The existing sidebar selection probe passed independently with four Xcode runtime warnings. Both full native runs recorded the same warnings.

The same six suites passed all 73 tests after the repair. Xcode reported zero runtime warnings. The tests now check the draft type in the alert and the absence of a repository write on a clean scheduled save as well as on quit.

Additional probes against 4b56da2e2 caught two failures in the same scope. A deleted definition was re-created both after undoing a buffered edit and when saving a different suite from Overview. A failed save warning also survived undo back to the saved content. Both arguments of cleanEditorDoesNotRepublishWhenLeaving and the separate status test failed. The other 73 tests passed.

The same six suites then passed 75 tests with zero runtime warnings. The full suite caught an old failure injection that depended on a second catalog write. A clean switch now skips the first write. The test targets selection of the destination and checks the exact publication and rollback order for both edited and clean sources. Two test iterations clarified that reopening retries snapshots across all suites and that the workspace-wide run lookup can find a different suite's run. The final test distinguishes retry in the current editor from relaunch recovery, verifies the original selection and edit, and decodes the recovered file in the destination.

The full native rerun passed 1,198 tests, with five optional document-quality tests skipped and zero runtime warnings. It excluded the separately configured Core AI resource test. The on-device delivery check recorded three matches. The standalone [Swift file](evidence/DeliveryCityTests.swift) matches the live test attachment byte for byte. A new Swift package ran that test successfully. Changing only the expected string in a disposable copy produced a failing test with three issues, one per attempt. Each showed the actual reply `Paris`.

## Returning to a failed result

Above native rerun and coverage recheck used local source `codex/prompt-first-workspace` at f6c56256ca7bcc5d8a10aad7d8a4a454b208ac72. The read-only coverage auditor confirmed that 71 paths were evidenced at that revision. The delegated plan reviewer accepted the combined intent, spec and plan at 3a94bcb8dd9ff7298736d6ebce4980395ecd7387 against that source at 12:49 UTC. The additional scope is criteria 7–8. Preserve raw versus prepared bytes, original thresholds, independent field checks and explicit judge-check collection.

Before repairs, an isolated Swift probe using RunWorkflowPanel's original menu expression returned `Meeting date` twice for different replies to that case. The native correction and reassessment suites returned 10 passes and two failures. All six changed-identity arguments failed alongside the contradictory score test. The additional hosted scenario for repeated replies has not been run locally.

The six focused suites then passed 122 tests with zero skips and no runtime warnings. A real on-device run failed the intentionally incorrect answer three times. A fresh store reopened the saved suite and run, copied reply two's original inputs to the check, and retained all three failures without starting another request. The native fixtures also covered confirming replacement of work, stale run and project selections, unsupported requests, reversed assessment order and reading the stored correction. Both CI route test modules passed all 76 tests.

At cab3c24d8, twelve additional saved-run variations exposed offers on inconsistent or absent turn evidence. The failing test is pinned at b107af066. The fix checks turn, history, subject instructions, response bytes and unique case/repetition identity. A changed effective prompt or rationale also invalidates a pending correction. Response provenance now fits in the header with full values under Response details. The correction sheet shows the answer, reference and prompt. All 123 tests in the seven focused suites passed, including the live saved failure and the header layout comparison at 280, 400 and 600 points. No tests were skipped and Xcode reported zero runtime warnings. The emitted Swift test matched the recorded file byte for byte. The documentation check found a missing comment on the changed render helper. After adding it, all 103 changed functions passed and the website's 43 tests passed.

## Disputed automatic passes

The independent non-author plan_gate accepted the combined intent, specification and plan at 45a4ee7271ffdf30b37a1741b73b25170462a763 against 7352b286a80ef3d6e2d563e07431e7db2c3bc3f2 under the delegated planning gate at 2026-12-29 13:26 UTC. The separate holdout matched expected overall and requirement verdicts on 24 of 28 controls and included a false pass. Verify latest-correction precedence, mixed results and switching assessments with the same sample IDs. Keep approval and automatic policy results explicit. This warning is local and can only cover reviewed evidence.

At 5f10faeed the fresh-store report still showed “All responses passed their checks” after the second of two automatic passes was marked unscored. The focused CI mapping test failed because editing the summary alone omitted EvaluationReviewUITests. After the change, 162 focused native tests passed with no skips or runtime warnings. The CI route modules passed all 76 tests. The full native pass with an expanded saved-report capture passed 1,206 tests and skipped five opt-in document campaigns, excluding the Core AI resources test. A visual inspection of the 665-point pane showed the search field overflowing to the right of Corrected. The layout needs another pass.

## Frozen grading controls

Each invocation of `EvaluationDocumentQualityTests/controlledAnswersHaveCorrectRequirementScores()` used its own output directory, the normal on-device scoring path and a checked-in fixture. All six invocations returned 65. Every expected control ID appeared once in its own set. Recomputing the status and sorted criterion pass flags from the evidence agreed with the harness's correctness flags. No model text, judge prompts or copied document data are included here.

| Fixture | Disagreement |
| --- | --- |
| `pilot-v1`, repeated in fresh storage | Both times `wrong-member` returned the right overall decision but failed the second requirement in error. |
| `corpus-v1` | The same attribution error, false failures on `source-match-correct` and `rollback-correct`, and no score for `rollback-wrong`. |
| `holdout-v1` | A false pass for `read-only-omission`, a false failure for `cutoff-correct` and attribution errors for `rename-wrong-auditor` and `read-only-wrong-edit`. |
| `generation-regressions-v3` | False passes on `repair-sync-protocol:6-wrong`, `repair-warehouse-runbook:8-wrong` and `v10-repair-editor-shortcuts:4-wrong`. False failure on `repair-editor-shortcuts:4-correct`. No score for `repair-retention-exceptions:6-correct`. |
| `generation-followup-v1` | False passes on `v15-repair-booking-guide:7-wrong` and `v15-repair-editor-shortcuts:4-wrong`. |

These checks used macOS 27.4 build 26D5036g on Apple silicon, Xcode 27.3 build 27C47, AFM 3 Core Advanced, 8,192 context tokens and greedy sampling. The document scorer and controls were unchanged across these runs. Pilot and main corpus checks preceded the saved-reply feature. Holdout and later controls preceded the disputed-pass presentation. They tested the document scorer directly. The release decision remains **hold**. See the [separate gates](../../docs/DOCUMENT_SUITE_QUALITY.md#review-and-qualification).

For reproducibility, use the matching Debug test build and fresh absolute output and result paths. The test runner uses a new isolated workspace. The two variables removed below ensure there is no external judge. The additional opt-in generation and semantic checks have separate prerequisites. Per-control diagnostics were checked from `controls.jsonl` while the temporary outputs were available.

```sh
# Use a different name for each run. For example, pair holdout with holdout-v1.
case_name=holdout
fixture=holdout-v1
timeout 1650 nice -n 10 env -u INTENTS_DOCUMENT_QUALITY_JUDGE_CONFIG -u TEST_RUNNER_INTENTS_DOCUMENT_QUALITY_JUDGE_CONFIG \
  TEST_RUNNER_INTENTS_DOCUMENT_QUALITY_CORPUS="$PWD/Verification/Automation/Fixtures/DocumentQuality/$fixture.json" \
  TEST_RUNNER_INTENTS_DOCUMENT_QUALITY_OUTPUT="$SCRATCH/$case_name" \
  xcodebuild -quiet -jobs 2 -project FoundationEvals/FoundationEvals.xcodeproj -scheme FoundationEvals \
  -configuration Debug -destination 'platform=macOS' -derivedDataPath "$DD" \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= test-without-building \
  -only-testing:'FoundationEvalsTests/EvaluationDocumentQualityTests/controlledAnswersHaveCorrectRequirementScores()' \
  -parallel-testing-enabled NO -resultBundlePath "$SCRATCH/$case_name.xcresult"
```

## Narrow report

At f1b1774f9 the native search field ended at 684.5 points in a 665-point pane. The added inspection also drew two isolation warnings from its nested AppKit helper. After fitting search alongside the heading, wrapping the picker below it where needed and isolating the helper to the main actor, the same assertion passed. The complete field is inside the pane with at least 20 points to spare and there were no warnings. The UI target has a corresponding assertion for the hosted viewport. The two "Example" rows still carried identical case and score labels in the narrow report even though the correction menu distinguished them.

## Local checks through the compact table repair

The case column now includes the reply number when repetitions would otherwise be indistinguishable and the separate Repetition column is hidden. Compare the [previous compact table](evidence/before-reply-labels.png) with the [updated selection](evidence/disputed-pass.png). The report fixture uses two automatic passes with the second marked unscored by a reviewer. These images are native off-screen windows.

The full Debug run with the new table label passed **1,206** native tests and skipped five opt-in document quality tests. It reported zero failures and zero Xcode runtime warnings. The resource-dependent Core AI integration was explicitly excluded. The freshly exported delivery file still matched the one in the clean package byte for byte. The UI test target compiled separately. No local XCUITest ran. The [base UI failures](#reproduced-before-editing) still need the updated hosted run.

```sh
# Set SCRATCH to a new absolute directory and DD to a fresh derived data directory.
timeout 2100 nice -n 10 env TEST_RUNNER_INTENTS_PROMPT_CHECK_LIVE=1 TEST_RUNNER_INTENTS_DOCUMENT_LIVE_SMOKE=1 xcodebuild -quiet -jobs 2 -project FoundationEvals/FoundationEvals.xcodeproj -scheme FoundationEvals -configuration Debug -destination 'platform=macOS' -derivedDataPath "$DD" CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= test -only-testing:FoundationEvalsTests '-skip-testing:FoundationEvalsTests/CoreAIModelLoaderTests/configuredResourcesLoadAndGenerate()' -parallel-testing-enabled NO -resultBundlePath "$SCRATCH/native8.xcresult"
timeout 1500 xcodebuild -quiet -jobs 2 -project FoundationEvals/FoundationEvals.xcodeproj -scheme FoundationEvals -configuration Debug -destination 'platform=macOS' -derivedDataPath "$DD" CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= build-for-testing -only-testing:FoundationEvalsUITests -resultBundlePath "$SCRATCH/uiBuild2.xcresult"
```

The diff-selected Python run passed 406 tests. Function documentation reached 3,112 of 3,112, including 115 of 115 changed functions. ShellCheck, example compilation, web JavaScript syntax, styles and all 43 website tests passed. These counts describe this code check. They do not include signed distribution, customer use or the separate opt-in controls above.

## Other local checks

The workspace was on Apple silicon with Swift 6.4.4. All tests used synthetic or disposable data. Portable and ProductionEvals sources did not change during this work. Verification in the native app does not imply that the standalone plugin acquired a new prompt-check command.

| Command | Observed result |
| --- | --- |
| `timeout 900 nice -n 12 env SWT_EXPERIMENTAL_MAXIMUM_PARALLELIZATION_WIDTH=4 swift test -j 2 --skip 'SiriStudioLiveTests/signedCourtsideSiri'` | Six successful runs, 58 + 70 + 10 + 5 + 58 + 39 tests. The signed Courtside Siri exercise was excluded. |
| `timeout 720 bash script/ci_sdk_consumer.sh` | A clean Swift package imported and built against the three published products. |
| `timeout 900 bash script/ci_production_evals.sh` | 89 package tests and 98 CLI assertions passed, including process, resume and timeout coverage. The package checked [settlement and verdict retention](../../Packages/ProductionEvals/Tests/ProductionEvalsTests/ProductionWorkflowTests.swift#L837) and [known retry costs](../../Packages/ProductionEvals/Tests/ProductionEvalsTests/ProductionWorkflowTests.swift#L872). These are fixture costs. |
| `python3 -m unittest script.tests.test_foundation_evals_cli script.tests.test_update_signature` | 13 passed. |
| `timeout 180 swift test -j 1 --package-path "$SCRATCH/AppCheck"` | The [exported file](evidence/DeliveryCityTests.swift) ran as the sole test in a new package with a Swift 6.2 manifest targeting macOS 26. The actual runtime was macOS 27.4. No Intents dependency was linked. |
| `timeout 180 swift test -j 1 --package-path "$SCRATCH/Negative"` | Deliberately failed. Changing only the expected answer produced a separate mismatch for each of the three attempts. |

To repeat the positive check, place a copy of the exported file under `Tests/CheckTests/` in a new directory with the following `Package.swift`. The device needs Foundation Models available. A generated test that cannot reach the on-device model reports a failed precondition. It never falls back to the network.

```swift
// swift-tools-version: 6.2
import PackageDescription
let package = Package(name: "Check", platforms: [.macOS(.v26)], targets: [.testTarget(name: "CheckTests")])
```

## Additional live developer checks

- `timeout 240 nice -n 10 swift examples/OneLetter/Check.swift > "$SCRATCH/oneLetter.json"` completed eight requests. The original instructions passed the control and reproduced the recorded miss with a leading R. The revised instructions passed both inputs. Each outcome required two equal replies. The [example script](../../examples/OneLetter/Check.swift) checks the recorded miss by digest. It uses temperature zero and a 128-token response limit.
- `timeout 240 nice -n 10 .build/debug/intents-bench run @routing --markdown` made six fresh requests using the checked-out starter. A matched none of the three examples. B matched all three. No requests errored. Each pairing used one observation per variant on this Mac.
- Both examples used the local model and synthetic inputs. These checks exercise the standalone command and a separate public Swift script. Neither path depends on the new screen.

## Conflicting judge examples

At 13:57 UTC the independent reviewer plan_gate requested changes to the combined intent, specification and plan at cd5e7855a1b620bbe4e9e99af13b1c60f6dd2ab2. A correction followed by enrollment from Samples could remove every check for that reply. The revised plan covers both orders, the shared connector and Mac action, retention across assessments, atomic rejection and the explicit case-wide group assignment.

At 2026-12-29 13:58 UTC plan_gate accepted the three documents together at ba367a67b34be67769e55f9eef1341be31442e69 against 7e152082d76bee38ad513b9bd4323211ebcdb97e under the delegated Plan gate. The reviewer confirmed the common storage entry point and no remaining material planning issues.

On the unmodified implementation the four new enrollment tests failed for all 13 parameter combinations. Repeated collection added a second correction example. Enrolling a review after the matching correction lost the correction example ID. Re-enrolling for another assessment removed the earlier example. The in-process connector also replaced the prior identity. The live refund comparison passed independently in the same invocation.

```sh
timeout 1250 nice -n 10 env TEST_RUNNER_INTENTS_PROMPT_CHECK_LIVE=1 TEST_RUNNER_INTENTS_DOCUMENT_LIVE_SMOKE=1 xcodebuild -quiet -jobs 2 -project FoundationEvals/FoundationEvals.xcodeproj -scheme FoundationEvals -configuration Debug -destination 'platform=macOS' -derivedDataPath "$DD" CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= test -only-testing:FoundationEvalsTests/JudgeExampleEnrollmentTests -only-testing:FoundationEvalsTests/PromptCheckTests/liveRefundComparison\(\) -parallel-testing-enabled NO -resultBundlePath "$SCRATCH/enrollBefore.xcresult"
```

## Reproduce the currency failure

The opt-in `PromptCheckTests.liveRefundComparison` takes only the edited input, expected value and two instruction strings from the checked-in [example](../../examples/OneLetter/Pair.json) through the bundled lesson. It calls the actual Overview runner six times with default sampling and a 256-token response cap. The lesson's recorded answers are never passed to the runner. The test requires three replies per instruction set, consistent exact grading and the right inputs on comparison. It leaves the number of matches to the model.

| Real calls on this Mac | Original instructions | Preserve notation and currency |
| --- | --- | --- |
| Overview check, first run | [0 of 3](evidence/refund-original.png) | [3 of 3](evidence/refund-revised.png) |
| Standalone Swift Testing, fresh sessions | [1 of 3](evidence/RefundOriginal.swift.txt) | [3 of 3](evidence/RefundAmountTests.swift) |

Only the instructions changed between the two checks. In the first native run the model returned `12.40` three times in place of `$12.40`. The native captures show the comparison. The generated files differ in instructions and their derived function names. The original test failed attempts one and three with the missing dollar sign in two new responses. Its file carries an extra `.txt` extension here so copying the evidence directory cannot automatically add the failing example to a target. The revised file passed independently. Each ran as the only test in a separate package with the [same manifest](#other-local-checks). Fresh inference may produce different counts.

```sh
timeout 180 nice -n 10 swift test -j 1 --package-path "$SCRATCH/RefundOriginal"
timeout 180 nice -n 10 swift test -j 1 --package-path "$SCRATCH/RefundRevised"
```

## Recheck retained examples

The same 13 combinations that failed at a07632415 now pass. A matching sample review and a separate correction keep their IDs and inherit the requested case group. A changed review, repeated correction example or contrary verdict cannot replace an earlier example. Adding an annotation without collection keeps prior examples. The connector tests call the in-process authority with synthetic records and read the result from a fresh store. A historical-conflicts fixture checks all three identity fields and an explicit removal. The [retained example](evidence/retained-example.png) and [older conflicts](evidence/conflicting-examples.png) use deliberately seeded local records.

The focused run passed 182 tests, with no skips or runtime warnings. Inspection prompted a contrast and wording adjustment before the complete run. A mechanical check of the test routes passed all eight cases. The selected Python checks passed 406 tests.

```sh
timeout 1500 nice -n 10 env TEST_RUNNER_INTENTS_PROMPT_CHECK_LIVE=1 TEST_RUNNER_INTENTS_DOCUMENT_LIVE_SMOKE=1 xcodebuild -quiet -jobs 2 -project FoundationEvals/FoundationEvals.xcodeproj -scheme FoundationEvals -configuration Debug -destination 'platform=macOS' -derivedDataPath "$DD" CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= test -only-testing:FoundationEvalsTests/JudgeExampleEnrollmentTests -only-testing:FoundationEvalsTests/JudgmentCorrectionPersistenceTests -only-testing:FoundationEvalsTests/EvaluationReviewWorkflowTests -only-testing:FoundationEvalsTests/EvaluationReassessmentIntegrityTests -only-testing:FoundationEvalsTests/EvaluationDevelopmentWorkflowTests -only-testing:FoundationEvalsTests/MCPWorkspaceCompletionTests -only-testing:FoundationEvalsTests/MCPFeatureTests -only-testing:FoundationEvalsTests/MCPStoreAuthorityTests -only-testing:FoundationEvalsTests/EntryPresentationTests -parallel-testing-enabled NO -resultBundlePath "$SCRATCH/enrollAfter.xcresult"
python3 -m unittest script.tests.test_ci_native_routes
```

## Full validation after the enrollment change

All 1,212 enabled native tests passed and five opt-in document-quality tests were skipped. The resource-specific Core AI test was excluded. Xcode reported no runtime warnings. The UI test target built successfully with the final accessibility labels. User interaction still needs the hosted run.

The delivery fixture matched three times. The [second original refund run](evidence/refund-original-repeat.png) varied, with `12.40` twice and then `$12.40`. The [revised instructions](evidence/refund-revised-repeat.png) again matched all three times. The three Swift files from this run matched the earlier standalone test inputs byte for byte.

```sh
timeout 2100 nice -n 10 env TEST_RUNNER_INTENTS_PROMPT_CHECK_LIVE=1 TEST_RUNNER_INTENTS_DOCUMENT_LIVE_SMOKE=1 xcodebuild -quiet -jobs 2 -project FoundationEvals/FoundationEvals.xcodeproj -scheme FoundationEvals -configuration Debug -destination 'platform=macOS' -derivedDataPath "$DD" CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= test -only-testing:FoundationEvalsTests '-skip-testing:FoundationEvalsTests/CoreAIModelLoaderTests/configuredResourcesLoadAndGenerate()' -parallel-testing-enabled NO -resultBundlePath "$SCRATCH/native9.xcresult"
timeout 1500 xcodebuild -quiet -jobs 2 -project FoundationEvals/FoundationEvals.xcodeproj -scheme FoundationEvals -configuration Debug -destination 'platform=macOS' -derivedDataPath "$DD" CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= build-for-testing -only-testing:FoundationEvalsUITests -resultBundlePath "$SCRATCH/uiBuild3.xcresult"
```

The full diff routes to all native tests, four hosted UI groups, the portable suites, the SDK consumer, ProductionEvals, 29 Python suites and two macOS Python suites. After the enrollment and route changes, 406 selected tests passed. The final local baseline checked documentation on 3,117 of 3,117 functions including 131 of 131 changed functions. ShellCheck, Python example compilation, JavaScript syntax, style consistency, 43 website tests and whitespace checks all passed. The portable and ProductionEvals inputs remain unchanged. The figures above use Xcode’s top-level test counts. The 13 enrollment cases are parameter combinations across four tests.

## First window before any commands

The independent plan reviewer plan_gate accepted criterion 12 with the combined intent, specification and plan at aceecb245a491ca749ef108328c6808359698d25 against 0b936f521109bde0d3d02e96e440ba86e4842201 at 14:30 UTC under the delegated Plan gate. The reviewer confirmed 26 launch sites in eight suites and requested an assertion before activation or menu navigation.

The isolated standalone Debug app produced a fresh workspace and remained alive with no workspace window in both foreground and background. The existing check for a process would have passed. With the original EvaluationReviewUITests arguments it created the correct workspace file but exposed zero normal windows and zero accessibility windows. The launch-only probe used a new disposable directory and ignored restoration. It selected only the new process by bundle, PID and explicit storage argument. No user input was synthesized. The new hosted test requires an actual, usable Overview before requesting any navigation. The local evidence is from the running app, not a local XCUITest session.

In a minimal SwiftUI example with the same data-driven WindowGroup, removing the custom New command or changing the window type was unnecessary. With the same following arguments, passing the bare connector switch or a different bare option produced zero visible windows. Giving the switch an explicit value or using just a paired storage option produced one. No change to the app scene or ordinary launch policy is warranted by these observations.

The regression in d07bad6fc uses the normal first-launch path, without requesting the editor or bringing the app forward. All eight UI suites now share [typed launch options](../../FoundationEvals/FoundationEvalsUITests/UITestStorage.swift). Re-expanding those options against d07bad6fc showed that the same 20 explicit and 6 named storage selections, window dimensions, direct testing mode and other arguments survived. The two deterministic suggestion fixtures also use an explicit value. A temporary Swift harness compiled the same argument builders with [the app's isolation resolver](../../FoundationEvals/FoundationEvals/Services/AppLaunchIsolation.swift). Named and explicit paths, with and without those suggestions, each chose the expected workspace, and a hosted process still chose its test-only directory. This exercise did not open Application Support.

A real Debug launch with `--disable-mcp-autostart YES --evaluation-storage "$FRESH" -SUEnableAutomaticChecks NO -SUAutomaticallyUpdate NO`, matching the new test's arguments, opened one 1,180 × 780 workspace and created `workspace-v1.json`. Repeating with restoration ignored produced one window. At the smaller 1,000 × 752 size the same controls were visible. A dark launch also showed one full window. The accessibility tree contained the prompt and expected answer fields, **Use an example**, **Run 3 checks**, **Swift test**, **Save as suite**, **Overview tools**, **Start tutorial** and **Recorded example**. The probe checked the owned process and closed it normally. No keyboard or mouse events were sent. The [original guide failures](#reproduced-before-editing) remain separate from this launch issue.

```sh
swiftc -parse-as-library "$SCRATCH/Isolation.swift" FoundationEvals/FoundationEvals/Services/AppLaunchIsolation.swift -module-cache-path "$SCRATCH/window-cache" -o "$SCRATCH/isolation-check" && "$SCRATCH/isolation-check"
timeout 1500 xcodebuild -quiet -jobs 2 -project FoundationEvals/FoundationEvals.xcodeproj -scheme FoundationEvals -configuration Debug -destination 'platform=macOS' -derivedDataPath "$DD" CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= build-for-testing -only-testing:FoundationEvalsUITests -resultBundlePath "$SCRATCH/uiBuild5.xcresult"
strings "$DD/Build/Products/Debug/FoundationEvalsUITests-Runner.app/Contents/PlugIns/FoundationEvalsUITests.xctest/Contents/MacOS/FoundationEvalsUITests" | grep -E '^test(FirstLaunchPresentsOverview|OverviewCheckExportsAndSavesWithoutRunning|WalkthroughResumesAtTheChangedInput|GuideFollowsPromptIntoSuite)(AndReturnError|WithCompletionHandler):$' | sort -u
```

The final UI build compiled the direct launch test, the export path and both guide tests. Each was present in the UI test bundle. Local XCUITest execution was excluded. The local Python routing and repository checks passed after documenting 11 functions flagged in this round. The full route still includes all four hosted UI groups. There were 406 passing Python tests, 3,117 of 3,117 documented production functions, 163 of 163 documented changed functions and 43 passing website tests.

```sh
CI_TEST_SELECTION=$(python3 -c 'import json,sys; print(json.dumps(json.load(open(sys.argv[1]))["python_tests"]))' "$SCRATCH/routes.json") python3 script/ci_run_tests.py python
python3 script/docstring_coverage.py --minimum 81 && python3 script/changed_function_docs.py --base d3f1cf535 && shellcheck script/*.sh && PYTHONPYCACHEPREFIX=$SCRATCH/pycache python3 -m compileall -q examples && (cd website && node --check dist/app.js && node --check dist/demo-data.mjs && node --check dist/demo-interactions.mjs && node scripts/inline-styles.mjs --check && node --test tests/*.test.mjs) && git diff --check d3f1cf535 && git diff --cached --check && git diff --check
```

## Local builds and the preview

The app source was at `0b936f521` for both ad hoc builds. The stock development script publishes to `dist/Intents.app`, where an existing build was left in place. The separate build used the same Debug scheme, an isolated build directory and the [local script's exclusive rename](../../script/local_app_build.py) into a new preview path. The tested and delivered Debug libraries matched byte for byte. Both bundles passed strict local signature checks, contained executable code and had no embedded XCTest bundle. Only Debug included the development dylib. Both reported the scheme defaults 1.0 build 1. The [release process](../../script/release.sh#L77) supplies the shipping version and build. There was no distribution identity, signed upgrade, notarization, upload or push. Release ignores the Debug evaluation-directory argument and was not launched against the developer's workspace.

```sh
timeout 2000 nice -n 10 xcodebuild -quiet -jobs 2 -project FoundationEvals/FoundationEvals.xcodeproj -scheme FoundationEvals -configuration Debug -destination 'platform=macOS' -derivedDataPath "$SCRATCH/Standalone" -clonedSourcePackagesDirPath "$DD/SourcePackages" -disableAutomaticPackageResolution CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= build
timeout 2600 nice -n 10 xcodebuild -quiet -jobs 2 -project FoundationEvals/FoundationEvals.xcodeproj -scheme FoundationEvals -configuration Release -destination 'platform=macOS' -derivedDataPath "$DD" CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= build
cmp "$SCRATCH/Try-Intents.command" "dist/Try Intents.command" && zsh -n 'dist/Try Intents.command' && cmp "$SCRATCH/Standalone/Build/Products/Debug/Intents.app/Contents/MacOS/FoundationEvals.debug.dylib" "dist/Intents Prompt Check.app/Contents/MacOS/FoundationEvals.debug.dylib" && app="dist/Intents Prompt Check.app" && test -x "$app/Contents/MacOS/FoundationEvals" && test -z "$(find "$app" -name '*.xctest' -print -quit)" && test -f "$app/Contents/MacOS/FoundationEvals.debug.dylib" && codesign --verify --strict --deep "$app" && plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist" && plutil -extract CFBundleVersion raw "$app/Contents/Info.plist" && codesign -dvv "$app" 2>&1 | grep -E "^(Signature=|Identifier=|TeamIdentifier=)" && echo "Checked executable, test bundles, configuration, version, and signature"
app="$DD/Build/Products/Release/Intents.app" && test -x "$app/Contents/MacOS/FoundationEvals" && test -z "$(find "$app" -name '*.xctest' -print -quit)" && test ! -e "$app/Contents/MacOS/FoundationEvals.debug.dylib" && codesign --verify --strict --deep "$app" && plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist" && plutil -extract CFBundleVersion raw "$app/Contents/Info.plist" && codesign -dvv "$app" 2>&1 | grep -E "^(Signature=|Identifier=|TeamIdentifier=)" && echo "Checked executable, test bundles, configuration, version, and signature"
```

The launch-only check also ran the actual `dist/Try Intents.command` with a fresh, disposable home path for the launcher. It verified the app's new PID, bundle, explicit storage path and disabled connector before inspecting [its active window](evidence/first-window.png). This opened a single 1,180 × 780 window with the expected controls. The [dark window](evidence/first-window-dark.png) came from a separate, inactive launch. The [plain Overview](evidence/overview.png) is a native fixture. Opening the bundle alone does not supply the preview storage option. Use the local command to keep saved evaluations separate.

The independent experience coverage check at 0b936f521 matched all 76 traces to the app and their [source inventory](source-queue.json). It initially identified the exceptional migration behavior and retained judge example conflict. Both were addressed in the [report](review.md), with the enrollment repair covered above. This check measures coverage. It does not establish usability with developers or grant release approval.

## Stable review and action log

At 14:51 UTC on 29 December 2026, stable_review independently examined the exact diff from d3f1cf5356b681052cfe7a95b6fac860b5d8a411 to ba0112071634b88b478fbda37ffb88af6ba4fdf1. Decision **changes requested**. Read-only review under REVIEW.md, without rerunning tests, changing external systems or supplying human approval.

- **Bugs.** Five important findings. At that revision the review draft cache treated a return to the saved text as a fresh edit and could lose the requested removal after a failed clear. The editor's normalized equality could omit Unicode byte-only edits. The hosted first-check test rejected its own Delivery example sheet. A reassessed exact run could display a correction count while hiding the reason. Recheck ignored the separate subject snapshot. The reviewer also traced cancellation, correction identity and both orders of judge-example enrollment.
- **Privacy and authority.** No further material finding. Generation, clipboard and export were explicit. The reviewer inspected local model selection, escaped Swift source, isolated launches, signature and symbol checks. There was no new telemetry, provider, keychain or publishing access.
- **Plan and evidence.** Criteria 6–9 and hosted workflow coverage needed follow-through. No additional missing approval at this stage. The independent check confirmed the plan pins, 76-journey inventory, native and hosted routing, the earlier native counts and a real window. Local evidence cannot settle hosted interaction, the physical devices, remote grading or signed update.

I confirmed the source paths at this head. In particular, FoundationEvalsRunLifecycleUITests lines 127–132 invoke UITestStorage.waitFor inside the sheet created by WorkspaceOverviewView lines 105–113. UITestStorage lines 111–135 throw when any sheet exists. Both tests using runFirstModelCheck reach this contradiction before creating a suite. The existing assertions must run on a hosted Mac to demonstrate interaction. The other four findings require native reproductions and fixes below.

## Reproducing the stable review findings

At 14:53 UTC the independent plan reviewer plan_gate accepted the intent, spec and revised plan at 0f7b56c7aabe1f8acb19bc957761d41ef635f8aa against ba0112071634b88b478fbda37ffb88af6ba4fdf1 for this targeted work. This acceptance is limited to the combined plan. It includes superseding failed deletions, byte-only edits during debounce and quit, assessment identity and label, stale snapshot removal while confirming, and the expected modal sheet.

For direct native assertions, the pre-fix eligibility guard was moved intact from RunDetailView to JudgmentTarget.savedReply. The report mode still returned the original run mode. On the four affected test suites Xcode reported 64 passing functions, one opt-in live check skipped and **seven failing functions**. All 24 new parameter combinations failed. The two standalone failures were the byte-only quit gate and an attempted removal that recursively removed a directory in the synthetic fixture. These failures concern temporary test files only.

- After a saved note, both a same-session edit and an edit after reopening tried to write an already durable value on Undo. An unavailable review directory silently dropped the clear request in all four retry scenarios.
- Both timed saves and the quit gate restored UTF-8 bytes for composed é after pasting a decomposed e and accent. This affected instructions, expected answers, buffered prompts and incomplete suite drafts. A storage failure still allowed termination.
- An exact-origin run with either a deterministic or a rubric reassessment showed a disputed pass and offered no matching correction detail.
- A stale digest, different instructions, a byte-distinct prompt, changed expectation, unrecorded attachment, duplicate or absent case and removed snapshot each left a stale recheck available at confirmation.

```sh
timeout 1400 nice -n 13 xcodebuild -quiet -jobs 1 -project FoundationEvals/FoundationEvals.xcodeproj -scheme FoundationEvals -configuration Debug -destination 'platform=macOS' -derivedDataPath "$DD" CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= test -only-testing:FoundationEvalsTests/EditorPerformanceTests -only-testing:FoundationEvalsTests/EvaluationReviewWorkflowTests -only-testing:FoundationEvalsTests/SavedPromptCheckTests -only-testing:FoundationEvalsTests/JudgmentCorrectionPersistenceTests -parallel-testing-enabled NO -resultBundlePath "$SCRATCH/reviewRed.xcresult"
timeout 1400 nice -n 13 xcodebuild -quiet -jobs 1 -project FoundationEvals/FoundationEvals.xcodeproj -scheme FoundationEvals -configuration Debug -destination 'platform=macOS' -derivedDataPath "$DD" CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= test '-only-testing:FoundationEvalsTests/EditorPerformanceTests/observedByteOnlyEditDebouncesBeforeLeaving()' -parallel-testing-enabled NO -resultBundlePath "$SCRATCH/observerRed.xcresult"
```

The additional isolated NSHostingView test failed with the existing SuiteAutosaveObserver still mounted. After a four-second deadline the persisted instructions retained the original bytes. The timed test reads back a fresh store before disappearance or quit can mask a missing autosave. An inline source check of the two first-model test flows also failed at the call to the generic sheet-rejecting wait, confirming the expected sheet mismatch.

## Repairs after independent review

At 15:12 UTC the expanded local tests passed on the implementation following `dfd5adeb5`. Xcode recorded **108 passing functions and 137 passing argument cases**, no failures or skips. This includes the mounted-editor debounce test, all four repaired paths, the opt-in local prompt and saved failure, adjacent storage recovery, reassessment, judge enrollment and repository linking. The separate sheet check below passed for the two first-model flows. It checks source ordering only. Actual interactions require the hosted UI suite.

- Saved and pending review text are separate. Undo to the durable value cancels a write. A failed clear keeps the last note in memory, stays hidden from re-editing on navigation, retries on flush and prevents a normal quit until the latest operation succeeds. Removal operates on a single file.
- An edit increments an observed counter. After debounce, when Swift says the contents are equal, the store compares the complete persisted bytes. The same rule covers incomplete drafts, saved definitions, buffered prompts, undo and the final quit gate.
- The first-check fixture waits for its Delivery example sheet, scopes the create button to that sheet and waits through dismissal. The general unexpected-sheet check stays in place.
- The report uses the selected assessment to identify a saved reply, correction and scoring mode, even when the original run used exact text. The original run configuration stays intact.
- A present subject snapshot must have a valid digest and agree with the recorded instructions, case and lack of attachments. Removing or replacing it during confirmation invalidates the handoff. Older runs without a separate snapshot still need the frozen definition and a matching recorded turn.

```sh
timeout 1600 nice -n 12 env TEST_RUNNER_INTENTS_PROMPT_CHECK_LIVE=1 xcodebuild -quiet -jobs 2 -project FoundationEvals/FoundationEvals.xcodeproj -scheme FoundationEvals -configuration Debug -destination 'platform=macOS' -derivedDataPath "$DD" CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= test -only-testing:FoundationEvalsTests/EditorPerformanceTests -only-testing:FoundationEvalsTests/EvaluationReviewWorkflowTests -only-testing:FoundationEvalsTests/SavedPromptCheckTests -only-testing:FoundationEvalsTests/JudgmentCorrectionPersistenceTests -only-testing:FoundationEvalsTests/EvaluationReassessmentIntegrityTests -only-testing:FoundationEvalsTests/JudgeExampleEnrollmentTests -only-testing:FoundationEvalsTests/RepositoryLinkIntegrityTests -only-testing:FoundationEvalsTests/EvaluationStorePersistenceRecoveryTests -only-testing:FoundationEvalsTests/PromptCheckTests -parallel-testing-enabled NO -resultBundlePath "$SCRATCH/reviewGreen.xcresult"
python3 - <<'PY'
from pathlib import Path
d=Path('FoundationEvals')
shared=(d/'FoundationEvalsUITests/UITestStorage.swift').read_text()
assert 'app.sheets.firstMatch' in shared and 'try requireNoAlert(in: app)' in shared
overview=(d/'FoundationEvals/Views/WorkspaceOverviewView.swift').read_text()
assert '.sheet(isPresented: $showingExample)' in overview and 'showingExample = false' in overview
s=(d/'FoundationEvalsUITests/FoundationEvalsRunLifecycleUITests.swift').read_text()
assert s.count('try runFirstModelCheck(endpointPath:')==2
start=s.index('app.menuItems["Delivery example"].click()')
end=s.index('let expected = app.textViews["Scoring expected text"]',start)
flow=s[start:end]
assert 'UITestStorage.waitFor(start,' not in flow, 'Generic wait rejects the expected delivery sheet in both flows'
assert 'app.sheets' in flow and '.buttons["Create example suite"]' in flow
assert flow.index('.waitForExistence(') < flow.index('start.click()') < flow.index('waitForNonExistence(')
print("Both first-check flows wait for the expected sheet through dismissal. General alert checks remain.")
PY
```

The documentation and shell checks, example compilation, JavaScript syntax and inline styles, 43 website tests and diff checks all passed. Documentation coverage was 3,122/3,122 overall and 180/180 changed functions.

```sh
python3 script/docstring_coverage.py --minimum 81 && python3 script/changed_function_docs.py --base d3f1cf535 && shellcheck script/*.sh && PYTHONPYCACHEPREFIX=$SCRATCH/pycache python3 -m compileall -q examples && (cd website && node --check dist/app.js && node --check dist/demo-data.mjs && node --check dist/demo-interactions.mjs && node scripts/inline-styles.mjs --check && node --test tests/*.test.mjs) && git diff --check d3f1cf535 && git diff --cached --check && git diff --check
```

## Four on-device comparisons

With the same synthetic refund input, default sampling and 256-token cap, these were the four recorded Mac runs of `PromptCheckTests.liveRefundComparison`. Each row used six new on-device sessions. Three responses with the original instructions came first, then three with the edited instructions. An external Swift Testing run is separate and appears [above](#reproduce-the-currency-failure).

| Xcode result | Original instructions | Require the original notation |
| --- | --- | --- |
| `enrollBefore` | [0/3](evidence/refund-original.png) | [3/3](evidence/refund-revised.png) |
| `native9` | [1/3](evidence/refund-original-repeat.png) | [3/3](evidence/refund-revised-repeat.png) |
| `reviewGreen` | [1/3](evidence/refund-original-third.png) | [3/3](evidence/refund-revised-third.png) |
| `native10` | [3/3](evidence/refund-original-last.png) | [3/3](evidence/refund-revised-last.png) |

The original instructions sometimes passed all three attempts. A single green count cannot clear a known problem. The fixed order, one model, one device and small sample all limit the inference. The final exported delivery and both refund files matched the originals in this record byte for byte. The native test checks the runner and its counts, allowing the model to vary. The exported test makes an assertion on each response.

## Local verification after repairs

At `6bcde5168a7415fa551be476eb58110112f9a636` the full non-UI Xcode run reported **1,220 passed, 0 failed, 5 skipped**. It also recorded 960 passing parameter rows and no runtime warning nodes. This includes three live prompt tests, a document smoke check and the mounted editor test. The skipped cases cover controlled answers, broad and focused document generation, semantic controls and historical false approvals. The resource-specific Core AI case was excluded. The normal run cannot override the separate [failed scoring controls](#frozen-grading-controls).

The fully selected local Python run passed 406 tests. The CI selection for the whole diff still includes the native suite, four UI groups, SDK consumer, ProductionEvals and the portable suites. The UI bundle built. All six selectors listed below were present. UI execution remains a hosted requirement. The local launch check and in-process view renders are different evidence.

```sh
timeout 2100 nice -n 10 env TEST_RUNNER_INTENTS_PROMPT_CHECK_LIVE=1 TEST_RUNNER_INTENTS_DOCUMENT_LIVE_SMOKE=1 xcodebuild -quiet -jobs 2 -project FoundationEvals/FoundationEvals.xcodeproj -scheme FoundationEvals -configuration Debug -destination 'platform=macOS' -derivedDataPath "$DD" CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= test -only-testing:FoundationEvalsTests '-skip-testing:FoundationEvalsTests/CoreAIModelLoaderTests/configuredResourcesLoadAndGenerate()' -parallel-testing-enabled NO -resultBundlePath "$SCRATCH/native10.xcresult"
timeout 1500 xcodebuild -quiet -jobs 2 -project FoundationEvals/FoundationEvals.xcodeproj -scheme FoundationEvals -configuration Debug -destination 'platform=macOS' -derivedDataPath "$DD" CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= build-for-testing -only-testing:FoundationEvalsUITests -resultBundlePath "$SCRATCH/uiBuild6.xcresult"
strings "$DD/Build/Products/Debug/FoundationEvalsUITests-Runner.app/Contents/PlugIns/FoundationEvalsUITests.xctest/Contents/MacOS/FoundationEvalsUITests" | grep -E '^test(FirstLaunchPresentsOverview|OverviewCheckExportsAndSavesWithoutRunning|WalkthroughResumesAtTheChangedInput|GuideFollowsPromptIntoSuite|FirstModelCheckExplainsTheSavedResult|FirstModelCheckFailureGuidesEditAndRerun)(AndReturnError|WithCompletionHandler):$' | sort -u
python3 - "$SCRATCH/routes.json" <<'ROUTES'
import json, os, subprocess, sys
from script.ci_routes import coverage
paths = set()
for args in (["diff", "--no-renames", "--name-only", "d3f1cf535...HEAD"],
             ["diff", "--no-renames", "--name-only", "HEAD"],
             ["ls-files", "--others", "--exclude-standard"]):
    paths.update(os.fsdecode(p) for p in subprocess.check_output(["git", *args, "-z"]).split(b"\0") if p)
with open(sys.argv[1], "w") as target:
    json.dump(coverage(sorted(paths)), target)
ROUTES
CI_TEST_SELECTION=$(python3 -c 'import json,sys; print(json.dumps(json.load(open(sys.argv[1]))["python_tests"]))' "$SCRATCH/routes.json") nice -n 15 python3 script/ci_run_tests.py python
```

`routes.json` contains the output of `script.ci_routes.coverage` for changed files since `d3f1cf535` including new files. Xcode counts and attachments were read with these commands for each result, here using the full run.

```sh
xcrun xcresulttool get test-results summary --path "$SCRATCH/native10.xcresult"
xcrun xcresulttool get test-results tests --path "$SCRATCH/native10.xcresult"
xcrun xcresulttool export attachments --path "$SCRATCH/native10.xcresult" --output-path "$SCRATCH/native10-images"
```

## Opening a 1.8.0 workspace

**Passed for synthetic local data.** The [writer](evidence/From180.swift.txt) ran under the [1.8.0 source](https://github.com/coryparrry/Intents/releases/tag/v1.8.0). The [reader](evidence/Reopen.swift.txt) ran under `6bcde5168`. Both tests were discovered, one passed in each build, no skips. These are local, source-built, ad hoc Debug test hosts. The installer, signing identity, updater, actual user preferences and other devices remain unverified.

- The writer created a linked repository and two suites in an empty location, using the old stores. It imported a PNG and saved a review, human correction, two judge examples, approval and incomplete drafts. The run, assessment and interrupted marker used synthetic fixtures. No production model call or customer data was needed.
- The new store loaded the unfinished case and review, recovered the interrupted run and removed its active marker. It reopened the correct original approval, annotation and two held-out examples, showed one disputed pass and retained the correction reason. It edited and undid the draft note, created a new three-attempt suite without run history, prepared for termination, then reopened each suite through a second store. It found one recovered interruption.
- Against an untouched copy of the original 11 files, nine matched byte for byte, including the test manifest. Only the active marker and workspace catalog changed. The new run record used the original interruption ID. Both the PNG and the linked file matched the original manifest. This is a compatibility check on these data types. The exceptional unsealed recovery described in the report was outside this fixture.

An initial archive missed the package manifest and never built. The first successful read of the linked path stopped at a test assumption. A literal prefix compared `/tmp` with `/private/tmp`. FileManager now verifies the file is inside the fixture repository. The path and byte checks both passed after restoring the original synthetic input. No product code changed for that retry. The build inputs were compared against Git, 498 files from the old version and 569 from the new one. In each case the only added Swift file was the isolated test.

To reproduce on a Mac with a fresh absolute `SCRATCH` path containing only letters, numbers, slashes, hyphens and underscores, use the pinned dependencies from a successful native build at `DD`. The steps below combine archive preparation and the two successful commands. The reader expects the original absolute repository path. Keep the workspace at `case1`. The copies use APFS cloning.

```sh
set -eu
test ! -e "$SCRATCH/Reopen"
mkdir -p "$SCRATCH/Reopen/old" "$SCRATCH/Reopen/new"
for revision in 5cdc347422fa59453bcf1635b3a7669d96813713 6bcde5168a7415fa551be476eb58110112f9a636; do
    git cat-file -e "$revision^{commit}" 2>/dev/null || git fetch origin "$revision"
done
git archive 5cdc347422fa59453bcf1635b3a7669d96813713 Package.swift FoundationEvals Sources Tests Packages/ProductionEvals/Sources/ProductionEvals plugins/apple-foundation-evals/native/AppEngine | tar -x -C "$SCRATCH/Reopen/old"
git archive 6bcde5168a7415fa551be476eb58110112f9a636 Package.swift FoundationEvals Sources Tests Packages/ProductionEvals/Sources/ProductionEvals plugins/apple-foundation-evals/native/AppEngine | tar -x -C "$SCRATCH/Reopen/new"
cp -cR "$DD/SourcePackages" "$SCRATCH/Reopen/Pinned"
python3 - "$SCRATCH" <<'PY'
from pathlib import Path
import sys
root=Path(sys.argv[1])
assert root.is_absolute() and ' ' not in str(root)
for name,revision in [('From180','old'),('Reopen','new')]:
    target=root/'Reopen'/revision/'FoundationEvals/FoundationEvalsTests/CompatibilityTests.swift'
    source=Path('intent/2026-12-29-prompt-check/evidence')/(name+'.swift.txt')
    with target.open('x') as out:
        out.write(source.read_text().replace('$SCRATCH',str(root)))
PY
(cd "$SCRATCH/Reopen/old" && timeout 2300 nice -n 17 env TEST_RUNNER_INTENTS_REOPEN_CASE=case1 xcodebuild -quiet -jobs 1 -project FoundationEvals/FoundationEvals.xcodeproj -scheme FoundationEvals -configuration Debug -destination 'platform=macOS' -derivedDataPath "$SCRATCH/Reopen/Build" -clonedSourcePackagesDirPath "$SCRATCH/Reopen/Pinned" -disableAutomaticPackageResolution -skipPackageUpdates CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= test -parallel-testing-enabled NO -only-testing:FoundationEvalsTests/CompatibilityTests -resultBundlePath "$SCRATCH/write180b.xcresult")
cp -cR "$SCRATCH/Reopen/case1" "$SCRATCH/Reopen/seed"
(cd "$SCRATCH/Reopen/new" && timeout 2300 nice -n 17 env TEST_RUNNER_INTENTS_REOPEN_CASE=case1 xcodebuild -quiet -jobs 1 -project FoundationEvals/FoundationEvals.xcodeproj -scheme FoundationEvals -configuration Debug -destination 'platform=macOS' -derivedDataPath "$SCRATCH/Reopen/Build" -clonedSourcePackagesDirPath "$SCRATCH/Reopen/Pinned" -disableAutomaticPackageResolution -skipPackageUpdates CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= test -parallel-testing-enabled NO -only-testing:FoundationEvalsTests/CompatibilityTests -resultBundlePath "$SCRATCH/readReviewB.xcresult")
```

## Final local decision

At 15:31 UTC on 29 December 2026, stable_review revisited the five requested changes from `ba0112071634b88b478fbda37ffb88af6ba4fdf1` to `6bcde5168a7415fa551be476eb58110112f9a636`. The independent reviewer found all five resolved in source and no remaining material issue in that scope. They checked draft undo and removal, Unicode edits through autosave, handling of the expected sheet, the selected correction and the subject snapshot. They inspected the 108 focused passes, 1,220 full passes with five skips and the compatibility pass. The earlier privacy and authority review stands. They did not run builds, UI automation or a signed installation. The independent experience reviewer also confirmed all 24 evidence links on the four affected journeys.

The separate preview was rebuilt at the reviewed source using the [Debug command](#local-builds-and-the-preview). Its signature, executable, launcher, absence of test bundles and byte comparison passed. The actual launcher, paired UI arguments and dark launch each opened a single window in fresh storage and exited normally. Light and dark captures matched the checked-in images byte for byte. No mouse or keyboard automation was used in the app. The updated walkthrough has 11 screens in four groups. I inspected the comparison in headless Chrome at 1,230 points wide and in dark appearance at 390 and 320 points.

**Hold distribution.** The earlier ad hoc Release build at `0b936f521` passed. The additional Release build using the same command at `6bcde5168` was interrupted with exit 130 to honor the request to wrap up. Repeat it before packaging. The five review fixes are covered by the Debug build. Hosted interaction, the known document scoring failures, signed update, device and human qualification remain open. No push, release or human approval.
