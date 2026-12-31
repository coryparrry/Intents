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

After the repair both targeting checks passed on the recorded trees. The existing bounded reveal helper defaults to the same suite editor geometry. The explicit sheet wheel target x≈541 sits inside x=524…1076 to the left of the control group and scrollbar. The warning and both actions now resolve in the sheet. No app behavior changed.

The UI build-for-testing command in [Siri verification](../2026-12-31-siri-recovery/verification.md) passed again. No local interaction. The following passed with 68 routing tests, 789/789 changed and 3,189/3,189 production functions documented.

```sh
python3 -m unittest script.tests.test_ci_routes
set -e
python3 script/changed_function_docs.py --base 5cdc34742
python3 script/docstring_coverage.py --minimum 81
git diff --check "$(git merge-base origin/main HEAD)" HEAD --
git diff --cached --check
git diff --check
```

Fetched origin/main at 5cdc347422fa59453bcf1635b3a7669d96813713 and origin/codex/overview-tools at 90121b39e1c05f0c69031ca19b203428c7052ff7. The full committed, staged, unstaged and untracked union via script.ci_routes.coverage is byte-identical to [the recorded route](../2026-12-31-release-stability/coverage.json). The proposed local PR draft with title `feat(workspace): test prompts with tools and review failures` passed script.release_notes.validate_pull_request with 33 entries. It discloses the maintainer's UI exception. No PR requested.

Reuse the [first push](../2026-12-31-release-stability/verification.md) native, macOS script, Swift, production, consumer, plugin and optimized build results and [Siri rerun](../2026-12-31-siri-recovery/verification.md) Python, script and website checks. Only two existing UI test files and the change records differ since the first push. All other test inputs, implementation, dependencies, workflows, build settings and environment remain unchanged. Hosted UI execution is pending under the maintainer's exception.

At 2026-12-31 12:51:54 UTC independent adversarial reviewer /root/controls_review found no material bugs, privacy or plan issues in a184d0d357641f1d336cc060ed575810723fbcb4..d955474c6e5124da86eb4c1959be39d8c2bb3e01. Reviewed the recorded trees, wheel placement, existing helper callers, alert handler, isolated storage, regression checkpoint and routing. Proceed to hosted verification. Check the exact GitHub Actions run on the next push for both review methods and Siri recovery, plus all UI groups, the optional settings repetition worker and aggregate. Do not merge or release.
