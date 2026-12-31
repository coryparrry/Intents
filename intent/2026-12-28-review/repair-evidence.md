# Local review repairs

The 28 December review covered e3708b729 plus the in-progress tutorial. The scope is the 38 indexed findings. The withdrawn IPv6 concern, duplicate SDK items and invalid-caller note are excluded.

## Implementation and risk

| Findings | Paths and behavior | Risk and check |
| --- | --- | --- |
| PE-01, PE-08 | NativeProductionExecutor, EvaluationStore and ProductionWorkspaceStore freeze effective case criteria and distinguish same-model judge identities. | A semantic override must resolve the approved independent judge. Older frozen jobs resolve conservatively. Exercise the native worker admission and scoring revision tests. |
| PE-02, PE-09–12 | ProductionExecution, ProductionRequestDeadline, ProductionProgress, ProductionAnalysis and ProductionEvalsCLI check worker selection and deadlines, pause on provider stops and avoid verifying idle datasets. | A request already dispatched may still finish. Preserve uncertain evidence. Test lease phases, journal delays, explicit mismatches and interruption. |
| PE-03–07 | ProductionEvals storage, review audit, reporting, CLI and native result details preserve unknown latency and costs, separate estimates, settle outstanding charges and bound optional cohort details. | Only verified amounts settle bills. Check old interrupted records, mixed retries, duplicate settlements, missing CLI options and late required cohorts. A report can omit optional groups with a notice. |
| DATA-01–04 | EvaluationStore, MCPWorkspaceControl, EvaluationDocumentDraft and DocumentSuiteView protect unresolved checkpoints, remove obsolete critical IDs and reuse linked definition paths. | Unreadable active-run markers block new runs until recovered or moved. Test relaunch, save, re-import and relink. |
| DATA-05, DATA-09 | EvaluationCaseImporter rejects trailing text after closing quotes and counts structurally valid JSONL rows. | Valid escaped quotes and all supported newlines must survive. Check physical line numbers and preview limits. |
| DATA-07–08 | EvaluationStore and JudgeConnectionsSettingsView invalidate stale check responses and refuse deletion when registered suites cannot be inspected. | Fail closed on unavailable suites. Exercise delayed checks and unreadable records. |
| UI-01–05 | ProductionJobs validates completion in the control transaction. Workspace views poll saved jobs, protect review drafts and cancelled CSV selections, expose exact input copying and defer empty attention results. | Explicit administrative revocation remains available. Exercise completion races, partial drafts, cancelled pickers, pasteboard contents and incomplete inventories. |
| INT-PB-01–03 | PromptBench test generation and runners distinguish discovery plans, propagate final callback cancellation and count either side of partial pairs. | Typecheck formerly colliding exports and test both execution orders. |
| SDK-01–02, SDK-06–07 | MacIntentTesting, its CLI and FoundationEvalsDeveloper require complete Siri and Xcode evidence, end failed dispatches and bound file reads. | Synthetic exports and imports cannot qualify a live device. Test failed Xcode outcomes, dispatch errors and sparse files. |
| CI-P01–03, CI-P05–06 | GitHub workflows, plugin launch script, CI routes and ci_sdk_consumer.sh enforce UI freshness, atomic runner publication, external library imports, published release wording and website checks. | Concurrent cold hosts can compile in parallel. Only one publishes. Check orphan recovery, stale bundles, missing assets and an external SwiftPM client. |
| CI-P04 | EvaluationReviewUITests follows the recorded example through the actual debugger and comparison controls. | The PR supersedes the original sheet. Check that the earlier single prompt returns unchanged after Done. The four tutorial entry files select the review class. |

## Original local verification before integration

- The final Xcode build for testing compiled both test bundles. 223 tests in 13 selected native suites passed with UI automation excluded.
- Production qualification passed 89 tests including 10,000 examples and 98 CLI assertions with real local worker processes.
- The portable package passed 238 tests with the live Siri suite excluded. The exported test fixtures typechecked. A separate SwiftPM client linked all three library products.
- Plugin typechecking, offline rebuild and 318 tests passed. Website syntax, inline styles and 40 tests passed. The sitemap test now compares every submitted path against the current dry-run list.
- 147 routing, workflow, source membership and documentation tests passed. The shared source map has no changed canonical entries.
- Independent review prompted additional checks for legacy zero latency, retry charge subtotals, oversized stop evidence and the tutorial prompt selector.
- No live provider, Siri, release, deployment or remote workflow was invoked.
