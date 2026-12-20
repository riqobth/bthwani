# Parcel quote approval

## User scenario

The Customer reviews the Operator's price before a Captain can accept a parcel. A changed quote requires another approval.

## Requirements

- Bind approval to the current quote revision and the requesting Customer.
- Hide unapproved offers from Captains and reject direct acceptance.
- Clear approval on repricing or cancellation. Preserve already assigned custody.
- Allow an unchanged approval to be retried after a lost response.
- Show the price and require explicit confirmation in the Customer application.

## Acceptance

- PostgreSQL checks ownership, stale approval, repricing, retry and custody.
- HTTP tests cover concurrent assignment after approval.
- The browser exercises the Customer approval and Captain handover.
