# Tutorial cursor review

On 28 December 2026 at 14:38:12 UTC, independent reviewer `plan_review` accepted these three documents together under the delegated Plan gate. The baseline is `37d9a0040fe3ca74a9a44626f07c7acd20efdb3b`.

| Document | Approved blob |
| --- | --- |
| [Intent](intent.md) | `a30cc9308b1d4500d57d72b005015c35926e6745` |
| [Spec](spec.md) | `c3d75848d5016baae7d6efccc8938d2db05bf33b` |
| [Plan](plan.md) | `546cdf4356ac2c1607856cc68b23edc8ba42981a` |

No material concerns. The reviewer verified shared scrolling content, the current step model and coverage of input, layout direction, movement and reduced motion.

## Implementation and verification

On 28 December 2026 at 14:45 UTC, independent reviewer `code_review` approved the baseline through tree `27918a81610c81cea270a574b63ae193326a2e59`, committed unchanged as `c8d0fe8dc466fe305f6153579ec14f6af2557766`. No material findings. The reviewer checked control attachment, pause and exit, disabled hit testing, accessibility, motion settings and the absence of new input permissions, telemetry, inference or draft changes. The native segment frames depend on the unlabelled pickers using equal widths. Hosted screenshots check the rendered result.

The active step supplies the target in RefundWalkthrough. Controls in DebuggerResults, PlaygroundView and RefundWalkthrough report bounds to the scrolling content. The arrow moves between targets and nudges while active. The target frame follows layout without an independent navigation state. Normal Playground use has no guide. The drawing and motion can be removed without a data migration.

- Generated the non-UI scheme with `python3 script/ci_core_scheme.py`. The initial `xcodebuild build-for-testing` of FoundationEvalsCoreCI needed an explicit CoreGraphics test import. The corrected Debug build with an isolated bundle ID passed. The FoundationEvalsTests selection in `python3 script/ci_native_tests.py` passed 1,156 tests including all 15 tutorial cases, with six opt-in skips. The signed development build opened with separate preview storage.
- `swiftc -frontend -parse FoundationEvals/FoundationEvalsUITests/EvaluationReviewUITests.swift`, diff checks, release note validation and the 37 documentation detector tests passed. Coverage reported 387 changed functions and 3,046 overall, all documented.
- The full PR coverage selection against `5cdc347422fa59453bcf1635b3a7669d96813713` was unchanged. The [integration checks](../2026-12-27-guided-debugger/verification.md) still apply for 237 Swift package tests, 413 script tests, 82 production tests, 89 CLI assertions, example execution, 43 site tests and lint. No shared library, example, workflow, dependency, script, site or lint input changed in this revision.
- The maintainer excluded local UI tests. [PR #215](https://github.com/coryparrry/Intents/pull/215) tracks hosted execution and screenshot inspection. Static screenshots verify placement, with motion timing and device-specific accessibility behavior outside their scope.
