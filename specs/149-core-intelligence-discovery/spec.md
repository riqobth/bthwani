# Domain intelligence and Arabic offer discovery

## Outcome

Advance [#60](https://github.com/riqobth/bthwani/issues/60) with useful
intelligence owned by the relevant domain. Across Customer, Merchant, Captain
and Operator, reuse authorized context and derive safe defaults to reduce
repeated entry. Preserve explicit review for consequential actions.

## Current increment

Catalog ranks published Store offers by exact ID, exact title, title prefix,
title match and other matching tokens. Arabic diacritics, alef variants and
Arabic/Persian digits are normalized for search only. Ties use offer ID.
Customer consumes the ranked results with a bounded search input, delayed
requests, stale-response protection and explicit retry on failure. Existing
checkout validation remains authoritative. No model or paid provider is used.

## Acceptance and remaining work

- Verify publication and Store scope, deterministic ranking, empty results,
  invalid input, malformed responses and outage behavior.
- Verify the actual browser journey and retained cart behavior against a
  compatible synthetic runtime before claiming integrated acceptance.
- Continue owner-backed defaults and explainable recommendations for Merchant,
  Captain and Operator, and budgeted basket comparisons for Customer. Validate
  each at its domain owner with permissions, freshness and recovery evidence.
- Forecasts and optional assistants require separate quality and cost evidence.
  Model activation, paid usage and production release remain owner decisions.
