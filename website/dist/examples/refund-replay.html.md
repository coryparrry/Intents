# One letter made the dollar sign disappear

[Open the recorded example](https://intents-workbench.coryparry.chatgpt.site/examples/refund-replay) · [Intents on GitHub](https://github.com/coryparrry/Intents) · [Project home](https://coryparry.dev/projects/intents)

The recorded example starts with a four-step tutorial. Choose **Add “R”** to see the miss, try the clearer instruction and check a new message. **Skip to report** opens the full inspector. Choose **Tutorial** to replay it.

A model on one Mac running macOS 27.4 received the same instruction twice for each input.

> What refund amount is requested? Reply with just the dollar amount.

| Synthetic message | Original | With the change |
|---|---|---|
| `Could you refund $12.40 for the broken mug?` | `$12.40` | `$12.40` |
| `RCould you refund $12.40 for the broken mug?` | `12.40` | `$12.40` |

The trigger started as a 32-character email subject. Intents removed parts of the edit, keeping a smaller version when both replies matched the same wrong answer. Six reductions left the letter R.

The added instruction was “Preserve the original notation exactly, including currency symbols, punctuation, and trailing zeroes. Output only the requested value.”

The change passed all eight email combinations, the reduced input and two separate examples twice. The recording includes 61 requests. This selected example cannot estimate a failure rate. Results can differ on other Macs.

## Check the same edit

In the replay, choose **Compare Macs**. Download and review `Check.swift` before running it on a Mac with Swift 6.2 or later, macOS 26 or later and Apple Intelligence enabled.

```sh
swift Check.swift > result.json
```

That makes eight on-device requests. Import `result.json` in the same replay to compare results locally. The file includes the macOS version, the experiment ID and verdicts. It omits prompts and replies.

You can also download a standalone Swift regression test, a two-input reproduction or a full comparison. The input debugger and Swift Testing library are in the development source. The Intents 1.8.0 installer predates them.
