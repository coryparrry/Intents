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
