# Verification tasks

| Step | Exercise | Expected evidence |
| --- | --- | --- |
| T01 | Run [locked migration verification](../../tools/locked-migrate/verify.py) with the [delivery fixture](../../backend/database/tests/delivery_sources.sql). | Both pools complete, prior order and ledger state survive upgrade, and runtime has no direct order access. |
| T02 | Regenerate sqlc and both OpenAPI consumers. Run [Go task tests](../../backend/internal/modules/fulfillment/delivery_test.go) and [client tests](../../packages/api-client/src/product-client.test.cjs). | Legacy omission, known pools, malformed responses and stage-specific privacy are covered. |
| T03 | Run the [runtime harness](../../tests/journeys/merchant-store-access/qualification/verify_dev.py) with the delivery browser enabled. | A competing Store revocation blocks the claim until commit. Reinstatement keeps the offer revision. |
| T04 | Exercise [Chrome delivery](../../tests/journeys/delivery/delivery-browser.cjs) with separate Customer and Captain sessions and authenticated Merchant transitions. | A saved platform order reaches receipt, the task clears, stock is consumed once and the wallet holds the agreed amount. |

Use the [local qualification environment](../../docs/DEVELOPMENT.md#continuous-live-development) and synthetic accounts. Integration and wider fleet acceptance remain on [#55](https://github.com/riqobth/bthwani/issues/55).

T05 verifies legacy and opt-in checkout reads against the original saved command in PostgreSQL and HTTP.

T06 exercises Merchant sign-in, acceptance, preparation and handover authorization in the real Merchant Web app during the platform delivery journey.

T07 exercises Captain account/task read failures in the polling tests and a real task-read outage in Chrome. The authenticated board hides the previous destination and actions, restores the current assignment automatically, then reconciles a deliberately lost decline response against actual Fulfillment state without a second write.

T08 races a real Merchant handover authorization against an already displayed Captain decline after claim. The obsolete command is rejected, its confirmation and destination are hidden while the read is pending, and the Captain continues from the currently authorized task without relaxing custody rules.

T09 interrupts the active Merchant orders read and the response to a real accepted order. Chrome shows an unavailable board, permits a fresh read, then recovers the actual accepted state without replay. The isolated Customer read verifies the revision and SQL verifies one inventory reservation.

Exercise Merchant confirmation cancellation, refresh and commit with real orders. Verify no write before confirmation, exactly one rejection and stock release afterward, and no change to Captain assignment after dismissing a reassignment prompt.

Use localized digits and uppercase letters in the actual Customer/Captain handoff journeys; assert the platform request contains the original exact proof. Unit-test that localization never accepts shorter proofs, separators, controls, non-hex or extra characters.

For a confirmed rejection, lose the command response after commit and fail the first stock read. Verify the order is still shown as rejected, old stock cannot be edited, and a catalogue-only retry shows the released quantity with exactly one stock release in PostgreSQL.

After losing a committed Merchant reoffer reply, verify the Merchant reads the offered state rather than resending. The original Captain sees only the service area until a second Captain claims; then only the new assignee sees the destination. Continue pickup and Customer receipt, and verify one reoffer, two claims, one hold and one stock consumption.
