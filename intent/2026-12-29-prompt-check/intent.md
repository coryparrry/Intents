# From a prompt to a regression test

Codex for the maintainer, 2026-12-29 11:24 UTC. Authoritative local record for 2026-12-29-prompt-check. The maintainer struggles to use the dense workspace in everyday development and requested local implementation, tests, developer research and a production readiness assessment.

An Apple developer who knows one expected answer should be able to check a real prompt, spot an inconsistent response, change instructions, and keep the exact test in Xcode without learning the rest of Intents. Keep the full workspace available. Assess the broader app separately in the [review](review.md), including recovery, recurring use, evidence gaps and distribution. Developer reports support the problem, not adoption or willingness to pay.

Base [PR 215](https://github.com/coryparrry/Intents/pull/215) at d3f1cf535 includes the latest integrated guides and fixes. Local main 933499c35 and origin/main 5cdc34742 differ and remain untouched. Preserve inline guidance and the recorded exercise. Use isolated fixtures. No changes to remote branches, publication, saved user data, paid integrations or telemetry. The maintainer owns release decisions. See [spec](spec.md) and [plan](plan.md) for the combined acceptance revision.

The production review uncovered an additional risk to authored work. If local storage stops accepting writes, quitting should protect pending suite and human-review drafts just as it protects Siri and batch drafts. This applies to edits already received by the stores. The new Overview check remains temporary.

A developer returning to a saved failure needs to act on the reply they are reading. An eligible failed exact-text result should open as a temporary check from its original inputs. An AI judgment needs a link to a human correction tied to that individual reply. Repeated samples must be distinguishable. The automated assessment and saved inputs remain intact.

When someone on the project has already identified a bad automated pass, the saved report and its approval and release views should bring that disagreement back to the developer's attention. A developer should be able to find the corrected replies directly without reading each one again.

A corrected reply can also serve as a known-good example when testing a judge. The developer needs to know when those decisions differ. Prevent a second correction from quietly teaching the judge two different expectations for the same reply and assessment. Preserve prior evidence until its owner explicitly removes a judge example.

The same protection applies when a developer starts with a saved correction, then uses **Use as judge check** on a sample review. Adding an example for a different assessment must keep earlier evidence.

The local preview and the hosted first-use exercise need to show a workspace without a menu workaround. Keep their evaluation storage separate and the local connector off. No change to ordinary app launch policy, production workers or saved window state.
