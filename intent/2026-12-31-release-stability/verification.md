# Release stabilization evidence

The independent non-author /root/stability_plan accepted intent.md, spec.md and plan.md together under delegated maintainer authority at 2026-12-31 11:48:59 UTC. Revision e690eb721e6a9710f240bb89ee3d6b2aa50b9040 against 7613c99c908e4ec789d231e0a168083394f5b33b. No material findings. Exercise alternating sides, mixed review and failed checks, errors, 499–501 requests and both reassessment directions. The decision covers implementation only.

## Reproduction on e690eb721 with added tests

Xcode Debug run red, 17 passed, four failed, one live opt-in skipped. Per side the frozen comparison produced six passes, two failures and two errors instead of two passes, six failures and two errors. Missing calls produced no search warning. A selected 501-turn conversation reached the injected executor. The successful AI reassessment read “All responses passed their checks”. All four are reproducible without real data.

Use a fresh D and a local PACKAGES directory containing the pinned dependencies. All native commands use the following options. Both focused runs select the two classes below with distinct result bundle paths.

```sh
native=(nice -n 15 xcodebuild -quiet -jobs 3 -project FoundationEvals/FoundationEvals.xcodeproj -scheme FoundationEvals -configuration Debug -destination 'platform=macOS' -derivedDataPath "$D/Build" -clonedSourcePackagesDirPath "$PACKAGES" -disableAutomaticPackageResolution -skipPackageUpdates CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= COMPILER_INDEX_STORE_ENABLE=NO GCC_GENERATE_DEBUGGING_SYMBOLS=NO DEBUG_INFORMATION_FORMAT= SWIFT_SERIALIZE_DEBUGGING_OPTIONS=NO)
focused=(test -parallel-testing-enabled NO -only-testing:FoundationEvalsTests/PromptToolWorkflowTests -only-testing:FoundationEvalsTests/JudgmentCorrectionPersistenceTests)
"${native[@]}" "${focused[@]}" -resultBundlePath "$D/red.xcresult"
```

## Focused repair

The four regressions from aa598a65c passed unchanged, with one additional decision-message test. Green result includes 22 passes, no failures and one opt-in model skip. Inspected the mounted [comparison](comparison.png) and [rubric](rubric.png). At 630 points the first missed call and both sets of corrected counts are visible. At 620 points the dark report shows advisory text and the original pass count. These are native synthetic captures, not accessibility automation.

```sh
"${native[@]}" "${focused[@]}" -collect-test-diagnostics never -resultBundlePath "$D/green.xcresult"
python3 script/changed_function_docs.py --base 5cdc34742
python3 script/docstring_coverage.py --minimum 81
git diff --check
```

Changed-function coverage passed 782/782, production documentation 3189/3189 and whitespace passed. The branch base still showed no GitHub runs at 7613c99c9. Parent PR #215 at d3f1cf535 has a [failed review and runs job](https://github.com/coryparrry/Intents/actions/runs/52377339848/job/162011104470). Later fixes are [recorded separately](../2026-12-29-prompt-check/verification.md#reproduced-before-editing).

### Invariants

- BenchRunner awaits each generation and then its receive callback before the next request. With the same workflow token, each completion therefore labels exactly its own last appended row. A generation error stays an error. A missed requirement changes a non-error to failed. Otherwise the recipe score remains. The totals count that same outcome by side. A recipe selects one scoring mode throughout, so review and scored passes cannot coexist. Debugger and Mac checks keep the original replies, with missing tool calls counted separately among replies.
- One selected conversation has n setup turns and one final prompt. Requiring n < 500 bounds its total by 500, and checking the sum independently protects a batch. Both checks precede dispatch.
- The displayed scoring mode is computed from the selected assessment with the existing fallback. The advisory is a projection of that mode. Earlier return paths retain incomplete, disputed, failed or unscored headlines. This changes no automatic verdict, serialized run, approval or release policy.

## Integrated local checks

Application revision 4d0ae2864a135bb7cd4e056eecb4ed974fc8958d, macOS 27.4 (26D5036g), Xcode 27.3 (27C47). The production source and tests match the green run. Fetched origin/main at 5cdc34742, confirmed by ls-remote. The union of committed, staged, unstaged and nonignored new paths per [contributing](../../docs/contributing.md#validation-before-pushing) selects [full coverage](coverage.json). The separate production and plugin filters match. There is no input-conversion selection.

```sh
CI_TEST_SELECTION='["FoundationEvalsTests"]' TEST_RUNNER_INTENTS_TOOLS_LIVE=1 nice -n 15 python3 script/ci_native_tests.py --products "$D/Build/Build/Products" --result "$D/core.xcresult"
CI_TEST_SELECTION='["FoundationEvalsTests/PromptCheckTests","FoundationEvalsTests/SavedPromptCheckTests","FoundationEvalsTests/EvaluationDocumentLiveTests"]' TEST_RUNNER_INTENTS_PROMPT_CHECK_LIVE=1 TEST_RUNNER_INTENTS_DOCUMENT_LIVE_SMOKE=1 nice -n 15 python3 script/ci_native_tests.py --products "$D/Build/Build/Products" --result "$D/live.xcresult"
```

The maintained native runner passed 1,241 top-level tests with 10 opt-in skips. holidayAlbum and liveConversation both passed using the real on-device model and simulated album titles. The follow-up passed all 16 tests including liveDeliveryCheck, liveRefundComparison, liveSavedFailure and generateAndRunOneDocumentCaseOnDevice. These overlap the larger run. Five quality campaigns and live news were not enabled. The normal CI policy excludes configured Core AI loading and the separate Playground model smoke. No private libraries were accessed. The UI runner compiled, but local XCUITest remains excluded per owner instructions.

The following checks also passed. The 241 portable Swift tests ran before editing, with no portable code, configuration, inputs or tests changed by the fixes. The initial sandbox could not compile the SwiftPM manifest, so the successful run used normal Xcode cache access. The script runner passed 406 tests including the 37 detector tests. Website tests passed 43/43.

```sh
CI_TEST_SELECTION='["*"]' nice -n 15 python3 script/ci_run_tests.py swift
set -e
npm ci --prefix Tools/DocstringCoverage --ignore-scripts --no-audit --no-fund
go run github.com/rhysd/actionlint/cmd/actionlint@v1.7.12 -color -ignore 'label "xcode-27" is unknown'
shellcheck script/*.sh
python3 -m compileall -q examples
(cd website && node --check dist/app.js && node --check dist/demo-data.mjs && node --check dist/demo-interactions.mjs && node scripts/inline-styles.mjs --check && node --test tests/*.test.mjs)
python3 -m unittest script.tests.test_docstring_coverage script.tests.test_changed_function_docs
CI_TEST_SELECTION=$(python3 -c 'import json,sys;print(json.dumps(json.load(open(sys.argv[1]))["python_tests"]))' "$D/coverage.json") python3 script/ci_run_tests.py python
git diff --check origin/main HEAD
git diff --cached --check
git diff --check
```

Resource note. Automatic review blocked a native rebuild with only 366 MiB free. Free space recovered to 4 GiB before the successful guarded rerun. The earlier builds, worktrees and saved evaluations were left intact.

### Plugin and macOS fixtures

All 13 macOS script tests passed. Plugin typecheck and UI rebuild matched the committed HTML. An initial isolated export omitted the root source map and failed the distribution test. Restoring that test input produced 318 passes without any product changes. Native core and boundary tests, native inference, engine protocol, app workflows, revision reporting and ZIP integrity passed. The engine protocol, workflow and revision suites reported inference disabled.

```sh
CI_TEST_SELECTION='["script.tests.test_foundation_evals_cli","script.tests.test_update_signature"]' nice -n 15 python3 script/ci_run_tests.py python
mkdir -p "$D/plugin"
git archive HEAD plugins/apple-foundation-evals script/shared_app_sources.json | tar -xf - -C "$D/plugin"
(
  cd "$D/plugin/plugins/apple-foundation-evals"
  npm ci --no-audit --no-fund
  npm run typecheck
  npm run build:ui
  cmp ui/app.html "$OLDPWD/plugins/apple-foundation-evals/ui/app.html"
  npm test
  SWIFT_MODULE_CACHE_PATH="$D/plugin/module-cache" npm run test:native
  node scripts/package.mjs "$D/apple-foundation-evals.zip"
  unzip -tq "$D/apple-foundation-evals.zip"
)
```

## Independent review

Independent non-author /root/stability_review reviewed 7613c99c9..4d0ae2864 at 2026-12-31 12:00 UTC. One Important bug under criterion 1. The comparison title and count classified an unavailable generation as an error while PromptToolOutput displayed a Miss badge. Debugger and Mac checks share this output. No privacy findings or other material spec findings. Verified in the shared view at PromptToolsView.swift:146. On 4d0ae2864 plus the new regression, 11 passed, one skipped, and generationErrorHasNoVerdictBadge failed on the error input. Identical rendering against the same unbadged view distinguishes a generation error from a real miss. The regression is pinned at 78a936a76.

```sh
badge=(test -parallel-testing-enabled NO -only-testing:FoundationEvalsTests/PromptToolWorkflowTests -collect-test-diagnostics never)
"${native[@]}" "${badge[@]}" -resultBundlePath "$D/badgeRed.xcresult"
"${native[@]}" "${badge[@]}" -resultBundlePath "$D/badgeGreen.xcresult"
```

The unchanged badge test passed after guarding the view on a reply with no generation error. The fixed run had 12 passes, one opt-in skip, no failures. A missed required call still displays Miss on a completed reply. The correction changes no check result or trace. Documentation passed for 784/784 changed functions and 3189/3189 production functions.
