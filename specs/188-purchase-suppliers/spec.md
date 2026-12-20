# Purchase suppliers

## User scenario

A Merchant registers a Store supplier and selects it when creating a purchase order. The supplier can be deactivated for future purchases while existing orders and receipts retain their original supplier.

## Requirements

- Scope supplier creation, reading and status changes to the current Store owner and access grant.
- Reject duplicate names within a Store and replay unchanged creation requests.
- Retain the supplier identity and name snapshot on new linked purchase orders.
- Prevent new orders for inactive suppliers and preserve existing order receiving.
- Keep historical orders with unlinked supplier names readable.
- Require explicit confirmation for supplier creation and status changes.

## Acceptance

- PostgreSQL verifies isolation, duplicate names, status revisions and purchase replay.
- HTTP and browser journeys verify supplier selection and purchase receiving recovery.
