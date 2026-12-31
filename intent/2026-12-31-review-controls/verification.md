# Review control verification

Independent non-author /root/controls_plan accepted the three planning files together at 83d44d2cdeb0e42b0fd263c116643c14bf2179e1 against a184d0d357641f1d336cc060ed575810723fbcb4 at 2026-12-31 12:48:55 UTC under delegated authority. No material findings. Use left padding for the batch wheel because the suite editor's right edge would overlap the vertical scrollbar.

The [original run](https://github.com/coryparrry/Intents/actions/runs/52962289859/job/163983143463) at 90121b39e failed testBatchSetupRevealsAdvancedOptionsWithoutLosingValues and testCorrectionTargetsOneOfTwoRepeatedReplies. Both prior walkthrough tests passed. The review job's ui-tests.log lines 302–330 show the preserved oversized name and attempted disclosure followed by a missing timeout. Line 990 records XCTest refusing a Touch Bar click. The checkpoint retains both failing interactions and adds checks for actual visibility, expansion, presence of the expected confirmation and dismissal.

The following diagnostic reads the exported accessibility attachments in the original job, with D pointing to the local evidence folder. Both source checks failed before the repair. These are checks of targeting against the captured conditions. Runtime verification requires hosted CI.

```sh
python3 - "$D/review-attachments" <<'PY'
from pathlib import Path
import sys,re
def tree(prefix):
    return next(Path(sys.argv[1]).glob(prefix+'*.txt')).read_text().splitlines()
batch,warning=tree('F639DCB7'),tree('48FB6A7A')
def bounds(row):
    x,y,w,h=map(float,re.search(r'\{\{([\d.]+), ([\d.]+)\}, \{([\d.]+), ([\d.]+)\}\}',row).groups())
    return y,y+h
view=bounds(batch[94])
button=bounds(next(row for row in batch if "identifier: 'Batch advanced options'" in row))
assert 'ScrollView' in batch[94] and view[1] < button[0]
assert 'Sheet,' in warning[164] and 'TouchBar,' in warning[319]
assert all("'Cancel'" in warning[row] for row in [168,320])
source=Path('FoundationEvals/FoundationEvalsUITests/EvaluationReviewUITests.swift').read_text()
click=source.split('XCTAssertEqual(name.value as? String, oversized)',1)[1].split('advanced.click()',1)[0]
cancel=source.split('app.buttons["Approve as baseline"].click()')[-1].split('\n    }')[0]
print('viewport',view,'control',button,'Cancel in sheet and Touch Bar')
print('reveals before click', 'reveal(advanced,' in click,'sheet-only cancel','confirmation.buttons["Cancel"]' in cancel)
assert 'reveal(advanced,' in click and 'confirmation.buttons["Cancel"]' in cancel and 'app.buttons["Cancel"]' not in cancel
PY
```
