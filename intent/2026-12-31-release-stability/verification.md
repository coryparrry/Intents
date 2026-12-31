# Release stabilization evidence

The independent non-author /root/stability_plan accepted intent.md, spec.md and plan.md together under delegated maintainer authority at 2026-12-31 11:48:59 UTC. Revision e690eb721e6a9710f240bb89ee3d6b2aa50b9040 against 7613c99c908e4ec789d231e0a168083394f5b33b. No material findings. Exercise alternating sides, mixed review and failed checks, errors, 499–501 requests and both reassessment directions. The decision covers implementation only.

## Reproduction on e690eb721 with added tests

Xcode Debug run red, 17 passed, four failed, one live opt-in skipped. Per side the frozen comparison produced six passes, two failures and two errors instead of two passes, six failures and two errors. Missing calls produced no search warning. A selected 501-turn conversation reached the injected executor. The successful AI reassessment read “All responses passed their checks”. All four are reproducible without real data.

Use a fresh D and a local PACKAGES directory containing the pinned dependencies. All native commands use the following options. Both focused runs select the two classes below with distinct result bundle paths.

```sh
native=(nice -n 15 xcodebuild -quiet -jobs 3 -project FoundationEvals/FoundationEvals.xcodeproj -scheme FoundationEvals -configuration Debug -destination 'platform=macOS' -derivedDataPath "$D/Build" -clonedSourcePackagesDirPath "$PACKAGES" -disableAutomaticPackageResolution -skipPackageUpdates CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= COMPILER_INDEX_STORE_ENABLE=NO GCC_GENERATE_DEBUGGING_SYMBOLS=NO DEBUG_INFORMATION_FORMAT= SWIFT_SERIALIZE_DEBUGGING_OPTIONS=NO)
focused=(test -parallel-testing-enabled NO -only-testing:FoundationEvalsTests/PromptToolWorkflowTests -only-testing:FoundationEvalsTests/JudgmentCorrectionPersistenceTests)
"${native[@]}" "${focused[@]}" -resultBundlePath "$D/red.xcresult"
```
