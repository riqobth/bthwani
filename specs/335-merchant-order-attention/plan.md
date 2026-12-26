# Plan

## Reference decision

Fleetbase Storefront `574e06c441e97072e30fcb30eea55416fb140de1`,
`server/src/Http/Controllers/AnalyticsController.php::attention`, reads actionable
records across the authorized Store and identifies the oldest pending work.
BTHWANI's existing order workspace sorts only the current page. Adapt the
read-only attention principle to Commerce's own order, custody and inspection
facts. Keep writes in existing transitions. No upstream code is imported.

## Implementation

1. Add a scoped Commerce read projection over the current order and follow-up
   facts. Bound and deterministically order the result before returning it.
2. Publish a separate typed HTTP read and validate its scope and reason order.
3. Show the five reasons in Merchant orders, opening the existing order lookup.
   Retire the page-only priority control and preserve history pagination.
4. Verify scoped SQL, HTTP, client and real browser failure and recovery paths.
5. Keep attention independent of the current order page. Refresh on order
   changes, explicit refresh, app resume and the active workspace interval.
   Discard responses from previous scopes and refresh attempts.
