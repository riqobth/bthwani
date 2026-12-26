# Implementation plan

- Scope: `apps/customer/src/features/shopping/GlobalShoppingScreen.tsx`,
  `apps/customer/src/features/orders/CustomerOrders.tsx`, and audit record
  `docs/audits/COMPETITOR-TAWSEELONE-2026-12-21.ar.md`.
- Global shopping UX:
  - Add an accessible quantity stepper (`إنقاص الكمية`, `زيادة الكمية`) beside
    the numeric quantity input, clamped at minimum `1`.
  - Add per-field inline validation errors (`url`, `options`, `quantity`,
    `destination`) with `role="alert"` directly below the corresponding field,
    replacing the single generic validation banner on submit.
  - Explain the quote-first workflow honestly inside the creation card
    (product cost, international shipping, duties, local delivery, and Yemen
    estimated delivery time are reviewed in the quote before acceptance).
  - Add clear loading (`SkeletonCard` + `role="status"`) and empty
    (`EmptyState`) states without hiding checkpoint recovery.
  - Add character length limit and hint (`500`) on options text and `2048` on
    product URL.
- Orders-to-carts shortcut:
  - Read non-empty store cart counts from `book.drafts` strictly when
    `book.drafts.owner === scope`, and show a quick action linking to `/` so
    customers can jump to `سلاتي` directly from `طلباتي`.
- Cross-app notes:
  - Merchant and Captain Tawseel One apps are gated behind sign-in (BLOCKED);
    preserve existing BTHWANI Merchant sign-in (`8aa41e1d`), Captain mission
    controls, and Operator shopping/feasibility views without speculative edits.
- Verification:
  - Run `pnpm run check:live` (typecheck + lint/checks for affected changes) and
    verify client tests and no regressions.
  - Record PASS/FAIL/BLOCKED honestly for every check and unverified surface.
