# Tasks

- [x] Implement owner-scoped coverage comparison and API.
- [x] Add Merchant selection and preview.
- [x] Verify SQL, HTTP and browser behavior.

Evidence includes 543 isolated migration checks, 509 runtime checks, 32 focused
Chrome and HTTP checks, three web builds, canonical OpenAPI validation and
successful live and fast checks. The sampled client property caught 4/4
planted defects. SQL verifies deactivation, authorization, no writes and
coverage after saving. Native rendering remains unverified.
