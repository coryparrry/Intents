# Integration evidence

The independent planreview agent accepted the combined plan under maintainer delegation on 28 December 2026 at 20:07:56 UTC. It verified that 85c91317c contains main 5cdc34742 and compared the original lesson at 9dfb52c9c with the local tutorial checkpoint. No material findings. The original local plan is [repair evidence](repair-evidence.md) to avoid a case-insensitive filename collision.

| Artifact | Accepted Git blob |
| --- | --- |
| [Intent](intent.md) | 315ceb08d986322f118b5622b0d6c92b6dc07943 |
| [Specification](spec.md) | d65274ba09bd4a756802bcb7f1130f8e07f3b10c |
| [Plan](plan.md) | 8cbd94352271e37652b19ad59fefc6554097d762 |

## Integration decisions

The [inline tutorial](../2026-12-28-feature-tutorials/inline-review.md) and [original integration](../2026-12-27-guided-debugger/intent.md) establish the current controls and hosted UI exception. The older modal UI test would assert the opposite of the approved experience. The existing recorded walkthrough now seeds a single prompt and verifies its return after Done. The spoken representation stays separate from the diff, while a dedicated copy action uses the exact input.

The new freshness check detected that the Vite version on main emits a different offline UI. Regenerating it twice produced matching output. The website dry run checks each sitemap URL, uniqueness and inclusion of the refund replay. The debugger already checks cancellation after its final callback on this branch.

## Combined pre-push verification

The router selected full coverage for the diff from 5cdc34742. The 29 Python modules and two macOS modules selected by `script/ci_routes.py` ran via `python3 script/ci_run_tests.py python` with the emitted selections. All 402 Python tests and 13 macOS tests passed. `CI_TEST_SELECTION='["*"]' python3 script/ci_run_tests.py swift --scratch-path .validation/integration/swift` passed 241 tests.

- `npm ci --prefix Tools/DocstringCoverage --ignore-scripts --no-audit --no-fund`, `python3 script/docstring_coverage.py --minimum 81` and `python3 script/changed_function_docs.py --base origin/main` passed with 3,076 documented functions and 518 changed functions.
- `go run github.com/rhysd/actionlint/cmd/actionlint@v1.7.12 -color -ignore 'label "xcode-27" is unknown'`, `shellcheck script/*.sh` with CI version 0.9.0, `python3 -m compileall -q examples` and Git diff checks passed. Local ShellCheck 0.12 reported SC2337 on the existing symbol upload pipeline. The uploader is unchanged.
- In website, Node syntax checks for app.js, demo-data.mjs and demo-interactions.mjs, `node scripts/inline-styles.mjs --check` and `node --test tests/*.test.mjs` passed with 43 tests.
- Hosted UI execution remains selected for native-intents, review+runs, suite-editor and traces. The maintainer excluded local UI execution. Live providers, signed Siri, remote devices and release packaging remain outside this verification.
- In plugins/apple-foundation-evals, `npm ci --no-audit --no-fund`, `npm run typecheck`, `npm run build:ui`, `git diff --exit-code -- ui/app.html` after staging regenerated output, `npm test`, `npm run test:native` and packaging passed. All 318 JS tests passed. The native process protocol completed an on-device inference. No provider credentials were required.
- Xcode built the FoundationEvals Debug scheme for testing with ad hoc signing and isolated derived data. `CI_TEST_SELECTION='["FoundationEvalsTests"]' python3 script/ci_native_tests.py` ran against those products. The result bundle reports 1,179 passes, 6 skips in document live and quality tests, and no failures. The 24 tutorial tests passed. UI tests compiled.
- `bash script/ci_production_evals.sh` passed 89 tests and 98 CLI assertions, including 10,000 fixture responses with no duplicate execution. `bash script/ci_sdk_consumer.sh` built a downstream client of the three public library products.

## Independent code review

On 28 December 2026 the independent integrationreview agent approved the diff from 5cdc34742 to a9449c1834079e98b233a6d7ed23038e8601da3a (tree 083fb8c92469fb0004fbb1e4481dfa412660f3e6). No material findings. The reviewer traced tutorial completion and draft preservation, exact copying, job control races, judge binding, latency and settlements. The privacy pass checked external disclosure and fixed telemetry categories. The plan pass checked the three accepted blobs, test evidence and package boundaries. Only this verification record changed afterward. Hosted UI, current-head CI and human merge approval remain separate.
