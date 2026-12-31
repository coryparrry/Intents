# Guided prompt debugging

This specification implements [the maintainer’s request](intent.md) at Git blob `1839e6a4bbe11dd3744d351f9b22212c99d04721`. The integration baseline is `5cdc347422fa`, including #211 and release #213. The baseline’s contributor, review, telemetry and source ownership rules apply. The maintainer’s explicit instruction takes precedence over local UI validation. The source request was to make Intents useful to Apple Foundation Models developers, teach the confusing UI, and put the work in one PR.

## Acceptance criteria

1. Overview, the sidebar and Help lead to a recorded walkthrough. A user can inspect the original, edit, repair and a separate example, skip or resume, and find an appropriate tool. No inference or creation of projects occurs on entry.
2. Single prompt, Compare prompts and Input debugger keep independent work. Existing edits, transferred prompts and Mac results require confirmation before replacement. Cancellation keeps the tutorial position. Project changes clear scratch data. A saved suite stays editable and produces a normal run only on explicit request.
3. Local Swift discovery never executes source. Importing samples, trying structured output, comparing prompts, shrinking a repeatable miss and exporting a regression each respect the input and scoring contract. A service failure or an unverified repair cannot count as a verified fix.
4. The CLI, Swift Testing helpers and app use the same experiment logic. The offline example teaches with recorded synthetic data. Private full-text exports stay opt-in. The public generator always uses the bundled example. A Mac check result omits message text.
5. Preserve existing upstream release files, workspace fixes and CI coverage. Label source-only functionality and point downloads at the actual public installer. No deployment, installer change or merge is in scope.

Use the existing workspace’s controls, suite storage, cancellation and validation paths. Retain only a tutorial marker in preferences. Generated content is covered by the same privacy and version checks as its source. See [review](review.md) for acceptance and any deviations.
