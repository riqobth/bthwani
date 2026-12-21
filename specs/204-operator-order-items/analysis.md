# Verification and decisions

The detail reads immutable Commerce order lines by exact order ID. It does not expose customer, address, stock identity or custody proof. The HTTP handler checks active Operator access before the read. The database projection follows the existing Operator monitor trust boundary.

The server limits the read to 51 lines and rejects an oversized result. The client validates the exact order, bounded line count, unique ascending item IDs and each line. A zero price remains valid. Discounts can make the order total differ from the sum of the lines.

The drawer loads on demand and discards results when closed. Denial, missing order and transient failure have separate states. The browser journey covers failure, denial, retry and successful display. The focused synthetic HTTP and browser qualification passed 46 checks.

100x sampled eight mutations of the standalone response scope predicate and caught all eight. The client validation tests cover malformed, foreign and excessive responses. The locked migration verifier passed 358 checks, including the v175 historical-price and privilege fixture. The live Operator browser journey and built browser journey passed. check:live and check:fast passed.

The initial bundled Chromium launch lacked a usable sandbox. The supported Chrome channel passed. Live startup initially lacked offline package metadata. A frozen online install with scripts disabled populated the cache, and the standard live startup then applied the additive migration and restored the API and Operator. No approval settings changed.
