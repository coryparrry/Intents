# Siri Studio verification

Independent non-author /root/siri_plan accepted intent.md, spec.md and plan.md together under delegated authority at 2026-12-31 12:37:18 UTC, revision 56ef6871d7811abefd713ec2499b3b2e7227e379 against 90121b39e1c05f0c69031ca19b203428c7052ff7. No material findings. Repair only the UI test interaction. Also verify the original first utterance survives removal to detect an incorrect target after renumbering.

The original hosted regression is testSiriStudioRecoversUnsavedEditsAndConfirmsTurnRemoval at 90121b39e. The [failing job](https://github.com/coryparrry/Intents/actions/runs/52962289859/job/163983143487) ran seven tests with one failure, line 445. In ui-results-native-intents, ui-tests.log lines 1211–1234 record the click and missing confirmation. Accessibility attachment 73F870A5 lines 75, 85–86 and 97 places the second turn button and removal control above the viewport while the reply field still has focus. Earlier successful clicks also produced some display diagnostics, so the finite geometry and absent confirmation are the relevant evidence.

Before the scroll fix, the following probe failed on the hosted coordinates and the unconditional click. The initial regression checkpoint adds translated geometry cases, an assertion before the click and a surviving-turn check to the pre-existing hosted failure. Local UI automation remains excluded.

```sh
python3 - <<'PY'
from pathlib import Path
code=Path('FoundationEvals/FoundationEvalsUITests/MacIntentTestingUITests.swift').read_text().split('func testSiriStudioRecoversUnsavedEditsAndConfirmsTurnRemoval()',1)[1].split('let attachment',1)[0]
assert 577 <= 540 + 13/2 < 1088 or 'removals.element(boundBy: 1).click()' not in code, 'Second removal is above the viewport and receives an unconditional click'
PY
```

The source probe passed after the fix. An isolated replay of the exact translated geometry test and predicate passed for 27 assertions with Foundation and CoreGraphics. The first harness used Foundation alone, which lacked the CGRect overlay. The test checks above, inside, below, horizontally clipped and empty frames. A 180-point upward scroll of the recorded page moves both controls into view if unobstructed. The actual helper remeasures after each scroll, requires containment inside the window-clipped editor and hittability, and fails after at most 12 scrolls. It never relies on the requested scroll amount actually being delivered. The test stops on its first failure.

```sh
python3 - "$D/geometry.swift" <<'PY'
import sys
from pathlib import Path
s = Path("FoundationEvals/FoundationEvalsUITests/MacIntentTestingUITests.swift").read_text()
s = s[s.index("    func testTurnControlsMustBeInsideConversation"):s.index("    /// Editing an expectation scrolls")]
s = s.replace("XCTAssertTrue(", "precondition(").replace("XCTAssertFalse(", "precondition(!")
Path(sys.argv[1]).write_text("import Foundation\nimport CoreGraphics\nstruct Replay {\n" + s + "}\nReplay().testTurnControlsMustBeInsideConversation()\n")
PY
swift "$D/geometry.swift"
python3 script/changed_function_docs.py --base 5cdc34742
python3 script/docstring_coverage.py --minimum 81
git diff --check
```

Documentation checks passed for 787/787 changed and 3,189/3,189 production functions. The [full branch route](../2026-12-31-release-stability/coverage.json) remains identical to the previous push. A change to an existing UI test class does not alter source membership. No app source or visible user behavior changed.

The Xcode 27.3 UI test build passed without launching XCUITest. The script and website validation commands from the [first push](../2026-12-31-release-stability/verification.md#integrated-local-checks) passed again with 406 Python tests, the 37-test detector subset, 43 website tests, ShellCheck, actionlint, example compilation, JS syntax and inline style verification.

```sh
nice -n 15 xcodebuild -quiet -jobs 3 -project FoundationEvals/FoundationEvals.xcodeproj -scheme FoundationEvals -configuration Debug -destination 'platform=macOS' -derivedDataPath "$D/Build" -clonedSourcePackagesDirPath "$PACKAGES" -disableAutomaticPackageResolution -skipPackageUpdates CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= COMPILER_INDEX_STORE_ENABLE=NO GCC_GENERATE_DEBUGGING_SYMBOLS=NO DEBUG_INFORMATION_FORMAT= SWIFT_SERIALIZE_DEBUGGING_OPTIONS=NO build-for-testing -only-testing:FoundationEvalsUITests
```

Reuse the base's native, portable Swift, macOS script, SDK, production, plugin and Release evidence for unchanged product, tests, build settings and dependencies on the same Mac. The only changed target is UI automation. The owner requires that interaction testing run on GitHub. Do not infer hosted success from compilation or geometry alone.

Independent adversarial review by /root/siri_review at 2026-12-31 12:46:15 UTC on 90121b39e1c05f0c69031ca19b203428c7052ff7..a184d0d357641f1d336cc060ed575810723fbcb4 found no material bugs, privacy or plan issues. The reviewer checked the original snapshot, conversation handlers, outer scroll target, surviving utterance and class routing. Proceed to hosted verification including the screenshot. No interaction or release approval inferred.
