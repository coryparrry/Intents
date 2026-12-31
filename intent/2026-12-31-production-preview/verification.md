# Production previews and hosted UI verification

Independent non-author /root/production_plan accepted the combined intent, spec and plan at 935914222100569c5b38c128a0be4c35178da2cc against 261ed6f8869bfcf5982c3afea384be2acf8cf083 under delegated authority at 2026-12-31 15:10:04 UTC. No material findings. Include the new-batch draft and a command job with native-shaped bytes. Check the declared job type before decoding native context.

All 39 inline review threads on [PR 235](https://github.com/coryparrry/Intents/pull/235) were answered and confirmed resolved. The top-level follow-up confirms #232, #233 and #234 are addressed and reports #236. The [prior verification](../2026-12-31-review-followup/verification.md) and [visual evidence](https://github.com/coryparrry/Intents/pull/235/artifacts/2) apply to the earlier app code.

## Before implementation

[Hosted run 52979439993](https://github.com/coryparrry/Intents/actions/runs/52979439993/attempts/1) at 261ed6f88 ran 77 passing UI tests. The 25-minute step limit expired immediately after Xcode reported success. The retained review result bundle reported 33 passes, no failures and no skips. The previous two runs of those 33 cases took 1,364 and 1,346 seconds, so the failed jobs alone were retried on another runner. Keep the step and job budgets unchanged.

Extracted the 77 method durations and eight suite durations from attempt 1 of jobs 164038366732, 164038366505, 164038366377 and 164038366527. The regression command below failed with both selectors assigned to review+runs. Using those observations for both allocations, the old longest group took 1,491.683 seconds. The new longest group is estimated at 1,041.846 seconds. Actual hosted time varies.

```sh
python3 -m unittest script.tests.test_ci_routes.MatrixTests.test_full_ui_separates_review_from_lifecycle
nice -n 15 xcodebuild -quiet -jobs 3 -project FoundationEvals/FoundationEvals.xcodeproj -scheme FoundationEvals -configuration Debug -destination 'platform=macOS' -derivedDataPath "$D/Build" -clonedSourcePackagesDirPath "$PACKAGES" -disableAutomaticPackageResolution -skipPackageUpdates CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= COMPILER_INDEX_STORE_ENABLE=NO GCC_GENERATE_DEBUGGING_SYMBOLS=NO DEBUG_INFORMATION_FORMAT= SWIFT_SERIALIZE_DEBUGGING_OPTIONS=NO SWIFT_ENABLE_EXPLICIT_MODULES=NO CLANG_ENABLE_EXPLICIT_MODULES=NO test -parallel-testing-enabled NO -collect-test-diagnostics never '-only-testing:FoundationEvalsTests/PromptToolWorkflowTests' -resultBundlePath "$D/ext-red.xcresult"
```

The new mixedProductionInputs test reproduced DecodingError.dataCorrupted on a valid typed row before implementation. The focused run reported 17 passes, one failure and one live opt-in skip. Local Xcode checks disable explicit modules in the temporary build to limit disk use.

## Fixes and checks

Both regressions were checkpointed at 68468b797. The retry of the earlier hosted job also recorded all 33 passes (1,494.223 seconds) and hit the 25-minute limit. Refreshed the 85 measured durations in script/ci_ui_timings.json. The full [selection](coverage.json) is unchanged apart from reasons and grouping. Eight suite selectors occur once each. The four groups are review, runs, native-intents and suite-editor+traces. UI execution remains hosted only by owner direction.

ToolPrompt.production preserves setup for a matching case identifier on import and ignores other input formats. ProductionPromptContext.prompt distinguishes a text-only worker, a native suite and an unreadable job configuration. The job views use the declared context kind. The new-batch picker stays bound to its native draft. ProductionPromptAction displays previews and result checks without dropping unsupported rows. DatasetPromptTools.fetch distinguishes an incompatible native case from a read error. PromptToolSheet explains the input limitation. Unknown external input bytes never become part of the worker check. No execution, storage or grading formats changed.

The incremental build first stopped on its disk guard. Clearing the temporary module cache allowed both test targets to build. The full native suite passed 1,260 tests with six opt-in skips as before. Confirmed mixedProductionInputs and productionPreviewContexts passed, including command data shaped like a native case, malformed native cases and context, retained setup and plain input. Inspected the isolated production controls capture. The test mounts the shared views with synthetic examples. It does not automate the desktop. Updated the 19-entry source probe for the shared context and action, all passed. The timing regression, 407 Python tests, 37 detector tests, 43 website tests, actionlint, shell and syntax checks passed. Documentation passed at 317/317 changed functions and 3,200/3,200 production functions. Proposed PR metadata validates with 21 entries. Reuse the previous portable, macOS script, SDK, plugin and production package evidence. Their code, selected tests and build inputs are unchanged. Only the allocation of UI suites differs.

```sh
nice -n 15 xcodebuild -quiet -jobs 3 -project FoundationEvals/FoundationEvals.xcodeproj -scheme FoundationEvals -configuration Debug -destination 'platform=macOS' -derivedDataPath "$D/Build" -clonedSourcePackagesDirPath "$PACKAGES" -disableAutomaticPackageResolution -skipPackageUpdates CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= COMPILER_INDEX_STORE_ENABLE=NO GCC_GENERATE_DEBUGGING_SYMBOLS=NO DEBUG_INFORMATION_FORMAT= SWIFT_SERIALIZE_DEBUGGING_OPTIONS=NO SWIFT_ENABLE_EXPLICIT_MODULES=NO CLANG_ENABLE_EXPLICIT_MODULES=NO build-for-testing -only-testing:FoundationEvalsTests -only-testing:FoundationEvalsUITests
TEST_RUNNER_INTENTS_PROMPT_CHECK_LIVE=1 TEST_RUNNER_INTENTS_DOCUMENT_LIVE_SMOKE=1 CI_TEST_SELECTION='["FoundationEvalsTests"]' TEST_RUNNER_INTENTS_TOOLS_LIVE=1 nice -n 15 python3 script/ci_native_tests.py --products "$D/Build/Build/Products" --result "$D/ext-full.xcresult"
xcrun xcresulttool get test-results summary --path "$D/ext-full.xcresult"
xcrun xcresulttool export attachments --path "$D/ext-full.xcresult" --output-path "$D/ext-attachments"
python3 intent/2026-12-31-review-followup/check_wiring.py
set -e
npm ci --prefix Tools/DocstringCoverage --ignore-scripts --no-audit --no-fund
go run github.com/rhysd/actionlint/cmd/actionlint@v1.7.12 -color -ignore 'label "xcode-27" is unknown'
shellcheck script/*.sh
python3 -m compileall -q examples
(cd website && node --check dist/app.js && node --check dist/demo-data.mjs && node --check dist/demo-interactions.mjs && node scripts/inline-styles.mjs --check && node --test tests/*.test.mjs)
python3 -m unittest script.tests.test_docstring_coverage script.tests.test_changed_function_docs
CI_TEST_SELECTION=$(python3 -c 'import json,sys;print(json.dumps(json.load(open(sys.argv[1]))["python_tests"]))' "$D/coverage.json") python3 script/ci_run_tests.py python
python3 script/changed_function_docs.py --base d3f1cf535
python3 script/docstring_coverage.py --minimum 81
git diff --check "$(git merge-base origin/codex/foundation-models-input-debugger HEAD)" HEAD --
git diff --cached --check
git diff --check
```

## Follow-up on the three review findings

Independent reviewer /root/production_review held 261ed6f88..c4ab657ed at 15:23:11 UTC. Confirmed that a matching result artifact could supply an external job’s prompt, workers without JSON settings lost the action, and the job control reused state on the same dataset. The timing replay and gate records held. The earlier statement about the job kind applies to the fallback projection at that revision. The normal result path also needs that boundary.

The focused command below produced 23 passes, two failures and one skip. The captured-job fixture still selected the matched artifact and all three opaqueWorkerContext cases failed. The connection probe failed on the missing job identity. Checkpoint 9531919fe extracted the unchanged detail selection for direct testing. ProductionResultDetailView.detailRun now requires a declared native context before displaying recorded prompt actions. A matched trace remains available separately through Inspect trace. Empty, opaque and untagged worker contexts offer text copies. A broken declared native context still reports a configuration error. The dataset control is keyed to the selected job, and both success and error results check ownership before publication. This last interaction has source coverage only.

```sh
nice -n 15 xcodebuild -quiet -jobs 3 -project FoundationEvals/FoundationEvals.xcodeproj -scheme FoundationEvals -configuration Debug -destination 'platform=macOS' -derivedDataPath "$D/Build" -clonedSourcePackagesDirPath "$PACKAGES" -disableAutomaticPackageResolution -skipPackageUpdates CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= COMPILER_INDEX_STORE_ENABLE=NO GCC_GENERATE_DEBUGGING_SYMBOLS=NO DEBUG_INFORMATION_FORMAT= SWIFT_SERIALIZE_DEBUGGING_OPTIONS=NO SWIFT_ENABLE_EXPLICIT_MODULES=NO CLANG_ENABLE_EXPLICIT_MODULES=NO test -parallel-testing-enabled NO -collect-test-diagnostics never '-only-testing:FoundationEvalsTests/PromptToolWorkflowTests' '-only-testing:FoundationEvalsTests/ProductionBatchNavigationTests' -resultBundlePath "$D/detail-red.xcresult"
nice -n 15 xcodebuild -quiet -jobs 3 -project FoundationEvals/FoundationEvals.xcodeproj -scheme FoundationEvals -configuration Debug -destination 'platform=macOS' -derivedDataPath "$D/Build" -clonedSourcePackagesDirPath "$PACKAGES" -disableAutomaticPackageResolution -skipPackageUpdates CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= COMPILER_INDEX_STORE_ENABLE=NO GCC_GENERATE_DEBUGGING_SYMBOLS=NO DEBUG_INFORMATION_FORMAT= SWIFT_SERIALIZE_DEBUGGING_OPTIONS=NO SWIFT_ENABLE_EXPLICIT_MODULES=NO CLANG_ENABLE_EXPLICIT_MODULES=NO build-for-testing -only-testing:FoundationEvalsTests -only-testing:FoundationEvalsUITests
TEST_RUNNER_INTENTS_PROMPT_CHECK_LIVE=1 TEST_RUNNER_INTENTS_DOCUMENT_LIVE_SMOKE=1 CI_TEST_SELECTION='["FoundationEvalsTests"]' TEST_RUNNER_INTENTS_TOOLS_LIVE=1 nice -n 15 python3 script/ci_native_tests.py --products "$D/Build/Build/Products" --result "$D/detail-full.xcresult"
xcrun xcresulttool get test-results summary --path "$D/detail-full.xcresult"
xcrun xcresulttool export attachments --path "$D/detail-full.xcresult" --output-path "$D/detail-attachments"
```

Both targets built. Native suite passed 1,261 with six opt-in skips and zero failures. The captured fixture and three opaque cases passed. Rechecked the mounted preview, external and incompatible native control capture, 19/19 source connections, 319/319 changed functions and 3,200/3,200 production functions. Script inputs are unchanged from the successful run above. No live external data.

## Verification before push

At 2026-12-31 15:27:18 UTC /root/production_review independently closed the three specific findings at 554ed04c8c36485e93465c56188d8ca124cfefb2. Checked the context fallback, captured trace separation, control identity and both read completion paths. No change to the checkpointed tests. Rebuilt a local arm64 Release candidate at this exact revision. The ad hoc signature and embedded source checks passed. Explicit modules and debug symbols were disabled for local disk constraints. Workspace defaults are 1.0 build 1. This is not signed for distribution.

```sh
nice -n 15 xcodebuild -quiet -jobs 2 -project FoundationEvals/FoundationEvals.xcodeproj -scheme FoundationEvals -configuration Release -destination 'platform=macOS' -derivedDataPath "$D/Build" -clonedSourcePackagesDirPath "$PACKAGES" -disableAutomaticPackageResolution -skipPackageUpdates CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= COMPILER_INDEX_STORE_ENABLE=NO SWIFT_ENABLE_EXPLICIT_MODULES=NO CLANG_ENABLE_EXPLICIT_MODULES=NO GCC_GENERATE_DEBUGGING_SYMBOLS=NO DEBUG_INFORMATION_FORMAT= ARCHS=arm64 FOUNDATION_EVALS_SOURCE_COMMIT=554ed04c8c36485e93465c56188d8ca124cfefb2 build
app="$D/Build/Build/Products/Release/Intents.app"
codesign --verify --deep --strict "$app"
test "$(plutil -extract FoundationEvalsSourceCommit raw "$app/Contents/Info.plist")" = 554ed04c8c36485e93465c56188d8ca124cfefb2
test ! -e "$app/Contents/PlugIns/FoundationEvalsTests.xctest"
lipo -archs "$app/Contents/MacOS/FoundationEvals"
dest="dist/Intents Candidate 554ed04c8.app"
test ! -e "$dest"
ditto "$app" "$dest"
codesign --verify --strict --deep "$dest"
plutil -extract FoundationEvalsSourceCommit raw "$dest/Contents/Info.plist"
```

Fetched the stacked target d3f1cf535, main 5cdc34742 and previous head 261ed6f88. The [full selection](coverage.json) reproduces for the combined diff. The actual draft PR metadata passed with 21 curated entries. Local UI interaction remains excluded by direction. Verify the new allocation, job results and feedback at the pushed SHA on [PR 235](https://github.com/coryparrry/Intents/pull/235). Keep it unmerged. Parent PR 215 review and CI, document scoring quality, real private data and device checks, upgrade qualification, distribution and human approvals remain separate.

## External notice follow-up

The updated #235 review on a431c777a confirmed the blocked actions were repaired and identified a remaining disclosure gap within #236. The accepted spec requires a clear text-only limitation. The result action depended on nonempty input data and the initial picker did not receive the notice. Before editing the views, python3 intent/2026-12-31-production-preview/check_notice.py found four missing connections out of six. Recheck the same paths, mount the plain external row and initial picker, and re-run native and hosted tests. No worker or access changes.

The [first rebalanced run](https://github.com/coryparrry/Intents/actions/runs/52991487069) passed at a431c777a. All 77 UI cases passed once. The longest step completed in 20 minutes 36 seconds including setup within the step. Review took 847 seconds of test time, lifecycle 555 seconds, native intents 558 seconds and editor plus traces 1,222 seconds. The optional ten-repeat job was skipped.

Checkpoint 7662ec308 preserves the failed disclosure probe. ProductionPromptAction now shows the context notice for plain rows. PromptToolAction forwards it to PromptToolSheet and PromptToolsView shows it in the picker. The editor uses the same notice. The source check now passes all six connections. The mounted plainWorkerNotice fixture shows the action and picker together with the worker settings and additional input limitation. Inspected both labels and the visible Cancel and Continue buttons.

The temporary build hit the disk guard and a signing error at low space. Cleared only reproducible build caches and duplicate attachment exports and resumed without changing the test selection. The same build-for-testing command passed for both targets. The native command above with notice-full.xcresult passed 1,262 tests with no failures and the same six opt-in skips. Exported the synthetic window to notice-attachments. Documentation passed for 320/320 changed functions and 3,200/3,200 production functions. The 19 source connections, complete selection and diff checks passed. Earlier script and portable checks are unaffected by the Mac-only disclosure and documentation. The new source probe is outside shipped code and ran directly.

At 2026-12-31 16:06:29 UTC independent reviewer /root/notice_review accepted a431c777a..61720ff02f411f9b69ddf0921408fb0ece59940f for the remaining #236 disclosure. No material findings. Verified both external routes into the picker and editor and the unchanged worker data boundary by source. The fixture mounts the two controls together for inspection. The click-through itself was not automated.

Re-ran the optimized local build above with source 61720ff02f411f9b69ddf0921408fb0ece59940f and destination Intents Candidate 61720ff02.app. Resumed following a space guard and temporary module cache cleanup. Verified arm64, embedded source, absent native test plug-in and strict ad hoc signatures. Version defaults and distribution limits are unchanged. The proposed diff against freshly fetched d3f1cf535 still matches coverage.json and the published description validates with 21 curated entries. Check GitHub for the subsequent hosted results. Keep the feature PR unmerged.
