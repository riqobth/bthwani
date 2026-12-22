# Tasks

- [x] Read canonical completed orders and verified Finance evidence for the authenticated Customer.
- [x] Publish the OpenAPI contract and regenerate Go and TypeScript bindings.
- [x] Display progress in the Customer account without blocking checkout.
- [x] Verify ownership, financial evidence, uncertainty and browser readback.
- [ ] Record measured results and remaining confirmation and appeal work in #52.

## Evidence

The focused real-browser and HTTP journey passed 69 checks in 23.417 seconds.
Local Postman passed 3 requests and 12 assertions. PostgreSQL fixtures cover
wallet settlement, both cash custody models and conflicting payment evidence.
The full locked migration verifier passed 426 checks in 270.917 seconds,
including settlement concurrent with merchant suspension. The accumulated
branch check passed in 17.363 seconds.

The Finance payment-source authority is shared by settlement and qualification.
Settlement locks active authorization rows until commit. Complaints do not
remove verified orders. Risk-based checkout confirmation, appeal and the
zero-payment policy remain open.
