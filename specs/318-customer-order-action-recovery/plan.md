# Plan

Keep recovery in the Customer order history, backed by the existing exact-order
reader and domain operations. Persist bounded, account-scoped checkpoints before
sending a write. Reconcile each checkpoint through an authorized read and offer
an explicit retry only when the original action is still valid. Use browser
session storage on Web and the device-only secure store on native targets.

## Reference decision

Fleetbase revision `556f3ae88c36b7e457db10739d890f08590d82b9` was previously
reviewed at `addon/services/storefront-order-actions.js` and
`addon/components/storefront/order/actions.js` in spec 287. Those paths provide
contextual actions and order hydration. BTHWANI retains its authorized reader,
financial idempotency and cancellation revision checks. No Fleetbase code is
imported.

Verify the pure transition and storage rules, Customer typecheck, and a focused
real-browser journey with durable database readback. The other role applications
do not own these Customer actions.
