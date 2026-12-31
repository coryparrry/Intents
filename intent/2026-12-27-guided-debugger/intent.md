# Make prompt regressions easy to understand and reproduce

The maintainer requested one pull request for the app, debugger and tutorial on 27 December 2026. This record covers integration on the current public branch. Existing development history and checks are recorded in [the entry plan](../../docs/intents-entry.md). This is a new integration review, with no retrospective claim of approval for earlier local work.

Developers have to figure out which screen to use, what failed and how to keep the result. Let them change a single input in a recorded example, inspect the repair, then work with their own prompt or Swift project. Help them save a reproducible test or share a synthetic case.

Include the Mac workspace, SwiftPM tools, recorded example, contributor entry points and accurate installation guidance. Protect saved projects, drafts, private data and provider choices. The maintainer explicitly excluded local UI testing. Use hosted checks for that coverage. Opening the PR does not authorize merging, publishing or deploying. Adoption remains an outcome to measure after release.

The [design](spec.md) and [plan](plan.md) share one independent acceptance decision in the [review record](review.md). No open product decision blocks integration.
