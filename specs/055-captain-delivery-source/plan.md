# Carry the selected pool through delivery

Commerce snapshots the choice on the order. Deriving it from membership would mislabel a BTHWANI delivery claimed by an affiliated Captain. [Fulfillment](../../backend/internal/modules/fulfillment/delivery.go) reads the value alongside the authorized task.

1. Apply [source selection](../../backend/database/migrations/00060_store_and_platform_delivery_sources.sql), [eligibility](../../backend/database/migrations/00061_captain_offer_and_custody_eligibility.sql) and [board projection](../../backend/database/migrations/00062_captain_delivery_source.sql) in sequence. Serialize claims on the order and lock qualifying Store membership for handover.
2. Older clients validate exact field counts. Preserve their response by default. The [OpenAPI](../../backend/contracts/http/openapi.json) operation `ListCaptainTasks` exposes `includeDeliverySource` for newer clients. Omit unknown historical sources. Reject invalid pool values in the [client](../../packages/api-client/src/validation/fulfillment.ts).
3. Show the recorded choice on [Mission](../../apps/captain/src/features/delivery/Mission.tsx) and during [Customer recovery](../../apps/customer/src/features/discovery/Market.tsx). Keep availability, affiliation and proof separate. The existing Merchant and Customer order views read the same snapshot.

4. Clear the visible Captain board when its identity or task read fails. Retry transient reads in the existing sequential poll; require a fresh authorized projection before bringing back controls or private fields. For Captain delivery write conflicts or missing tasks, discard the previous actionable projection before the ensuing readback. Preserve Customer partial reads and receipt error handling.

5. Recover the Merchant order board through its existing Store-scoped order and availability reads. Distinguish unavailable from empty, suppress stale commands, and read stock independently after a rejection command, including an unknown reply; offer a catalogue-only retry after read failure. No new authority, endpoint or background writer.

## Legacy checkout reads

[Migration 63](../../backend/database/migrations/00063_legacy_delivery_attempt_projection.sql) removes delivery source from the legacy projection alongside handover and destination. Opt-in retains the full original command.

Keep the Merchant confirmation inline, scoped to the displayed order and revision. Use the existing Commerce transition, clear the confirmation on refresh, and never add another dispatch or inventory writer. The server still decides whether the action is valid.
