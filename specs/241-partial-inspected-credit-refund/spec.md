# Partial inspected internal credit refund

[Finance #23](https://github.com/riqobth/bthwani/issues/23) owns the financial
posting and [Store Orders #52](https://github.com/riqobth/bthwani/issues/52)
owns return inspection. An authorized Finance operator reviews an inspected
partial return and records its synthetic refund to the original internal wallet.
Customer and Merchant read the receipt in their authorized order views.

## Scope

Extend the single-line, settled wallet order in [240](../240-inspected-credit-refund/spec.md).
The immutable inspection covers fewer units than sold. Require current
attestation, original payment and settlement, captured synthetic agreement and
available original funding. The original Customer and Merchant cannot approve.
The refund uses the exact unit price and allocates the original commission in
proportion to returned units, rounding down in minor units. The remaining
commission stays with the unreturned units. This is a synthetic policy only.

One inspection and refund per order are supported. Multiple lines, successive
partial returns, cash, mixed tender and external providers require separate
allocation and policy decisions. Preserve the existing full refund path and
prevent cross-path request reuse.

## Acceptance

Verify exact original postings and quantities, balanced reversal, authorization,
funding limits, concurrent requests, replay, changed evidence and restart.
Exercise Operator confirmation and recovery and Customer and Merchant readback
through real HTTP and browsers. Record remaining limitations in the owning issues.
