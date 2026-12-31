# Evidence

The independent non-author /root/expanded_plan accepted intent.md, spec.md and plan.md together under delegated authority at 2026-12-29 16:29 UTC, revision 2aeacf42476bf67ab3e0a7a7c50d5bb4572e23e4 against 0940f629b. Check request ceilings, isolation from exports, late callbacks and both original and effective inputs. The current owner correction supersedes the earlier Overview-only delivery. The active conversation, previous verification and owning sources supply the scope. No additional chat lookup available.

## Review and regression checkpoint

Independent reviewer /root/app_scope_review requested changes on 0940f629b..72f299207. Verified the missing exact references, trace instructions, selected debugger repair and generation settings, judge span actions and Profile preview. The following source probe reproduced all five missing paths. The native replayContext regression exercises the expected behavior. Preliminary standalone swiftc probes were inconclusive due to target and dependency module settings. Use the Xcode scheme for native validation.

```sh
python3 - <<'PY'
from pathlib import Path
root=Path('FoundationEvals/FoundationEvals')
checks=[('Stores/PromptToolWorkflow','let answer = scoring == .exactMatch ? expected : ""'),('Views/DebuggerResults','PromptToolAction(.debugCell(report, cell))'),('Views/FeatureControlsView','selectedPage == .profile'),('Views/WorkflowSpanDetail','PromptToolAction(.single(judge.prompt'),('Views/ConversationTraceSection','effective: turn.effectivePrompt, instructions: instructions')]
missing=[file for file,text in checks if text not in (root/(file+'.swift')).read_text()]
assert not missing,missing
PY
```

The source probe passed all five checks after f2f42f48b. The same independent reviewer accepted all corrections at that revision. Exact answers now carry over only for exact scoring. Debugger cells use both visible instruction versions, the same input and recipe generation settings. Profile can preview the combined instructions. Recorded judge inputs and attempts have explicit actions. Trace rows receive their parent instructions.

## Checks and limits

The first incremental build had snapshotted its source list before the new files existed. After refreshing, both expand and context passed 109 native checks with four skipped. The context build included the latest selection and presentation changes before the review fixes. I inspected native captures for comparisons, suite cases, batch preview and the Playground conversation. No personal data or real external providers were used. Launching the real model with synthetic Photos data produced a searchAlbums call for holiday and the simulated albums. The model chooses when to call a tool and wording can vary.

Use D for an isolated result folder and PACKAGES for the local Swift package cache.

```sh
nice -n 15 env TEST_RUNNER_INTENTS_TOOLS_LIVE=1 xcodebuild -quiet -jobs 2 -project FoundationEvals/FoundationEvals.xcodeproj -scheme FoundationEvals -configuration Debug -destination 'platform=macOS' -derivedDataPath "$D/Build" -clonedSourcePackagesDirPath "$PACKAGES" -disableAutomaticPackageResolution -skipPackageUpdates CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= test -parallel-testing-enabled NO -only-testing:FoundationEvalsTests/PromptToolWorkflowTests -only-testing:FoundationEvalsTests/PromptToolsTests -only-testing:FoundationEvalsTests/PromptCheckTests -only-testing:FoundationEvalsTests/SavedPromptCheckTests -only-testing:FoundationEvalsTests/EntryPresentationTests -only-testing:FoundationEvalsTests/PlaygroundTests -only-testing:FoundationEvalsTests/BenchSessionTests -only-testing:FoundationEvalsTests/DebuggerSessionTests -only-testing:FoundationEvalsTests/CustomToolTests -only-testing:FoundationEvalsTests/TutorialTests -resultBundlePath "$D/replay.xcresult"
python3 -m unittest script.tests.test_changed_function_docs script.tests.test_docstring_coverage script.tests.test_ci_native_routes script.tests.test_ci_routes
python3 script/changed_function_docs.py --base 515e7e335
plutil -lint FoundationEvals/Configuration/AppInfo.plist
git diff --check 515e7e335 HEAD
```

All 113 Python checks passed. Changed-function coverage passed 95/95 for the complete tool branch and 45/45 for the expansion alone. Plist and whitespace checks passed.

## Publication scope

GitHub already contains the preceding workspace at 515e7e335 on codex/prompt-first-workspace. The complete proposed tool diff against that branch selects full coverage because of the Overview privacy keys. See [the route selection](coverage.json). The local focused checks do not cover all Swift, Python, native, production and SDK checks. Local XCUITest is excluded by owner guidance, covering four selected groups. No release or merge approval.

Proposed release note

- Try eight simulated or real tools while writing and comparing prompts, debugging inputs or reviewing recorded examples. Inspect calls and replies locally and reuse simulated answers in Playground and suites.

## Final validation

On f2f42f48b, the replay test run passed 110 tests, including replayContext and liveConversation, with no failures. Four opt-in cases were skipped (liveDeliveryCheck, liveRefundComparison, newsWithoutRedirect and liveSavedFailure). The model used simulated inputs. Real private stores, remote execution and every individual UI interaction remain unverified. `python3 script/docstring_coverage.py --minimum 81` passed 3,186/3,186.

Inspect the [comparison](comparison.png), [case](cases.png), [batch](batch.png) and [holiday album conversation](conversation.png) captured from native views.

The maintainer explicitly authorized pushing the feature branch unmerged after focused validation and independent review, with a validation exception. The router selected the same full check sets against fetched origin/main due to changes in the inherited CI workflow. Only the checks recorded here and in the preceding Overview record were exercised for these tool changes. Full local validation and hosted CI are outstanding. Disclose this exception if opening a PR.

Standalone ad hoc Debug build passed with the following command. The app contains the six expected privacy descriptions and no embedded FoundationEvalsTests.xctest. The original and copied apps passed strict signature verification.

```sh
nice -n 15 xcodebuild -quiet -jobs 2 -project FoundationEvals/FoundationEvals.xcodeproj -scheme FoundationEvals -configuration Debug -destination 'platform=macOS' -derivedDataPath "$D/Build" -clonedSourcePackagesDirPath "$PACKAGES" -disableAutomaticPackageResolution -skipPackageUpdates CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= build
codesign --verify --strict --deep "dist/Intents App-Wide Tools.app"
```
