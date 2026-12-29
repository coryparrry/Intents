# Verification

At 2026-12-29 15:52 UTC independent non-author reviewer /root/plan accepted intent.md, spec.md and plan.md together at 0aadfaa8cf7cf4c4b519ac1141a04013652a33c3 against 515e7e335 under delegated authority. Reviewed entry point, recheck replacement, cancellation, privacy and testing. Exercise pending consent, redirect refusal and simulated file isolation. No additional chat lookup available. Owner's current request and previous prompt-check record govern.

## Development checks

The route tests passed 76 cases with `python3 -m unittest script.tests.test_ci_native_routes script.tests.test_ci_routes`. The standalone preliminary Swift check caught an inaccessible private enclosing type in the generated arguments conformance. Exposing the nested Function inside the internal runner corrected it. An early probe needed the Xcode macro host and Swift Testing plugin directory. The subsequent preliminary type checks passed. These probes used an older testable local library for dependencies and temporary shims for missing Overview state. They are not a built-app test.

An isolated Swift executable linked the new runner to the cached testable app library on this Mac. Each run used a fresh on-device model session and only the indicated tool. The sample queries below are synthetic. These observations establish tool selection for those runs, not general accuracy.

| Prompt | Recorded function and query |
| --- | --- |
| Find my holiday album | searchAlbums with holiday, returned Summer Holiday, Holiday in Rome and Family Holiday |
| When am I next free? | calendarAgenda with an empty query |
| Find John's phone number | findContacts with John |
| What's overdue? | findReminders with overdue |
| Find my latest invoice | findFiles with invoice |
| Where am I? | currentLocation with an empty query |
| Find the latest news about railways | searchNews with railways |
| Check the status of order 123 | lookupOrder with 123 |

The first simulated file run listed both names without identifying the latest. We added modification dates to the sample and the real provider. A second probe with two disposable invoice files used the real directory reader, returned newest first, and the model chose Invoice B.pdf correctly. A disposable loopback service verified the exact POST path and JSON query for order 123, returning HTTP 200 and the expected body. The approval closure accepted only that query and server. No personal library, location, external news or third-party service was used.

## Boundaries

Only selected kinds become functions. The simulated branch dispatches directly to fixtures. Real sessions validate outbound isolation at configuration and read time. Each network call needs a one-shot decision and uses the existing isolated no-redirect policy. Real runs never enter the document encoder. The versioned document has no live flag, endpoint, directory, model responses or trace fields. It contains user-entered text, so the user still needs to review it before sharing. The generation token changes on stop and project reset. A stale task cannot install results after reset. A network operation already sent cannot be recalled.

The reader limits are deliberate. Files and Photos scan at most 5,000 entries. Calendar examines the next 24 hours. Web searches Google News headlines. The operating system may require broader read/write permission even for a read-only request. Manual qualification still needs a consenting test account for the private providers and a real news request. No live private records, hosted UI tests, signed distribution, release or merge are claimed.

## Live news regression

The first live lookup after the synthetic probes used only the public topic railways. The runner returned “News search unavailable.” The unqualified RSS address returned HTTP 302. The same query with explicit English UK edition parameters returned HTTP 200 and XML in a header check. Keep the redirect refusal. Reproduce with the opt-in newsWithoutRedirect case and the isolated probe. No private data was sent.

After the failing test checkpoint df2e13841, the same isolated adapter probe returned **10 headlines** using an explicit UK edition. No redirect was followed and no headline content retained. The fixed edition avoids inferring the owner's location. Added deterministic URL checks for special characters and edition selection.

## Independent code review

At 16:13 UTC on 29 December, non-author reviewer /root/review_tools checked 515e7e335..11610b5a3 against the accepted plan. The review identified three material counterexamples. Source inspection confirmed the early argument guard, discarded EventKit token and reliance on sample defaults. The synthetic harness printed false for each of “Pinned sample”, “Rejected trace” and “Fetch cancelled”. Checkpoint bc7f084ec added the regression cases and a callback seam.

* The recorder now reserves a call before rejecting an oversized query and retains only a bounded rejection message. No approval or lookup occurs.
* An asynchronous stream allows cancellation to wake the waiting task even when EventKit suppresses its callback. The deferred handler cancels the request and the scan checks a synchronized stop flag between items.
* Simulated documents include effective sample strings for all enabled successful functions. Hidden fixture fields stay excluded.

The same synthetic executable rebuilt against the fixes reported true for all three. Routing passed 76 tests, changed-function coverage passed 53/53, the property list lint and whitespace checks passed. Native verification follows separately.
