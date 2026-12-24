# Store agreement-gap readiness

Owners [#54](https://github.com/riqobth/bthwani/issues/54) and
[#23](https://github.com/riqobth/bthwani/issues/23).

## Outcome

When a published Store has scheduled terms for the checkout currency and no
version currently applies, explain the payment restriction and offer recovery.
Keep the Customer's cart and address. Give the authorized Merchant a route to
the existing agreement view and the Finance owner for unresolved terms.

## Requirements

- Finance owns the current eligibility decision and agreement capture. Reuse
  the same effective-time and currency rules for reads and commitment.
  An unscheduled currency retains its existing fallback. Existing orders keep
  their captured terms.
- Distinguish a known agreement gap from an unpublished or inaccessible Store
  and a failed read. Public responses expose only the minimum checkout reason
  and payment choice needed. They never expose agreement IDs, rates, dates,
  review state or private Store data. A missing Store remains indistinguishable
  from an unpublished Store.
- Block checkout for a known gap, including free pickup. Explain that the
  payment arrangement is temporarily unavailable, offer recheck and preserve
  the cart and destination. Revalidate on retry and at commitment.
- An authorized Store owner sees the current scoped blocker and can open the
  existing agreement view. Show when Finance review or scheduling is required.
  Never offer Merchant activation or invent a rate, agreement, date or approval.
  Clear the scoped read on denial and allow recovery after access is restored.
- Missing or unavailable evidence never implies financial eligibility. The
  owner checks permission and current terms at each operation.

## Acceptance

- Verify active cash and wallet, future/expired schedules, currency without a
  schedule, free orders, unavailable Store and read failure against the
  authoritative checkout path.
- Verify a gap opening or closing while checkout is open, stale responses,
  retry, retained cart and a commit-time denial after a prior successful read.
- Verify owner-only Merchant read and handoff, revoked/foreign grant denial,
  restoration and no private terms in public responses.
- Exercise PostgreSQL, HTTP and affected Customer and Merchant browser
  journeys with synthetic data. Preserve historical order terms and existing
  Finance approval separation.
