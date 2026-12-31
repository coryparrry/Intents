# Layout evidence

At 16:32:59 UTC on 28 December 2026, independent plan_review accepted the combined layout intent, spec and plan at e8308edc1 under the delegated Plan gate. The respective Git blobs are e3aef356249fa21b1d081dc9f68f30fd8dd61721, 1afae057cf6b05244d25b36839c5b388c6534df3 and 94305c449115ac0c04999da015fb28544e671a64. No material concerns. Include a minimum-size window with status visible in hosted visual review.

The maintainer's screenshot of the first prompt shows Next starting near y=200 and Single prompt ending near y=441 in image pixels. The new placement assertion requires Next below Single prompt. The image fails it and shows the disabled Back button. ContentView places the instruction before the detail and its accent background extends through the clear toolbar. No local UI automation by request.

## Local result

Checkpoint 6c9b59d3e captured the regression. The retained implementation is the diff from e8308edc1 to e7fc60840. The temporary review snapshot is unavailable, so exact correspondence with the independent review cannot be confirmed. The footer follows the flexible editor, with a 66-point reservation for the 44-point status capsule and its 14-point bottom inset. The prompt header shows the guide title. The getting-started page explains disclosure and navigation.

These historical counts have no preserved exact build revision and cannot qualify e7fc60840 or later changes. The isolated FoundationEvalsCoreCI macOS Debug build succeeded. FoundationEvalsTests reported 1,162 passes including 21 TutorialTests, six skips and zero failures. Logs and results are in .validation/layout-final*. The 111 routing and documentation tests passed. Changed-function documentation reported 2/2, full coverage 3,058/3,058. Swift parsing of EvaluationReviewUITests.swift and diff checks passed. The Intents Guide preview passed strict deep signature checks and both binary comparisons. It stayed open in the background with separate storage and MCP autostart off.

The hosted UI test requests 1,000 × 700 and checks step placement and controls. It was parsed only. Confirm the actual minimum window height, text wrapping and simultaneous run status in hosted screenshots. No local UI testing, live model verification, hosted run, push or release.
