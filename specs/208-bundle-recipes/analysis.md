# Design review

Use the existing offer identity and integer quantities. Normalize component order for replay, reject duplicate offer IDs, and preserve the original recipe even if a component later becomes unavailable. Availability is recalculated separately and can fail when an offer is paused.

The highest risks are duplicate drafts after a lost response, cross-Store access, and treating the same physical stock as independent. Draft creation must not reserve stock. A future checkout must combine all component demand with ordinary cart demand under the inventory locks and retain the recipe snapshot. Prepacked stock requires a separate recorded assembly operation.

Fresh-context review is unavailable without authorization for additional agents. Review authorization, replay, ordering and failure paths locally and record actual test evidence.

## Verification

The isolated PostgreSQL fixture passed scoped read and write denial, revoked access, reordered replay, changed input conflicts, paused offers and unchanged stock and reservations. A separate concurrent PostgreSQL probe observed the second request waiting on the first and confirmed one durable recipe. The full migration verifier is running through v186.

Go request parsing and client contract tests cover malformed data. The Merchant Chrome journey saved a recipe, lost the response, reloaded the page, retried the same command, listed the saved recipe and reopened its components for preview. check:live, check:fast and Merchant Web export passed.

The 100x review used the installed verification guidance and the real PostgreSQL concurrency probe. No exhaustive model or independent fresh-context review was performed. Publication, checkout integration and prepacked assembly remain open.
