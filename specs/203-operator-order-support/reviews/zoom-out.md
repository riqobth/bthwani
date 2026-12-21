# Stage 5 — Initial zoom out

The zoom-out reviewer found no blocker. The filtered and general SQL paths can drift in state and cursor behavior. The plan requires parity checks across all states and pages.

The inventive reviewer found that the initial query aggregated message history before pagination. Migration 00174 replaces that aggregation with a latest-message index lookup per matching case. The remaining sort grows with the number of cases for an order.
