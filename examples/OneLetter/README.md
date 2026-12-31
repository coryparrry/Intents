# Can one letter make the dollar sign disappear?

A model on one Mac answered `$12.40` for `Could you refund $12.40 for the broken mug?` and `12.40` when an extra **R** preceded the question. An old subject line triggered the failure first. Intents removed pieces of that subject until a single letter reproduced it twice.

The inputs are synthetic. Try the same edit with Apple Intelligence enabled on a Mac running macOS 26 or later with Swift 6.2 or later. This folder has no package dependencies. Read [Check.swift](Check.swift) before running it.

## Check just the edit

From this folder, run the following in Terminal.

```sh
swift Check.swift > result.json
```

This makes eight requests on your Mac, two for each cell below. Progress and the observed verdicts appear in Terminal. The reference used macOS 27.4.0.

| Prompt | Original input | With an extra R |
|---|---|---|
| Original | Pass | Same miss |
| With the change | Pass | Pass |

A passing control and **Same miss** on the edit reproduce the failure. Both replies must match the original wrong answer byte for byte. **Miss** means the check failed. **Varies** means the two replies differed. Your result can differ from the reference.

Open the recorded HTML replay, choose **Compare Macs** and import `result.json`. A copy of the replay is in `website/dist/examples/refund-replay.html` in the Intents checkout. Result files contain a check ID, macOS version and verdicts. They can be matched to this example and contain no reply text.

To check that the input and setting constants still match the export without running the model, use `swift Check.swift --verify`. Review code from others before running it. This check does not establish who wrote a file.

## Run the repair in Swift Testing

```sh
swift test
```

The [standalone test](Tests/RefundTests/RefundRegressionTests.swift) makes 22 local requests. It checks the modified prompt against all 11 inputs twice and requires identical replies on both attempts. A failure is useful evidence about your own setup. The single example cannot show whether the change works for other tasks.

## Investigate your own example

Open [Pair.json](Pair.json) from **Playground → Input debugger → Start → Open reproduction JSON** in a development build of [Intents](https://github.com/coryparrry/Intents). Replace the two inputs with synthetic text from your own task. Both should have the same expected answer. Read the [input debugger guide](https://github.com/coryparrry/Intents/blob/main/docs/wiki/Input-debugger.md) for details.

To refresh these generated files, download the two-input reproduction from the recorded example as `Pair.json`. Run these commands from the repository root for the script and test.

```sh
swift run intents-bench example --mac-check > examples/OneLetter/Check.swift
swift run intents-bench example --swift > examples/OneLetter/Tests/RefundTests/RefundRegressionTests.swift
```
