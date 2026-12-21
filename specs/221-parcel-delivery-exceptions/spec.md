# Parcel Delivery Exceptions and Return Lifecycle

Issue: #57 (`logistics`, independent courier journeys)

## Problem
Once a parcel is picked up (`in_transit`), there is no authorized workflow to record a failed delivery attempt (recipient unavailable, invalid address, refused, damaged, or other), pause delivery confirmation, retry delivery with a fresh handoff code, or close the parcel as returned to sender.

## Requirements
- Extend `logistics.parcel_requests` status enum with `exception` (active, captain retains custody) and `returned` (terminal, moves to Customer history).
- Record `exception_reason`, `exception_note`, `exception_count`, and `exception_at` with database CHECK constraints.
- Only the assigned active Captain can call `report_exception` from `in_transit`, `retry_delivery` from `exception` back to `in_transit`, or `mark_returned` from `exception` to `returned`.
- Entering `exception` clears `handoff_code` so a stale code cannot confirm delivery; retrying delivery rotates a fresh `handoff_code`.
- Stale revisions return `409`; unauthorized or foreign captains return `403`/`404`; invalid reasons or notes return `400`.
- Customer, Captain, and Operator views display the new statuses, exception context, and allowed next actions.
