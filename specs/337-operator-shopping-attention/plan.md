# Plan

## Reference decision

Fleetbase Storefront `574e06c441e97072e30fcb30eea55416fb140de1`,
`server/src/Http/Controllers/AnalyticsController.php::attention`, identifies
pending work across the authorized scope. It does not establish financial
obligations for BTHWANI. Adapt the scoped attention principle to the existing
Finance custody evidence projection. Preserve its policy requirement and
historical read. No upstream code is imported.

## Implementation

1. Extend the authorized Finance evidence read with a policy-required filter
   applied before pagination. Keep the existing unfiltered function compatible.
2. Add the optional HTTP filter and validate it on both sides of the contract.
3. Use the filtered read for the dashboard and retain exact evidence navigation.
4. Verify SQL, HTTP, client and the real Operator journey, including failures.
