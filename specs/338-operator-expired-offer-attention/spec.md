# Operator expired offer attention

## Outcome

The Operator can find the oldest created ready orders whose delivery offers
have expired, including orders outside the newest monitor page, and open the
exact existing dispatch workspace. Expiration does not establish the cause
of a delay or authorize reassignment.

## Acceptance

- Read current Commerce and Fulfillment monitor facts under Operator access.
- Return up to five orders ordered by creation time and ID, with an indication
  of additional work. Exclude other statuses and delivery stages.
- Show the creation time and source. Open the exact order or the filtered
  dispatch workspace. Keep writes under the existing assignment authority.
- Distinguish unavailable and denied reads from an empty list, discard stale
  responses, and permit retry.
- Verify the contract, authorization, ordering, page boundary and real Web
  navigation and recovery.
