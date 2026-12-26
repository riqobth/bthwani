# Captain pickup location

## Scenario
An assigned Captain sees the Store's published address captured when dispatch began, before travelling to collect an order.

## Requirements and acceptance
- Capture the published Store name, city and address when a delivery offer is first created. Preserve the snapshot across retries and reassignment.
- Expose it only to the assigned Captain before pickup, with an opt-in contract. Never expose customer information to an offer.
- Do not infer a location for older deliveries or unavailable published Stores. Show guidance to confirm with the Store when absent.
- Show the address as the published Store location, with guidance to confirm the collection point. Preserve existing custody and authorization rules.
- When the snapshot is absent, require a separate explicit confirmation that the Captain checked the location with the Store and physically received the order. Canceling or changing the task revision clears the confirmation. The server remains responsible for assignment and custody authorization.

## Scope
The published Store address is the current dispatch location. Branch-specific delivery routing remains separate. No existing records are rewritten.
