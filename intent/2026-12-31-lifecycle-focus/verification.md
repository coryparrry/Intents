# First model check focus

Under the maintainer's delegation, independent reviewer /root/focus_plan accepted all three planning files at 819d01aa930abd314d8d3f6af8d367bade6abfe3 against d39de8c345706e0dde95b5e4511d6f34ba7d4772 at 16:37:21 UTC on 31 December 2026. No material findings. Confirm the field and return target are reachable and keep the wheel off the scrollbar.

The [failure](https://github.com/coryparrry/Intents/actions/runs/52997222757/job/164096955595) was a keyboard event failure in testFirstModelCheckExplainsTheSavedResult. Confirmed against the exported accessibility tree and screen recording. The endpoint began at 975 and ended at 1001, with only three points inside the visible scroll view. The captured cursor at 35.4 seconds is a resize cursor. The other first model check passed. The [app code](../2026-12-31-production-preview/verification.md) is unchanged.

The new pre-click assertion would reject that frame. The retained diagnostic checks the observed coordinates and both boundaries and then inspects the reveal order. Before implementation python3 intent/2026-12-31-lifecycle-focus/check_endpoint.py failed with "clipped endpoint was not revealed". Local geometry and source checks cannot verify event dispatch. The maintainer requires hosted UI interaction only.

## Repair

Checkpoint 187b1d564 preserves the pre-click assertion and the failed replay. configureLoopbackModel now checks menu dismissal and the absence of blocking alerts, waits for the enabled field, reveals it with scrollIntoView and returns to the suite name through the same helper. With a 750-point scroll view the new gesture lands at x=1172.5 in the trailing margin, clear of the scrollbar. The exact URL comparison and result assertions remain. Added the recurring field visibility guidance to docs/ci.md.

The following passed with 322/322 changed functions, 3,200/3,200 production functions, and all geometry and connection checks. Both the initial build and a final incremental UI build passed. The full diff against d3f1cf535 still reproduces [the same selection](../2026-12-31-production-preview/coverage.json). Proposed metadata validates with 21 curated entries.

```sh
python3 intent/2026-12-31-lifecycle-focus/check_endpoint.py
nice -n 15 xcodebuild -quiet -jobs 3 -project FoundationEvals/FoundationEvals.xcodeproj -scheme FoundationEvals -configuration Debug -destination 'platform=macOS' -derivedDataPath "$D/Build" -clonedSourcePackagesDirPath "$PACKAGES" -disableAutomaticPackageResolution -skipPackageUpdates CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= COMPILER_INDEX_STORE_ENABLE=NO GCC_GENERATE_DEBUGGING_SYMBOLS=NO DEBUG_INFORMATION_FORMAT= SWIFT_SERIALIZE_DEBUGGING_OPTIONS=NO build-for-testing -only-testing:FoundationEvalsUITests
python3 intent/2026-12-31-review-followup/check_wiring.py
python3 intent/2026-12-31-production-preview/check_notice.py
python3 script/changed_function_docs.py --base d3f1cf535
python3 script/docstring_coverage.py --minimum 81
git diff --check origin/codex/foundation-models-input-debugger...HEAD
git diff --check
git diff --cached --check
```

Reuse the [prior candidate and native checks](../2026-12-31-production-preview/verification.md) and [hosted regression results](https://github.com/coryparrry/Intents/actions/runs/52997222757/job/164096955547). Since 61720ff02 only one UI test file and documentation including the replay have changed. Production app, native tests, dependencies, workflow scripts, portable targets, site and plugin inputs are unchanged. The previous UI run failed, so verify the entire selected UI matrix on the new hosted head. No local UI automation, merge or release.

Independent reviewer /root/focus_review inspected d39de8c345706e0dde95b5e4511d6f34ba7d4772..38d4029c04844faa3ebcb8f7a17507cf034c51d4 and the hosted hierarchy and recording. At 16:41:49 UTC on 31 December 2026 the source review found no material issues. The scrollbar starts at 1192, the name has 16 points of top padding and all seven setup callers retain their assertions. No access changes. Actual PR metadata passed with 21 entries. Fetched base d3f1cf535 and previous branch head d39de8c34. Keep the draft unmerged and verify the [current PR checks](https://github.com/coryparrry/Intents/pull/235/checks) and any new feedback after push.
