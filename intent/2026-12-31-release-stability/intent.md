# Stabilize the current Mac candidate

Codex for the maintainer, 2026-12-31 11:48 UTC. This directory is the authoritative follow-up on codex/overview-tools at 7613c99c9, including the workspace and PR #215 ancestry. The manifest still says 1.8.0. No new version chosen.

The maintainer asked to continue stabilization for release after [app-wide tools](../2026-12-29-app-prompt-tools/verification.md). Developers need to see when a required tool was missed even if the text passed, and when a favorable rubric assessment needs human verification. The [previous readiness report](../2026-12-29-prompt-check/review.md) records false approvals on frozen document cases. Test the integrated branch and produce a local Release build where possible.

Keep existing model contracts, human corrections, exports, saved evaluations and plain prompt behavior intact. Use synthetic data and no local XCUITest or private stores. No push exception carried forward, merge, publishing or signing with distribution credentials. The maintainer owns release decisions. [Specification](spec.md) and [plan](plan.md) await combined review.
