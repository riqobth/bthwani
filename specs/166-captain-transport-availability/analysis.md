# Analysis

The existing transport offer functions checked active Captain status while Store delivery also required the current receiving window. Acceptance now checks the locked Captain record after acquiring the target row. Existing assignments remain accessible when the receiving window ends. No vehicle certification or new financial policy is inferred from availability.

## Verification

- PostgreSQL migration qualification passed 284 checks, including a real concurrent availability stop and rejection of both waiting acceptance operations.
- Focused HTTP and Chrome passed 59 checks, including stop, resume, offer visibility and existing ride/parcel journeys.
- Customer, Captain and Operator Web builds passed, as did check:live and check:fast.
- Native device qualification remains open. Synthetic data only.
