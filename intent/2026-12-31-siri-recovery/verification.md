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
