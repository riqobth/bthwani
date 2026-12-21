# Synthetic agreement preview

## Outcome

Advance [#23](https://github.com/riqobth/bthwani/issues/23) by letting an authorized Operator compare commission and Merchant net for a hypothetical Store order against its existing synthetic agreement versions.

## Scope and design

Finance owns the calculation and authorization. Read the immutable version, currency, effective interval and consent/review/scheduling evidence. Compute commission by truncating exact minor-unit arithmetic and subtract it from the sample total. The preview creates no order, posting, consent, review or activation. It does not choose terms for an order or claim that a version is effective now.

Expose a read-only Operator endpoint scoped to one Store and a nonnegative safe integer sample total. The Operator workspace selects an existing Store, enters the sample amount and displays each version's currency, period, evidence and calculated amounts. An empty result explains that no versions exist. Preserve input on failure and clear results when inputs change.

## Acceptance

- Deny non-Operators and recheck active authority at the Finance owner.
- Reject invalid amounts and retain exact results at the supported limit.
- Verify zero, rounding, multiple versions, Store isolation and unchanged ledger/evidence.
- Validate the generated contract, client response, error recovery and actual Operator interaction.
- Existing orders retain their captured terms. Real commercial decisions and activation remain outside scope.

## Implementation and verification

1. Add a read-only Finance query with active Operator authorization and exact minor-unit division. Preserve existing versions and evidence.
2. Publish the OpenAPI response and generate Go and TypeScript bindings. Validate scope, version identity and arithmetic at the consumers.
3. Add the preview to the existing Operator finance workspace using Ant Design and existing Arabic typography and RTL behavior. Retain input on failure and invalidate stale results.
4. Verify PostgreSQL authorization, boundary amounts and unchanged ledger; exercise the actual HTTP and browser journey with synthetic versions, including retry and narrow screens.
