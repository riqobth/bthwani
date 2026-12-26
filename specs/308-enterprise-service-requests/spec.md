# Enterprise service requests

> Retired by the owner decision of 2026-12-26. See
> [retirement scope](../346-retire-enterprise-services/spec.md).
> This specification remains as historical context.


Owner [#57](https://github.com/riqobth/bthwani/issues/57), product decision 68 and quote consent decision 69.

## Scope

Customers can request an independently configured service, provide the locations and private PDF documents required by its policy, review an explicit quote and accept the exact unexpired revision. Operators manage service policies separately from reviewing requests and issuing quotes. This workflow creates no payment, dispatch, invoice or financial posting.

## Requirements

1. Policies have immutable revisions, explicit activation, location requirements, required document kinds, quote terms and cancellation terms. No service, rate or policy is seeded. New requests use the latest active revision and retain it.
2. A request has a Customer-scoped idempotency key. Repeating the same intent returns its current receipt. Reusing the key for different intent conflicts. Both locations are required when the policy requires them. Any supplied locations must be complete, finite and within geographic bounds.
3. Only the owning Customer can upload a required PDF, up to 1 MiB. Documents are private to the owner and the authorized Operator view. Replacing a document invalidates the current quote. Document bytes never appear in list responses.
4. An authorized Operator issues an explicit amount, currency, scope and expiry after the required documents are present. The quote is immutable. Repricing creates a new revision and invalidates prior approval. Quote retries bind the actor, revision, key and complete intent.
5. Customer acceptance locks and checks the exact current quote and its expiry. Repeated acceptance returns the original commitment. Cancellation is allowed before acceptance. Accepted cancellation, execution, correspondence and invoicing require separate owner-backed workflows.
6. Lists are scoped, bounded and paginated. Failed and delayed reads must clear stale private content. Unknown writes preserve their original intent and are recovered through authoritative readback or an explicit identical retry.

## Reference decision

The existing parcel owner supplies useful identity, quote and recovery patterns. The inspected [Customer Portal](https://github.com/samriqobth/customer-portal) revision `13d0e941197d003d4e894e93f41fdb41a0cd67c7` contains `server/src/Http/Controllers/Internal/v1/ServiceQuoteController.php` and `DocumentController.php`. Its quote selection delegates to Fleet-Ops, and its document view is account scoped. BTHWANI adapts the scoped ownership and quote review, and keeps its own policies and immutable snapshots in Logistics. No external code, Stripe checkout, public file storage or real terms are imported.

## Acceptance

- PostgreSQL proves role denial, no default offerings, policy revision history, complete location and PDF validation, idempotency, private readback, quote expiry and replacement, acceptance and pre-acceptance cancellation.
- Go tests prove strict request parsing, error mapping, scoped document download and safe input bounds.
- Customer and Operator must complete the actual synthetic request, document and quote journey through the API and database. Verify interrupted responses, unauthorized access and changed terms. Keep execution, invoicing and financial settlement open until separately verified.
