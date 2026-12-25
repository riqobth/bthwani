# Consistency review

Performance counts completed orders by current status and creation time. The
existing top-five list is grouped by historical title and unit. Only a matching
current discrete offer can receive a suggestion. The catalogue owns the stock
attention threshold. The new read does not change stock or authorize purchases.
The existing performance endpoint remains compatible. Empty suggestions apply
only to the five historical offers in the selected period.

## Verification

- Go tests cover scoped and mismatched periods, changed and measured offers,
  malformed snapshots, missing grants, and deterministic stock ordering.
- Client tests reject inconsistent scope, data and ordering.
- A disposable local Store and synthetic orders passed the real Chromium
  journey at 320, 390 and 1100 pixels, including a foreign Store denial,
  changing the period and opening the existing stock editor.
- Local Postman CLI 1.83.0 passed 5 HTTP request cases and 11 assertions,
  including invalid period and unauthenticated requests.
- 100x detected all 6 targeted Go mutations. The first run missed the
  independent period field guard, so an explicit test was added.
- The screenshot passed the local Impeccable detector. No authorized Android
  device was available. This capability does not forecast demand, include
  measured stock, or create purchases.
