# Plan

## Reference decision

Reuse the existing Commerce Operator monitor and Fulfillment delivery progress
projection. Its current descending ID page hides older expired offers from
dashboard attention. Adapt the scoped attention approach inspected in Fleetbase
Storefront `574e06c441e97072e30fcb30eea55416fb140de1`,
`server/src/Http/Controllers/AnalyticsController.php::attention`. Fleetbase
does not determine BTHWANI's delivery state or reassignment permission.
No upstream code is imported.

## Implementation

1. Add a bounded read of current ready orders with expired delivery offers,
   ordered by creation time and ID before applying the limit.
2. Expose a typed Operator-only HTTP read and validate the result.
3. Update the existing dashboard and navigate to exact or filtered dispatch
   details. Preserve the current dispatch transitions.
4. Verify ordering, access, failure, recovery and real navigation.
