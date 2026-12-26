# Operator policy management hub

## Scope
- Add a dedicated `السياسات` (`#/policies`) route in `@bthwani/operator`, separated from visual design (`#/appearance`) and financial ledger execution (`#/ledger`), as the first authoritative vertical slice of Issue `#85`.
- Keep single write authority at the owning domains (no duplicate commission or appearance forms):
  - **Finance (`#23`)**: readback of experimental Store commission settings via `GET /operator/commissions`. Select a Store by name and ID to inspect its current rate, with a shortcut to `#/ledger?storeId=…`. The shortcut preselects the Store and leaves the rate blank for explicit entry.
  - **Appearance (`#29` / `#58`)**: live readback of the published Merchant personalization policy (`published.personalAllowed` and `publishedRevision`) via `GET /operator/appearance/apps/merchant` with a shortcut to `#/appearance/merchant` that selects the Merchant application.
  - **Pending owner-approved policies**: explicitly display Commerce cancellation/refund rules (`#52`) and Identity privacy/retention/account-rights controls (`#53`) as not yet active, without inventing default commercial or legal terms.
- Keep the policy surface focused on broad decisions in business language. Daily work and Merchant Store settings remain in their existing workspaces. Pending decisions are informational and do not activate terms.
- Enforce `401` / `403` auth boundaries and preserve successful readbacks on partial failures with explicit manual refresh.

## Acceptance
- Operator can navigate to `#/policies`, inspect live owner-backed commission summary and Merchant personalization readbacks, refresh them, and jump directly to `#/ledger` or `#/appearance`.
- Opening Merchant personalization selects the Merchant editor. Failed reads show their own unavailable state without hiding successful sources or presenting stale values.
- Unauthorized (`401` / `403`) errors trigger the Operator session handlers cleanly.
- `pnpm run check:fast`, `pnpm --filter @bthwani/operator run build:web`, and `operator-navigation-browser.cjs` pass against the running local `preview` environment.

The policy workspace navigation and partial read failure/retry passed
`operator-navigation-browser.cjs` against the synthetic preview with
`BTHWANI_BROWSER_CHANNEL=chrome` at 320, 430 and 1200 pixels.
The Operator Web build and `check:fast` passed. Vite reports a large
application chunk, which remains a performance improvement opportunity.

The Merchant application editor compares published and draft personalization
for a synthetic account with and without a saved color. The comparison is
local and does not publish or change personal preferences. The appearance
owner enforces the published policy when a Merchant changes a preference.
The disposable HTTP qualification verifies draft isolation, publication,
denied personal changes, stale revisions and restoration of the saved color.
An unconfirmed Appearance write locks editing and publication until a fresh
read succeeds. The editor retains the uncertainty message and offers reload.

## Owner readback freshness

Publishing a changed Merchant personalization policy requires confirmation.
The confirmation explains how saved personal preferences will be applied.
Canceling leaves the saved draft and published policy unchanged.
Restoring a Merchant appearance version also confirms immediate publication
because the restored version may change the personalization policy.

- Returning to Policies after a Finance commission change or Merchant appearance publication reads the respective owner again and preserves the selected Store when available.
- Refresh, window focus and becoming visible revalidate active readbacks independently. A failed read clears its previous value and can be retried.
- Responses from an earlier visit or refresh cannot replace a newer read or trigger session handling after leaving the workspace.
- Verify owner writes, fresh reads, delayed responses and partial failure recovery through the actual Operator browser and API with synthetic data.
