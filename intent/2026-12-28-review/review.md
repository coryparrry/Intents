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
