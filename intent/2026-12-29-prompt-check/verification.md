# Verification record

Independent plan acceptance at 2026-12-29 11:26 UTC by read-only non-author plan_gate under REVIEW.md. Accepted all three documents at f78c3be095918b7677b5d69c6a190ed10731e748 against d3f1cf5356b681052cfe7a95b6fac860b5d8a411. No material planning objections. Verify exactly three generate calls, capture the project before saving, and exercise keyboard routing with a runnable suite and Tutorials.

## Reproduced before editing

[Hosted review and runs shard](https://github.com/coryparrry/Intents/actions/runs/52377339848/job/162011104470) at the base failed two existing EvaluationReviewUITests. The downstream compile gate reported that worker failure. The artifact ui-results-review+runs confirms two different causes.

- testGuideFollowsPromptIntoSuite reached the saved case. In attachment FBBA118E the 1000 × 752 window at (210,226) contained a 1000 × 3002 split view. Pause was at y=3132. The “Saved case” screenshot 7BC6E8A1 shows neither the guide nor sidebar footer. Retain the click and require containment of both controls. Check multiple sizes with a native host.
- testWalkthroughResumesAtTheChangedInput searched for a button. In attachment 749DA065 the item exists at (619,428) as a link. Present navigation actions as buttons with consistent roles across both entry and resume. Keep testing their behavior.

## Local evidence

- The first native pass at 40ceeae30 passed 1,188 tests with six explicit document checks skipped. The external Core AI resource test was excluded. After adding the named Swift file and open-ended draft path, the focused run passed 38 tests with no skips. The live delivery fixture in PromptCheckTests called the on-device model three times and recorded three exact matches. The original generator was also compiled in a clean Swift package. Its delivery test ran three more fresh sessions and passed.
- The before images in [evidence](evidence) are the original hosted attachments CA42FDE1 and 7BC6E8A1. The after images are synthetic SwiftUI renders from EntryPresentationTests. The detail captures omit macOS window chrome. The empty detail has no tutorial object. The full saved-case window is hidden and inactive, which affects vibrancy and the sidebar selection. The two sizing checks use 1,000 × 700 and 1,180 × 780 viewports. The mixed replies are injected to demonstrate a failure. No captured customer data was used.
- The script runner passed all 402 selected Python tests before the archive regression was added. ShellCheck 0.12.0 found SC2337 in the existing verify-only path. At 25dc43469 the new verbose signature fixture failed on the unmodified script. At a6f03d2f7 all eight local archive tests passed and shell lint was clean. Every codesign and upload invocation in those unit tests is a fixture.
- The [readiness review](review.md) distinguishes source traces, native fixtures, live model calls and outstanding release checks. Passing a native render or building an automation target does not establish a hosted UI pass.
