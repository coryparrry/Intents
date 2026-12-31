# First model check focus

Under the maintainer's delegation, independent reviewer /root/focus_plan accepted all three planning files at 819d01aa930abd314d8d3f6af8d367bade6abfe3 against d39de8c345706e0dde95b5e4511d6f34ba7d4772 at 16:37:21 UTC on 31 December 2026. No material findings. Confirm the field and return target are reachable and keep the wheel off the scrollbar.

The [failure](https://github.com/coryparrry/Intents/actions/runs/52997222757/job/164096955595) was a keyboard event failure in testFirstModelCheckExplainsTheSavedResult. Confirmed against the exported accessibility tree and screen recording. The endpoint began at 975 and ended at 1001, with only three points inside the visible scroll view. The captured cursor at 35.4 seconds is a resize cursor. The other first model check passed. The [app code](../2026-12-31-production-preview/verification.md) is unchanged.

The new pre-click assertion would reject that frame. The retained diagnostic checks the observed coordinates and both boundaries and then inspects the reveal order. Before implementation python3 intent/2026-12-31-lifecycle-focus/check_endpoint.py failed with "clipped endpoint was not revealed". Local geometry and source checks cannot verify event dispatch. The maintainer requires hosted UI interaction only.
