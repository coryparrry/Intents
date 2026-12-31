# PR 235 review verification

Independent non-author /root/followup_plan accepted intent, spec and plan together under delegated authority at 2026-12-31 13:24:34 UTC, 66e038c6692a1b4838c740ab2fb56638eb62a87e against eedb45d1760f09b0e6f7dabb8d71e059e34197d2. No material findings. Cover atomic rejection, both cancellation paths and byte-limited agenda output. Preserve local-only custom endpoints and synthetic data.

The earlier hosted dispatch passed 77 UI tests and ten additional settings repetitions. This includes the two tutorial scenarios from #215, both review scenarios and both Siri checks in the previous records. The recovered Siri screenshot shows the first utterance after removal. This evidence predates the follow-up.

At 66e038c66 before implementation, 43 native tests passed, four opt-ins skipped and seven failed. Failures were invalidCalibrationSource, incompleteCorrectedReport, disclosureApprovalRejectsBufferedPromptsBeforeSaving, pairedPreviewAnswer, cancelledLookup, agendaLimit and deliveryOptions. Both cancellation exits lacked terminal records. All 15 targeted view connections were absent in the focused diagnostic. The source probe is a one-time comparison against review claims, independent of native and hosted interaction tests.

```sh
python3 intent/2026-12-31-review-followup/check_wiring.py
nice -n 15 xcodebuild -quiet -jobs 3 -project FoundationEvals/FoundationEvals.xcodeproj -scheme FoundationEvals -configuration Debug -destination 'platform=macOS' -derivedDataPath "$D/Build" -clonedSourcePackagesDirPath "$PACKAGES" -disableAutomaticPackageResolution -skipPackageUpdates CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= COMPILER_INDEX_STORE_ENABLE=NO GCC_GENERATE_DEBUGGING_SYMBOLS=NO DEBUG_INFORMATION_FORMAT= SWIFT_SERIALIZE_DEBUGGING_OPTIONS=NO test -parallel-testing-enabled NO -collect-test-diagnostics never '-only-testing:FoundationEvalsTests/JudgeExampleEnrollmentTests' '-only-testing:FoundationEvalsTests/JudgmentCorrectionPersistenceTests' '-only-testing:FoundationEvalsTests/PromptToolsTests' '-only-testing:FoundationEvalsTests/PromptToolWorkflowTests' '-only-testing:FoundationEvalsTests/SavedPromptCheckTests' '-only-testing:FoundationEvalsTests/MCPAppControlTests/disclosureApprovalRejectsBufferedPromptsBeforeSaving()' '-only-testing:FoundationEvalsTests/EvaluationReassessmentIntegrityTests/correctedJudgeCollectionInvalidatesOnlyAfterSuccessfulPersistence()' -resultBundlePath "$D/follow-red.xcresult"
xcrun xcresulttool get test-results summary --path "$D/follow-red.xcresult"
```

## Decisions and results

- **Judge evidence.** Models/JudgmentTarget.swift and Stores/EvaluationStore.swift now check the selected contract, case digest, subject snapshot and stored images before collecting an example. Notes can still be saved without enrollment. The canonical disclosure guard compares exact editor content. The two positive persistence fixtures now use evidence-bound model assessments. JudgeExampleEnrollmentTests covers mode, missing snapshot, stale digest, corrupt snapshot, threshold, case digest, missing image and incomplete-report guidance. Reviewed the native conflicting-verdict capture and asserted the pane warning for both conflicting rows and its removal.
- **Prompt context.** Stores/PromptToolWorkflow.swift carries retained earlier prompts into recorded and production previews. ConversationTraceSection and WorkflowSpanDetail select history before the turn. SiriStudioInspector uses the selected repeat. ProductionWorkspaceSheets, ProductionWorkspaceView and ProductionResultDetailView use the encoded case's setup with the row prompt and answer, plus suite settings when available. A dataset without a scoring contract treats an explicit expected field as the editable exact reference. A known rubric never uses its reference for exact matching. No previous responses, restored transcript or personal stores are loaded by these previews. CaseImportView and the suggested revision action copy the editor settings. Preview checks cover production row overrides, malformed input, retained and reset history, the revised prompt and the paired debugger anchor.
- **Scope.** Oversize judge inputs, empty or document practice, missing profile instructions and stale experiments cannot start misleading comparisons. A developer-device run also disables the suite toolbar action. SavedPromptCheck.swift permits prewarming and streaming only when the two recorded configurations agree. Both cancellation paths in Services/PromptToolRunner.swift finalize admitted calls without output. LivePromptTools.swift reserves space for the agenda notice before hitting the line or UTF-8 cap. Long multibyte titles and a gap at the limit are covered. The lifecycle UI test waits for the delivery menu item.
- **Evidence.** The first incremental compile found a missing UTF-8 view on a string comparison. After correction, the same focused invocation with follow-green2.xcresult passed 51 with four skips and no failures. The diagnostic now finds 15/15 connections. Native and UI build-for-testing passed. The full non-UI suite passed 1,255 with zero failures and six opt-in skips including live news and the five document campaigns. The standard manual exclusions still apply. Confirmed actual execution of liveConversation, holidayAlbum and liveSavedFailure. The mounted conversation shows a real on-device call to simulated searchAlbums, one earlier prompt and simulated output. No private Photos access.
- **Reproduction.** Both pinned archives resolve locally. Added a fetch fallback and route generation to the earlier compatibility instructions. Use Xcode's TEST_RUNNER_ forwarding for the opt-ins. The local HTTP bridge remains explicitly restricted to loopback with per-query consent under the accepted [original contract](../2026-12-29-overview-tools/spec.md). No remote HTTP support was added.

```sh
nice -n 15 xcodebuild -quiet -jobs 3 -project FoundationEvals/FoundationEvals.xcodeproj -scheme FoundationEvals -configuration Debug -destination 'platform=macOS' -derivedDataPath "$D/Build" -clonedSourcePackagesDirPath "$PACKAGES" -disableAutomaticPackageResolution -skipPackageUpdates CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= COMPILER_INDEX_STORE_ENABLE=NO GCC_GENERATE_DEBUGGING_SYMBOLS=NO DEBUG_INFORMATION_FORMAT= SWIFT_SERIALIZE_DEBUGGING_OPTIONS=NO build-for-testing -only-testing:FoundationEvalsTests -only-testing:FoundationEvalsUITests
TEST_RUNNER_INTENTS_PROMPT_CHECK_LIVE=1 TEST_RUNNER_INTENTS_DOCUMENT_LIVE_SMOKE=1 CI_TEST_SELECTION='["FoundationEvalsTests"]' TEST_RUNNER_INTENTS_TOOLS_LIVE=1 nice -n 15 python3 script/ci_native_tests.py --products "$D/Build/Build/Products" --result "$D/follow-full.xcresult"
xcrun xcresulttool get test-results summary --path "$D/follow-full.xcresult"
xcrun xcresulttool export attachments --path "$D/follow-full.xcresult" --output-path "$D/final-attachments"
npm ci --prefix Tools/DocstringCoverage --ignore-scripts --no-audit --no-fund
go run github.com/rhysd/actionlint/cmd/actionlint@v1.7.12 -color -ignore 'label "xcode-27" is unknown'
shellcheck script/*.sh
python3 -m compileall -q examples
(cd website && node --check dist/app.js && node --check dist/demo-data.mjs && node --check dist/demo-interactions.mjs && node scripts/inline-styles.mjs --check && node --test tests/*.test.mjs)
python3 -m unittest script.tests.test_docstring_coverage script.tests.test_changed_function_docs
CI_TEST_SELECTION=$(python3 -c 'import json,sys;print(json.dumps(json.load(open(sys.argv[1]))["python_tests"]))' "$D/coverage.json") python3 script/ci_run_tests.py python
python3 script/changed_function_docs.py --base d3f1cf535
python3 script/docstring_coverage.py --minimum 81
git diff --check "$(git merge-base origin/main HEAD)" HEAD --
git diff --cached --check
git diff --check
```

The pre-push union against fetched d3f1cf535 selects [full coverage](coverage.json). All selections match the [main diff](../2026-12-31-release-stability/coverage.json), with only reasons differing. 406 Python checks, 37 detector tests, 43 website tests, syntax checks, actionlint and ShellCheck passed. The changed-function check initially requested a comment on the modified baseline test. Use the [integrated local results](../2026-12-31-release-stability/verification.md) for the unchanged portable Swift, macOS scripts, plugin, SDK consumer and production package. Implementation changes are confined to the Mac app, its tests and documentation. No changes to dependency locks, Xcode membership, shared app engine, CLI, SDK, workflows or environment. Hosted UI testing remains required after the authorized local exception.

### Prior gate evidence

The following records contain the delegated independent non-author decisions, exact combined intent, specification and plan revisions, dates and scope. Retain those pinned documents unchanged. The [workflow](../../docs/sdlc/workflow.md) governs reserved decisions and retained approvals. Reopen the combined gate for material changes or unresolved material findings.

- [Prompt check and revisions](../2026-12-29-prompt-check/verification.md)
- [Overview tools](../2026-12-29-overview-tools/verification.md)
- [App prompt tools](../2026-12-29-app-prompt-tools/verification.md)
- [Release stabilization](../2026-12-31-release-stability/verification.md)
- [Siri recovery](../2026-12-31-siri-recovery/verification.md)
- [Review controls](../2026-12-31-review-controls/verification.md)

## Additional gate and review findings

At 13:39 UTC independent reviewer /root/followup_review held eedb45d17..c4d448edd for the rubric, prompt and expected answer mismatch, loss of recorded generation settings, missing final-turn exact answers and #232 and #233 in the top-level comment. No additional privacy findings. The linked paired answer ticket #234 is covered by pairedPreviewAnswer. /root/linked_plan independently accepted all three revised planning files at 53284c123ac8ff87b63e97d05138bd20fc7dc77a against c4d448edd0c9c5439030a1ac5b2ff5f43991b211 at 2026-12-31 13:39:15 UTC under delegated authority. Retain settings on unchanged Continue and Cancel. Explicit replacement must clear identical inputs too.

At 53284c123 the linked-red.xcresult rerun of the focused command reproduced the additional rubric and authored-text failures in invalidCalibrationSource, 52 passed, one failed and four skipped. The probe failed at four added entry points. Checkpoint c4be4540e. The optimized intermediate app at c4d448edd passed the signature and source check but is superseded.

JudgmentTarget now derives rubric criteria from the selected assessment and requires a unique case with byte-identical prompt and expected text. PromptCheck.applyPicker and the picker completion path retain results on Cancel and unchanged settings. PromptToolWorkflow transfers the model settings to previous setup turns and both recorded input variants. The saved trace actions distinguish scored exact turns from setup turns. PlaygroundView and ConversationConfigurationEditor restrict setup copies to preceding prompts. The comparison covers enabled and disabled temperature, nondefault limit, final reset versus active projection and unchanged, edited or explicitly replaced settings. No saved transcript or past response is replayed.

Re-ran the build-for-testing and full native commands above with linked-full.xcresult. 1,257 passed with no failures and the same six opt-in skips. All nine invalidCalibrationSource cases, pickerPreservesEvidence and both earlierTurnSettings cases passed. Both test targets built. 19/19 reviewed connections, 311/311 changed functions, 3,198/3,198 production functions and whitespace checks passed. The generated coverage recipe matched selected coverage. Both archived package manifests were readable. The linked fixes change Mac code only, so the previous script checks and unaffected package results still apply. Proposed PR metadata passes with 20 curated entries. The maintainer's exception for local XCUITest remains disclosed.

## Review menu enrollment

At 2026-12-31 13:48:50 UTC /root/linked_review independently held c4d448edd..bf1eea2f6. The picker, generation settings, earlier inputs and correction dialog passed review. ReviewSampleEditor could still enroll a human review against an altered assessment. No additional privacy findings. This is a second entry point under the same accepted requirement. For future enrollment changes, exercise both the review menu and the correction sheet with the same altered evidence.

The first intermediate rebuild and an attempted focused run ran out of space. These yielded no valid results. After cleanup, the focused command above with route-red.xcresult reported 55 passes, four opt-in skips and one failing test. All three arguments to reviewCannotEnrollAlteredEvidence failed before the fix. Checkpoint f81d37770 retains the test. EvaluationStore.addReviewToJudgeChecks in Stores/EvaluationStore+Review.swift now selects the correct JudgmentTarget and shares collectionIssue with the correction route. It preserves the annotation, image checks, retained verdict handling and identical review re-enrollment. There is no change to saved formats or retrospective review of existing examples.

The same build-for-testing command built native and UI targets. With route-full.xcresult, the full command passed 1,258 native tests, zero failures and six skips as above. Confirmed all three new rows and nine calibration rows passed. Inspected the synthetic light conversation and conflict captures and dark rubric advisory exported to route-attachments. The album call used the real local model and simulated data. No local XCUITest. Documentation passed for 312/312 changed functions and 3,198/3,198 production functions. All 19 wiring checks and diff checks passed.

## Push decision

Independent reviewer /root/linked_review closed the specific remaining finding at 2026-12-31 14:00:39 UTC on bf1eea2f6..97ef721fa415b747ee45214c82fac6160a1f3885. The selected target now passes the shared guard before mutation. Repeat enrollment, image validation and the three unchanged regression cases held. No further access or privacy findings. This review covers the feature fixes only.

Built the optimized arm64 app from 97ef721fa. Both ad hoc signature checks passed, the candidate contains the requested source revision and no native test plug-in. Workspace defaults remain version 1.0 build 1. This is a local evaluation build only. No distribution signature, notarization, updater or release claim.

```sh
nice -n 15 xcodebuild -quiet -jobs 2 -project FoundationEvals/FoundationEvals.xcodeproj -scheme FoundationEvals -configuration Release -destination 'platform=macOS' -derivedDataPath "$D/Build" -clonedSourcePackagesDirPath "$PACKAGES" -disableAutomaticPackageResolution -skipPackageUpdates CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= COMPILER_INDEX_STORE_ENABLE=NO ARCHS=arm64 FOUNDATION_EVALS_SOURCE_COMMIT=97ef721fa415b747ee45214c82fac6160a1f3885 build
app="$D/Build/Build/Products/Release/Intents.app"
codesign --verify --deep --strict "$app"
test "$(plutil -extract FoundationEvalsSourceCommit raw "$app/Contents/Info.plist")" = 97ef721fa415b747ee45214c82fac6160a1f3885
test ! -e "$app/Contents/PlugIns/FoundationEvalsTests.xctest"
lipo -archs "$app/Contents/MacOS/FoundationEvals"
dest="dist/Intents Candidate 97ef721fa.app"
test ! -e "$dest"
ditto "$app" "$dest"
codesign --verify --strict --deep "$dest"
plutil -extract FoundationEvalsSourceCommit raw "$dest/Contents/Info.plist"
```

Fetched main at 5cdc34742, the stacked base at d3f1cf535 and the prior feature head at eedb45d17. The complete diff including local changes regenerates [coverage.json](coverage.json) exactly. Reuse the script results above and the [portable, production, consumer and plugin checks](../2026-12-31-release-stability/verification.md) because the follow-up changes only Mac sources, tests and documentation outside those inputs. All affected native checks were repeated. Validated 20 curated entries against the actual PR title and body. The maintainer authorized hosted UI execution in place of local UI automation. Verify all selected jobs on the pushed revision, check review threads and retain [PR 235](https://github.com/coryparrry/Intents/pull/235) unmerged. The earlier document judge errors, private-store and device qualification, parent review and human release decisions remain open.
