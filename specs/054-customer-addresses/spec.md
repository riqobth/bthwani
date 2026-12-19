# Customer saved delivery addresses and recipients

[Store operations #54](https://github.com/riqobth/bthwani/issues/54) · [Checkout #52](https://github.com/riqobth/bthwani/issues/52) · [Experience #29](https://github.com/riqobth/bthwani/issues/29) · [Plan](plan.md) · [Verification tasks](tasks.md)

## User scenarios

1. A Customer saves delivery addresses (label, active service area, street address, recipient name, default flag) in their account and can edit, set default, or delete them.
2. When checking out for delivery at a Store, the Customer sees saved addresses matching the Store's service areas for one-tap fill, while addresses outside the Store's service areas are clearly marked and manual entry remains available.
3. Switching accounts or logging out clears saved address state immediately with zero cross-account leakage. Editing or deleting a saved address never mutates an already-committed order's delivery destination snapshot.

## Acceptance

- `geography.customer_addresses` enforces owner isolation, a maximum of 20 addresses per person, a single default address per person via partial unique index, and active city/service-area validation on create and update.
- Existing saved addresses whose service area is later deactivated by an Operator remain readable with `serviceAreaActive: false` and cannot be used for new checkouts until updated.
- `scope_runtime` has no direct write access to `geography.customer_addresses`.
- A temporary address read failure is not an empty address book: show retry guidance, block address creation or editing while required data is unavailable, and restore the same list when the read recovers. Do not block unrelated account reads or manual checkout solely because enrichment failed.
- In checkout or the saved-address form, changing a previously chosen service area requires re-entering the street address. Keep the recipient and label, keep the street for a same-area selection, and allow one-tap replacement with another eligible saved address. Never apply this rule to committed snapshots.

- Refreshing a Store preserves an unfinished address for the same service area and disables new checkout until fresh data arrives. If that service area is no longer eligible, the street must not follow the fallback area. Preserve the recipient and require the Customer to enter a street or select a currently eligible saved address before confirming.

- The new-address form appears before the list; edit opens inside the selected address card. Keep one editor active until the Customer saves or dismisses it so another address action cannot overwrite that draft.
