# Tasks

- [x] Share schedule evaluation between checkout and preview.
- [x] Expose the authorized read-only contract and Merchant editor.
- [x] Verify permissions, boundary times, no writes and browser readback.

Evidence includes PostgreSQL migration qualification (542 checks), runtime
qualification (510 checks), focused Chrome qualification (30 checks), three
web builds, canonical OpenAPI validation and the live and fast checks.
The sampled client invariant caught all four planted defects. Native rendering
has not been verified for this shared UI change.
