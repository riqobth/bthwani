# Plan

Extend the acknowledged Commerce review with one row per physically returned
order line. Store actor and timestamps internally, but expose only line,
count, and observed condition through the scoped order projections. Reuse the
existing Merchant order screen and Customer receipt. Keep finance, logistics,
and inventory untouched.
