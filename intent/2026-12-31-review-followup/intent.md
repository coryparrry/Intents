# Stabilize judge checks and prompt replay

Codex for the maintainer on 31 December 2026. [PR 235](https://github.com/coryparrry/Intents/pull/235) received 39 automated findings after [branch CI](https://github.com/coryparrry/Intents/actions/runs/52968033252) passed. Continue release stabilization on this feature branch. Prevent unsuitable evidence from affecting judge calibration, preserve request context, avoid misleading previews, make cancellation and limited output explicit, and correct documentation and checks. Keep existing local tool permissions, real data exclusions and storage contracts. No local XCUITest, parent branch changes, merge, distribution or release. Under the delegated gate an independent non-author must accept exact [spec](spec.md), [plan](plan.md) and intent together before implementation. Retain owner decisions and route reserved choices to their owners. Reopen for material deviations.

## Linked issue follow-up

A separate top-level comment on #235 identifies [#232](https://github.com/coryparrry/Intents/issues/232) and [#233](https://github.com/coryparrry/Intents/issues/233). Expand the scope at c4d448edd to protect temporary results and earlier-turn generation settings. The paired answer fix already covers #234. Same owner boundaries. Accept this revision of all three files together before further implementation.
