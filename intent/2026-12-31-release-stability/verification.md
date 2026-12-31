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
