# Plan

Finance extends the existing partial refund owner with per-line immutable
receipts. The forward migration preserves historical keys and full refunds.
Validate the original settlement and all line prices, then allocate by
cumulative value. Lock the order and funding accounts before posting.

Reuse existing HTTP contracts and Operator confirmation. Customer and Merchant
read each inspected line in their existing order views. Verify old receipts,
rounding, concurrent lines, insufficient funds, request conflicts and restart
with PostgreSQL, real HTTP and browser journeys.
